import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import 'package:gradeflow/models/classroom_display_snapshot.dart';
import 'package:gradeflow/services/classroom_display_transport.dart';

/// Browser [BroadcastChannel] transport for same-device dual-screen sync.
///
/// BroadcastChannel does NOT replay historical messages to newly opened or
/// refreshed tabs; the receiver must issue an explicit `stateRequest` on boot
/// and reconnect, and the authoritative teacher workspace replies with the
/// latest complete snapshot.
class WebBroadcastClassroomDisplayTransport
    implements ClassroomDisplayTransport {
  WebBroadcastClassroomDisplayTransport(this.sessionId)
      : _channel = web.BroadcastChannel(
          'gradeflow_classroom_display_v1_$sessionId',
        ) {
    _channel.onmessage = ((web.MessageEvent event) {
      if (_disposed || _controller.isClosed) return;
      final data = event.data;
      if (data == null) return;
      try {
        final raw = data.dartify();
        if (raw is String) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final envelope = ClassroomDisplayEnvelope.tryFromJson(
              Map<String, dynamic>.from(decoded),
            );
            if (envelope != null && envelope.sessionId == sessionId) {
              _controller.add(envelope);
            }
          }
        }
      } catch (_) {
        // Ignore malformed messages; receiver fails closed.
      }
    }).toJS;
  }

  @override
  final String sessionId;

  final web.BroadcastChannel _channel;
  final StreamController<ClassroomDisplayEnvelope> _controller =
      StreamController<ClassroomDisplayEnvelope>.broadcast();
  bool _disposed = false;

  @override
  Stream<ClassroomDisplayEnvelope> get messages => _controller.stream;

  @override
  void send(ClassroomDisplayEnvelope envelope) {
    if (_disposed) return;
    try {
      final encoded = jsonEncode(envelope.toJson());
      _channel.postMessage(encoded.toJS);
    } catch (_) {
      // Ignore postMessage errors if channel is closing.
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _channel.onmessage = null;
    _channel.close();
    unawaited(_controller.close());
  }
}

ClassroomDisplayTransport createPlatformClassroomDisplayTransport(
  String sessionId,
) {
  return WebBroadcastClassroomDisplayTransport(sessionId);
}
