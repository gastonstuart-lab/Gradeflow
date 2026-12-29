import 'dart:async';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/services/staff_document_cloud_loader.dart';
import 'package:gradeflow/services/staff_document_pdf_builder.dart';

typedef StaffDocumentPdfBytesLoader = Future<Uint8List?> Function(
  NoticeAccessGrant grant,
  CanonicalStaffDocument document,
);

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

  /// Loads authorized `%PDF-1.4` bytes for [document] when available.
  /// Returns `null` if the current backend does not yet have binary PDF
  /// storage wired (e.g. pending `firebase_storage` dependency approval).
  Future<Uint8List?> loadDocumentPdfBytes({
    required NoticeAccessGrant grant,
    required CanonicalStaffDocument document,
  });

  /// Publishes a canonical PDF document via server-authorized callable.
  Future<CanonicalStaffDocument> publishDocumentPdf({
    required NoticeAccessGrant grant,
    required String docId,
    required String title,
    required String summary,
    required String fileName,
    required Uint8List pdfBytes,
    required List<String> audienceIds,
    List<String> spaceIds = const [],
    List<String> classIds = const [],
  });
}

class FirestoreStaffSpaceRepository implements StaffSpaceRepository {
  FirestoreStaffSpaceRepository({
    FirebaseFirestore? firestore,
    StaffDocumentPdfBytesLoader? pdfBytesLoader,
  })  : _firestore = firestore,
        _pdfBytesLoader = pdfBytesLoader;

  final FirebaseFirestore? _firestore;
  final StaffDocumentPdfBytesLoader? _pdfBytesLoader;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _spacesRef(String schoolKey) =>
      _db.collection('schools').doc(schoolKey).collection('staffSpaces');

