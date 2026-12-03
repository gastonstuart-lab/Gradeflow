import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gradeflow/models/direct_message_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';

abstract class DirectMessageRepository {
  Future<NoticeAccessGrant?> loadAccessGrant(String uid);

  Future<List<StaffDirectoryMember>> loadStaffDirectory(String schoolKey);

  Stream<List<DirectMessageThread>> watchThreads({
    required String schoolKey,
    required String uid,
  });

  Future<DirectMessageThread> ensureDirectThread({
    required NoticeAccessGrant senderGrant,
    required StaffDirectoryMember colleague,
  });

  Stream<List<DirectMessageItem>> watchMessages({
    required String schoolKey,
    required String threadId,
  });

  /// Sends a message using [clientMessageId] as the deterministic document ID.
  /// If a reconnect retry attempts to write an already-persisted
  /// [clientMessageId], the repository treats it as already delivered and does
  /// NOT create a duplicate message.
  Future<DirectMessageItem> sendMessage({
    required NoticeAccessGrant senderGrant,
    required String threadId,
    required String body,
    required String clientMessageId,
  });

  Stream<DirectThreadReadState?> watchReadState({
    required String schoolKey,
    required String threadId,
    required String uid,
  });

  Future<void> markThreadRead({
    required String schoolKey,
    required String threadId,
    required String uid,
    String? lastReadMessageId,
  });
}

