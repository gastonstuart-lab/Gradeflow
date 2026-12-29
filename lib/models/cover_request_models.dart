import 'package:cloud_firestore/cloud_firestore.dart';

enum CoverRequestStatus {
  unassigned,
  assigned,
  confirmed,
  cancelled,
}

/// Deterministic canonical key `(classId, dateIso, period)` preventing
/// duplicate cover requests for the same lesson occurrence.
String canonicalCoverRequestKey({
  required String classId,
  required String dateIso,
  required String period,
}) {
  String clean(String v) => v.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  return '${clean(classId)}__${clean(dateIso)}__${clean(period)}';
}

DateTime _parseCoverTs(dynamic value, DateTime fallback) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value) ?? fallback;
  return fallback;
}

/// Lightweight school staff member entry from `schools/{schoolKey}/staffDirectory/{uid}`.
class StaffDirectoryCandidate {
  const StaffDirectoryCandidate({
    required this.uid,
    required this.displayName,
    required this.role,
    this.department = '',
    this.active = true,
  });

  final String uid;
  final String displayName;
  final String role;
  final String department;
  final bool active;

  static StaffDirectoryCandidate? tryFromData(
    String uid,
    Map<String, dynamic>? data,
  ) {
    if (data == null || data['active'] != true) return null;
    final name = (data['displayName'] as String?)?.trim() ?? '';
    if (name.isEmpty) return null;
    return StaffDirectoryCandidate(
      uid: uid,
      displayName: name,
      role: (data['role'] as String?)?.trim() ?? 'teacher',
      department: (data['department'] as String?)?.trim() ?? '',
      active: true,
    );
  }
}

/// Shared one-lesson cover request stored at
/// `schools/{schoolKey}/coverRequests/{requestKey}`.
///
/// Owner policy:
/// - Teachers arrange cover by default (may specify a cover colleague directly
///   or leave unassigned for Academic Affairs).
/// - Authorised Academic Affairs / Office staff can assign or reassign cover on
///   the exact same record when needed (e.g. sudden illness).
/// - One-lesson only: never modifies the recurring weekly timetable.
class CoverRequestRecord {
  const CoverRequestRecord({
    required this.requestKey,
    required this.schoolKey,
    required this.classId,
    required this.className,
    required this.dateIso,
    required this.period,
    required this.requestedByUid,
    required this.requestedByName,
    required this.reason,
    required this.handoverSummary,
    required this.status,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.lessonTimeLabel = '',
    this.roomLabel = '',
    this.assignedCoverUid,
    this.assignedCoverName,
    this.assignedByUid,
    this.assignedByName,
    this.assignedByRoleLabel,
    this.confirmedAt,
  });

  final String requestKey;
  final String schoolKey;
  final String classId;
  final String className;
  final String dateIso;
  final String period;
  final String lessonTimeLabel;
  final String roomLabel;
  final String requestedByUid;
  final String requestedByName;
  final String reason;
  final String handoverSummary;
  final CoverRequestStatus status;
  final int revision;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? assignedCoverUid;
  final String? assignedCoverName;
  final String? assignedByUid;
  final String? assignedByName;
  final String? assignedByRoleLabel;
  final DateTime? confirmedAt;

  bool get isActive => status != CoverRequestStatus.cancelled;
  bool get isUnassigned => status == CoverRequestStatus.unassigned;
  bool get hasAssignedCover =>
      (assignedCoverUid ?? '').trim().isNotEmpty &&
      (status == CoverRequestStatus.assigned ||
          status == CoverRequestStatus.confirmed);

