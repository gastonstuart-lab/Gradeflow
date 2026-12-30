import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';

abstract class CoverRequestRepository {
  Future<NoticeAccessGrant?> loadAccessGrant(String uid);

  Future<List<StaffDirectoryCandidate>> loadStaffDirectory(String schoolKey);

  Stream<List<CoverRequestRecord>> watchRequests({
    required NoticeAccessGrant grant,
  });

  Future<CoverRequestRecord> upsertCoverRequest({
    required NoticeAccessGrant requesterGrant,
    required String classId,
    required String className,
    required String dateIso,
    required String period,
    required String reason,
    required String handoverSummary,
    String lessonTimeLabel = '',
    String roomLabel = '',
    String lessonGoal = '',
    String booksAndMaterials = '',
    String essentialNotes = '',
    List<CoverSeatEntry> seatingSnapshot = const [],
    String? initialCoverUid,
    String? initialCoverName,
  });

  Future<CoverRequestRecord> assignCoverTeacher({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required String coverUid,
    required String coverName,
  });

  Future<void> confirmCoverAssignment({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
  });

  Future<void> declineCoverAssignment({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
  });

  Future<void> submitHandbackNote({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required String handbackNote,
  });

  Future<void> setOfficialAttendanceSubmitted({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required bool submitted,
  });

  Future<void> assignOfficeOwner({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required String? ownerUid,
    required String? ownerName,
  });

  Future<void> cancelCoverRequest({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
  });
}

