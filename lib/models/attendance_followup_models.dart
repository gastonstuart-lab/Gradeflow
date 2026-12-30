import 'package:cloud_firestore/cloud_firestore.dart';

enum LessonAttendanceStatus {
  present,
  late,
  absent,
}

enum OfficeFollowUpStatus {
  open,
  handled,
}

/// Deterministic composite key `(classId, dateIso, period, studentCode)` to
/// prevent duplicate attendance records and support clean teacher corrections.
String canonicalAttendanceRecordKey({
  required String classId,
  required String dateIso,
  required String period,
  required String studentCode,
}) {
  String clean(String v) => v.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  return '${clean(classId)}__${clean(dateIso)}__${clean(period)}__${clean(studentCode)}';
}

DateTime _parseAttTimestamp(dynamic value, DateTime fallback) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value) ?? fallback;
  return fallback;
}

/// Shared operational attendance record stored at
/// `schools/{schoolKey}/attendanceRecords/{recordKey}`.
///
/// Automatically visible to authorized Attendance Office / Admin roles via
/// server-provisioned `communicationAccess/{uid}` grants — teachers never
/// re-report routine attendance manually. Private teacher notes are NEVER
/// stored in this document.
class AttendanceFollowUpRecord {
  const AttendanceFollowUpRecord({
    required this.recordKey,
    required this.schoolKey,
    required this.classId,
    required this.className,
    required this.dateIso,
    required this.period,
    required this.studentCode,
    required this.studentDisplayName,
    required this.status,
    required this.reportedByUid,
    required this.reportedByName,
    required this.revision,
    required this.updatedAt,
    this.followUpStatus = OfficeFollowUpStatus.open,
    this.handledByUid,
    this.handledByName,
    this.handledAt,
    this.classTeacherUid,
    this.coverRequestKey,
    this.officeOwnerUid,
    this.officeOwnerName,
  });

  final String recordKey;
  final String schoolKey;
  final String classId;
  final String className;
  final String dateIso;
  final String period;
  final String studentCode;
  final String studentDisplayName;
  final LessonAttendanceStatus status;
  final String reportedByUid;
  final String reportedByName;
  final int revision;
  final DateTime updatedAt;
  final OfficeFollowUpStatus followUpStatus;
  final String? handledByUid;
  final String? handledByName;
  final DateTime? handledAt;
  final String? classTeacherUid;
  final String? coverRequestKey;
  final String? officeOwnerUid;
  final String? officeOwnerName;

  /// Neutral factual status text — never asserts parent contact or external
  /// system updates that did not actually occur.
  String get neutralStatusSummary {
    if (followUpStatus == OfficeFollowUpStatus.handled) {
      final who = (handledByName ?? 'Office staff').trim();
      return 'Handled by $who · Status recorded';
    }
    return 'Open for attendance office review';
  }

  AttendanceFollowUpRecord copyWith({
    LessonAttendanceStatus? status,
    int? revision,
    DateTime? updatedAt,
    OfficeFollowUpStatus? followUpStatus,
    String? handledByUid,
    String? handledByName,
    DateTime? handledAt,
    String? classTeacherUid,
    String? coverRequestKey,
    String? officeOwnerUid,
    String? officeOwnerName,
    bool clearOfficeOwner = false,
  }) {
    return AttendanceFollowUpRecord(
      recordKey: recordKey,
      schoolKey: schoolKey,
      classId: classId,
      className: className,
      dateIso: dateIso,
      period: period,
      studentCode: studentCode,
      studentDisplayName: studentDisplayName,
      status: status ?? this.status,
      reportedByUid: reportedByUid,
      reportedByName: reportedByName,
      revision: revision ?? this.revision,
      updatedAt: updatedAt ?? this.updatedAt,
      followUpStatus: followUpStatus ?? this.followUpStatus,
      handledByUid: handledByUid ?? this.handledByUid,
      handledByName: handledByName ?? this.handledByName,
      handledAt: handledAt ?? this.handledAt,
      classTeacherUid: classTeacherUid ?? this.classTeacherUid,
      coverRequestKey: coverRequestKey ?? this.coverRequestKey,
      officeOwnerUid:
          clearOfficeOwner ? null : (officeOwnerUid ?? this.officeOwnerUid),
      officeOwnerName:
          clearOfficeOwner ? null : (officeOwnerName ?? this.officeOwnerName),
    );
  }

