import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/seating/classroom_picker_animator.dart';
import 'package:gradeflow/models/classroom_display_snapshot.dart';
import 'package:gradeflow/screens/classroom_display_screen.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/classroom_display_controller.dart';
import 'package:gradeflow/services/classroom_display_transport.dart';
import 'package:gradeflow/services/communication_service.dart';
import 'package:gradeflow/services/student_score_service.dart';

void main() {
  group('Classroom Display Phase 1A Sync & Isolation Verification', () {
    test(
      '1. Path parser accepts valid /display/:sessionId and rejects unsafe paths',
      () {
        expect(parseClassroomDisplaySessionId('/display/room_7b_01'), 'room_7b_01');
        expect(parseClassroomDisplaySessionId('/display/abc-123'), 'abc-123');
        expect(parseClassroomDisplaySessionId('/display/'), isNull);
        expect(parseClassroomDisplaySessionId('/display/a'), isNull);
        expect(parseClassroomDisplaySessionId('/display/a/b'), isNull);
        expect(parseClassroomDisplaySessionId('/os/home'), isNull);
        expect(parseClassroomDisplaySessionId('/communication'), isNull);
        expect(parseClassroomDisplaySessionId('/display/../../etc'), isNull);
      },
    );

    test(
      '2. Late join & refresh recovery via explicit stateRequest + renderer ack + latency',
      () async {
        final hub = InMemoryClassroomDisplayHub();
        var nowMs = 1700000000000;
        DateTime clock() => DateTime.fromMillisecondsSinceEpoch(nowMs);

        // Teacher workspace starts and configures timer BEFORE display opens.
        // Because the transport mirrors BroadcastChannel (no replay), the
        // display must actively send stateRequest on connect.
        final publisher = ClassroomDisplayPublisherController(
          sessionId: 'sess_sync_1',
          transport: InMemoryClassroomDisplayTransport(
            sessionId: 'sess_sync_1',
            hub: hub,
          ),
          classTitle: '7B Science',
          heartbeatInterval: Duration.zero,
          clock: clock,
        );
        publisher.configureTimer(
          durationSeconds: 300,
          activityLabel: 'Lab Warm-Up',
          theme: 'Ocean',
        );
        publisher.startTimer();
        expect(publisher.revision, 3);
        expect(publisher.displayConnected, isFalse);

        // Advance clock 12ms and connect late-joining display.
        nowMs += 12;
        final receiver = ClassroomDisplayReceiverController(
          sessionId: 'sess_sync_1',
          transport: InMemoryClassroomDisplayTransport(
            sessionId: 'sess_sync_1',
            hub: hub,
          ),
          heartbeatTimeout: const Duration(seconds: 6),
          clock: clock,
        );

        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(publisher.stateRequestsServed, 1);
        expect(receiver.status, DisplayConnectionStatus.synced);
        expect(receiver.lastRenderedRevision, 3);
        expect(receiver.snapshot.mode, ClassroomDisplayMode.timer);
        expect(receiver.snapshot.timer.activityLabel, 'Lab Warm-Up');
        expect(receiver.snapshot.timer.isRunning, isTrue);
        expect(receiver.acksSent, 1);
        expect(publisher.isSyncedToLatest, isTrue);
        expect(publisher.lastAckedRevision, 3);
        expect(publisher.lastAckLatencyMs, isNotNull);

        // Simulate display browser refresh: old receiver disposed, fresh
        // receiver boots in blank standby and recovers latest state via stateRequest.
        receiver.dispose();
        final refreshedReceiver = ClassroomDisplayReceiverController(
          sessionId: 'sess_sync_1',
          transport: InMemoryClassroomDisplayTransport(
            sessionId: 'sess_sync_1',
            hub: hub,
          ),
          heartbeatTimeout: const Duration(seconds: 6),
          clock: clock,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(publisher.stateRequestsServed, 2);
        expect(refreshedReceiver.status, DisplayConnectionStatus.synced);
        expect(refreshedReceiver.lastRenderedRevision, 3);
        expect(refreshedReceiver.snapshot.timer.activityLabel, 'Lab Warm-Up');

        refreshedReceiver.dispose();
        publisher.dispose();
      },
    );

    test(
      '3. Stale out-of-order updates are dropped; teacher browser refresh rolls epoch cleanly',
      () async {
        final hub = InMemoryClassroomDisplayHub();
        var nowMs = 1700000001000;
        DateTime clock() => DateTime.fromMillisecondsSinceEpoch(nowMs);

        final publisher1 = ClassroomDisplayPublisherController(
          sessionId: 'sess_epoch_1',
          transport: InMemoryClassroomDisplayTransport(
            sessionId: 'sess_epoch_1',
            hub: hub,
          ),
          heartbeatInterval: Duration.zero,
          clock: clock,
        );
        final receiver = ClassroomDisplayReceiverController(
          sessionId: 'sess_epoch_1',
          transport: InMemoryClassroomDisplayTransport(
            sessionId: 'sess_epoch_1',
            hub: hub,
          ),
          heartbeatTimeout: const Duration(seconds: 6),
          clock: clock,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        publisher1.configureTimer(durationSeconds: 120, activityLabel: 'Round 1');
        publisher1.configureTimer(durationSeconds: 240, activityLabel: 'Round 2');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(receiver.lastRenderedRevision, 3);
        expect(receiver.snapshot.timer.activityLabel, 'Round 2');

        // Inject a stale revision (rev 2 in same epoch) from a rogue/delayed peer.
        final rogueTransport = InMemoryClassroomDisplayTransport(
          sessionId: 'sess_epoch_1',
          hub: hub,
        );
        rogueTransport.send(
          ClassroomDisplayEnvelope(
            type: ClassroomDisplayMessageType.snapshot,
            sessionId: 'sess_epoch_1',
            senderId: 'delayed_peer',
            sentAtEpochMs: nowMs,
            publisherEpoch: publisher1.publisherEpoch,
            revision: 2,
            snapshot: ClassroomDisplaySnapshot(
              sessionId: 'sess_epoch_1',
              publisherEpoch: publisher1.publisherEpoch,
              revision: 2,
              mode: ClassroomDisplayMode.timer,
              updatedAtEpochMs: nowMs,
              timer: const ClassroomDisplayTimerState(
                durationSeconds: 60,
                remainingSeconds: 60,
                activityLabel: 'Stale Round',
              ),
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(receiver.droppedStaleCount, 1);
        expect(receiver.lastRenderedRevision, 3);
        expect(receiver.snapshot.timer.activityLabel, 'Round 2');

        // Simulate teacher browser refresh: publisher1 is disposed and a new
        // publisher2 boots at revision 1 with a strictly higher publisherEpoch
        // (even if clock did not advance, previousEpoch guarantees epoch + 1).
        final oldEpoch = publisher1.publisherEpoch;
        publisher1.dispose();

        final publisher2 = ClassroomDisplayPublisherController(
          sessionId: 'sess_epoch_1',
          transport: InMemoryClassroomDisplayTransport(
            sessionId: 'sess_epoch_1',
            hub: hub,
          ),
          previousEpoch: oldEpoch,
          heartbeatInterval: Duration.zero,
          clock: clock,
        );
        publisher2.configureTimer(
          durationSeconds: 180,
          activityLabel: 'Post-Refresh Activity',
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(publisher2.publisherEpoch, greaterThan(oldEpoch));
        expect(receiver.lastRenderedEpoch, publisher2.publisherEpoch);
        expect(receiver.lastRenderedRevision, 2);
        expect(receiver.snapshot.timer.activityLabel, 'Post-Refresh Activity');
        expect(publisher2.isSyncedToLatest, isTrue);

        rogueTransport.dispose();
        receiver.dispose();
        publisher2.dispose();
      },
    );

    test(
      '4. Safe failure: endSession blanks immediately and lost heartbeat blanks on timeout',
      () async {
        final hub = InMemoryClassroomDisplayHub();
        final publisher = ClassroomDisplayPublisherController(
          sessionId: 'sess_fail_1',
          transport: InMemoryClassroomDisplayTransport(
            sessionId: 'sess_fail_1',
            hub: hub,
          ),
          heartbeatInterval: Duration.zero,
        );
        final receiver = ClassroomDisplayReceiverController(
          sessionId: 'sess_fail_1',
          transport: InMemoryClassroomDisplayTransport(
            sessionId: 'sess_fail_1',
            hub: hub,
          ),
          heartbeatTimeout: const Duration(milliseconds: 120),
        );

        await Future<void>.delayed(const Duration(milliseconds: 20));
        publisher.configureTimer(durationSeconds: 90, activityLabel: 'Quiz');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(receiver.isBlankedOrSafe, isFalse);

        // Wait past heartbeatTimeout with no heartbeats -> must auto-blank.
        await Future<void>.delayed(const Duration(milliseconds: 160));
        expect(receiver.status, DisplayConnectionStatus.timedOut);
        expect(receiver.isBlankedOrSafe, isTrue);
        expect(receiver.snapshot.blanked, isTrue);

        // Teacher reconnects / sends heartbeat -> receiver requests state and recovers.
        publisher.sendHeartbeatNow();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(receiver.status, DisplayConnectionStatus.synced);
        expect(receiver.isBlankedOrSafe, isFalse);

        // Explicit teacher endSession -> immediate fail-closed blanking.
        publisher.endSession();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(receiver.status, DisplayConnectionStatus.ended);
        expect(receiver.isBlankedOrSafe, isTrue);
        expect(receiver.snapshot.mode, ClassroomDisplayMode.ended);

        receiver.dispose();
        publisher.dispose();
      },
    );

    test(
      '5. Privacy allowlist: picker publishes only display labels and zero private fields',
      () async {
        final hub = InMemoryClassroomDisplayHub();
        final publisher = ClassroomDisplayPublisherController(
          sessionId: 'sess_priv_1',
          transport: InMemoryClassroomDisplayTransport(
            sessionId: 'sess_priv_1',
            hub: hub,
          ),
          pickerAnimator: ClassroomPickerAnimator(random: Random(7)),
          heartbeatInterval: Duration.zero,
        );
        final receiver = ClassroomDisplayReceiverController(
          sessionId: 'sess_priv_1',
          transport: InMemoryClassroomDisplayTransport(
            sessionId: 'sess_priv_1',
            hub: hub,
          ),
          heartbeatTimeout: const Duration(seconds: 6),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final picked = await publisher.runPicker(
          displayLabels: const ['Maya', 'Liam', 'Chloe'],
          reduceMotion: true,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(picked, isNotNull);
        expect(receiver.snapshot.mode, ClassroomDisplayMode.picker);
        expect(receiver.snapshot.picker.selectedLabel, picked);

        final serialized = receiver.snapshot.toJson();
        expect(
          serialized.keys.toSet(),
          equals({
            'sessionId',
            'publisherEpoch',
            'revision',
            'mode',
            'updatedAtEpochMs',
            'blanked',
            'classTitle',
            'timer',
            'picker',
          }),
        );
        final rawText = serialized.toString();
        expect(rawText, isNot(contains('studentId')));
        expect(rawText, isNot(contains('grade')));
        expect(rawText, isNot(contains('attendance')));
        expect(rawText, isNot(contains('privateNote')));

        receiver.dispose();
        publisher.dispose();
      },
    );

    testWidgets(
      '6. DisplayOnlyApp mounts standalone with ZERO private providers and syncs Timer + Picker UI',
      (tester) async {
        final hub = InMemoryClassroomDisplayHub();
        final publisher = ClassroomDisplayPublisherController(
          sessionId: 'sess_ui_1',
          transport: InMemoryClassroomDisplayTransport(
            sessionId: 'sess_ui_1',
            hub: hub,
          ),
          classTitle: '7B Science',
          pickerAnimator: ClassroomPickerAnimator(random: Random(3)),
          heartbeatInterval: Duration.zero,
        );

        await tester.pumpWidget(
          DisplayOnlyApp(
            sessionId: 'sess_ui_1',
            transport: InMemoryClassroomDisplayTransport(
              sessionId: 'sess_ui_1',
              hub: hub,
            ),
            heartbeatTimeout: const Duration(seconds: 60),
          ),
        );
        await tester.pump(const Duration(milliseconds: 30));

        // Verify ZERO private teacher providers exist in the DisplayOnlyApp tree.
        final stageContext = tester.element(
          find.byKey(const ValueKey('classroom-display-stage')),
        );
        expect(Provider.of<AuthService?>(stageContext, listen: false), isNull);
        expect(
          Provider.of<CommunicationService?>(stageContext, listen: false),
          isNull,
        );
        expect(
          Provider.of<StudentScoreService?>(stageContext, listen: false),
          isNull,
        );

        // Teacher switches to Timer -> display updates.
        publisher.configureTimer(
          durationSeconds: 180,
          activityLabel: 'Group Discussion',
        );
        await tester.pump(const Duration(milliseconds: 30));
        expect(find.text('Group Discussion'), findsOneWidget);
        expect(find.text('03:00'), findsOneWidget);

        // Teacher runs Picker -> display renders only the allowlisted first name.
        final picked = await publisher.runPicker(
          displayLabels: const ['Alex', 'Sam', 'Kai'],
          reduceMotion: true,
        );
        await tester.pump(const Duration(milliseconds: 30));
        expect(find.text(picked!), findsOneWidget);

        // Teacher ends session -> display blanks cleanly.
        publisher.endSession();
        await tester.pump(const Duration(milliseconds: 30));
        expect(
          find.byKey(const ValueKey('classroom-display-standby')),
          findsOneWidget,
        );
        expect(find.text(picked), findsNothing);

        publisher.dispose();
      },
    );
  });
}