  CollectionReference<Map<String, dynamic>> _docsRef(String schoolKey) =>
      _db.collection('schools').doc(schoolKey).collection('sharedDocuments');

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
    return _db.runTransaction<StaffSpaceMessage>((transaction) async {
      final existing = await transaction.get(msgRef);
      if (existing.exists) {
        final parsed = StaffSpaceMessage.tryFromData(
          existing.id,
          spaceId,
          senderGrant.schoolKey,
          existing.data(),
        );
        if (parsed == null ||
            parsed.senderUid != senderGrant.uid ||
            parsed.body != trimmed) {
          throw StateError('Retry must match the persisted sender and body.');
        }
        return parsed;
      }

      transaction.set(msgRef, {
        'senderUid': senderGrant.uid,
        'senderName': senderGrant.displayName,
        'body': trimmed,
        'clientMessageId': safeClientId,
        'createdAt': FieldValue.serverTimestamp(),
      });

      final preview =
          trimmed.length > 120 ? '${trimmed.substring(0, 117)}...' : trimmed;
      transaction.update(_spacesRef(senderGrant.schoolKey).doc(spaceId), {
        'lastMessagePreview': preview,
        'lastMessageAt': FieldValue.serverTimestamp(),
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
    });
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

  @override
  Future<Uint8List?> loadDocumentPdfBytes({
    required NoticeAccessGrant grant,
    required CanonicalStaffDocument document,
  }) async {
    if (document.schoolKey != grant.schoolKey ||
        !document.audienceIds.any(grant.canReadAudience)) {
      throw StateError('PERMISSION_DENIED: Not authorized for this document.');
    }
    final loader = _pdfBytesLoader;
    if (loader == null) return null;
    return loader(grant, document);
  }

  @override
  Future<CanonicalStaffDocument> publishDocumentPdf({
    required NoticeAccessGrant grant,
    required String docId,
    required String title,
    required String summary,
    required String fileName,
    required Uint8List pdfBytes,
    required List<String> audienceIds,
    List<String> spaceIds = const [],
    List<String> classIds = const [],
  }) async {
    final result = await publishStaffDocumentPdfViaCloudFunction(
      grant: grant,
      docId: docId,
      title: title,
      summary: summary,
      fileName: fileName,
      pdfBytes: pdfBytes,
      audienceIds: audienceIds,
      spaceIds: spaceIds,
      classIds: classIds,
    );
    return CanonicalStaffDocument(
      docId: (result['docId'] as String?) ?? docId,
      schoolKey: grant.schoolKey,
      displayTitle: (result['title'] as String?) ?? title,
      rawFileName: (result['fileName'] as String?) ?? fileName,
      versionLabel: 'v1',
      pageCount: 1,
      audienceIds: audienceIds,
      spaceIds: spaceIds,
      classIds: classIds,
      uploadedByName: (result['uploadedByName'] as String?) ?? grant.displayName,
      updatedAt: DateTime.now(),
      summaryText: summary,
      storagePath: result['storagePath'] as String?,
      fileSizeBytes: (result['byteSize'] as num?)?.toInt() ?? pdfBytes.length,
    );
  }
}

class InMemoryStaffSpaceRepository implements StaffSpaceRepository {
  InMemoryStaffSpaceRepository({
    Map<String, NoticeAccessGrant>? grants,
    List<StaffSpace>? spaces,
    List<CanonicalStaffDocument>? documents,
    Map<String, Uint8List>? pdfBytesByDocId,
  })  : _grants = Map<String, NoticeAccessGrant>.from(grants ?? const {}),
        _spaces = {
          for (final s in spaces ?? const <StaffSpace>[]) s.spaceId: s,
        },
        _documents = {
          for (final d in documents ?? const <CanonicalStaffDocument>[])
            d.docId: d,
        },
        _pdfBytesCache =
            Map<String, Uint8List>.from(pdfBytesByDocId ?? const {});

  final Map<String, NoticeAccessGrant> _grants;
  final Map<String, StaffSpace> _spaces;
  final Map<String, CanonicalStaffDocument> _documents;
  final Map<String, Uint8List> _pdfBytesCache;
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
  Stream<List<StaffSpace>> watchSpaces(
      {required NoticeAccessGrant grant}) async* {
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

  @override
  Future<Uint8List?> loadDocumentPdfBytes({
    required NoticeAccessGrant grant,
    required CanonicalStaffDocument document,
  }) async {
    final stored = _documents[document.docId];
    if (stored == null ||
        stored.schoolKey != grant.schoolKey ||
        !stored.audienceIds.any(grant.canReadAudience)) {
      throw StateError('PERMISSION_DENIED: Not authorized for this document.');
    }
    final cached = _pdfBytesCache[document.docId];
    if (cached != null) return cached;
    final generated = await buildCanonicalStaffPdfBytes(stored);
    _pdfBytesCache[document.docId] = generated;
    return generated;
  }

  @override
  Future<CanonicalStaffDocument> publishDocumentPdf({
    required NoticeAccessGrant grant,
    required String docId,
    required String title,
    required String summary,
    required String fileName,
    required Uint8List pdfBytes,
    required List<String> audienceIds,
    List<String> spaceIds = const [],
    List<String> classIds = const [],
  }) async {
    if (grant.role != NoticeStaffRole.admin &&
        grant.role != NoticeStaffRole.deptLead) {
      throw StateError(
        'PERMISSION_DENIED: Only admins or department leads may publish PDFs.',
      );
    }
    if (pdfBytes.length < 5 ||
        String.fromCharCodes(pdfBytes.sublist(0, 5)) != '%PDF-') {
      throw ArgumentError('Uploaded file must be a valid PDF (%PDF- header).');
    }
    final doc = CanonicalStaffDocument(
      docId: docId.trim(),
      schoolKey: grant.schoolKey,
      displayTitle: title.trim(),
      rawFileName: fileName.trim(),
      versionLabel: 'v1',
      pageCount: 1,
      audienceIds: List<String>.from(audienceIds),
      spaceIds: List<String>.from(spaceIds),
      classIds: List<String>.from(classIds),
      uploadedByName: grant.displayName,
      updatedAt: DateTime.now(),
      summaryText: summary.trim(),
      storagePath:
          'schools/${grant.schoolKey}/sharedDocuments/${docId.trim()}/${fileName.trim()}',
      fileSizeBytes: pdfBytes.length,
    );
    _documents[doc.docId] = doc;
    _pdfBytesCache[doc.docId] = Uint8List.fromList(pdfBytes);
    _emit();
    return doc;
  }

  void dispose() {
    unawaited(_changes.close());
  }
}
