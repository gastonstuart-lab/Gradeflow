import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/components/seating/classroom_picker_animator.dart';
import 'package:gradeflow/models/classroom_display_snapshot.dart';
import 'package:gradeflow/services/classroom_display_transport.dart';

typedef ClockNow = DateTime Function();

/// Authoritative teacher-side Classroom Display controller.
///
/// Holds the single source of truth for the display snapshot, publishes
/// immutable versioned snapshots, responds to `stateRequest` from joining or
/// reconnecting displays with the latest complete snapshot, tracks renderer
/// acknowledgements + round-trip latency, and emits periodic heartbeats.
///
/// Refresh safety: each publisher instance uses a monotonically increasing
/// [publisherEpoch] (defaulting to current epoch ms, or strictly greater than
/// [previousEpoch] when restored/recreated after a teacher browser refresh) so
/// a connected display never rejects valid post-refresh updates as stale.
class ClassroomDisplayPublisherController extends ChangeNotifier {
  ClassroomDisplayPublisherController({
    required this.sessionId,
    ClassroomDisplayTransport? transport,
    ClassroomPickerAnimator? pickerAnimator,
    String classTitle = '',
    int? initialEpoch,
    int? previousEpoch,
    Duration heartbeatInterval = const Duration(seconds: 2),
    ClockNow? clock,
  })  : _transport =
            transport ?? createDefaultClassroomDisplayTransport(sessionId),
        _pickerAnimator = pickerAnimator ?? ClassroomPickerAnimator(),
        _clock = clock ?? DateTime.now,
        _heartbeatInterval = heartbeatInterval,
        _senderId =
            'teacher_${sessionId}_${(clock ?? DateTime.now)().microsecondsSinceEpoch}' {
    final nowMs = _clock().millisecondsSinceEpoch;
    final safeEpoch = initialEpoch ??
        (previousEpoch != null ? max(nowMs, previousEpoch + 1) : nowMs);
    _snapshot = ClassroomDisplaySnapshot(
      sessionId: sessionId,
      publisherEpoch: safeEpoch,
      revision: 1,
      mode: ClassroomDisplayMode.standby,
      updatedAtEpochMs: nowMs,
      blanked: false,
      classTitle: classTitle,
    );
    _subscription = _transport.messages.listen(_handleIncoming);
    _startHeartbeat();
    _broadcastCurrentSnapshot();
  }

  final String sessionId;
  final ClassroomDisplayTransport _transport;
  final ClassroomPickerAnimator _pickerAnimator;
  final ClockNow _clock;
  final Duration _heartbeatInterval;
  final String _senderId;

  late ClassroomDisplaySnapshot _snapshot;
  StreamSubscription<ClassroomDisplayEnvelope>? _subscription;
  Timer? _heartbeatTimer;
  bool _disposed = false;
  bool _sessionEnded = false;

  int? _lastAckedEpoch;
  int? _lastAckedRevision;
  int? _lastAckLatencyMs;
  bool _displayConnected = false;
  bool _displayBlanked = true;
  int _stateRequestsServed = 0;

  ClassroomDisplaySnapshot get snapshot => _snapshot;
  int get publisherEpoch => _snapshot.publisherEpoch;
  int get revision => _snapshot.revision;
  bool get sessionEnded => _sessionEnded;
  bool get displayConnected => _displayConnected;
  bool get displayBlanked => _displayBlanked;
  int? get lastAckedEpoch => _lastAckedEpoch;
  int? get lastAckedRevision => _lastAckedRevision;
  int? get lastAckLatencyMs => _lastAckLatencyMs;
  int get stateRequestsServed => _stateRequestsServed;

