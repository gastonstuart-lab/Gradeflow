import 'package:cloud_firestore/cloud_firestore.dart';

enum NoticeStaffRole {
  admin,
  deptLead,
  teacher,
}

/// Canonical school-office permission scopes stored optionally on
/// `communicationAccess/{uid}.officeScopes`.
class OfficeScopes {
  OfficeScopes._();

  static const String academicAffairs = 'academic_affairs';
  static const String attendanceOffice = 'attendance_office';
  static const String generalAffairs = 'general_affairs';
  static const String studentAffairs = 'student_affairs';
  static const String equipmentAdmin = 'equipment_admin';
  static const String leadership = 'leadership';

  static const List<String> all = [
    academicAffairs,
    attendanceOffice,
    generalAffairs,
    studentAffairs,
    equipmentAdmin,
    leadership,
  ];

  static String label(String scope, {required bool zh}) => switch (scope) {
        academicAffairs => zh ? '教務處' : 'Academic Affairs',
        attendanceOffice => zh ? '生教組／點名' : 'Attendance Office',
        generalAffairs => zh ? '總務處' : 'General Affairs',
        studentAffairs => zh ? '學務處' : 'Student Affairs',
        equipmentAdmin => zh ? '設備管理' : 'Equipment Admin',
        leadership => zh ? '校長室／領導層' : 'Leadership',
        _ => scope,
      };
}

enum SchoolNoticeStatus {
  active,
  withdrawn,
}

/// Administrator-provisioned staff access grant for School Notices.
///
/// Stored at `communicationAccess/{uid}` and never writable by client apps.
/// School membership and publisher authority are never inferred from email
/// domains or private `/users/{uid}` profile strings.
class NoticeAccessGrant {
  const NoticeAccessGrant({
    required this.uid,
    required this.schoolKey,
    required this.displayName,
    required this.role,
    required this.audienceIds,
    required this.canPublishAudiences,
    this.officeScopes = const [],
    this.departments = const [],
  });

  final String uid;
  final String schoolKey;
  final String displayName;
  final NoticeStaffRole role;
  final List<String> audienceIds;
  final List<String> canPublishAudiences;
  final List<String> officeScopes;
  final List<String> departments;

  /// Backwards-compatible effective office scopes: legacy admin/deptLead grants
  /// without an explicit `officeScopes` array retain Academic/Attendance access.
  List<String> get effectiveOfficeScopes {
    if (officeScopes.isNotEmpty) return officeScopes;
    if (role == NoticeStaffRole.admin) {
      return const [
        OfficeScopes.academicAffairs,
        OfficeScopes.attendanceOffice,
      ];
    }
    if (audienceIds.contains('attendance-office')) {
      return const [OfficeScopes.attendanceOffice];
    }
    if (role == NoticeStaffRole.deptLead) {
      return const [OfficeScopes.academicAffairs];
    }
    return const [];
  }

  bool hasOfficeScope(String scope) {
    final scopes = effectiveOfficeScopes;
    return scopes.contains(scope) || scopes.contains(OfficeScopes.leadership);
  }

  bool get isPublisher => canPublishAudiences.isNotEmpty;

  bool canReadAudience(String audienceId) => audienceIds.contains(audienceId);

  bool canPublishTo(String audienceId) =>
      canPublishAudiences.contains(audienceId);

  static final RegExp _safeKey = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');

  static NoticeAccessGrant? tryFromData(
    String uid,
    Map<String, dynamic>? data,
  ) {
    if (data == null || data['active'] != true) return null;
    final schoolKey = data['schoolKey'];
    final displayName = data['displayName'];
    final roleRaw = data['role'];
    final audiencesRaw = data['audienceIds'];
    final publishRaw = data['canPublishAudiences'];

    if (schoolKey is! String || !_safeKey.hasMatch(schoolKey)) return null;
    if (displayName is! String ||
        displayName.trim().isEmpty ||
        displayName.length > 100) {
      return null;
    }
    if (roleRaw is! String) return null;
    final role = NoticeStaffRole.values.cast<NoticeStaffRole?>().firstWhere(
          (r) => r?.name == roleRaw,
          orElse: () => null,
        );
    if (role == null) return null;

    if (audiencesRaw is! List || audiencesRaw.length > 50) return null;
    final audiences = <String>[];
    for (final item in audiencesRaw) {
      if (item is! String || !_safeKey.hasMatch(item)) return null;
      if (!audiences.contains(item)) audiences.add(item);
    }

    final publishAudiences = <String>[];
    if (publishRaw != null) {
      if (publishRaw is! List || publishRaw.length > 50) return null;
      for (final item in publishRaw) {
        if (item is! String || !_safeKey.hasMatch(item)) return null;
        if (!publishAudiences.contains(item)) publishAudiences.add(item);
      }
    }

    final parsedOfficeScopes = <String>[];
    final rawScopes = data['officeScopes'];
    if (rawScopes is List) {
      for (final item in rawScopes.take(20)) {
        if (item is String &&
            OfficeScopes.all.contains(item) &&
            !parsedOfficeScopes.contains(item)) {
          parsedOfficeScopes.add(item);
        }
      }
    }

    final parsedDepartments = <String>[];
    final rawDepts = data['departments'];
    if (rawDepts is List) {
      for (final item in rawDepts.take(20)) {
        if (item is String &&
            _safeKey.hasMatch(item) &&
            !parsedDepartments.contains(item)) {
          parsedDepartments.add(item);
        }
      }
    }

    return NoticeAccessGrant(
      uid: uid,
      schoolKey: schoolKey,
      displayName: displayName.trim(),
      role: role,
      audienceIds: List.unmodifiable(audiences),
      canPublishAudiences: List.unmodifiable(publishAudiences),
      officeScopes: List.unmodifiable(parsedOfficeScopes),
      departments: List.unmodifiable(parsedDepartments),
    );
  }
}

