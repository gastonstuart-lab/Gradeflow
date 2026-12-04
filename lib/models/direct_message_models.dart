import 'package:cloud_firestore/cloud_firestore.dart';

/// Deterministic 1:1 thread ID for two distinct staff UIDs so concurrent
/// thread creation from both sides always resolves to the exact same thread.
String canonicalDirectThreadId(String uidA, String uidB) {
  final a = uidA.trim();
  final b = uidB.trim();
  if (a.isEmpty || b.isEmpty || a == b) {
    throw ArgumentError('Direct thread requires two distinct non-empty UIDs.');
  }
  final sorted = [a, b]..sort();
  return 'dm__${sorted[0]}__${sorted[1]}';
}

DateTime _parseTimestamp(dynamic value, DateTime fallback) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value) ?? fallback;
  return fallback;
}

/// Scoped, administrator-provisioned staff colleague entry stored at
/// `schools/{schoolKey}/staffDirectory/{uid}`. Never contains students,
/// parents, personal contact details, or private gradebook data.
class StaffDirectoryMember {
  const StaffDirectoryMember({
    required this.uid,
    required this.schoolKey,
    required this.displayName,
    required this.roleLabel,
    this.department = '',
    this.active = true,
  });

  final String uid;
  final String schoolKey;
  final String displayName;
  final String roleLabel;
  final String department;
  final bool active;

  static StaffDirectoryMember? tryFromData(
    String uid,
    String expectedSchoolKey,
    Map<String, dynamic>? data,
  ) {
    if (data == null || data['active'] != true) return null;
    final schoolKey = (data['schoolKey'] as String?)?.trim() ?? '';
    final displayName = (data['displayName'] as String?)?.trim() ?? '';
    final roleLabel = (data['roleLabel'] as String?)?.trim() ?? 'Staff';
    final department = (data['department'] as String?)?.trim() ?? '';
    if (schoolKey.isEmpty ||
        schoolKey != expectedSchoolKey ||
        displayName.isEmpty) {
      return null;
    }
    return StaffDirectoryMember(
      uid: uid,
      schoolKey: schoolKey,
      displayName: displayName,
      roleLabel: roleLabel.isEmpty ? 'Staff' : roleLabel,
      department: department,
      active: true,
    );
  }
}

/// Provisioned 1:1 staff direct message thread stored at
/// `schools/{schoolKey}/directThreads/{threadId}`.
class DirectMessageThread {
  const DirectMessageThread({
    required this.threadId,
    required this.schoolKey,
    required this.participantUids,
    required this.participantNames,
    required this.participantRoles,
    required this.lastMessagePreview,
    required this.lastMessageAt,
    required this.lastSenderUid,
    required this.createdAt,
    required this.updatedAt,
  });

  final String threadId;
  final String schoolKey;
  final List<String> participantUids;
  final Map<String, String> participantNames;
  final Map<String, String> participantRoles;
  final String lastMessagePreview;
  final DateTime lastMessageAt;
  final String lastSenderUid;
  final DateTime createdAt;
  final DateTime updatedAt;

  String otherParticipantUid(String myUid) {
    return participantUids.firstWhere(
      (id) => id != myUid,
      orElse: () => myUid,
    );
  }

  String otherParticipantName(String myUid) {
    final otherUid = otherParticipantUid(myUid);
    return participantNames[otherUid] ?? 'Colleague';
  }

  String otherParticipantRole(String myUid) {
    final otherUid = otherParticipantUid(myUid);
    return participantRoles[otherUid] ?? 'Staff';
  }