  bool get isSyncedToLatest =>
      _displayConnected &&
      _lastAckedEpoch == _snapshot.publisherEpoch &&
      _lastAckedRevision == _snapshot.revision;

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    if (_heartbeatInterval <= Duration.zero) return;
    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) {
      if (_disposed || _sessionEnded) return;
      _transport.send(
        ClassroomDisplayEnvelope(
          type: ClassroomDisplayMessageType.heartbeat,
          sessionId: sessionId,
          senderId: _senderId,
          sentAtEpochMs: _clock().millisecondsSinceEpoch,
          publisherEpoch: _snapshot.publisherEpoch,
          revision: _snapshot.revision,
        ),
      );
    });
  }

  void _handleIncoming(ClassroomDisplayEnvelope envelope) {
    if (_disposed || envelope.sessionId != sessionId) return;
    if (envelope.senderId == _senderId) return;

    switch (envelope.type) {
      case ClassroomDisplayMessageType.stateRequest:
        _stateRequestsServed++;
        _broadcastCurrentSnapshot();
        notifyListeners();
        break;
      case ClassroomDisplayMessageType.ack:
        final ackEpoch = envelope.publisherEpoch;
        final ackRev = envelope.revision;
        if (ackEpoch != null && ackRev != null) {
          final isNewerAck = _lastAckedEpoch == null ||
              ackEpoch > _lastAckedEpoch! ||
              (ackEpoch == _lastAckedEpoch! &&
                  ackRev >= (_lastAckedRevision ?? 0));
          if (isNewerAck) {
            _lastAckedEpoch = ackEpoch;
            _lastAckedRevision = ackRev;
            _displayConnected = true;
            _displayBlanked = envelope.blanked ?? false;
            final nowMs = _clock().millisecondsSinceEpoch;
            _lastAckLatencyMs = max(0, nowMs - envelope.sentAtEpochMs);
            notifyListeners();
          }
        }
        break;
      case ClassroomDisplayMessageType.snapshot:
      case ClassroomDisplayMessageType.heartbeat:
      case ClassroomDisplayMessageType.endSession:
        break;
    }
  }

  void _commit(
    ClassroomDisplaySnapshot Function(ClassroomDisplaySnapshot current, int nowMs)
        updater,
  ) {
    if (_disposed) return;
    _sessionEnded = false;
    final nowMs = _clock().millisecondsSinceEpoch;
    final updated = updater(_snapshot, nowMs);
    _snapshot = updated.copyWith(
      sessionId: sessionId,
      publisherEpoch: _snapshot.publisherEpoch,
      revision: _snapshot.revision + 1,
      updatedAtEpochMs: nowMs,
    );
    _broadcastCurrentSnapshot();
    notifyListeners();
  }

  void _broadcastCurrentSnapshot() {
    if (_disposed) return;
    _transport.send(
      ClassroomDisplayEnvelope(
        type: ClassroomDisplayMessageType.snapshot,
        sessionId: sessionId,
        senderId: _senderId,
        sentAtEpochMs: _clock().millisecondsSinceEpoch,
        publisherEpoch: _snapshot.publisherEpoch,
        revision: _snapshot.revision,
        snapshot: _snapshot,
      ),
    );
  }

  /// Explicitly publishes a fresh heartbeat immediately (useful for tests).
  void sendHeartbeatNow() {
    if (_disposed || _sessionEnded) return;
    _transport.send(
      ClassroomDisplayEnvelope(
        type: ClassroomDisplayMessageType.heartbeat,
        sessionId: sessionId,
        senderId: _senderId,
        sentAtEpochMs: _clock().millisecondsSinceEpoch,
        publisherEpoch: _snapshot.publisherEpoch,
        revision: _snapshot.revision,
      ),
    );
  }

  void showStandby() {
    _pickerAnimator.cancel();
    _commit(
      (current, _) => current.copyWith(
        mode: ClassroomDisplayMode.standby,
        blanked: false,
      ),
    );
  }

  void setBlanked(bool blanked) {
    _commit((current, _) => current.copyWith(blanked: blanked));
  }

  void showTimer() {
    _commit(
      (current, _) => current.copyWith(
        mode: ClassroomDisplayMode.timer,
        blanked: false,
      ),
    );
  }

  void configureTimer({
    required int durationSeconds,
    String? theme,
    String? activityLabel,
  }) {
    final safeDuration = durationSeconds.clamp(1, 59999);
    _commit(
      (current, _) => current.copyWith(
        mode: ClassroomDisplayMode.timer,
        blanked: false,
        timer: current.timer.copyWith(
          durationSeconds: safeDuration,
          remainingSeconds: safeDuration,
          clearEndsAt: true,
          isRunning: false,
          theme: theme ?? current.timer.theme,
          activityLabel: activityLabel ?? current.timer.activityLabel,
        ),
      ),
    );
  }

  void startTimer() {
    _commit((current, nowMs) {
      final baseSeconds = current.timer.remainingSeconds <= 0
          ? current.timer.durationSeconds
          : current.timer.remainingSeconds;
      return current.copyWith(
        mode: ClassroomDisplayMode.timer,
        blanked: false,
        timer: current.timer.copyWith(
          remainingSeconds: baseSeconds,
          endsAtEpochMs: nowMs + (baseSeconds * 1000),
          isRunning: true,
        ),
      );
    });
  }

  void pauseTimer() {
    _commit((current, nowMs) {
      final remaining = current.timer.effectiveRemainingSeconds(
        now: DateTime.fromMillisecondsSinceEpoch(nowMs),
      );
      return current.copyWith(
        mode: ClassroomDisplayMode.timer,
        timer: current.timer.copyWith(
          remainingSeconds: remaining,
          clearEndsAt: true,
          isRunning: false,
        ),
      );
    });
  }

  void resetTimer() {
    _commit(
      (current, _) => current.copyWith(
        mode: ClassroomDisplayMode.timer,
        timer: current.timer.copyWith(
          remainingSeconds: current.timer.durationSeconds,
          clearEndsAt: true,
          isRunning: false,
        ),
      ),
    );
  }

  void showPicker({String title = 'Student Picker'}) {
    _commit(
      (current, _) => current.copyWith(
        mode: ClassroomDisplayMode.picker,
        blanked: false,
        picker: current.picker.copyWith(
          title: title,
          isAnimating: false,
        ),
      ),
    );
  }

  /// Runs [ClassroomPickerAnimator] strictly on the teacher side using
  /// pre-sanitized student-safe display labels (e.g. first names or table
  /// labels). Only the allowlisted label is published to the display.
  Future<String?> runPicker({
    required List<String> displayLabels,
    String title = 'Student Picker',
    String pickTarget = 'student',
    bool nonRepeating = true,
    bool reduceMotion = false,
  }) async {
    final safeLabels = displayLabels
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (safeLabels.isEmpty) return null;

    final chosen = await _pickerAnimator.animate(
      candidateIds: safeLabels,
      nonRepeatingStudents: nonRepeating,
      reduceMotion: reduceMotion,
      onHighlight: (label) {
        if (_disposed || _sessionEnded) return;
        _commit(
          (current, _) => current.copyWith(
            mode: ClassroomDisplayMode.picker,
            blanked: false,
            picker: ClassroomDisplayPickerState(
              title: title,
              selectedLabel: label,
              isAnimating: true,
              pickTarget: pickTarget,
            ),
          ),
        );
      },
    );
    if (_disposed || _sessionEnded || chosen == null) return null;

    _commit(
      (current, _) => current.copyWith(
        mode: ClassroomDisplayMode.picker,
        blanked: false,
        picker: ClassroomDisplayPickerState(
          title: title,
          selectedLabel: chosen,
          isAnimating: false,
          pickTarget: pickTarget,
        ),
      ),
    );
    return chosen;
  }

  void endSession({String reason = 'Teacher ended classroom display session.'}) {
    if (_disposed) return;
    _pickerAnimator.cancel();
    _sessionEnded = true;
    _heartbeatTimer?.cancel();
    final nowMs = _clock().millisecondsSinceEpoch;
    _snapshot = _snapshot.copyWith(
      revision: _snapshot.revision + 1,
      mode: ClassroomDisplayMode.ended,
      blanked: true,
      updatedAtEpochMs: nowMs,
      timer: _snapshot.timer.copyWith(isRunning: false, clearEndsAt: true),
      picker: const ClassroomDisplayPickerState(),
    );
    _transport.send(
      ClassroomDisplayEnvelope(
        type: ClassroomDisplayMessageType.endSession,
        sessionId: sessionId,
        senderId: _senderId,
        sentAtEpochMs: nowMs,
        publisherEpoch: _snapshot.publisherEpoch,
        revision: _snapshot.revision,
        snapshot: _snapshot,
        reason: reason,
      ),
    );
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pickerAnimator.cancel();
    _heartbeatTimer?.cancel();
    unawaited(_subscription?.cancel());
    _transport.dispose();
    super.dispose();
  }
}