class FirestoreDirectMessageRepository implements DirectMessageRepository {
  FirestoreDirectMessageRepository({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _threadsRef(String schoolKey) =>
      _db.collection('schools').doc(schoolKey).collection('directThreads');

  CollectionReference<Map<String, dynamic>> _messagesRef(
    String schoolKey,
    String threadId,
  ) =>
      _threadsRef(schoolKey).doc(threadId).collection('messages');

  DocumentReference<Map<String, dynamic>> _readStateRef(
    String schoolKey,
    String threadId,
    String uid,
  ) =>
      _threadsRef(schoolKey).doc(threadId).collection('readStates').doc(uid);

  @override
  Future<NoticeAccessGrant?> loadAccessGrant(String uid) async {
    try {
      final doc = await _db.collection('communicationAccess').doc(uid).get();
      if (!doc.exists) return null;
      return NoticeAccessGrant.tryFromData(uid, doc.data());
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return null;
      rethrow;
    }
  }

  @override
  Future<List<StaffDirectoryMember>> loadStaffDirectory(
    String schoolKey,
  ) async {
    final snap = await _db
        .collection('schools')
        .doc(schoolKey)
        .collection('staffDirectory')
        .where('active', isEqualTo: true)
        .get();
    final members = <StaffDirectoryMember>[];
    for (final doc in snap.docs) {
      final parsed =
          StaffDirectoryMember.tryFromData(doc.id, schoolKey, doc.data());
      if (parsed != null) members.add(parsed);
    }
    members.sort((a, b) => a.displayName.compareTo(b.displayName));
    return members;
  }

  @override
  Stream<List<DirectMessageThread>> watchThreads({
    required String schoolKey,
    required String uid,
  }) {
    // A new local thread appears before its parent document is committed.
    // Opening child listeners then fails the rules' parent existence check.
    // Keep known threads responsive, but expose new ones only after the ack.
    final committedThreadIds = <String>{};
    return _threadsRef(schoolKey)
        .where('participantUids', arrayContains: uid)
        .snapshots(includeMetadataChanges: true)
        .map((snap) {
      final list = <DirectMessageThread>[];
      for (final doc in snap.docs) {
        if (!doc.metadata.hasPendingWrites) committedThreadIds.add(doc.id);
        if (!committedThreadIds.contains(doc.id)) continue;
        final parsed = DirectMessageThread.tryFromData(doc.id, doc.data());
        if (parsed != null) list.add(parsed);
      }
      list.sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
      return list;
    });
  }

  @override
  Future<DirectMessageThread> ensureDirectThread({
    required NoticeAccessGrant senderGrant,
    required StaffDirectoryMember colleague,
  }) async {
    if (senderGrant.schoolKey != colleague.schoolKey) {
      throw StateError('Cross-school direct messages are not permitted.');
    }
    final threadId = canonicalDirectThreadId(senderGrant.uid, colleague.uid);
    final ref = _threadsRef(senderGrant.schoolKey).doc(threadId);
    return _db.runTransaction<DirectMessageThread>((transaction) async {
      final now = DateTime.now();
      final existing = await transaction.get(ref);
      if (existing.exists) {
        final parsed =
            DirectMessageThread.tryFromData(threadId, existing.data());
        if (parsed != null) return parsed;
      }

      final participants = [senderGrant.uid, colleague.uid]..sort();
      final senderRoleLabel = switch (senderGrant.role) {
        NoticeStaffRole.admin => 'Admin',
        NoticeStaffRole.deptLead => 'Department Lead',
        NoticeStaffRole.teacher => 'Teacher',
      };
      final payload = <String, Object?>{
        'schoolKey': senderGrant.schoolKey,
        'participantUids': participants,
        'participantNames': {
          senderGrant.uid: senderGrant.displayName,
          colleague.uid: colleague.displayName,
        },
        'participantRoles': {
          senderGrant.uid: senderRoleLabel,
          colleague.uid: colleague.roleLabel,
        },
        'lastMessagePreview': '',
        'lastMessageAt': FieldValue.serverTimestamp(),
        'lastSenderUid': '',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      transaction.set(ref, payload);
      return DirectMessageThread(
        threadId: threadId,
        schoolKey: senderGrant.schoolKey,
        participantUids: List.unmodifiable(participants),
        participantNames: Map.unmodifiable({
          senderGrant.uid: senderGrant.displayName,
          colleague.uid: colleague.displayName,
        }),
        participantRoles: Map.unmodifiable({
          senderGrant.uid: senderRoleLabel,
          colleague.uid: colleague.roleLabel,
        }),
        lastMessagePreview: '',
        lastMessageAt: now,
        lastSenderUid: '',
        createdAt: now,
        updatedAt: now,
      );
    });
  }

  @override
  Stream<List<DirectMessageItem>> watchMessages({
    required String schoolKey,
    required String threadId,
  }) {
    return _messagesRef(schoolKey, threadId)
        .orderBy('createdAt', descending: false)
        .snapshots()
        .map((snap) {
      final items = <DirectMessageItem>[];
      for (final doc in snap.docs) {
        final parsed = DirectMessageItem.tryFromData(
          doc.id,
          threadId,
          schoolKey,
          doc.data(),
        );
        if (parsed != null) items.add(parsed);
      }
      return items;
    });
  }

  @override
  Future<DirectMessageItem> sendMessage({
    required NoticeAccessGrant senderGrant,
    required String threadId,
    required String body,
    required String clientMessageId,
  }) async {
    final trimmed = body.trim();
    final safeClientId = clientMessageId.trim();
    if (trimmed.isEmpty || safeClientId.isEmpty) {
      throw ArgumentError('Body and clientMessageId are required.');
    }
    final ref = _messagesRef(senderGrant.schoolKey, threadId).doc(safeClientId);
    return _db.runTransaction<DirectMessageItem>((transaction) async {
      final now = DateTime.now();
      final existing = await transaction.get(ref);
      if (existing.exists) {
        final parsed = DirectMessageItem.tryFromData(
            existing.id, threadId, senderGrant.schoolKey, existing.data());
        if (parsed == null ||
            parsed.senderUid != senderGrant.uid ||
            parsed.body != trimmed) {
          throw StateError('Retry must match the persisted sender and body.');
        }
        return parsed;
      }
      transaction.set(ref, {
        'senderUid': senderGrant.uid,
        'senderName': senderGrant.displayName,
        'body': trimmed,
        'clientMessageId': safeClientId,
        'createdAt': FieldValue.serverTimestamp(),
      });
      final preview =
          trimmed.length > 120 ? '${trimmed.substring(0, 117)}...' : trimmed;
      transaction.update(_threadsRef(senderGrant.schoolKey).doc(threadId), {
        'lastMessagePreview': preview,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'lastSenderUid': senderGrant.uid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(
          _readStateRef(senderGrant.schoolKey, threadId, senderGrant.uid),
          {
            'uid': senderGrant.uid,
            'lastReadAt': FieldValue.serverTimestamp(),
            'lastReadMessageId': safeClientId,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true));
      return DirectMessageItem(
          messageId: safeClientId,
          threadId: threadId,
          schoolKey: senderGrant.schoolKey,
          senderUid: senderGrant.uid,
          senderName: senderGrant.displayName,
          body: trimmed,
          clientMessageId: safeClientId,
          createdAt: now);
    });
  }

  @override
  Stream<DirectThreadReadState?> watchReadState({
    required String schoolKey,
    required String threadId,
    required String uid,
  }) {
    return _readStateRef(schoolKey, threadId, uid).snapshots().map((doc) {
      if (!doc.exists) return null;
      return DirectThreadReadState.tryFromData(uid, threadId, doc.data());
    });
  }

  @override
  Future<void> markThreadRead({
    required String schoolKey,
    required String threadId,
    required String uid,
    String? lastReadMessageId,
  }) async {
    await _readStateRef(schoolKey, threadId, uid).set({
      'uid': uid,
      'lastReadAt': FieldValue.serverTimestamp(),
      if (lastReadMessageId != null) 'lastReadMessageId': lastReadMessageId,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}

/// Deterministic in-memory repository enforcing the exact school membership,
/// participant isolation, and clientMessageId idempotency rules for Flutter tests.
class InMemoryDirectMessageRepository implements DirectMessageRepository {
  InMemoryDirectMessageRepository({
    Map<String, NoticeAccessGrant>? grants,
    Map<String, List<StaffDirectoryMember>>? directories,
  })  : _grants = Map<String, NoticeAccessGrant>.from(grants ?? const {}),
        _directories = {
          for (final entry
              in (directories ?? const <String, List<StaffDirectoryMember>>{})
                  .entries)
            entry.key: List<StaffDirectoryMember>.from(entry.value),
        };

  final Map<String, NoticeAccessGrant> _grants;
  final Map<String, List<StaffDirectoryMember>> _directories;
  final Map<String, Map<String, DirectMessageThread>> _threadsBySchool = {};
  final Map<String, Map<String, DirectMessageItem>> _messagesByThread = {};
  final Map<String, Map<String, DirectThreadReadState>> _readStatesByThread =
      {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// When true, the next [sendMessage] throws a transient network error AFTER
  /// optionally persisting (or before persisting) to test reconnect idempotency.
  bool failNextSendBeforeWrite = false;
  bool failNextSendAfterWrite = false;

  void _emit() {
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  Future<NoticeAccessGrant?> loadAccessGrant(String uid) async => _grants[uid];

  @override
  Future<List<StaffDirectoryMember>> loadStaffDirectory(
      String schoolKey) async {
    final list = List<StaffDirectoryMember>.from(
      (_directories[schoolKey] ?? const <StaffDirectoryMember>[])
          .where((m) => m.active),
    );
    list.sort((a, b) => a.displayName.compareTo(b.displayName));
    return list;
  }

  List<DirectMessageThread> _currentThreads(String schoolKey, String uid) {
    final threads =
        (_threadsBySchool[schoolKey]?.values ?? const <DirectMessageThread>[])
            .where((t) => t.participantUids.contains(uid))
            .toList();
    threads.sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
    return threads;
  }

  @override
  Stream<List<DirectMessageThread>> watchThreads({
    required String schoolKey,
    required String uid,
  }) async* {
    yield _currentThreads(schoolKey, uid);
    await for (final _ in _changes.stream) {
      yield _currentThreads(schoolKey, uid);
    }
  }

  @override
  Future<DirectMessageThread> ensureDirectThread({
    required NoticeAccessGrant senderGrant,
    required StaffDirectoryMember colleague,
  }) async {
    if (senderGrant.schoolKey != colleague.schoolKey) {
      throw StateError('PERMISSION_DENIED: Cross-school messaging blocked.');
    }
    final members = _directories[senderGrant.schoolKey] ?? const [];
    final validColleague =
        members.any((m) => m.uid == colleague.uid && m.active);
    if (!validColleague) {
      throw StateError(
          'PERMISSION_DENIED: Recipient is not provisioned in school.');
    }

    final threadId = canonicalDirectThreadId(senderGrant.uid, colleague.uid);
    final schoolMap =
        _threadsBySchool.putIfAbsent(senderGrant.schoolKey, () => {});
    final existing = schoolMap[threadId];
    if (existing != null) return existing;

    final now = DateTime.now();
    final participants = [senderGrant.uid, colleague.uid]..sort();
    final thread = DirectMessageThread(
      threadId: threadId,
      schoolKey: senderGrant.schoolKey,
      participantUids: List.unmodifiable(participants),
      participantNames: Map.unmodifiable({
        senderGrant.uid: senderGrant.displayName,
        colleague.uid: colleague.displayName,
      }),
      participantRoles: Map.unmodifiable({
        senderGrant.uid: senderGrant.role.name,
        colleague.uid: colleague.roleLabel,
      }),
      lastMessagePreview: '',
      lastMessageAt: now,
      lastSenderUid: '',
      createdAt: now,
      updatedAt: now,
    );
    schoolMap[threadId] = thread;
    _emit();
    return thread;
  }

  List<DirectMessageItem> _currentMessages(String threadId) {
    final list = List<DirectMessageItem>.from(
      _messagesByThread[threadId]?.values ?? const <DirectMessageItem>[],
    );
    list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  @override
  Stream<List<DirectMessageItem>> watchMessages({
    required String schoolKey,
    required String threadId,
  }) async* {
    yield _currentMessages(threadId);
    await for (final _ in _changes.stream) {
      yield _currentMessages(threadId);
    }
  }

  @override
  Future<DirectMessageItem> sendMessage({
    required NoticeAccessGrant senderGrant,
    required String threadId,
    required String body,
    required String clientMessageId,
  }) async {
    final thread = _threadsBySchool[senderGrant.schoolKey]?[threadId];
    if (thread == null || !thread.participantUids.contains(senderGrant.uid)) {
      throw StateError('PERMISSION_DENIED: Not a participant of this thread.');
    }
    if (failNextSendBeforeWrite) {
      failNextSendBeforeWrite = false;
      throw StateError('Transient network disconnect before write.');
    }

    final threadMsgs = _messagesByThread.putIfAbsent(threadId, () => {});
    final existing = threadMsgs[clientMessageId];
    if (existing != null) {
      // Idempotent duplicate prevention on reconnect!
      return existing;
    }

    final now = DateTime.now();
    final item = DirectMessageItem(
      messageId: clientMessageId,
      threadId: threadId,
      schoolKey: senderGrant.schoolKey,
      senderUid: senderGrant.uid,
      senderName: senderGrant.displayName,
      body: body.trim(),
      clientMessageId: clientMessageId,
      createdAt: now,
    );
    threadMsgs[clientMessageId] = item;
    _threadsBySchool[senderGrant.schoolKey]![threadId] = thread.copyWith(
      lastMessagePreview: item.body,
      lastMessageAt: now,
      lastSenderUid: senderGrant.uid,
      updatedAt: now,
    );
    _readStatesByThread.putIfAbsent(threadId, () => {})[senderGrant.uid] =
        DirectThreadReadState(
      uid: senderGrant.uid,
      threadId: threadId,
      lastReadAt: now,
      lastReadMessageId: clientMessageId,
    );
    _emit();

    if (failNextSendAfterWrite) {
      failNextSendAfterWrite = false;
      throw StateError('Transient network disconnect after write.');
    }
    return item;
  }

  @override
  Stream<DirectThreadReadState?> watchReadState({
    required String schoolKey,
    required String threadId,
    required String uid,
  }) async* {
    yield _readStatesByThread[threadId]?[uid];
    await for (final _ in _changes.stream) {
      yield _readStatesByThread[threadId]?[uid];
    }
  }

  @override
  Future<void> markThreadRead({
    required String schoolKey,
    required String threadId,
    required String uid,
    String? lastReadMessageId,
  }) async {
    final thread = _threadsBySchool[schoolKey]?[threadId];
    if (thread == null || !thread.participantUids.contains(uid)) {
      throw StateError('PERMISSION_DENIED: Not a participant of this thread.');
    }
    _readStatesByThread.putIfAbsent(threadId, () => {})[uid] =
        DirectThreadReadState(
      uid: uid,
      threadId: threadId,
      lastReadAt: DateTime.now().add(const Duration(milliseconds: 1)),
      lastReadMessageId: lastReadMessageId,
    );
    _emit();
  }

  void dispose() {
    unawaited(_changes.close());
  }
}
