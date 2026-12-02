import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';

abstract class StaffSpaceRepository {
  Future<NoticeAccessGrant?> loadAccessGrant(String uid);

  Stream<List<StaffSpace>> watchSpaces({
    required NoticeAccessGrant grant,
  });

  Stream<List<StaffSpaceMessage>> watchMessages({
    required String schoolKey,
    required String spaceId,
  });

  Future<StaffSpaceMessage> sendMessage({
    required NoticeAccessGrant senderGrant,
    required String spaceId,
    required String body,
    required String clientMessageId,
  });

  Stream<List<CanonicalStaffDocument>> watchDocuments({
    required NoticeAccessGrant grant,
  });
}

class FirestoreStaffSpaceRepository implements StaffSpaceRepository {
  FirestoreStaffSpaceRepository({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _spacesRef(String schoolKey) =>
      _db.collection('schools').doc(schoolKey).collection('staffSpaces');

  CollectionReference<Map<String, dynamic>> _docsRef(String schoolKey) =>
      _db.collection('schools').doc(schoolKey).collection('sharedDocuments');

  @override
  Future<NoticeAccessGrant?> loadAccessGrant(String uid) async {
    final doc = await _db.collection('communicationAccess').doc(uid).get();
    if (!doc.exists) return null;
    return NoticeAccessGrant.tryFromData(uid, doc.data());
  }

  @override
  Stream<List<StaffSpace>> watchSpaces({required NoticeAccessGrant grant}) {
    if (grant.audienceIds.isEmpty) {
      return Stream.value(const <StaffSpace>[]);
    }
    return _spacesRef(grant.schoolKey)
        .where('audienceId', whereIn: grant.audienceIds.take(30).toList())
        .snapshots()
        .map((snap) {
      final list = <StaffSpace>[];
      for (final doc in snap.docs) {
        final parsed =
            StaffSpace.tryFromData(doc.id, grant.schoolKey, doc.data());
        if (parsed != null) list.add(parsed);
      }
      list.sort((a, b) => a.name.compareTo(b.name));
      return list;
    });
  }

  @override
  Stream<List<StaffSpaceMessage>> watchMessages({
    required String schoolKey,
    required String spaceId,
  }) {
    return _spacesRef(schoolKey)
        .doc(spaceId)
        .collection('messages')
        .orderBy('createdAt', descending: false)
        .snapshots()
        .map((snap) {
      final list = <StaffSpaceMessage>[];
      for (final doc in snap.docs) {
        final parsed = StaffSpaceMessage.tryFromData(
          doc.id,
          spaceId,
          schoolKey,
          doc.data(),
        );
        if (parsed != null) list.add(parsed);
      }
      return list;
    });
  }

  @override
  Future<StaffSpaceMessage> sendMessage({
    required NoticeAccessGrant senderGrant,
    required String spaceId,
    required String body,
    required String clientMessageId,
  }) async {
    final trimmed = body.trim();
    final safeClientId = clientMessageId.trim();
    if (trimmed.isEmpty || safeClientId.isEmpty) {
      throw ArgumentError('Body and clientMessageId are required.');
    }
    final now = DateTime.now();
    final msgRef = _spacesRef(senderGrant.schoolKey)
        .doc(spaceId)
        .collection('messages')
        .doc(safeClientId);
    final existing = await msgRef.get();
    if (existing.exists) {
      final parsed = StaffSpaceMessage.tryFromData(
        existing.id,
        spaceId,
        senderGrant.schoolKey,
        existing.data(),
      );
      if (parsed != null) return parsed;
    }

    await msgRef.set({
      'senderUid': senderGrant.uid,
      'senderName': senderGrant.displayName,
      'body': trimmed,
      'clientMessageId': safeClientId,
      'createdAt': Timestamp.fromDate(now),
    });

    final preview =
        trimmed.length > 120 ? '${trimmed.substring(0, 117)}...' : trimmed;
    await _spacesRef(senderGrant.schoolKey).doc(spaceId).update({
      'lastMessagePreview': preview,
      'lastMessageAt': Timestamp.fromDate(now),
      'lastSenderUid': senderGrant.uid,
    });

    return StaffSpaceMessage(
      messageId: safeClientId,
      spaceId: spaceId,
      schoolKey: senderGrant.schoolKey,
      senderUid: senderGrant.uid,
      senderName: senderGrant.displayName,
      body: trimmed,
      clientMessageId: safeClientId,
      createdAt: now,
    );
  }

  @override
  Stream<List<CanonicalStaffDocument>> watchDocuments({
    required NoticeAccessGrant grant,
  }) {
    if (grant.audienceIds.isEmpty) {
      return Stream.value(const <CanonicalStaffDocument>[]);
    }
    return _docsRef(grant.schoolKey)
        .where(
          'audienceIds',
          arrayContainsAny: grant.audienceIds.take(30).toList(),
        )
        .snapshots()
        .map((snap) {
      final list = <CanonicalStaffDocument>[];
      for (final doc in snap.docs) {
        final parsed = CanonicalStaffDocument.tryFromData(
          doc.id,
          grant.schoolKey,
          doc.data(),
        );
        if (parsed != null) list.add(parsed);
      }
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    });
  }
}

class InMemoryStaffSpaceRepository implements StaffSpaceRepository {
  InMemoryStaffSpaceRepository({
    Map<String, NoticeAccessGrant>? grants,
    List<StaffSpace>? spaces,
    List<CanonicalStaffDocument>? documents,
  })  : _grants = Map<String, NoticeAccessGrant>.from(grants ?? const {}),
        _spaces = {
          for (final s in spaces ?? const <StaffSpace>[]) s.spaceId: s,
        },
        _documents = {
          for (final d in documents ?? const <CanonicalStaffDocument>[])
            d.docId: d,
        };

  final Map<String, NoticeAccessGrant> _grants;
  final Map<String, StaffSpace> _spaces;
  final Map<String, CanonicalStaffDocument> _documents;
  final Map<String, Map<String, StaffSpaceMessage>> _messagesBySpace = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  void _emit() {
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  Future<NoticeAccessGrant?> loadAccessGrant(String uid) async => _grants[uid];

  List<StaffSpace> _visibleSpaces(NoticeAccessGrant grant) {
    final list = _spaces.values
        .where(
          (s) =>
              s.schoolKey == grant.schoolKey &&
              grant.canReadAudience(s.audienceId),
        )
        .toList();
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  @override
  Stream<List<StaffSpace>> watchSpaces({required NoticeAccessGrant grant}) async* {
    yield _visibleSpaces(grant);
    await for (final _ in _changes.stream) {
      yield _visibleSpaces(grant);
    }
  }

  List<StaffSpaceMessage> _currentMessages(String spaceId) {
    final list = List<StaffSpaceMessage>.from(
      _messagesBySpace[spaceId]?.values ?? const <StaffSpaceMessage>[],
    );
    list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  @override
  Stream<List<StaffSpaceMessage>> watchMessages({
    required String schoolKey,
    required String spaceId,
  }) async* {
    yield _currentMessages(spaceId);
    await for (final _ in _changes.stream) {
      yield _currentMessages(spaceId);
    }
  }

  @override
  Future<StaffSpaceMessage> sendMessage({
    required NoticeAccessGrant senderGrant,
    required String spaceId,
    required String body,
    required String clientMessageId,
  }) async {
    final space = _spaces[spaceId];
    if (space == null ||
        space.schoolKey != senderGrant.schoolKey ||
        !senderGrant.canReadAudience(space.audienceId)) {
      throw StateError('PERMISSION_DENIED: Not authorized for this space.');
    }
    final spaceMsgs = _messagesBySpace.putIfAbsent(spaceId, () => {});
    final existing = spaceMsgs[clientMessageId];
    if (existing != null) return existing;

    final now = DateTime.now();
    final msg = StaffSpaceMessage(
      messageId: clientMessageId,
      spaceId: spaceId,
      schoolKey: senderGrant.schoolKey,
      senderUid: senderGrant.uid,
      senderName: senderGrant.displayName,
      body: body.trim(),
      clientMessageId: clientMessageId,
      createdAt: now,
    );
    spaceMsgs[clientMessageId] = msg;
    _spaces[spaceId] = space.copyWith(
      lastMessagePreview: msg.body,
      lastMessageAt: now,
      lastSenderUid: senderGrant.uid,
    );
    _emit();
    return msg;
  }

  List<CanonicalStaffDocument> _visibleDocuments(NoticeAccessGrant grant) {
    final list = _documents.values
        .where(
          (d) =>
              d.schoolKey == grant.schoolKey &&
              d.audienceIds.any(grant.canReadAudience),
        )
        .toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Stream<List<CanonicalStaffDocument>> watchDocuments({
    required NoticeAccessGrant grant,
  }) async* {
    yield _visibleDocuments(grant);
    await for (final _ in _changes.stream) {
      yield _visibleDocuments(grant);
    }
  }

  void dispose() {
    unawaited(_changes.close());
  }
}
