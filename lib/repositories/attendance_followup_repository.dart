import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';

bool grantHasOfficeAccess(NoticeAccessGrant grant) {
  return grant.role == NoticeStaffRole.admin ||
      grant.audienceIds.contains('attendance-office');
}

abstract class AttendanceFollowUpRepository {
  Future<NoticeAccessGrant?> loadAccessGrant(String uid);

  Stream<List<AttendanceFollowUpRecord>> watchRecords({
    required NoticeAccessGrant grant,
  });

  Future<AttendanceFollowUpRecord> upsertAttendanceRecord({
    required NoticeAccessGrant teacherGrant,
    required String classId,
    required String className,
    required String dateIso,
    required String period,
    required String studentCode,
    required String studentDisplayName,
    required LessonAttendanceStatus status,
    String? classTeacherUid,
    String? coverRequestKey,
  });

  Future<void> markRecordHandled({
    required NoticeAccessGrant officeGrant,
    required String recordKey,
  });

  Future<void> assignOfficeOwner({
    required NoticeAccessGrant officeGrant,
    required String recordKey,
    required String? ownerUid,
    required String? ownerName,
  });

  Stream<List<AttendanceFollowUpMessage>> watchMessages({
    required NoticeAccessGrant grant,
    required String recordKey,
  });

  Future<AttendanceFollowUpMessage> sendFollowUpMessage({
    required NoticeAccessGrant senderGrant,
    required String recordKey,
    required String body,
    required String clientMessageId,
  });

  Future<PrivateAttendanceNote?> loadPrivateNote({
    required String ownerUid,
    required String recordKey,
  });

  Future<void> savePrivateNote({
    required String ownerUid,
    required String recordKey,
    required String note,
  });
}

