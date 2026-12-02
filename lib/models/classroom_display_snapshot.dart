import 'dart:math';

/// Strictly allowlisted modes that may ever be rendered on the student-facing
/// Classroom Display. Private teacher data (grades, attendance, messages,
/// notices, student IDs, private notes) is never part of this contract.
enum ClassroomDisplayMode {
  standby,
  timer,
  picker,
  ended,
}

enum ClassroomDisplayMessageType {
  stateRequest,
  snapshot,
  ack,
  heartbeat,
  endSession,
}

class ClassroomDisplayTimerState {
  const ClassroomDisplayTimerState({
    this.durationSeconds = 180,
    this.remainingSeconds = 180,
    this.endsAtEpochMs,
    this.isRunning = false,
    this.theme = 'Neon',
    this.activityLabel = '',
  });

  final int durationSeconds;
  final int remainingSeconds;
  final int? endsAtEpochMs;
  final bool isRunning;
  final String theme;
  final String activityLabel;

  int effectiveRemainingSeconds({DateTime? now}) {
    if (!isRunning || endsAtEpochMs == null) {
      return max(0, remainingSeconds);
    }
    final currentMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final diffMs = endsAtEpochMs! - currentMs;
    if (diffMs <= 0) return 0;
    return (diffMs / 1000).ceil();
  }

  ClassroomDisplayTimerState copyWith({
    int? durationSeconds,
    int? remainingSeconds,
    int? endsAtEpochMs,
    bool clearEndsAt = false,
    bool? isRunning,
    String? theme,
    String? activityLabel,
  }) {
    return ClassroomDisplayTimerState(
      durationSeconds: durationSeconds ?? this.durationSeconds,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      endsAtEpochMs: clearEndsAt ? null : (endsAtEpochMs ?? this.endsAtEpochMs),
      isRunning: isRunning ?? this.isRunning,
      theme: theme ?? this.theme,
      activityLabel: activityLabel ?? this.activityLabel,
    );
  }

  Map<String, Object?> toJson() => {
        'durationSeconds': durationSeconds,
        'remainingSeconds': remainingSeconds,
        'endsAtEpochMs': endsAtEpochMs,
        'isRunning': isRunning,
        'theme': theme,
        'activityLabel': activityLabel,
      };

  factory ClassroomDisplayTimerState.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ClassroomDisplayTimerState();
    return ClassroomDisplayTimerState(
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 180,
      remainingSeconds: (json['remainingSeconds'] as num?)?.toInt() ?? 180,
      endsAtEpochMs: (json['endsAtEpochMs'] as num?)?.toInt(),
      isRunning: json['isRunning'] == true,
      theme: (json['theme'] as String?) ?? 'Neon',
      activityLabel: (json['activityLabel'] as String?) ?? '',
    );
  }
}

class ClassroomDisplayPickerState {
  const ClassroomDisplayPickerState({
    this.title = 'Student Picker',
    this.selectedLabel,
    this.isAnimating = false,
    this.pickTarget = 'student',
  });

  /// Safe display heading (e.g. "Student Picker" or "Table Picker").
  final String title;

  /// Strictly allowlisted student-safe display label (first name or table label).
  /// Never a student ID, full roster record, score, or attendance status.
  final String? selectedLabel;

  final bool isAnimating;
  final String pickTarget;

  ClassroomDisplayPickerState copyWith({
    String? title,
    String? selectedLabel,
    bool clearSelectedLabel = false,
    bool? isAnimating,
    String? pickTarget,
  }) {
    return ClassroomDisplayPickerState(
      title: title ?? this.title,
      selectedLabel:
          clearSelectedLabel ? null : (selectedLabel ?? this.selectedLabel),
      isAnimating: isAnimating ?? this.isAnimating,
      pickTarget: pickTarget ?? this.pickTarget,
    );
  }

  Map<String, Object?> toJson() => {
        'title': title,
        'selectedLabel': selectedLabel,
        'isAnimating': isAnimating,
        'pickTarget': pickTarget,
      };

