import 'dart:async';
import 'package:gradeflow/models/classroom_display_snapshot.dart';
import 'package:gradeflow/services/classroom_display_transport_stub.dart'
    if (dart.library.js_interop) 'package:gradeflow/services/classroom_display_transport_web.dart'
    as platform_transport;

/// Transport-agnostic contract for Classroom Display synchronization.
///
/// Milestone 1 uses same-device [BroadcastChannel] on web.
/// Milestone 2 (independent devices, e.g. iPad controlling a separate classroom
/// PC) will implement this exact interface over a short-lived token-scoped
/// remote display session channel without changing publisher/receiver logic.
abstract class ClassroomDisplayTransport {
  String get sessionId;

  /// Stream of incoming wire envelopes from peer endpoints on this session.
  Stream<ClassroomDisplayEnvelope> get messages;

  /// Publishes a wire envelope to peer endpoints on this session.
  void send(ClassroomDisplayEnvelope envelope);

  void dispose();
}

/// Creates the platform default same-device transport (`BroadcastChannel` on
/// web; local in-memory loopback on non-web).
ClassroomDisplayTransport createDefaultClassroomDisplayTransport(
  String sessionId,
) {
  return platform_transport.createPlatformClassroomDisplayTransport(sessionId);
}

/// Shared in-memory hub used for deterministic tests and non-web local sync.
/// Note: intentionally mirrors BroadcastChannel semantics — it does NOT replay
/// past messages to late joiners, forcing explicit `stateRequest` recovery.
class InMemoryClassroomDisplayHub {
  final Map<String, Set<InMemoryClassroomDisplayTransport>> _channels = {};

  void _register(InMemoryClassroomDisplayTransport client) {
    _channels
        .putIfAbsent(client.sessionId, () => <InMemoryClassroomDisplayTransport>{})
        .add(client);
  }

  void _unregister(InMemoryClassroomDisplayTransport client) {
    final peers = _channels[client.sessionId];
    peers?.remove(client);
    if (peers != null && peers.isEmpty) {
      _channels.remove(client.sessionId);
    }
  }

  void _broadcast(
    InMemoryClassroomDisplayTransport sender,
    ClassroomDisplayEnvelope envelope,
  ) {
    final peers = List<InMemoryClassroomDisplayTransport>.from(
      _channels[sender.sessionId] ?? const <InMemoryClassroomDisplayTransport>[],
    );
    for (final peer in peers) {
      if (identical(peer, sender)) continue;
      // Round-trip through JSON to guarantee wire-format compatibility with
      // BroadcastChannel and future remote transports.
      final decoded = ClassroomDisplayEnvelope.tryFromJson(
        Map<String, dynamic>.from(envelope.toJson()),
      );
      if (decoded != null) {
        peer._deliver(decoded);
      }
    }
  }
}

class InMemoryClassroomDisplayTransport implements ClassroomDisplayTransport {
  InMemoryClassroomDisplayTransport({
    required this.sessionId,
    required InMemoryClassroomDisplayHub hub,
  }) : _hub = hub {
    _hub._register(this);
  }

  @override
  final String sessionId;

  final InMemoryClassroomDisplayHub _hub;
  final StreamController<ClassroomDisplayEnvelope> _controller =
      StreamController<ClassroomDisplayEnvelope>.broadcast();
  bool _disposed = false;

  @override
  Stream<ClassroomDisplayEnvelope> get messages => _controller.stream;

  void _deliver(ClassroomDisplayEnvelope envelope) {
    if (_disposed || _controller.isClosed) return;
    _controller.add(envelope);
  }

  @override
  void send(ClassroomDisplayEnvelope envelope) {
    if (_disposed) return;
    _hub._broadcast(this, envelope);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _hub._unregister(this);
    unawaited(_controller.close());
  }
}