class FirestoreAttendanceFollowUpRepository
    implements AttendanceFollowUpRepository {
  FirestoreAttendanceFollowUpRepository({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;
  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _recordsRef(String schoolKey) =>
      _db.collection('schools').doc(schoolKey).collection('attendanceRecords');

  DocumentReference<Map<String, dynamic>> _privateNoteRef(
    String ownerUid,
    String recordKey,
  ) =>
      _db
          .collection('users')
          .doc(ownerUid)
          .collection('privateAttendanceNotes')
          .doc(recordKey);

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
  Stream<List<AttendanceFollowUpRecord>> watchRecords({
    required NoticeAccessGrant grant,
  }) {
    if (grantHasOfficeAccess(grant)) {
      return _recordsRef(grant.schoolKey).snapshots().map((snap) {
        return _parseAndSortRecords(snap.docs, grant.schoolKey);
      });
    }
    // Non-office teachers receive BOTH records they logged AND attendance
    // logged by a covering teacher for their own covered lessons.
    final controller = StreamController<List<AttendanceFollowUpRecord>>();
    List<AttendanceFollowUpRecord> reported = const [];
    List<AttendanceFollowUpRecord> owned = const [];
    void emitMerged() {
      if (controller.isClosed) return;
      final byKey = <String, AttendanceFollowUpRecord>{};
      for (final r in reported) {
        byKey[r.recordKey] = r;
      }
      for (final r in owned) {
        byKey[r.recordKey] = r;
      }
      final merged = byKey.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      controller.add(merged);
    }

    final sub1 = _recordsRef(grant.schoolKey)
        .where('reportedByUid', isEqualTo: grant.uid)
        .snapshots()
        .listen(
      (snap) {
        reported = _parseAndSortRecords(snap.docs, grant.schoolKey);
        emitMerged();
      },
      onError: controller.addError,
    );
    final sub2 = _recordsRef(grant.schoolKey)
        .where('classTeacherUid', isEqualTo: grant.uid)
        .snapshots()
        .listen(
      (snap) {
        owned = _parseAndSortRecords(snap.docs, grant.schoolKey);
        emitMerged();
      },
      onError: controller.addError,
    );
    controller.onCancel = () async {
      await sub1.cancel();
      await sub2.cancel();
    };
    return controller.stream;
  }

  List<AttendanceFollowUpRecord> _parseAndSortRecords(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    String schoolKey,
  ) {
    final list = <AttendanceFollowUpRecord>[];
    for (final doc in docs) {
      final parsed = AttendanceFollowUpRecord.tryFromData(
        doc.id,
        schoolKey,
        doc.data(),
      );
      if (parsed != null) list.add(parsed);
    }
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Future<AttendanceFollowUpRecord> upsertAttendanceRecord({
    required NoticeAccessGrant teacherGrant,
    required String classId,
    required String className,
    required String dateIso,
    required String period,
    required String studentCode,
    required String studentDisplayName,
    required LessonAttendanceStatus status,
    String? classTeacherUid,
    String? coverRequestKey,
  }) async {
    final key = canonicalAttendanceRecordKey(
      classId: classId,
      dateIso: dateIso,
      period: period,
      studentCode: studentCode,
    );
    final cleanClassTeacherUid = (classTeacherUid ?? '').trim();
    final cleanCoverRequestKey = (coverRequestKey ?? '').trim();
    final ref = _recordsRef(teacherGrant.schoolKey).doc(key);
    final now = DateTime.now();
    final nextRev = await _db.runTransaction<int>((transaction) async {
      final existing = await transaction.get(ref);
      final nextRev =
          ((existing.data()?['revision'] as num?)?.toInt() ?? 0) + 1;
      if (existing.exists) {
        // Preserve recorded identity/labels even if the class was renamed.
        transaction.update(ref, {
          'status': status.name,
          'revision': nextRev,
          'followUpStatus': OfficeFollowUpStatus.open.name,
          'updatedAt': Timestamp.fromDate(now),
          'handledByUid': FieldValue.delete(),
          'handledByName': FieldValue.delete(),
          'handledAt': FieldValue.delete(),
        });
        return nextRev;
      }
      transaction.set(ref, {
        'schoolKey': teacherGrant.schoolKey,
        'classId': classId,
        'className': className,
        'dateIso': dateIso,
        'period': period,
        'studentCode': studentCode,
        'studentDisplayName': studentDisplayName,
        'status': status.name,
        'reportedByUid': teacherGrant.uid,
        'reportedByName': teacherGrant.displayName,
        if (cleanClassTeacherUid.isNotEmpty)
          'classTeacherUid': cleanClassTeacherUid,
        if (cleanCoverRequestKey.isNotEmpty)
          'coverRequestKey': cleanCoverRequestKey,
        'revision': nextRev,
        'followUpStatus': OfficeFollowUpStatus.open.name,
        'updatedAt': Timestamp.fromDate(now),
        // A correction reopens the follow-up and clears stale Office handling.
        // Replace only this operational record; messages and private notes live
        // in separate documents and are preserved.
      });
      return nextRev;
    });

    return AttendanceFollowUpRecord(
      recordKey: key,
      schoolKey: teacherGrant.schoolKey,
      classId: classId,
      className: className,
      dateIso: dateIso,
      period: period,
      studentCode: studentCode,
      studentDisplayName: studentDisplayName,
      status: status,
      reportedByUid: teacherGrant.uid,
      reportedByName: teacherGrant.displayName,
      revision: nextRev,
      updatedAt: now,
      classTeacherUid:
          cleanClassTeacherUid.isNotEmpty ? cleanClassTeacherUid : null,
      coverRequestKey:
          cleanCoverRequestKey.isNotEmpty ? cleanCoverRequestKey : null,
    );
  }

  @override
  Future<void> markRecordHandled({
    required NoticeAccessGrant officeGrant,
    required String recordKey,
  }) async {
    if (!grantHasOfficeAccess(officeGrant)) {
      throw StateError('PERMISSION_DENIED: Office role required.');
    }
    final now = DateTime.now();
    await _recordsRef(officeGrant.schoolKey).doc(recordKey).update({
      'followUpStatus': OfficeFollowUpStatus.handled.name,
      'handledByUid': officeGrant.uid,
      'handledByName': officeGrant.displayName,
      'handledAt': Timestamp.fromDate(now),
      'updatedAt': Timestamp.fromDate(now),
    });
  }

  @override
  Future<void> assignOfficeOwner({
    required NoticeAccessGrant officeGrant,
    required String recordKey,
    required String? ownerUid,
    required String? ownerName,
  }) async {
    if (!grantHasOfficeAccess(officeGrant)) {
      throw StateError('PERMISSION_DENIED: Office role required.');
    }
    final cleanUid = (ownerUid ?? '').trim();
    final cleanName = (ownerName ?? '').trim();
    final hasOwner = cleanUid.isNotEmpty && cleanName.isNotEmpty;
    await _recordsRef(officeGrant.schoolKey).doc(recordKey).update({
      'officeOwnerUid': hasOwner ? cleanUid : FieldValue.delete(),
      'officeOwnerName': hasOwner ? cleanName : FieldValue.delete(),
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  @override
  Stream<List<AttendanceFollowUpMessage>> watchMessages({
    required NoticeAccessGrant grant,
    required String recordKey,
  }) {
    return _recordsRef(grant.schoolKey)
        .doc(recordKey)
        .collection('messages')
        .orderBy('createdAt', descending: false)
        .snapshots()
        .map((snap) {
      final list = <AttendanceFollowUpMessage>[];
      for (final doc in snap.docs) {
        final parsed = AttendanceFollowUpMessage.tryFromData(
          doc.id,
          recordKey,
          grant.schoolKey,
          doc.data(),
        );
        if (parsed != null) list.add(parsed);
      }
      return list;
    });
  }

  @override
  Future<AttendanceFollowUpMessage> sendFollowUpMessage({
    required NoticeAccessGrant senderGrant,
    required String recordKey,
    required String body,
    required String clientMessageId,
  }) async {
    final trimmed = body.trim();
    final safeClientId = clientMessageId.trim();
    if (trimmed.isEmpty || safeClientId.isEmpty) {
      throw ArgumentError('Body and clientMessageId are required.');
    }
    final now = DateTime.now();
    final roleLabel = grantHasOfficeAccess(senderGrant)
        ? 'Attendance Office'
        : 'Class Teacher';
    final msgRef = _recordsRef(senderGrant.schoolKey)
        .doc(recordKey)
        .collection('messages')
        .doc(safeClientId);
    final existing = await msgRef.get();
    if (existing.exists) {
      final parsed = AttendanceFollowUpMessage.tryFromData(
        existing.id,
        recordKey,
        senderGrant.schoolKey,
        existing.data(),
      );
      if (parsed != null) return parsed;
    }

    await msgRef.set({
      'senderUid': senderGrant.uid,
      'senderName': senderGrant.displayName,
      'senderRoleLabel': roleLabel,
      'body': trimmed,
      'clientMessageId': safeClientId,
      'createdAt': FieldValue.serverTimestamp(),
    });

    return AttendanceFollowUpMessage(
      messageId: safeClientId,
      recordKey: recordKey,
      schoolKey: senderGrant.schoolKey,
      senderUid: senderGrant.uid,
      senderName: senderGrant.displayName,
      senderRoleLabel: roleLabel,
      body: trimmed,
      clientMessageId: safeClientId,
      createdAt: now,
    );
  }

  @override
  Future<PrivateAttendanceNote?> loadPrivateNote({
    required String ownerUid,
    required String recordKey,
  }) async {
    final doc = await _privateNoteRef(ownerUid, recordKey).get();
    if (!doc.exists) return null;
    final data = doc.data();
    if (data == null) return null;
    return PrivateAttendanceNote(
      recordKey: recordKey,
      ownerUid: ownerUid,
      note: (data['note'] as String?) ?? '',
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<void> savePrivateNote({
    required String ownerUid,
    required String recordKey,
    required String note,
  }) async {
    await _privateNoteRef(ownerUid, recordKey).set({
      'ownerUid': ownerUid,
      'recordKey': recordKey,
      'note': note.trim(),
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }
}

class InMemoryAttendanceFollowUpRepository
    implements AttendanceFollowUpRepository {
  InMemoryAttendanceFollowUpRepository({
    Map<String, NoticeAccessGrant>? grants,
  }) : _grants = Map<String, NoticeAccessGrant>.from(grants ?? const {});

  final Map<String, NoticeAccessGrant> _grants;
  final Map<String, Map<String, AttendanceFollowUpRecord>> _recordsBySchool =
      {};
  final Map<String, Map<String, Map<String, AttendanceFollowUpMessage>>>
      _messagesBySchoolAndRecord = {};
  final Map<String, Map<String, PrivateAttendanceNote>> _privateNotesByOwner =
      {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  void _emit() {
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  Future<NoticeAccessGrant?> loadAccessGrant(String uid) async => _grants[uid];

  List<AttendanceFollowUpRecord> _visibleRecords(NoticeAccessGrant grant) {
    final all = _recordsBySchool[grant.schoolKey]?.values ??
        const <AttendanceFollowUpRecord>[];
    final filtered = grantHasOfficeAccess(grant)
        ? all.toList()
        : all
            .where(
              (r) =>
                  r.reportedByUid == grant.uid ||
                  r.classTeacherUid == grant.uid,
            )
            .toList();
    filtered.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return filtered;
  }

  @override
  Stream<List<AttendanceFollowUpRecord>> watchRecords({
    required NoticeAccessGrant grant,
  }) async* {
    yield _visibleRecords(grant);
    await for (final _ in _changes.stream) {
      yield _visibleRecords(grant);
    }
  }

  @override
  Future<AttendanceFollowUpRecord> upsertAttendanceRecord({
    required NoticeAccessGrant teacherGrant,
    required String classId,
    required String className,
    required String dateIso,
    required String period,
    required String studentCode,
    required String studentDisplayName,
    required LessonAttendanceStatus status,
    String? classTeacherUid,
    String? coverRequestKey,
  }) async {
    final key = canonicalAttendanceRecordKey(
      classId: classId,
      dateIso: dateIso,
      period: period,
      studentCode: studentCode,
    );
    final schoolMap =
        _recordsBySchool.putIfAbsent(teacherGrant.schoolKey, () => {});
    final prev = schoolMap[key];
    final prevRev = prev?.revision ?? 0;
    final cleanClassTeacherUid = (classTeacherUid ?? '').trim();
    final cleanCoverRequestKey = (coverRequestKey ?? '').trim();
    final record = AttendanceFollowUpRecord(
      recordKey: key,
      schoolKey: teacherGrant.schoolKey,
      classId: classId,
      className: className,
      dateIso: dateIso,
      period: period,
      studentCode: studentCode,
      studentDisplayName: studentDisplayName,
      status: status,
      reportedByUid: prev?.reportedByUid ?? teacherGrant.uid,
      reportedByName: prev?.reportedByName ?? teacherGrant.displayName,
      revision: prevRev + 1,
      updatedAt: DateTime.now(),
      classTeacherUid: prev?.classTeacherUid ??
          (cleanClassTeacherUid.isNotEmpty ? cleanClassTeacherUid : null),
      coverRequestKey: prev?.coverRequestKey ??
          (cleanCoverRequestKey.isNotEmpty ? cleanCoverRequestKey : null),
      officeOwnerUid: prev?.officeOwnerUid,
      officeOwnerName: prev?.officeOwnerName,
    );
    schoolMap[key] = record;
    _emit();
    return record;
  }

  @override
  Future<void> markRecordHandled({
    required NoticeAccessGrant officeGrant,
    required String recordKey,
  }) async {
    if (!grantHasOfficeAccess(officeGrant)) {
      throw StateError('PERMISSION_DENIED: Office role required.');
    }
    final schoolMap = _recordsBySchool[officeGrant.schoolKey];
    final existing = schoolMap?[recordKey];
    if (existing == null) {
      throw StateError('Record not found.');
    }
    final now = DateTime.now();
    schoolMap![recordKey] = existing.copyWith(
      followUpStatus: OfficeFollowUpStatus.handled,
      handledByUid: officeGrant.uid,
      handledByName: officeGrant.displayName,
      handledAt: now,
      updatedAt: now,
    );
    _emit();
  }

  @override
  Future<void> assignOfficeOwner({
    required NoticeAccessGrant officeGrant,
    required String recordKey,
    required String? ownerUid,
    required String? ownerName,
  }) async {
    if (!grantHasOfficeAccess(officeGrant)) {
      throw StateError('PERMISSION_DENIED: Office role required.');
    }
    final schoolMap = _recordsBySchool[officeGrant.schoolKey];
    final existing = schoolMap?[recordKey];
    if (existing == null) {
      throw StateError('Record not found.');
    }
    final cleanUid = (ownerUid ?? '').trim();
    final cleanName = (ownerName ?? '').trim();
    final hasOwner = cleanUid.isNotEmpty && cleanName.isNotEmpty;
    schoolMap![recordKey] = existing.copyWith(
      officeOwnerUid: hasOwner ? cleanUid : null,
      officeOwnerName: hasOwner ? cleanName : null,
      clearOfficeOwner: !hasOwner,
      updatedAt: DateTime.now(),
    );
    _emit();
  }

  bool _canAccessRecord(NoticeAccessGrant grant, AttendanceFollowUpRecord rec) {
    if (rec.schoolKey != grant.schoolKey) return false;
    return grantHasOfficeAccess(grant) ||
        rec.reportedByUid == grant.uid ||
        rec.classTeacherUid == grant.uid;
  }

  List<AttendanceFollowUpMessage> _currentMessages(
    NoticeAccessGrant grant,
    String recordKey,
  ) {
    final rec = _recordsBySchool[grant.schoolKey]?[recordKey];
    if (rec == null || !_canAccessRecord(grant, rec)) {
      return const <AttendanceFollowUpMessage>[];
    }
    final map = _messagesBySchoolAndRecord[grant.schoolKey]?[recordKey];
    final list = List<AttendanceFollowUpMessage>.from(
      map?.values ?? const <AttendanceFollowUpMessage>[],
    );
    list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  @override
  Stream<List<AttendanceFollowUpMessage>> watchMessages({
    required NoticeAccessGrant grant,
    required String recordKey,
  }) async* {
    yield _currentMessages(grant, recordKey);
    await for (final _ in _changes.stream) {
      yield _currentMessages(grant, recordKey);
    }
  }

  @override
  Future<AttendanceFollowUpMessage> sendFollowUpMessage({
    required NoticeAccessGrant senderGrant,
    required String recordKey,
    required String body,
    required String clientMessageId,
  }) async {
    final rec = _recordsBySchool[senderGrant.schoolKey]?[recordKey];
    if (rec == null || !_canAccessRecord(senderGrant, rec)) {
      throw StateError('PERMISSION_DENIED: Not authorized for this record.');
    }
    final trimmed = body.trim();
    final safeClientId = clientMessageId.trim();
    if (trimmed.isEmpty || safeClientId.isEmpty) {
      throw ArgumentError('Body and clientMessageId are required.');
    }
    final schoolMsgs = _messagesBySchoolAndRecord.putIfAbsent(
      senderGrant.schoolKey,
      () => {},
    );
    final recMsgs = schoolMsgs.putIfAbsent(recordKey, () => {});
    final existing = recMsgs[safeClientId];
    if (existing != null) return existing;

    final now = DateTime.now();
    final roleLabel = grantHasOfficeAccess(senderGrant)
        ? 'Attendance Office'
        : 'Class Teacher';
    final msg = AttendanceFollowUpMessage(
      messageId: safeClientId,
      recordKey: recordKey,
      schoolKey: senderGrant.schoolKey,
      senderUid: senderGrant.uid,
      senderName: senderGrant.displayName,
      senderRoleLabel: roleLabel,
      body: trimmed,
      clientMessageId: safeClientId,
      createdAt: now,
    );
    recMsgs[safeClientId] = msg;
    _emit();
    return msg;
  }

  @override
  Future<PrivateAttendanceNote?> loadPrivateNote({
    required String ownerUid,
    required String recordKey,
  }) async {
    return _privateNotesByOwner[ownerUid]?[recordKey];
  }

  @override
  Future<void> savePrivateNote({
    required String ownerUid,
    required String recordKey,
    required String note,
  }) async {
    _privateNotesByOwner.putIfAbsent(ownerUid, () => {})[recordKey] =
        PrivateAttendanceNote(
      recordKey: recordKey,
      ownerUid: ownerUid,
      note: note.trim(),
      updatedAt: DateTime.now(),
    );
  }

  void dispose() {
    unawaited(_changes.close());
  }
}