  factory ClassroomDisplayPickerState.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ClassroomDisplayPickerState();
    return ClassroomDisplayPickerState(
      title: (json['title'] as String?) ?? 'Student Picker',
      selectedLabel: json['selectedLabel'] as String?,
      isAnimating: json['isAnimating'] == true,
      pickTarget: (json['pickTarget'] as String?) ?? 'student',
    );
  }
}

/// Immutable, versioned display state snapshot published by the teacher
/// workspace (authoritative source) and rendered by any display client
/// (same-device BroadcastChannel or future independent-device remote transport).
class ClassroomDisplaySnapshot {
  const ClassroomDisplaySnapshot({
    required this.sessionId,
    required this.publisherEpoch,
    required this.revision,
    required this.mode,
    required this.updatedAtEpochMs,
    this.blanked = false,
    this.classTitle = '',
    this.timer = const ClassroomDisplayTimerState(),
    this.picker = const ClassroomDisplayPickerState(),
  });

  final String sessionId;

  /// Monotonic publisher epoch (ms timestamp or incremented epoch) so that if
  /// the teacher refreshes their browser, a new epoch is accepted cleanly
  /// without the display rejecting valid subsequent revisions as stale.
  final int publisherEpoch;

  /// Strictly increasing revision number within [publisherEpoch].
  final int revision;

  final ClassroomDisplayMode mode;
  final int updatedAtEpochMs;
  final bool blanked;

  /// Optional student-safe class display title (e.g. "7B Science").
  final String classTitle;

  final ClassroomDisplayTimerState timer;
  final ClassroomDisplayPickerState picker;

  /// Returns true when this snapshot is strictly fresher than the receiver's
  /// currently rendered `(lastEpoch, lastRevision)` pair.
  bool isFresherThan({
    required int lastEpoch,
    required int lastRevision,
  }) {
    if (publisherEpoch > lastEpoch) return true;
    if (publisherEpoch < lastEpoch) return false;
    return revision > lastRevision;
  }

  bool get isSafeBlankOrEnded =>
      blanked ||
      mode == ClassroomDisplayMode.standby ||
      mode == ClassroomDisplayMode.ended;

  ClassroomDisplaySnapshot copyWith({
    String? sessionId,
    int? publisherEpoch,
    int? revision,
    ClassroomDisplayMode? mode,
    int? updatedAtEpochMs,
    bool? blanked,
    String? classTitle,
    ClassroomDisplayTimerState? timer,
    ClassroomDisplayPickerState? picker,
  }) {
    return ClassroomDisplaySnapshot(
      sessionId: sessionId ?? this.sessionId,
      publisherEpoch: publisherEpoch ?? this.publisherEpoch,
      revision: revision ?? this.revision,
      mode: mode ?? this.mode,
      updatedAtEpochMs: updatedAtEpochMs ?? this.updatedAtEpochMs,
      blanked: blanked ?? this.blanked,
      classTitle: classTitle ?? this.classTitle,
      timer: timer ?? this.timer,
      picker: picker ?? this.picker,
    );
  }

  /// Strictly allowlisted JSON payload. No extraneous keys are serialized.
  Map<String, Object?> toJson() => {
        'sessionId': sessionId,
        'publisherEpoch': publisherEpoch,
        'revision': revision,
        'mode': mode.name,
        'updatedAtEpochMs': updatedAtEpochMs,
        'blanked': blanked,
        'classTitle': classTitle,
        'timer': timer.toJson(),
        'picker': picker.toJson(),
      };

