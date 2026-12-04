import 'package:cloud_firestore/cloud_firestore.dart';

enum StaffSpaceKind {
  department,
  classSpace,
}

DateTime _parseSpaceTimestamp(dynamic value, DateTime fallback) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value) ?? fallback;
  return fallback;
}

List<String> _parseStringList(dynamic value) {
  if (value is! List) return const [];
  return List.unmodifiable(
    value.whereType<String>().map((e) => e.trim()).where((e) => e.isNotEmpty),
  );
}

/// Scoped Department or Class staff collaboration space stored at
/// `schools/{schoolKey}/staffSpaces/{spaceId}`.
///
/// Access is strictly governed by `communicationAccess/{uid}.audienceIds`
/// containing [audienceId]. Students and parents never have access.
class StaffSpace {
  const StaffSpace({
    required this.spaceId,
    required this.schoolKey,
    required this.kind,
    required this.name,
    required this.audienceId,
    required this.description,
    required this.lastMessagePreview,
    required this.lastMessageAt,
    required this.lastSenderUid,
    this.classId,
  });

  final String spaceId;
  final String schoolKey;
  final StaffSpaceKind kind;
  final String name;
  final String audienceId;
  final String? classId;
  final String description;
  final String lastMessagePreview;
  final DateTime lastMessageAt;
  final String lastSenderUid;

  String get audienceSummary => kind == StaffSpaceKind.classSpace
      ? 'Class staff space · Staff only'
      : 'Department space · Staff only';

  StaffSpace copyWith({
    String? lastMessagePreview,
    DateTime? lastMessageAt,
    String? lastSenderUid,
  }) {
    return StaffSpace(
      spaceId: spaceId,
      schoolKey: schoolKey,
      kind: kind,
      name: name,
      audienceId: audienceId,
      classId: classId,
      description: description,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      lastSenderUid: lastSenderUid ?? this.lastSenderUid,
    );
  }

  static StaffSpace? tryFromData(
    String spaceId,
    String expectedSchoolKey,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;
    final schoolKey = (data['schoolKey'] as String?)?.trim() ?? '';
    final name = (data['name'] as String?)?.trim() ?? '';
    final audienceId = (data['audienceId'] as String?)?.trim() ?? '';
    if (schoolKey != expectedSchoolKey || name.isEmpty || audienceId.isEmpty) {
      return null;
    }
    final kindRaw = (data['kind'] as String?)?.trim();
    final kind = kindRaw == 'classSpace'
        ? StaffSpaceKind.classSpace
        : StaffSpaceKind.department;
    final now = DateTime.now();
    return StaffSpace(
      spaceId: spaceId,
      schoolKey: schoolKey,
      kind: kind,
      name: name,
      audienceId: audienceId,
      classId: (data['classId'] as String?)?.trim(),
      description: (data['description'] as String?)?.trim() ?? '',
      lastMessagePreview: (data['lastMessagePreview'] as String?) ?? '',
      lastMessageAt: _parseSpaceTimestamp(data['lastMessageAt'], now),
      lastSenderUid: (data['lastSenderUid'] as String?) ?? '',
    );
  }
}

/// Immutable staff space message keyed by deterministic [clientMessageId].
class StaffSpaceMessage {
  const StaffSpaceMessage({
    required this.messageId,
    required this.spaceId,
    required this.schoolKey,
    required this.senderUid,
    required this.senderName,
    required this.body,
    required this.clientMessageId,
    required this.createdAt,
  });

  final String messageId;
  final String spaceId;
  final String schoolKey;
  final String senderUid;
  final String senderName;
  final String body;
  final String clientMessageId;
  final DateTime createdAt;

  static StaffSpaceMessage? tryFromData(
    String messageId,
    String spaceId,
    String schoolKey,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;
    final senderUid = (data['senderUid'] as String?)?.trim() ?? '';
    final senderName = (data['senderName'] as String?)?.trim() ?? 'Staff';
    final body = (data['body'] as String?)?.trim() ?? '';
    final clientMessageId =
        (data['clientMessageId'] as String?)?.trim() ?? messageId;
    if (senderUid.isEmpty || body.isEmpty) return null;
    return StaffSpaceMessage(
      messageId: messageId,
      spaceId: spaceId,
      schoolKey: schoolKey,
      senderUid: senderUid,
      senderName: senderName.isEmpty ? 'Staff' : senderName,
      body: body,
      clientMessageId: clientMessageId,
      createdAt: _parseSpaceTimestamp(data['createdAt'], DateTime.now()),
    );
  }
}