enum DisplayConnectionStatus {
  connecting,
  synced,
  timedOut,
  ended,
}

/// Isolated student-facing Classroom Display receiver controller.
///
/// - Starts in safe standby/blank mode (fail-closed) with zero teacher data.
/// - Sends an explicit `stateRequest` on connect and reconnect (so late joins
///   or browser refreshes never rely on BroadcastChannel history).
/// - Enforces monotonic `(publisherEpoch, revision)` ordering, dropping stale
///   or out-of-order updates.
/// - Sends renderer `ack` after accepting each snapshot.
/// - Automatically blanks the display on `endSession` or heartbeat timeout.
class ClassroomDisplayReceiverController extends ChangeNotifier {
  ClassroomDisplayReceiverController({
    required this.sessionId,
    ClassroomDisplayTransport? transport,
    Duration heartbeatTimeout = const Duration(seconds: 6),
    ClockNow? clock,
  })  : _transport =
            transport ?? createDefaultClassroomDisplayTransport(sessionId),
        _heartbeatTimeout = heartbeatTimeout,
        _clock = clock ?? DateTime.now,
        _senderId =
            'display_${sessionId}_${(clock ?? DateTime.now)().microsecondsSinceEpoch}' {
    _snapshot = ClassroomDisplaySnapshot(
      sessionId: sessionId,
      publisherEpoch: 0,
      revision: 0,
      mode: ClassroomDisplayMode.standby,
      updatedAtEpochMs: _clock().millisecondsSinceEpoch,
      blanked: true,
    );
    _subscription = _transport.messages.listen(_handleIncoming);
    requestState();
  }