class SchoolNotice {
  const SchoolNotice({
    required this.noticeId,
    required this.schoolKey,
    required this.version,
    required this.status,
    required this.audienceId,
    required this.audienceLabel,
    required this.title,
    required this.body,
    required this.urgent,
    required this.urgencyReason,
    required this.requiresAck,
    required this.publishedByUid,
    required this.publishedByName,
    required this.publishedAt,
    required this.updatedAt,
    this.changeSummary,
  });

  final String noticeId;
  final String schoolKey;
  final int version;
  final SchoolNoticeStatus status;
  final String audienceId;
  final String audienceLabel;
  final String title;
  final String body;
  final bool urgent;
  final String urgencyReason;
  final bool requiresAck;
  final String publishedByUid;
  final String publishedByName;
  final DateTime publishedAt;
  final DateTime updatedAt;
  final String? changeSummary;

  bool get isActive => status == SchoolNoticeStatus.active;

  factory SchoolNotice.fromMap(
    String noticeId,
    String schoolKey,
    Map<String, dynamic> map,
  ) {
    final statusRaw = map['status'] as String? ?? 'active';
    final status = statusRaw == 'withdrawn'
        ? SchoolNoticeStatus.withdrawn
        : SchoolNoticeStatus.active;
    return SchoolNotice(
      noticeId: noticeId,
      schoolKey: schoolKey,
      version: (map['version'] as num?)?.toInt() ?? 1,
      status: status,
      audienceId: map['audienceId'] as String? ?? 'all-staff',
      audienceLabel:
          map['audienceLabel'] as String? ?? audienceLabelFor(map['audienceId'] as String? ?? 'all-staff'),
      title: (map['title'] as String? ?? '').trim(),
      body: (map['body'] as String? ?? '').trim(),
      urgent: map['urgent'] == true,
      urgencyReason: (map['urgencyReason'] as String? ?? '').trim(),
      requiresAck: map['requiresAck'] == true,
      publishedByUid: map['publishedByUid'] as String? ?? '',
      publishedByName: map['publishedByName'] as String? ?? 'School Admin',
      publishedAt: _parseTimestamp(map['publishedAt']),
      updatedAt: _parseTimestamp(map['updatedAt']),
      changeSummary: (map['changeSummary'] as String?)?.trim(),
    );
  }

  static String audienceLabelFor(String audienceId) {
    switch (audienceId) {
      case 'all-staff':
        return 'All Demo Academy staff';
      case 'science-team':
      case 'science-dept':
        return 'Science Department staff';
      default:
        return audienceId;
    }
  }

  static DateTime _parseTimestamp(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw) ?? DateTime.now();
    return DateTime.now();
  }
}

class NoticeReceipt {
  const NoticeReceipt({
    required this.uid,
    required this.readVersion,
    this.readAt,
    required this.ackedVersion,
    this.ackedAt,
    this.priorAckVersions = const [],
  });

  final String uid;
  final int readVersion;
  final DateTime? readAt;
  final int ackedVersion;
  final DateTime? ackedAt;
  final List<int> priorAckVersions;

  bool isReadFor(int version) => readVersion >= version;
  bool isConfirmedFor(int version) => ackedVersion >= version;

  factory NoticeReceipt.fromMap(String uid, Map<String, dynamic> map) {
    final priorRaw = map['priorAckVersions'];
    final prior = priorRaw is List
        ? priorRaw.whereType<num>().map((n) => n.toInt()).toList()
        : const <int>[];
    return NoticeReceipt(
      uid: uid,
      readVersion: (map['readVersion'] as num?)?.toInt() ?? 0,
      readAt: _tryParseTimestamp(map['readAt']),
      ackedVersion: (map['ackedVersion'] as num?)?.toInt() ?? 0,
      ackedAt: _tryParseTimestamp(map['ackedAt']),
      priorAckVersions: List.unmodifiable(prior),
    );
  }

  static DateTime? _tryParseTimestamp(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }
}

class NoticePublishDraft {
  const NoticePublishDraft({
    required this.clientNoticeId,
    required this.audienceId,
    required this.title,
    required this.body,
    this.requiresAck = false,
    this.urgent = false,
    this.urgencyReason = '',
  });

  final String clientNoticeId;
  final String audienceId;
  final String title;
  final String body;
  final bool requiresAck;
  final bool urgent;
  final String urgencyReason;
}

class NoticeAckTally {
  const NoticeAckTally({
    required this.noticeId,
    required this.version,
    required this.confirmedCount,
    required this.readCount,
  });

  final String noticeId;
  final int version;
  final int confirmedCount;
  final int readCount;
}