  DirectMessageThread copyWith({
    String? lastMessagePreview,
    DateTime? lastMessageAt,
    String? lastSenderUid,
    DateTime? updatedAt,
  }) {
    return DirectMessageThread(
      threadId: threadId,
      schoolKey: schoolKey,
      participantUids: participantUids,
      participantNames: participantNames,
      participantRoles: participantRoles,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      lastSenderUid: lastSenderUid ?? this.lastSenderUid,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static DirectMessageThread? tryFromData(
    String threadId,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;
    final schoolKey = (data['schoolKey'] as String?)?.trim() ?? '';
    final rawParticipants = data['participantUids'];
    if (schoolKey.isEmpty ||
        rawParticipants is! List ||
        rawParticipants.length != 2) {
      return null;
    }
    final participantUids = rawParticipants
        .whereType<String>()
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (participantUids.length != 2 ||
        participantUids[0] == participantUids[1]) {
      return null;
    }

    final namesMap = <String, String>{};
    if (data['participantNames'] is Map) {
      for (final entry in (data['participantNames'] as Map).entries) {
        if (entry.key is String && entry.value is String) {
          namesMap[entry.key as String] = entry.value as String;
        }
      }
    }
    final rolesMap = <String, String>{};
    if (data['participantRoles'] is Map) {
      for (final entry in (data['participantRoles'] as Map).entries) {
        if (entry.key is String && entry.value is String) {
          rolesMap[entry.key as String] = entry.value as String;
        }
      }
    }

    final now = DateTime.now();
    final createdAt = _parseTimestamp(data['createdAt'], now);
    final updatedAt = _parseTimestamp(data['updatedAt'], createdAt);
    final lastMessageAt = _parseTimestamp(data['lastMessageAt'], updatedAt);

    return DirectMessageThread(
      threadId: threadId,
      schoolKey: schoolKey,
      participantUids: List.unmodifiable(participantUids),
      participantNames: Map.unmodifiable(namesMap),
      participantRoles: Map.unmodifiable(rolesMap),
      lastMessagePreview: (data['lastMessagePreview'] as String?) ?? '',
      lastMessageAt: lastMessageAt,
      lastSenderUid: (data['lastSenderUid'] as String?) ?? '',
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

/// Immutable 1:1 message item stored at
/// `schools/{schoolKey}/directThreads/{threadId}/messages/{clientMessageId}`.
///
/// Using [clientMessageId] as the Firestore document ID guarantees idempotent
/// delivery so retries on reconnect never create duplicate messages.
class DirectMessageItem {
  const DirectMessageItem({
    required this.messageId,
    required this.threadId,
    required this.schoolKey,
    required this.senderUid,
    required this.senderName,
    required this.body,
    required this.clientMessageId,
    required this.createdAt,
  });

  final String messageId;
  final String threadId;
  final String schoolKey;
  final String senderUid;
  final String senderName;
  final String body;
  final String clientMessageId;
  final DateTime createdAt;

  static DirectMessageItem? tryFromData(
    String messageId,
    String threadId,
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
    return DirectMessageItem(
      messageId: messageId,
      threadId: threadId,
      schoolKey: schoolKey,
      senderUid: senderUid,
      senderName: senderName.isEmpty ? 'Staff' : senderName,
      body: body,
      clientMessageId: clientMessageId,
      createdAt: _parseTimestamp(data['createdAt'], DateTime.now()),
    );
  }
}

/// Per-participant read state stored at
/// `schools/{schoolKey}/directThreads/{threadId}/readStates/{uid}`.
class DirectThreadReadState {
  const DirectThreadReadState({
    required this.uid,
    required this.threadId,
    required this.lastReadAt,
    this.lastReadMessageId,
  });

  final String uid;
  final String threadId;
  final DateTime lastReadAt;
  final String? lastReadMessageId;

  static DirectThreadReadState? tryFromData(
    String uid,
    String threadId,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;
    final lastReadAt = _parseTimestamp(data['lastReadAt'], DateTime.fromMillisecondsSinceEpoch(0));
    return DirectThreadReadState(
      uid: uid,
      threadId: threadId,
      lastReadAt: lastReadAt,
      lastReadMessageId: data['lastReadMessageId'] as String?,
    );
  }
}

enum DirectMessageDeliveryStatus {
  sending,
  delivered,
  failed,
}

class PendingDirectMessage {
  const PendingDirectMessage({
    required this.clientMessageId,
    required this.threadId,
    required this.body,
    required this.createdAt,
    required this.status,
    this.errorMessage,
  });

  final String clientMessageId;
  final String threadId;
  final String body;
  final DateTime createdAt;
  final DirectMessageDeliveryStatus status;
  final String? errorMessage;

  PendingDirectMessage copyWith({
    DirectMessageDeliveryStatus? status,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PendingDirectMessage(
      clientMessageId: clientMessageId,
      threadId: threadId,
      body: body,
      createdAt: createdAt,
      status: status ?? this.status,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
