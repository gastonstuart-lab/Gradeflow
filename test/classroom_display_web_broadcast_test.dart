@TestOn('browser')
library;

import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/seating/classroom_picker_animator.dart';
import 'package:gradeflow/models/classroom_display_snapshot.dart';
import 'package:gradeflow/services/classroom_display_controller.dart';
import 'package:gradeflow/services/classroom_display_transport_web.dart';

void main() {
  group('Real Chrome BroadcastChannel Classroom Display Sync', () {
    test(
      'End-to-end BroadcastChannel: stateRequest recovery, ack latency, stale drop, teacher refresh epoch rollover, timeout & endSession blanking',
      () async {
        const sessionId = 'chrome_bc_sess_01';

        // 1. Authoritative teacher workspace boots and configures Timer BEFORE display joins.
        final teacher1 = ClassroomDisplayPublisherController(
          sessionId: sessionId,
          transport: WebBroadcastClassroomDisplayTransport(sessionId),
          classTitle: '7B Science',
          pickerAnimator: ClassroomPickerAnimator(random: Random(11)),
          heartbeatInterval: Duration.zero,
        );
        teacher1.configureTimer(
          durationSeconds: 240,
          activityLabel: 'Chrome BroadcastChannel Warm-Up',
          theme: 'Ocean',
        );
        teacher1.startTimer();
        expect(teacher1.revision, 3);

        // 2. Display opens late -> BroadcastChannel does not replay past messages,
        // so display sends explicit stateRequest and receives full snapshot.
        final display = ClassroomDisplayReceiverController(
          sessionId: sessionId,
          transport: WebBroadcastClassroomDisplayTransport(sessionId),
          heartbeatTimeout: const Duration(milliseconds: 250),
        );

        await Future<void>.delayed(const Duration(milliseconds: 80));

        expect(teacher1.stateRequestsServed, greaterThanOrEqualTo(1));
        expect(display.status, DisplayConnectionStatus.synced);
        expect(display.lastRenderedRevision, 3);
        expect(display.snapshot.timer.activityLabel, 'Chrome BroadcastChannel Warm-Up');
        expect(teacher1.isSyncedToLatest, isTrue);
        expect(teacher1.lastAckLatencyMs, isNotNull);
        final initialLatencyMs = teacher1.lastAckLatencyMs!;

        // 3. Picker publishes only allowlisted first name over BroadcastChannel.
        final picked = await teacher1.runPicker(
          displayLabels: const ['Maya', 'Liam', 'Chloe'],
          reduceMotion: true,
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(picked, isNotNull);
        expect(display.snapshot.mode, ClassroomDisplayMode.picker);
        expect(display.snapshot.picker.selectedLabel, picked);
        final pickerLatencyMs = teacher1.lastAckLatencyMs!;

        // 4. Stale update is dropped cleanly.
        final staleSender = WebBroadcastClassroomDisplayTransport(sessionId);
        staleSender.send(
          ClassroomDisplayEnvelope(
            type: ClassroomDisplayMessageType.snapshot,
            sessionId: sessionId,
            senderId: 'stale_browser_tab',
            sentAtEpochMs: DateTime.now().millisecondsSinceEpoch,
            publisherEpoch: teacher1.publisherEpoch,
            revision: 1,
            snapshot: ClassroomDisplaySnapshot(
              sessionId: sessionId,
              publisherEpoch: teacher1.publisherEpoch,
              revision: 1,
              mode: ClassroomDisplayMode.timer,
              updatedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
              timer: const ClassroomDisplayTimerState(
                activityLabel: 'Stale Browser Frame',
              ),
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(display.droppedStaleCount, 1);
        expect(display.snapshot.mode, ClassroomDisplayMode.picker);

        // 5. Heartbeat timeout blanks display automatically, then heartbeat recovers.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(display.status, DisplayConnectionStatus.timedOut);
        expect(display.isBlankedOrSafe, isTrue);

        teacher1.sendHeartbeatNow();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(display.status, DisplayConnectionStatus.synced);
        expect(display.isBlankedOrSafe, isFalse);

        // 6. Teacher browser refresh rolls publisherEpoch -> display accepts rev 1/2.
        final oldEpoch = teacher1.publisherEpoch;
        teacher1.dispose();

        final teacher2 = ClassroomDisplayPublisherController(
          sessionId: sessionId,
          transport: WebBroadcastClassroomDisplayTransport(sessionId),
          previousEpoch: oldEpoch,
          heartbeatInterval: Duration.zero,
        );
        teacher2.configureTimer(
          durationSeconds: 120,
          activityLabel: 'Post-Refresh Chrome Timer',
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(display.lastRenderedEpoch, teacher2.publisherEpoch);
        expect(display.lastRenderedRevision, 2);
        expect(display.snapshot.timer.activityLabel, 'Post-Refresh Chrome Timer');

        // 7. Teacher ends session -> display blanks immediately.
        teacher2.endSession();
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(display.status, DisplayConnectionStatus.ended);
        expect(display.isBlankedOrSafe, isTrue);

        // Print measured real Chrome BroadcastChannel latencies for evidence log.
        // ignore: avoid_print
        print(
          'CHROME_BROADCAST_METRICS initialLatencyMs=$initialLatencyMs '
          'pickerLatencyMs=$pickerLatencyMs '
          'postRefreshLatencyMs=${teacher2.lastAckLatencyMs} '
          'droppedStale=${display.droppedStaleCount} '
          'acksSent=${display.acksSent}',
        );

        staleSender.dispose();
        display.dispose();
        teacher2.dispose();
      },
    );
  });
}