  final String sessionId;
  final ClassroomDisplayTransport _transport;
  final Duration _heartbeatTimeout;
  final ClockNow _clock;
  final String _senderId;

  late ClassroomDisplaySnapshot _snapshot;
  StreamSubscription<ClassroomDisplayEnvelope>? _subscription;
  Timer? _timeoutTimer;
  bool _disposed = false;

  DisplayConnectionStatus _status = DisplayConnectionStatus.connecting;
  int _lastRenderedEpoch = 0;
  int _lastRenderedRevision = 0;
  int _droppedStaleCount = 0;
  int _acksSent = 0;
  String _statusMessage = 'Waiting for teacher display session…';

  ClassroomDisplaySnapshot get snapshot => _snapshot;
  DisplayConnectionStatus get status => _status;
  int get lastRenderedEpoch => _lastRenderedEpoch;
  int get lastRenderedRevision => _lastRenderedRevision;
  int get droppedStaleCount => _droppedStaleCount;
  int get acksSent => _acksSent;
  String get statusMessage => _statusMessage;

  bool get isBlankedOrSafe =>
      _status != DisplayConnectionStatus.synced || _snapshot.isSafeBlankOrEnded;

  /// Explicitly requests the latest complete snapshot from the authoritative
  /// teacher workspace (used on initial boot and reconnect/refresh).
  void requestState() {
    if (_disposed) return;
    _transport.send(
      ClassroomDisplayEnvelope(
        type: ClassroomDisplayMessageType.stateRequest,
        sessionId: sessionId,
        senderId: _senderId,
        sentAtEpochMs: _clock().millisecondsSinceEpoch,
      ),
    );
    _armTimeoutTimer();
  }

  void _armTimeoutTimer() {
    _timeoutTimer?.cancel();
    if (_heartbeatTimeout <= Duration.zero) return;
    _timeoutTimer = Timer(_heartbeatTimeout, _handleSessionTimeout);
  }

  void _handleSessionTimeout() {
    if (_disposed || _status == DisplayConnectionStatus.ended) return;
    _status = DisplayConnectionStatus.timedOut;
    _statusMessage = 'Display paused — teacher session disconnected.';
    _snapshot = ClassroomDisplaySnapshot(
      sessionId: sessionId,
      publisherEpoch: _lastRenderedEpoch,
      revision: _lastRenderedRevision,
      mode: ClassroomDisplayMode.standby,
      updatedAtEpochMs: _clock().millisecondsSinceEpoch,
      blanked: true,
    );
    notifyListeners();
  }