  static AttendanceFollowUpRecord? tryFromData(
    String recordKey,
    String expectedSchoolKey,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;
    final schoolKey = (data['schoolKey'] as String?)?.trim() ?? '';
    final classId = (data['classId'] as String?)?.trim() ?? '';
    final className = (data['className'] as String?)?.trim() ?? '';
    final dateIso = (data['dateIso'] as String?)?.trim() ?? '';
    final period = (data['period'] as String?)?.trim() ?? '';
    final studentCode = (data['studentCode'] as String?)?.trim() ?? '';
    final studentDisplayName =
        (data['studentDisplayName'] as String?)?.trim() ?? '';
    if (schoolKey != expectedSchoolKey ||
        classId.isEmpty ||
        studentDisplayName.isEmpty) {
      return null;
    }
    final statusName = (data['status'] as String?)?.trim();
    final status = LessonAttendanceStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => LessonAttendanceStatus.present,
    );
    final followName = (data['followUpStatus'] as String?)?.trim();
    final followUpStatus = followName == OfficeFollowUpStatus.handled.name
        ? OfficeFollowUpStatus.handled
        : OfficeFollowUpStatus.open;
    final now = DateTime.now();
    return AttendanceFollowUpRecord(
      recordKey: recordKey,
      schoolKey: schoolKey,
      classId: classId,
      className: className.isEmpty ? classId : className,
      dateIso: dateIso,
      period: period,
      studentCode: studentCode,
      studentDisplayName: studentDisplayName,
      status: status,
      reportedByUid: (data['reportedByUid'] as String?) ?? '',
      reportedByName: (data['reportedByName'] as String?) ?? 'Teacher',
      revision: (data['revision'] as num?)?.toInt() ?? 1,
      updatedAt: _parseAttTimestamp(data['updatedAt'], now),
      followUpStatus: followUpStatus,
      handledByUid: data['handledByUid'] as String?,
      handledByName: data['handledByName'] as String?,
      handledAt: data['handledAt'] != null
          ? _parseAttTimestamp(data['handledAt'], now)
          : null,
      classTeacherUid: (data['classTeacherUid'] as String?)?.trim(),
      coverRequestKey: (data['coverRequestKey'] as String?)?.trim(),
      officeOwnerUid: (data['officeOwnerUid'] as String?)?.trim(),
      officeOwnerName: (data['officeOwnerName'] as String?)?.trim(),
    );
  }
}

/// Immutable Teacher <-> Attendance Office follow-up message stored at
/// `schools/{schoolKey}/attendanceRecords/{recordKey}/messages/{clientMessageId}`.
///
/// Readable and writable ONLY by the reporting teacher (`reportedByUid`) or
/// authorized Attendance Office / Admin roles. Private teacher notes stay
/// strictly isolated under `/users/{uid}/privateAttendanceNotes/{recordKey}`.
class AttendanceFollowUpMessage {
  const AttendanceFollowUpMessage({
    required this.messageId,
    required this.recordKey,
    required this.schoolKey,
    required this.senderUid,
    required this.senderName,
    required this.senderRoleLabel,
    required this.body,
    required this.clientMessageId,
    required this.createdAt,
  });

  final String messageId;
  final String recordKey;
  final String schoolKey;
  final String senderUid;
  final String senderName;
  final String senderRoleLabel;
  final String body;
  final String clientMessageId;
  final DateTime createdAt;

  static AttendanceFollowUpMessage? tryFromData(
    String messageId,
    String recordKey,
    String schoolKey,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;
    final senderUid = (data['senderUid'] as String?)?.trim() ?? '';
    final senderName = (data['senderName'] as String?)?.trim() ?? 'Staff';
    final senderRoleLabel =
        (data['senderRoleLabel'] as String?)?.trim() ?? 'Staff';
    final body = (data['body'] as String?)?.trim() ?? '';
    final clientMessageId =
        (data['clientMessageId'] as String?)?.trim() ?? messageId;
    if (senderUid.isEmpty || body.isEmpty) return null;
    return AttendanceFollowUpMessage(
      messageId: messageId,
      recordKey: recordKey,
      schoolKey: schoolKey,
      senderUid: senderUid,
      senderName: senderName.isEmpty ? 'Staff' : senderName,
      senderRoleLabel: senderRoleLabel.isEmpty ? 'Staff' : senderRoleLabel,
      body: body,
      clientMessageId: clientMessageId,
      createdAt: _parseAttTimestamp(data['createdAt'], DateTime.now()),
    );
  }
}

/// Strictly private teacher note stored under
/// `users/{uid}/privateAttendanceNotes/{recordKey}`.
/// Never visible to Attendance Office, Admin, other teachers, or students.
class PrivateAttendanceNote {
  const PrivateAttendanceNote({
    required this.recordKey,
    required this.ownerUid,
    required this.note,
    required this.updatedAt,
  });

  final String recordKey;
  final String ownerUid;
  final String note;
  final DateTime updatedAt;
}
