import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gradeflow/models/school_notice_models.dart';

abstract class SchoolNoticeRepository {
  Future<NoticeAccessGrant?> loadAccessGrant({required String uid});

  Future<List<SchoolNotice>> loadNotices({required NoticeAccessGrant grant});

  Future<Map<String, NoticeReceipt>> loadMyReceipts({
    required NoticeAccessGrant grant,
    required List<String> noticeIds,
  });

  Future<NoticeReceipt> markNoticeRead({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
    NoticeReceipt? existingReceipt,
  });

  Future<NoticeReceipt> confirmNoticeVersion({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
    NoticeReceipt? existingReceipt,
  });

  Future<SchoolNotice> publishNotice({
    required NoticeAccessGrant grant,
    required NoticePublishDraft draft,
  });

  Future<SchoolNotice> issueSubstantiveCorrection({
    required NoticeAccessGrant grant,
    required SchoolNotice existing,
    required String updatedTitle,
    required String updatedBody,
    required String changeSummary,
    required bool requestFreshAck,
  });

  Future<NoticeAckTally> loadPublisherTally({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
  });
}

/// Firestore implementation backed by administrator-provisioned
/// `communicationAccess/{uid}` grants and `schools/{schoolKey}/notices`.
class FirestoreSchoolNoticeRepository implements SchoolNoticeRepository {
  FirestoreSchoolNoticeRepository({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  @override
  Future<NoticeAccessGrant?> loadAccessGrant({required String uid}) async {
    try {
      final doc = await _db.collection('communicationAccess').doc(uid).get();
      if (!doc.exists) return null;
      return NoticeAccessGrant.tryFromData(uid, doc.data());
    } on FirebaseException catch (e) {
      // Closed containment/production rules deny reads on /communicationAccess;
      // treat cleanly as unprovisioned without breaking non-communication flows.
      if (e.code == 'permission-denied') return null;
      rethrow;
    }
  }

  @override
  Future<List<SchoolNotice>> loadNotices({
    required NoticeAccessGrant grant,
  }) async {
    if (grant.audienceIds.isEmpty) return const [];
    final chunks = <List<String>>[];
    for (var i = 0; i < grant.audienceIds.length; i += 10) {
      final end = (i + 10 < grant.audienceIds.length)
          ? i + 10
          : grant.audienceIds.length;
      chunks.add(grant.audienceIds.sublist(i, end));
    }

    final notices = <SchoolNotice>[];
    for (final chunk in chunks) {
      final snap = await _db
          .collection('schools')
          .doc(grant.schoolKey)
          .collection('notices')
          .where('audienceId', whereIn: chunk)
          .limit(30)
          .get();
      for (final doc in snap.docs) {
        notices.add(SchoolNotice.fromMap(doc.id, grant.schoolKey, doc.data()));
      }
    }
    notices.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return notices;
  }

  @override
  Future<Map<String, NoticeReceipt>> loadMyReceipts({
    required NoticeAccessGrant grant,
    required List<String> noticeIds,
  }) async {
    final results = <String, NoticeReceipt>{};
    for (final noticeId in noticeIds) {
      final doc = await _db
          .collection('schools')
          .doc(grant.schoolKey)
          .collection('notices')
          .doc(noticeId)
          .collection('receipts')
          .doc(grant.uid)
          .get();
      if (doc.exists && doc.data() != null) {
        results[noticeId] = NoticeReceipt.fromMap(grant.uid, doc.data()!);
      }
    }
    return results;
  }

  @override
  Future<NoticeReceipt> markNoticeRead({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
    NoticeReceipt? existingReceipt,
  }) async {
    if (!grant.canReadAudience(notice.audienceId)) {
      throw StateError('You do not have access to this notice audience.');
    }
    final nextReadVersion = (existingReceipt?.readVersion ?? 0) > notice.version
        ? existingReceipt!.readVersion
        : notice.version;
    final ref = _db
        .collection('schools')
        .doc(grant.schoolKey)
        .collection('notices')
        .doc(notice.noticeId)
        .collection('receipts')
        .doc(grant.uid);

    await ref.set({
      'uid': grant.uid,
      'readVersion': nextReadVersion,
      'readAt': FieldValue.serverTimestamp(),
      'ackedVersion': existingReceipt?.ackedVersion ?? 0,
      'priorAckVersions': existingReceipt?.priorAckVersions ?? const <int>[],
    }, SetOptions(merge: true));

    final fresh = await ref.get();
    return NoticeReceipt.fromMap(grant.uid, fresh.data() ?? const {});
  }

  @override
  Future<NoticeReceipt> confirmNoticeVersion({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
    NoticeReceipt? existingReceipt,
  }) async {
    if (!grant.canReadAudience(notice.audienceId)) {
      throw StateError('You do not have access to this notice audience.');
    }
    if (!notice.isActive || !notice.requiresAck) {
      throw StateError('This notice does not accept confirmation.');
    }
    if (existingReceipt != null && existingReceipt.isConfirmedFor(notice.version)) {
      return existingReceipt;
    }

    final prior = <int>[
      ...?existingReceipt?.priorAckVersions,
      if (existingReceipt != null &&
          existingReceipt.ackedVersion > 0 &&
          existingReceipt.ackedVersion < notice.version &&
          !existingReceipt.priorAckVersions.contains(existingReceipt.ackedVersion))
        existingReceipt.ackedVersion,
    ];

    final ref = _db
        .collection('schools')
        .doc(grant.schoolKey)
        .collection('notices')
        .doc(notice.noticeId)
        .collection('receipts')
        .doc(grant.uid);

    await ref.set({
      'uid': grant.uid,
      'readVersion': notice.version,
      'readAt': FieldValue.serverTimestamp(),
      'ackedVersion': notice.version,
      'ackedAt': FieldValue.serverTimestamp(),
      'priorAckVersions': prior,
    }, SetOptions(merge: true));

    final fresh = await ref.get();
    return NoticeReceipt.fromMap(grant.uid, fresh.data() ?? const {});
  }

  @override
  Future<SchoolNotice> publishNotice({
    required NoticeAccessGrant grant,
    required NoticePublishDraft draft,
  }) async {
    if (!grant.canPublishTo(draft.audienceId)) {
      throw StateError('Publisher authority is required for this audience.');
    }
    final title = draft.title.trim();
    final body = draft.body.trim();
    if (title.isEmpty || body.isEmpty) {
      throw ArgumentError('Notice title and body are required.');
    }
    if (draft.urgent && draft.urgencyReason.trim().isEmpty) {
      throw ArgumentError('Urgent notices require a visible reason.');
    }

    final ref = _db
        .collection('schools')
        .doc(grant.schoolKey)
        .collection('notices')
        .doc(draft.clientNoticeId);

    // Deterministic clientNoticeId ensures duplicate-click retries create one notice.
    final existing = await ref.get();
    if (existing.exists && existing.data() != null) {
      return SchoolNotice.fromMap(ref.id, grant.schoolKey, existing.data()!);
    }

    await ref.set({
      'noticeId': draft.clientNoticeId,
      'schoolKey': grant.schoolKey,
      'version': 1,
      'status': SchoolNoticeStatus.active.name,
      'audienceId': draft.audienceId,
      'audienceLabel': SchoolNotice.audienceLabelFor(draft.audienceId),
      'title': title,
      'body': body,
      'urgent': draft.urgent,
      'urgencyReason': draft.urgent ? draft.urgencyReason.trim() : '',
      'requiresAck': draft.requiresAck,
      'publishedByUid': grant.uid,
      'publishedByName': grant.displayName,
      'publishedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'changeSummary': null,
    });

    final created = await ref.get();
    return SchoolNotice.fromMap(ref.id, grant.schoolKey, created.data()!);
  }

  @override
  Future<SchoolNotice> issueSubstantiveCorrection({
    required NoticeAccessGrant grant,
    required SchoolNotice existing,
    required String updatedTitle,
    required String updatedBody,
    required String changeSummary,
    required bool requestFreshAck,
  }) async {
    if (!grant.canPublishTo(existing.audienceId)) {
      throw StateError('Publisher authority is required to correct this notice.');
    }
    final nextVersion = existing.version + 1;
    final ref = _db
        .collection('schools')
        .doc(grant.schoolKey)
        .collection('notices')
        .doc(existing.noticeId);

    await ref.update({
      'version': nextVersion,
      'title': updatedTitle.trim(),
      'body': updatedBody.trim(),
      'requiresAck': requestFreshAck ? true : existing.requiresAck,
      'changeSummary': changeSummary.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    final fresh = await ref.get();
    return SchoolNotice.fromMap(ref.id, grant.schoolKey, fresh.data()!);
  }

  @override
  Future<NoticeAckTally> loadPublisherTally({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
  }) async {
    if (!grant.canPublishTo(notice.audienceId)) {
      throw StateError('Only authorized publishers can read acknowledgement tallies.');
    }
    final snap = await _db
        .collection('schools')
        .doc(grant.schoolKey)
        .collection('notices')
        .doc(notice.noticeId)
        .collection('receipts')
        .get();
    var confirmed = 0;
    var read = 0;
    for (final doc in snap.docs) {
      final receipt = NoticeReceipt.fromMap(doc.id, doc.data());
      if (receipt.isReadFor(notice.version)) read += 1;
      if (receipt.isConfirmedFor(notice.version)) confirmed += 1;
    }
    return NoticeAckTally(
      noticeId: notice.noticeId,
      version: notice.version,
      confirmedCount: confirmed,
      readCount: read,
    );
  }
}