  String get shortCode {
    final hash = requestKey.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0xFFF);
    return 'C-${(hash % 900 + 100)}';
  }

  CoverRequestRecord copyWith({
    String? reason,
    String? handoverSummary,
    String? lessonTimeLabel,
    String? roomLabel,
    CoverRequestStatus? status,
    int? revision,
    DateTime? updatedAt,
    String? assignedCoverUid,
    String? assignedCoverName,
    String? assignedByUid,
    String? assignedByName,
    String? assignedByRoleLabel,
    DateTime? confirmedAt,
    bool clearAssignment = false,
  }) {
    return CoverRequestRecord(
      requestKey: requestKey,
      schoolKey: schoolKey,
      classId: classId,
      className: className,
      dateIso: dateIso,
      period: period,
      lessonTimeLabel: lessonTimeLabel ?? this.lessonTimeLabel,
      roomLabel: roomLabel ?? this.roomLabel,
      requestedByUid: requestedByUid,
      requestedByName: requestedByName,
      reason: reason ?? this.reason,
      handoverSummary: handoverSummary ?? this.handoverSummary,
      status: status ?? this.status,
      revision: revision ?? this.revision,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      assignedCoverUid:
          clearAssignment ? null : (assignedCoverUid ?? this.assignedCoverUid),
      assignedCoverName: clearAssignment
          ? null
          : (assignedCoverName ?? this.assignedCoverName),
      assignedByUid:
          clearAssignment ? null : (assignedByUid ?? this.assignedByUid),
      assignedByName:
          clearAssignment ? null : (assignedByName ?? this.assignedByName),
      assignedByRoleLabel: clearAssignment
          ? null
          : (assignedByRoleLabel ?? this.assignedByRoleLabel),
      confirmedAt: clearAssignment ? null : (confirmedAt ?? this.confirmedAt),
    );
  }

  static CoverRequestRecord? tryFromData(
    String requestKey,
    String expectedSchoolKey,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;
    final schoolKey = (data['schoolKey'] as String?)?.trim() ?? '';
    final classId = (data['classId'] as String?)?.trim() ?? '';
    final className = (data['className'] as String?)?.trim() ?? '';
    final dateIso = (data['dateIso'] as String?)?.trim() ?? '';
    final period = (data['period'] as String?)?.trim() ?? '';
    final requestedByUid = (data['requestedByUid'] as String?)?.trim() ?? '';
    if (schoolKey != expectedSchoolKey ||
        classId.isEmpty ||
        className.isEmpty ||
        dateIso.isEmpty ||
        period.isEmpty ||
        requestedByUid.isEmpty) {
      return null;
    }
    final statusName = (data['status'] as String?)?.trim();
    final status = CoverRequestStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => CoverRequestStatus.unassigned,
    );
    final now = DateTime.now();
    return CoverRequestRecord(
      requestKey: requestKey,
      schoolKey: schoolKey,
      classId: classId,
      className: className,
      dateIso: dateIso,
      period: period,
      lessonTimeLabel: (data['lessonTimeLabel'] as String?)?.trim() ?? '',
      roomLabel: (data['roomLabel'] as String?)?.trim() ?? '',
      requestedByUid: requestedByUid,
      requestedByName:
          (data['requestedByName'] as String?)?.trim() ?? 'Class Teacher',
      reason: (data['reason'] as String?)?.trim() ?? '',
      handoverSummary: (data['handoverSummary'] as String?)?.trim() ?? '',
      status: status,
      revision: (data['revision'] as num?)?.toInt() ?? 1,
      createdAt: _parseCoverTs(data['createdAt'], now),
      updatedAt: _parseCoverTs(data['updatedAt'], now),
      assignedCoverUid: (data['assignedCoverUid'] as String?)?.trim(),
      assignedCoverName: (data['assignedCoverName'] as String?)?.trim(),
      assignedByUid: (data['assignedByUid'] as String?)?.trim(),
      assignedByName: (data['assignedByName'] as String?)?.trim(),
      assignedByRoleLabel: (data['assignedByRoleLabel'] as String?)?.trim(),
      confirmedAt: data['confirmedAt'] != null
          ? _parseCoverTs(data['confirmedAt'], now)
          : null,
    );
  }
}