  void _handleIncoming(ClassroomDisplayEnvelope envelope) {
    if (_disposed || envelope.sessionId != sessionId) return;
    if (envelope.senderId == _senderId) return;

    switch (envelope.type) {
      case ClassroomDisplayMessageType.snapshot:
        final incoming = envelope.snapshot;
        if (incoming == null || incoming.sessionId != sessionId) return;
        final isFresher = incoming.isFresherThan(
          lastEpoch: _lastRenderedEpoch,
          lastRevision: _lastRenderedRevision,
        );
        final isReconnectSameRevision =
            _status != DisplayConnectionStatus.synced &&
                incoming.publisherEpoch == _lastRenderedEpoch &&
                incoming.revision == _lastRenderedRevision;
        if (!isFresher && !isReconnectSameRevision) {
          _droppedStaleCount++;
          notifyListeners();
          return;
        }
        _lastRenderedEpoch = incoming.publisherEpoch;
        _lastRenderedRevision = incoming.revision;
        _snapshot = incoming;
        if (incoming.mode == ClassroomDisplayMode.ended) {
          _status = DisplayConnectionStatus.ended;
          _statusMessage = 'Classroom display session ended.';
          _timeoutTimer?.cancel();
        } else {
          _status = DisplayConnectionStatus.synced;
          _statusMessage = incoming.blanked
              ? 'Display paused by teacher.'
              : 'Connected to classroom display.';
          _armTimeoutTimer();
        }
        _sendAck(
          publisherEpoch: incoming.publisherEpoch,
          revision: incoming.revision,
          originalSentAtEpochMs: envelope.sentAtEpochMs,
          blanked: isBlankedOrSafe,
        );
        notifyListeners();
        break;

      case ClassroomDisplayMessageType.heartbeat:
        final hbEpoch = envelope.publisherEpoch ?? 0;
        final hbRev = envelope.revision ?? 0;
        if (hbEpoch < _lastRenderedEpoch) {
          _droppedStaleCount++;
          return;
        }
        if (_status == DisplayConnectionStatus.synced) {
          _armTimeoutTimer();
        }
        // If heartbeat advertises a newer epoch/revision than we have rendered
        // (e.g. a dropped packet or post-refresh teacher), request full state.
        if (hbEpoch > _lastRenderedEpoch ||
            (hbEpoch == _lastRenderedEpoch && hbRev > _lastRenderedRevision) ||
            _status != DisplayConnectionStatus.synced) {
          requestState();
        }
        break;

      case ClassroomDisplayMessageType.endSession:
        final endEpoch = envelope.publisherEpoch ?? _lastRenderedEpoch;
        final endRev = envelope.revision ?? (_lastRenderedRevision + 1);
        if (endEpoch < _lastRenderedEpoch) {
          _droppedStaleCount++;
          return;
        }
        _lastRenderedEpoch = endEpoch;
        _lastRenderedRevision = max(_lastRenderedRevision, endRev);
        _timeoutTimer?.cancel();
        _status = DisplayConnectionStatus.ended;
        _statusMessage =
            envelope.reason ?? 'Classroom display session ended.';
        _snapshot = ClassroomDisplaySnapshot(
          sessionId: sessionId,
          publisherEpoch: _lastRenderedEpoch,
          revision: _lastRenderedRevision,
          mode: ClassroomDisplayMode.ended,
          updatedAtEpochMs: _clock().millisecondsSinceEpoch,
          blanked: true,
        );
        _sendAck(
          publisherEpoch: _lastRenderedEpoch,
          revision: _lastRenderedRevision,
          originalSentAtEpochMs: envelope.sentAtEpochMs,
          blanked: true,
        );
        notifyListeners();
        break;

      case ClassroomDisplayMessageType.stateRequest:
      case ClassroomDisplayMessageType.ack:
        break;
    }
  }

  void _sendAck({
    required int publisherEpoch,
    required int revision,
    required int originalSentAtEpochMs,
    required bool blanked,
  }) {
    _acksSent++;
    _transport.send(
      ClassroomDisplayEnvelope(
        type: ClassroomDisplayMessageType.ack,
        sessionId: sessionId,
        senderId: _senderId,
        sentAtEpochMs: originalSentAtEpochMs,
        publisherEpoch: publisherEpoch,
        revision: revision,
        blanked: blanked,
      ),
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timeoutTimer?.cancel();
    unawaited(_subscription?.cancel());
    _transport.dispose();
    super.dispose();
  }
}