  static ClassroomDisplaySnapshot? tryFromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final sessionId = (json['sessionId'] as String?)?.trim() ?? '';
    final publisherEpoch = (json['publisherEpoch'] as num?)?.toInt();
    final revision = (json['revision'] as num?)?.toInt();
    final updatedAtEpochMs = (json['updatedAtEpochMs'] as num?)?.toInt();
    if (sessionId.isEmpty ||
        publisherEpoch == null ||
        revision == null ||
        updatedAtEpochMs == null) {
      return null;
    }
    final modeName = json['mode'] as String?;
    final mode = ClassroomDisplayMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => ClassroomDisplayMode.standby,
    );
    return ClassroomDisplaySnapshot(
      sessionId: sessionId,
      publisherEpoch: publisherEpoch,
      revision: revision,
      mode: mode,
      updatedAtEpochMs: updatedAtEpochMs,
      blanked: json['blanked'] == true,
      classTitle: (json['classTitle'] as String?) ?? '',
      timer: ClassroomDisplayTimerState.fromJson(
        json['timer'] is Map ? Map<String, dynamic>.from(json['timer'] as Map) : null,
      ),
      picker: ClassroomDisplayPickerState.fromJson(
        json['picker'] is Map ? Map<String, dynamic>.from(json['picker'] as Map) : null,
      ),
    );
  }
}

/// Transport-agnostic wire envelope shared by BroadcastChannel (Milestone 1)
/// and future remote independent-device display transports (Milestone 2).
class ClassroomDisplayEnvelope {
  const ClassroomDisplayEnvelope({
    required this.type,
    required this.sessionId,
    required this.senderId,
    required this.sentAtEpochMs,
    this.publisherEpoch,
    this.revision,
    this.snapshot,
    this.blanked,
    this.reason,
  });

  final ClassroomDisplayMessageType type;
  final String sessionId;
  final String senderId;
  final int sentAtEpochMs;
  final int? publisherEpoch;
  final int? revision;
  final ClassroomDisplaySnapshot? snapshot;
  final bool? blanked;
  final String? reason;

  Map<String, Object?> toJson() => {
        'v': 1,
        'type': type.name,
        'sessionId': sessionId,
        'senderId': senderId,
        'sentAtEpochMs': sentAtEpochMs,
        if (publisherEpoch != null) 'publisherEpoch': publisherEpoch,
        if (revision != null) 'revision': revision,
        if (snapshot != null) 'snapshot': snapshot!.toJson(),
        if (blanked != null) 'blanked': blanked,
        if (reason != null) 'reason': reason,
      };

  static ClassroomDisplayEnvelope? tryFromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final typeName = json['type'] as String?;
    final sessionId = (json['sessionId'] as String?)?.trim() ?? '';
    final senderId = (json['senderId'] as String?)?.trim() ?? '';
    final sentAtEpochMs = (json['sentAtEpochMs'] as num?)?.toInt();
    if (typeName == null ||
        sessionId.isEmpty ||
        senderId.isEmpty ||
        sentAtEpochMs == null) {
      return null;
    }
    ClassroomDisplayMessageType? type;
    for (final candidate in ClassroomDisplayMessageType.values) {
      if (candidate.name == typeName) {
        type = candidate;
        break;
      }
    }
    if (type == null) return null;
    ClassroomDisplaySnapshot? snapshot;
    if (json['snapshot'] is Map) {
      snapshot = ClassroomDisplaySnapshot.tryFromJson(
        Map<String, dynamic>.from(json['snapshot'] as Map),
      );
    }
    return ClassroomDisplayEnvelope(
      type: type,
      sessionId: sessionId,
      senderId: senderId,
      sentAtEpochMs: sentAtEpochMs,
      publisherEpoch: (json['publisherEpoch'] as num?)?.toInt(),
      revision: (json['revision'] as num?)?.toInt(),
      snapshot: snapshot,
      blanked: json['blanked'] as bool?,
      reason: json['reason'] as String?,
    );
  }
}

/// Parses `/display/<sessionId>` paths cleanly for boot-time routing before
/// Firebase or AppProviders are initialized.
String? parseClassroomDisplaySessionId(String rawPath) {
  final cleaned = rawPath.trim();
  if (cleaned.isEmpty) return null;
  final uri = Uri.tryParse(cleaned);
  final segments = (uri?.pathSegments ?? const <String>[])
      .where((s) => s.isNotEmpty)
      .toList();
  if (segments.length == 2 && segments[0] == 'display') {
    final sessionId = segments[1].trim();
    if (sessionId.isNotEmpty &&
        RegExp(r'^[A-Za-z0-9_-]{3,64}$').hasMatch(sessionId)) {
      return sessionId;
    }
  }
  return null;
}