/// Single canonical staff document stored at
/// `schools/{schoolKey}/sharedDocuments/{docId}` and linked across Department
/// spaces, Class resources, and the Documents tab without duplication.
class CanonicalStaffDocument {
  const CanonicalStaffDocument({
    required this.docId,
    required this.schoolKey,
    required this.displayTitle,
    required this.rawFileName,
    required this.versionLabel,
    required this.pageCount,
    required this.audienceIds,
    required this.spaceIds,
    required this.classIds,
    required this.uploadedByName,
    required this.updatedAt,
    required this.summaryText,
    this.previewPages = const [],
    this.storagePath,
    this.fileSizeBytes,
    this.noticeIds = const [],
    this.threadIds = const [],
  });

  final String docId;
  final String schoolKey;
  final String displayTitle;
  final String rawFileName;
  final String versionLabel;
  final int pageCount;
  final List<String> audienceIds;
  final List<String> spaceIds;
  final List<String> classIds;
  final String uploadedByName;
  final DateTime updatedAt;
  final String summaryText;
  final List<String> previewPages;
  final String? storagePath;
  final int? fileSizeBytes;
  final List<String> noticeIds;
  final List<String> threadIds;

  String get audienceDisplayLabel {
    if (audienceIds.contains('all-staff')) return 'All school staff';
    if (audienceIds.contains('science-dept') &&
        audienceIds.contains('class-7b')) {
      return 'Science Dept & 7B Staff';
    }
    if (audienceIds.contains('science-dept')) return 'Science Department';
    if (audienceIds.contains('class-7b')) return '7B Science Staff';
    return audienceIds.isEmpty ? 'Staff only' : audienceIds.join(' · ');
  }

  String get formattedFileSize {
    final bytes = fileSizeBytes;
    if (bytes == null || bytes <= 0) return 'PDF';
    if (bytes < 1024) return '$bytes B';
    final kb = (bytes / 1024).round();
    if (kb < 1024) return '$kb KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static CanonicalStaffDocument? tryFromData(
    String docId,
    String expectedSchoolKey,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;
    final schoolKey = (data['schoolKey'] as String?)?.trim() ?? '';
    final displayTitle = (data['displayTitle'] as String?)?.trim() ?? '';
    final rawFileName = (data['rawFileName'] as String?)?.trim() ?? '';
    final audienceIds = _parseStringList(data['audienceIds']);
    if (schoolKey != expectedSchoolKey ||
        displayTitle.isEmpty ||
        rawFileName.isEmpty ||
        audienceIds.isEmpty) {
      return null;
    }
    return CanonicalStaffDocument(
      docId: docId,
      schoolKey: schoolKey,
      displayTitle: displayTitle,
      rawFileName: rawFileName,
      versionLabel: (data['versionLabel'] as String?)?.trim() ?? 'v1',
      pageCount: (data['pageCount'] as num?)?.toInt() ?? 1,
      audienceIds: audienceIds,
      spaceIds: _parseStringList(data['spaceIds']),
      classIds: _parseStringList(data['classIds']),
      uploadedByName: (data['uploadedByName'] as String?)?.trim() ?? 'Staff',
      updatedAt: _parseSpaceTimestamp(data['updatedAt'], DateTime.now()),
      summaryText: (data['summaryText'] as String?)?.trim() ?? '',
      previewPages: _parseStringList(data['previewPages']),
      storagePath: (data['storagePath'] as String?)?.trim(),
      fileSizeBytes: (data['fileSizeBytes'] as num?)?.toInt(),
      noticeIds: _parseStringList(data['noticeIds']),
      threadIds: _parseStringList(data['threadIds']),
    );
  }
}