class FirestoreCoverRequestRepository implements CoverRequestRepository {
  FirestoreCoverRequestRepository({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;
  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _requestsRef(String schoolKey) =>
      _db.collection('schools').doc(schoolKey).collection('coverRequests');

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
  Future<List<StaffDirectoryCandidate>> loadStaffDirectory(
    String schoolKey,
  ) async {
    try {
      final snap = await _db
          .collection('schools')
          .doc(schoolKey)
          .collection('staffDirectory')
          .get();
      final list = <StaffDirectoryCandidate>[];
      for (final doc in snap.docs) {
        final parsed = StaffDirectoryCandidate.tryFromData(doc.id, doc.data());
        if (parsed != null) list.add(parsed);
      }
      list.sort((a, b) => a.displayName.compareTo(b.displayName));
      return list;
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return const [];
      rethrow;
    }
  }

  @override
  Stream<List<CoverRequestRecord>> watchRequests({
    required NoticeAccessGrant grant,
  }) {
    if (grantHasOfficeAccess(grant)) {
      return _requestsRef(grant.schoolKey).snapshots().map((snap) {
        return _parseAndSort(snap.docs, grant.schoolKey);
      });
    }
    // Teachers read their own requested cover records + lessons assigned to them.
    final controller = StreamController<List<CoverRequestRecord>>();
    List<CoverRequestRecord> requested = const [];
    List<CoverRequestRecord> assigned = const [];
    void emitMerged() {
      if (controller.isClosed) return;
      final byKey = <String, CoverRequestRecord>{};
      for (final r in requested) {
        byKey[r.requestKey] = r;
      }
      for (final r in assigned) {
        byKey[r.requestKey] = r;
      }
      final merged = byKey.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      controller.add(merged);
    }

    final sub1 = _requestsRef(grant.schoolKey)
        .where('requestedByUid', isEqualTo: grant.uid)
        .snapshots()
        .listen(
      (snap) {
        requested = _parseAndSort(snap.docs, grant.schoolKey);
        emitMerged();
      },
      onError: controller.addError,
    );
    final sub2 = _requestsRef(grant.schoolKey)
        .where('assignedCoverUid', isEqualTo: grant.uid)
        .snapshots()
        .listen(
      (snap) {
        assigned = _parseAndSort(snap.docs, grant.schoolKey);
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

  List<CoverRequestRecord> _parseAndSort(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    String schoolKey,
  ) {
    final list = <CoverRequestRecord>[];
    for (final doc in docs) {
      final parsed = CoverRequestRecord.tryFromData(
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
  Future<CoverRequestRecord> upsertCoverRequest({
    required NoticeAccessGrant requesterGrant,
    required String classId,
    required String className,
    required String dateIso,
    required String period,
    required String reason,
    required String handoverSummary,
    String lessonTimeLabel = '',
    String roomLabel = '',
    String lessonGoal = '',
    String booksAndMaterials = '',
    String essentialNotes = '',
    List<CoverSeatEntry> seatingSnapshot = const [],
    String? initialCoverUid,
    String? initialCoverName,
  }) async {
    final key = canonicalCoverRequestKey(
      classId: classId,
      dateIso: dateIso,
      period: period,
    );
    final ref = _requestsRef(requesterGrant.schoolKey).doc(key);
    final now = DateTime.now();
    final hasCover = (initialCoverUid ?? '').trim().isNotEmpty &&
        (initialCoverName ?? '').trim().isNotEmpty;
    final status =
        hasCover ? CoverRequestStatus.assigned : CoverRequestStatus.unassigned;
    final roleLabel = grantHasOfficeAccess(requesterGrant)
        ? 'Academic Affairs'
        : 'Class Teacher';
    final serializedSeats =
        seatingSnapshot.map((s) => s.toMap()).toList(growable: false);

    final nextRev = await _db.runTransaction<int>((tx) async {
      final existing = await tx.get(ref);
      final rev = ((existing.data()?['revision'] as num?)?.toInt() ?? 0) + 1;
      if (existing.exists) {
        final patch = <String, Object?>{
          'reason': reason.trim(),
          'handoverSummary': handoverSummary.trim(),
          'lessonTimeLabel': lessonTimeLabel.trim(),
          'roomLabel': roomLabel.trim(),
          'lessonGoal': lessonGoal.trim(),
          'booksAndMaterials': booksAndMaterials.trim(),
          'essentialNotes': essentialNotes.trim(),
          if (serializedSeats.isNotEmpty) 'seatingSnapshot': serializedSeats,
          'status': status.name,
          'revision': rev,
          'updatedAt': Timestamp.fromDate(now),
          if (hasCover) ...{
            'assignedCoverUid': initialCoverUid!.trim(),
            'assignedCoverName': initialCoverName!.trim(),
            'assignedByUid': requesterGrant.uid,
            'assignedByName': requesterGrant.displayName,
            'assignedByRoleLabel': roleLabel,
          } else ...{
            'assignedCoverUid': FieldValue.delete(),
            'assignedCoverName': FieldValue.delete(),
            'assignedByUid': FieldValue.delete(),
            'assignedByName': FieldValue.delete(),
            'assignedByRoleLabel': FieldValue.delete(),
            'confirmedAt': FieldValue.delete(),
          },
        };
        tx.update(ref, patch);
        return rev;
      }
      tx.set(ref, {
        'schoolKey': requesterGrant.schoolKey,
        'classId': classId.trim(),
        'className': className.trim(),
        'dateIso': dateIso.trim(),
        'period': period.trim(),
        'lessonTimeLabel': lessonTimeLabel.trim(),
        'roomLabel': roomLabel.trim(),
        'requestedByUid': requesterGrant.uid,
        'requestedByName': requesterGrant.displayName,
        'reason': reason.trim(),
        'handoverSummary': handoverSummary.trim(),
        'lessonGoal': lessonGoal.trim(),
        'booksAndMaterials': booksAndMaterials.trim(),
        'essentialNotes': essentialNotes.trim(),
        if (serializedSeats.isNotEmpty) 'seatingSnapshot': serializedSeats,
        'status': status.name,
        'revision': rev,
        'createdAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
        if (hasCover) ...{
          'assignedCoverUid': initialCoverUid!.trim(),
          'assignedCoverName': initialCoverName!.trim(),
          'assignedByUid': requesterGrant.uid,
          'assignedByName': requesterGrant.displayName,
          'assignedByRoleLabel': roleLabel,
        },
      });
      return rev;
    });

    return CoverRequestRecord(
      requestKey: key,
      schoolKey: requesterGrant.schoolKey,
      classId: classId.trim(),
      className: className.trim(),
      dateIso: dateIso.trim(),
      period: period.trim(),
      lessonTimeLabel: lessonTimeLabel.trim(),
      roomLabel: roomLabel.trim(),
      requestedByUid: requesterGrant.uid,
      requestedByName: requesterGrant.displayName,
      reason: reason.trim(),
      handoverSummary: handoverSummary.trim(),
      lessonGoal: lessonGoal.trim(),
      booksAndMaterials: booksAndMaterials.trim(),
      essentialNotes: essentialNotes.trim(),
      seatingSnapshot: seatingSnapshot,
      status: status,
      revision: nextRev,
      createdAt: now,
      updatedAt: now,
      assignedCoverUid: hasCover ? initialCoverUid!.trim() : null,
      assignedCoverName: hasCover ? initialCoverName!.trim() : null,
      assignedByUid: hasCover ? requesterGrant.uid : null,
      assignedByName: hasCover ? requesterGrant.displayName : null,
      assignedByRoleLabel: hasCover ? roleLabel : null,
    );
  }

  @override
  Future<CoverRequestRecord> assignCoverTeacher({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required String coverUid,
    required String coverName,
  }) async {
    final ref = _requestsRef(actorGrant.schoolKey).doc(requestKey);
    final now = DateTime.now();
    final roleLabel = grantHasOfficeAccess(actorGrant)
        ? 'Academic Affairs'
        : 'Class Teacher';
    final updated = await _db.runTransaction<CoverRequestRecord>((tx) async {
      final snap = await tx.get(ref);
      final current = CoverRequestRecord.tryFromData(
        requestKey,
        actorGrant.schoolKey,
        snap.data(),
      );
      if (current == null) {
        throw StateError('Cover request not found.');
      }
      final isOffice = grantHasOfficeAccess(actorGrant);
      if (!isOffice && current.requestedByUid != actorGrant.uid) {
        throw StateError('PERMISSION_DENIED: Only the requesting teacher or Academic Affairs may assign cover.');
      }
      final nextRev = current.revision + 1;
      tx.update(ref, {
        'status': CoverRequestStatus.assigned.name,
        'assignedCoverUid': coverUid.trim(),
        'assignedCoverName': coverName.trim(),
        'assignedByUid': actorGrant.uid,
        'assignedByName': actorGrant.displayName,
        'assignedByRoleLabel': roleLabel,
        'revision': nextRev,
        'updatedAt': Timestamp.fromDate(now),
        'confirmedAt': FieldValue.delete(),
      });
      return current.copyWith(
        status: CoverRequestStatus.assigned,
        assignedCoverUid: coverUid.trim(),
        assignedCoverName: coverName.trim(),
        assignedByUid: actorGrant.uid,
        assignedByName: actorGrant.displayName,
        assignedByRoleLabel: roleLabel,
        revision: nextRev,
        updatedAt: now,
      );
    });
    return updated;
  }

  @override
  Future<void> confirmCoverAssignment({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
  }) async {
    final ref = _requestsRef(actorGrant.schoolKey).doc(requestKey);
    final now = DateTime.now();
    await _db.runTransaction<void>((tx) async {
      final snap = await tx.get(ref);
      final current = CoverRequestRecord.tryFromData(
        requestKey,
        actorGrant.schoolKey,
        snap.data(),
      );
      if (current == null) throw StateError('Cover request not found.');
      tx.update(ref, {
        'status': CoverRequestStatus.confirmed.name,
        'confirmedAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
        'revision': current.revision + 1,
      });
    });
  }

  @override
  Future<void> declineCoverAssignment({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
  }) async {
    final ref = _requestsRef(actorGrant.schoolKey).doc(requestKey);
    final now = DateTime.now();
    await _db.runTransaction<void>((tx) async {
      final snap = await tx.get(ref);
      final current = CoverRequestRecord.tryFromData(
        requestKey,
        actorGrant.schoolKey,
        snap.data(),
      );
      if (current == null) throw StateError('Cover request not found.');
      tx.update(ref, {
        'status': CoverRequestStatus.unassigned.name,
        'assignedCoverUid': FieldValue.delete(),
        'assignedCoverName': FieldValue.delete(),
        'assignedByUid': FieldValue.delete(),
        'assignedByName': FieldValue.delete(),
        'assignedByRoleLabel': FieldValue.delete(),
        'confirmedAt': FieldValue.delete(),
        'lastDeclinedByName': actorGrant.displayName,
        'updatedAt': Timestamp.fromDate(now),
        'revision': current.revision + 1,
      });
    });
  }

  @override
  Future<void> submitHandbackNote({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required String handbackNote,
  }) async {
    final ref = _requestsRef(actorGrant.schoolKey).doc(requestKey);
    final now = DateTime.now();
    await _db.runTransaction<void>((tx) async {
      final snap = await tx.get(ref);
      final current = CoverRequestRecord.tryFromData(
        requestKey,
        actorGrant.schoolKey,
        snap.data(),
      );
      if (current == null) throw StateError('Cover request not found.');
      tx.update(ref, {
        'handbackNote': handbackNote.trim(),
        'handbackByUid': actorGrant.uid,
        'handbackByName': actorGrant.displayName,
        'handbackAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
        'revision': current.revision + 1,
      });
    });
  }

  @override
  Future<void> setOfficialAttendanceSubmitted({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required bool submitted,
  }) async {
    final ref = _requestsRef(actorGrant.schoolKey).doc(requestKey);
    final now = DateTime.now();
    await _db.runTransaction<void>((tx) async {
      final snap = await tx.get(ref);
      final current = CoverRequestRecord.tryFromData(
        requestKey,
        actorGrant.schoolKey,
        snap.data(),
      );
      if (current == null) throw StateError('Cover request not found.');
      tx.update(ref, {
        'officialAttendanceSubmitted': submitted,
        'officialSubmittedByName':
            submitted ? actorGrant.displayName : FieldValue.delete(),
        'officialSubmittedAt':
            submitted ? Timestamp.fromDate(now) : FieldValue.delete(),
        'updatedAt': Timestamp.fromDate(now),
        'revision': current.revision + 1,
      });
    });
  }

  @override
  Future<void> assignOfficeOwner({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required String? ownerUid,
    required String? ownerName,
  }) async {
    if (!grantHasOfficeAccess(actorGrant)) {
      throw StateError('PERMISSION_DENIED: Office role required.');
    }
    final cleanUid = (ownerUid ?? '').trim();
    final cleanName = (ownerName ?? '').trim();
    final hasOwner = cleanUid.isNotEmpty && cleanName.isNotEmpty;
    final ref = _requestsRef(actorGrant.schoolKey).doc(requestKey);
    final now = DateTime.now();
    await _db.runTransaction<void>((tx) async {
      final snap = await tx.get(ref);
      final current = CoverRequestRecord.tryFromData(
        requestKey,
        actorGrant.schoolKey,
        snap.data(),
      );
      if (current == null) throw StateError('Cover request not found.');
      tx.update(ref, {
        'officeOwnerUid': hasOwner ? cleanUid : FieldValue.delete(),
        'officeOwnerName': hasOwner ? cleanName : FieldValue.delete(),
        'updatedAt': Timestamp.fromDate(now),
        'revision': current.revision + 1,
      });
    });
  }

  @override
  Future<void> cancelCoverRequest({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
  }) async {
    final ref = _requestsRef(actorGrant.schoolKey).doc(requestKey);
    final now = DateTime.now();
    await _db.runTransaction<void>((tx) async {
      final snap = await tx.get(ref);
      final current = CoverRequestRecord.tryFromData(
        requestKey,
        actorGrant.schoolKey,
        snap.data(),
      );
      if (current == null) throw StateError('Cover request not found.');
      tx.update(ref, {
        'status': CoverRequestStatus.cancelled.name,
        'updatedAt': Timestamp.fromDate(now),
        'revision': current.revision + 1,
      });
    });
  }
}

class InMemoryCoverRequestRepository implements CoverRequestRepository {
  InMemoryCoverRequestRepository({
    Map<String, NoticeAccessGrant>? grants,
    Map<String, List<StaffDirectoryCandidate>>? staffBySchool,
  })  : _grants = Map<String, NoticeAccessGrant>.from(grants ?? const {}),
        _staffBySchool = {
          for (final e in (staffBySchool ?? const {}).entries)
            e.key: List<StaffDirectoryCandidate>.from(e.value),
        };

  final Map<String, NoticeAccessGrant> _grants;
  final Map<String, List<StaffDirectoryCandidate>> _staffBySchool;
  final Map<String, Map<String, CoverRequestRecord>> _bySchool = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  void _emit() {
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  Future<NoticeAccessGrant?> loadAccessGrant(String uid) async => _grants[uid];

  @override
  Future<List<StaffDirectoryCandidate>> loadStaffDirectory(
    String schoolKey,
  ) async {
    return List<StaffDirectoryCandidate>.from(
      _staffBySchool[schoolKey] ?? const [],
    );
  }

  List<CoverRequestRecord> _visible(NoticeAccessGrant grant) {
    final all =
        _bySchool[grant.schoolKey]?.values ?? const <CoverRequestRecord>[];
    final filtered = grantHasOfficeAccess(grant)
        ? all.toList()
        : all
            .where(
              (r) =>
                  r.requestedByUid == grant.uid ||
                  r.assignedCoverUid == grant.uid,
            )
            .toList();
    filtered.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return filtered;
  }

  @override
  Stream<List<CoverRequestRecord>> watchRequests({
    required NoticeAccessGrant grant,
  }) async* {
    yield _visible(grant);
    await for (final _ in _changes.stream) {
      yield _visible(grant);
    }
  }

  @override
  Future<CoverRequestRecord> upsertCoverRequest({
    required NoticeAccessGrant requesterGrant,
    required String classId,
    required String className,
    required String dateIso,
    required String period,
    required String reason,
    required String handoverSummary,
    String lessonTimeLabel = '',
    String roomLabel = '',
    String lessonGoal = '',
    String booksAndMaterials = '',
    String essentialNotes = '',
    List<CoverSeatEntry> seatingSnapshot = const [],
    String? initialCoverUid,
    String? initialCoverName,
  }) async {
    final key = canonicalCoverRequestKey(
      classId: classId,
      dateIso: dateIso,
      period: period,
    );
    final schoolMap = _bySchool.putIfAbsent(requesterGrant.schoolKey, () => {});
    final prev = schoolMap[key];
    final now = DateTime.now();
    final hasCover = (initialCoverUid ?? '').trim().isNotEmpty &&
        (initialCoverName ?? '').trim().isNotEmpty;
    final roleLabel = grantHasOfficeAccess(requesterGrant)
        ? 'Academic Affairs'
        : 'Class Teacher';
    final rec = CoverRequestRecord(
      requestKey: key,
      schoolKey: requesterGrant.schoolKey,
      classId: classId.trim(),
      className: className.trim(),
      dateIso: dateIso.trim(),
      period: period.trim(),
      lessonTimeLabel: lessonTimeLabel.trim(),
      roomLabel: roomLabel.trim(),
      requestedByUid: prev?.requestedByUid ?? requesterGrant.uid,
      requestedByName: prev?.requestedByName ?? requesterGrant.displayName,
      reason: reason.trim(),
      handoverSummary: handoverSummary.trim(),
      lessonGoal: lessonGoal.trim(),
      booksAndMaterials: booksAndMaterials.trim(),
      essentialNotes: essentialNotes.trim(),
      seatingSnapshot: seatingSnapshot.isNotEmpty
          ? seatingSnapshot
          : (prev?.seatingSnapshot ?? const []),
      status: hasCover
          ? CoverRequestStatus.assigned
          : CoverRequestStatus.unassigned,
      revision: (prev?.revision ?? 0) + 1,
      createdAt: prev?.createdAt ?? now,
      updatedAt: now,
      assignedCoverUid: hasCover ? initialCoverUid!.trim() : null,
      assignedCoverName: hasCover ? initialCoverName!.trim() : null,
      assignedByUid: hasCover ? requesterGrant.uid : null,
      assignedByName: hasCover ? requesterGrant.displayName : null,
      assignedByRoleLabel: hasCover ? roleLabel : null,
      handbackNote: prev?.handbackNote ?? '',
      handbackByUid: prev?.handbackByUid,
      handbackByName: prev?.handbackByName,
      handbackAt: prev?.handbackAt,
      officialAttendanceSubmitted: prev?.officialAttendanceSubmitted ?? false,
      officialSubmittedByName: prev?.officialSubmittedByName,
      officialSubmittedAt: prev?.officialSubmittedAt,
      officeOwnerUid: prev?.officeOwnerUid,
      officeOwnerName: prev?.officeOwnerName,
    );
    schoolMap[key] = rec;
    _emit();
    return rec;
  }

  @override
  Future<CoverRequestRecord> assignCoverTeacher({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required String coverUid,
    required String coverName,
  }) async {
    final schoolMap = _bySchool[actorGrant.schoolKey];
    final current = schoolMap?[requestKey];
    if (current == null) throw StateError('Cover request not found.');
    final isOffice = grantHasOfficeAccess(actorGrant);
    if (!isOffice && current.requestedByUid != actorGrant.uid) {
      throw StateError('PERMISSION_DENIED');
    }
    final now = DateTime.now();
    final roleLabel = isOffice ? 'Academic Affairs' : 'Class Teacher';
    final updated = current.copyWith(
      status: CoverRequestStatus.assigned,
      assignedCoverUid: coverUid.trim(),
      assignedCoverName: coverName.trim(),
      assignedByUid: actorGrant.uid,
      assignedByName: actorGrant.displayName,
      assignedByRoleLabel: roleLabel,
      revision: current.revision + 1,
      updatedAt: now,
    );
    schoolMap![requestKey] = updated;
    _emit();
    return updated;
  }

  @override
  Future<void> confirmCoverAssignment({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
  }) async {
    final schoolMap = _bySchool[actorGrant.schoolKey];
    final current = schoolMap?[requestKey];
    if (current == null) throw StateError('Cover request not found.');
    final now = DateTime.now();
    schoolMap![requestKey] = current.copyWith(
      status: CoverRequestStatus.confirmed,
      confirmedAt: now,
      updatedAt: now,
      revision: current.revision + 1,
    );
    _emit();
  }

  @override
  Future<void> declineCoverAssignment({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
  }) async {
    final schoolMap = _bySchool[actorGrant.schoolKey];
    final current = schoolMap?[requestKey];
    if (current == null) throw StateError('Cover request not found.');
    final now = DateTime.now();
    schoolMap![requestKey] = current.copyWith(
      status: CoverRequestStatus.unassigned,
      clearAssignment: true,
      lastDeclinedByName: actorGrant.displayName,
      updatedAt: now,
      revision: current.revision + 1,
    );
    _emit();
  }

  @override
  Future<void> submitHandbackNote({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required String handbackNote,
  }) async {
    final schoolMap = _bySchool[actorGrant.schoolKey];
    final current = schoolMap?[requestKey];
    if (current == null) throw StateError('Cover request not found.');
    final now = DateTime.now();
    schoolMap![requestKey] = current.copyWith(
      handbackNote: handbackNote.trim(),
      handbackByUid: actorGrant.uid,
      handbackByName: actorGrant.displayName,
      handbackAt: now,
      updatedAt: now,
      revision: current.revision + 1,
    );
    _emit();
  }

  @override
  Future<void> setOfficialAttendanceSubmitted({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required bool submitted,
  }) async {
    final schoolMap = _bySchool[actorGrant.schoolKey];
    final current = schoolMap?[requestKey];
    if (current == null) throw StateError('Cover request not found.');
    final now = DateTime.now();
    schoolMap![requestKey] = current.copyWith(
      officialAttendanceSubmitted: submitted,
      officialSubmittedByName: submitted ? actorGrant.displayName : null,
      officialSubmittedAt: submitted ? now : null,
      updatedAt: now,
      revision: current.revision + 1,
    );
    _emit();
  }

  @override
  Future<void> assignOfficeOwner({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
    required String? ownerUid,
    required String? ownerName,
  }) async {
    if (!grantHasOfficeAccess(actorGrant)) {
      throw StateError('PERMISSION_DENIED: Office role required.');
    }
    final schoolMap = _bySchool[actorGrant.schoolKey];
    final current = schoolMap?[requestKey];
    if (current == null) throw StateError('Cover request not found.');
    final cleanUid = (ownerUid ?? '').trim();
    final cleanName = (ownerName ?? '').trim();
    final hasOwner = cleanUid.isNotEmpty && cleanName.isNotEmpty;
    schoolMap![requestKey] = current.copyWith(
      officeOwnerUid: hasOwner ? cleanUid : null,
      officeOwnerName: hasOwner ? cleanName : null,
      clearOfficeOwner: !hasOwner,
      updatedAt: DateTime.now(),
      revision: current.revision + 1,
    );
    _emit();
  }

  @override
  Future<void> cancelCoverRequest({
    required NoticeAccessGrant actorGrant,
    required String requestKey,
  }) async {
    final schoolMap = _bySchool[actorGrant.schoolKey];
    final current = schoolMap?[requestKey];
    if (current == null) throw StateError('Cover request not found.');
    schoolMap![requestKey] = current.copyWith(
      status: CoverRequestStatus.cancelled,
      updatedAt: DateTime.now(),
      revision: current.revision + 1,
    );
    _emit();
  }

  void dispose() {
    unawaited(_changes.close());
  }
}
