import 'package:gradeflow/services/classroom_display_transport.dart';

final InMemoryClassroomDisplayHub _fallbackHub = InMemoryClassroomDisplayHub();

ClassroomDisplayTransport createPlatformClassroomDisplayTransport(
  String sessionId,
) {
  return InMemoryClassroomDisplayTransport(
    sessionId: sessionId,
    hub: _fallbackHub,
  );
}
