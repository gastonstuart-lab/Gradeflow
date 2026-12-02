import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/direct_messages_workspace.dart';
import 'package:gradeflow/models/direct_message_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_notification_shade.dart';
import 'package:gradeflow/repositories/direct_message_repository.dart';
import 'package:gradeflow/services/communication_service.dart';
import 'package:gradeflow/services/direct_message_service.dart';
import 'package:gradeflow/services/global_system_shell_service.dart';

void main() {
  const claireGrant = NoticeAccessGrant(
    uid: 'uid_claire',
    schoolKey: 'school-a',
    displayName: 'Claire Lin',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff'],
    canPublishAudiences: [],
  );
  const meiGrant = NoticeAccessGrant(
    uid: 'uid_mei',
    schoolKey: 'school-a',
    displayName: 'Mei Chen',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff'],
    canPublishAudiences: [],
  );
  const claireDir = StaffDirectoryMember(
    uid: 'uid_claire',
    schoolKey: 'school-a',
    displayName: 'Claire Lin',
    roleLabel: 'Teacher',
    department: 'Science',
  );
  const meiDir = StaffDirectoryMember(
    uid: 'uid_mei',
    schoolKey: 'school-a',
    displayName: 'Mei Chen',
    roleLabel: 'Teacher',
    department: 'Science',
  );

  group('Communication Centre Slice B2 — Provisioned 1:1 Direct Messages', () {
    test('1. canonicalDirectThreadId is deterministic regardless of order', () {
      expect(
        canonicalDirectThreadId('uid_mei', 'uid_claire'),
        equals(canonicalDirectThreadId('uid_claire', 'uid_mei')),
      );
      expect(
        canonicalDirectThreadId('uid_mei', 'uid_claire'),
        equals('dm__uid_claire__uid_mei'),
      );
      expect(
        () => canonicalDirectThreadId('uid_claire', 'uid_claire'),
        throwsArgumentError,
      );
    });

    test(
      '2. Two provisioned teachers exchange messages with unread indicators, persistence, and duplicate prevention on reconnect retry',
      () async {
        final repo = InMemoryDirectMessageRepository(
          grants: {'uid_claire': claireGrant, 'uid_mei': meiGrant},
          directories: {
            'school-a': [claireDir, meiDir],
          },
        );
        final claireSvc = DirectMessageService(
          repository: repo,
          useCloudBackend: true,
        );
        final meiSvc = DirectMessageService(
          repository: repo,
          useCloudBackend: true,
        );

        await claireSvc.bindForUid('uid_claire');
        await meiSvc.bindForUid('uid_mei');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Claire starts 1:1 thread with Mei and sends message 1.
        final thread = await claireSvc.openOrCreateDirectThread(meiDir);
        expect(thread, isNotNull);
        final sent1 = await claireSvc.sendMessage('Hi Mei, ready for Lab 3?');
        expect(sent1, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Mei sees the thread and unread indicator = 1.
        expect(meiSvc.threads.length, 1);
        expect(meiSvc.totalUnreadCount, 1);
        expect(meiSvc.isThreadUnread(thread!.threadId), isTrue);

        // Mei opens the thread -> unread indicator clears to 0.
        meiSvc.selectThread(thread.threadId);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(meiSvc.totalUnreadCount, 0);
        expect(meiSvc.selectedMessages.length, 1);
        expect(meiSvc.selectedMessages.first.body, 'Hi Mei, ready for Lab 3?');

        // 1. Simulate transient disconnect BEFORE write -> pending outbox holds
        // the failed message, then retry succeeds with the same clientMessageId.
        repo.failNextSendBeforeWrite = true;
        final failedFirstAttempt = await meiSvc.sendMessage('Yes, see you at 10!');
        expect(failedFirstAttempt, isFalse);
        expect(meiSvc.pendingOutbox.length, 1);

        final retryClientId = meiSvc.pendingOutbox.first.clientMessageId;
        final retryOk = await meiSvc.retryPendingMessage(retryClientId);
        expect(retryOk, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // 2. Simulate duplicate reconnect send with the exact same clientMessageId
        // -> idempotent repository must NOT create a duplicate message.
        final dupReconnect = await meiSvc.sendMessage(
          'Yes, see you at 10!',
          clientMessageId: retryClientId,
        );
        expect(dupReconnect, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Message count must be exactly 2 (zero duplicates on reconnect retry!).
        expect(meiSvc.selectedMessages.length, 2);
        expect(
          meiSvc.selectedMessages.where((m) => m.body == 'Yes, see you at 10!').length,
          1,
        );

        // Account switch clears all private messaging state immediately.
        await claireSvc.bindForUid(null);
        expect(claireSvc.hasAccess, isFalse);
        expect(claireSvc.threads, isEmpty);
        expect(claireSvc.selectedMessages, isEmpty);

        claireSvc.dispose();
        meiSvc.dispose();
        repo.dispose();
      },
    );

    testWidgets(
      '3. DirectMessagesWorkspace preserves A3 guardrails, colleague picker, Teach Mode redaction, and unprovisioned fail-closed',
      (tester) async {
        final repo = InMemoryDirectMessageRepository(
          grants: {'uid_claire': claireGrant, 'uid_mei': meiGrant},
          directories: {
            'school-a': [claireDir, meiDir],
          },
        );
        final svc = DirectMessageService(repository: repo, useCloudBackend: true);
        final osCtrl = GradeFlowOSController();
        await svc.bindForUid('uid_claire');

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<DirectMessageService>.value(value: svc),
              ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
            ],
            child: const MaterialApp(
              home: Scaffold(body: DirectMessagesWorkspace()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open colleague picker and select Mei Chen.
        await tester.tap(find.byKey(const ValueKey('dm-new-message-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Mei Chen'), findsOneWidget);
        await tester.tap(find.text('Mei Chen'));
        await tester.pumpAndSettle();

        // Single audience guardrail + recipient beside Send button.
        expect(find.byKey(const ValueKey('dm-audience-badge')), findsOneWidget);
        expect(find.text('Private 1:1 · Staff only'), findsOneWidget);
        expect(find.text('Send to Mei Chen'), findsOneWidget);

        // Send a message and confirm it renders.
        await tester.enterText(
          find.byKey(const ValueKey('dm-composer-input')),
          'Checking lab equipment.',
        );
        await tester.tap(find.byKey(const ValueKey('dm-send-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Checking lab equipment.'), findsNWidgets(2));

        // Teach Mode redacts private staff messages completely.
        osCtrl.setSurface(OSSurface.teach);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('dm-teach-mode-redacted')),
          findsOneWidget,
        );
        expect(find.text('Checking lab equipment.'), findsNothing);

        // Exit Teach Mode and switch to unprovisioned user -> Access unavailable.
        osCtrl.setSurface(OSSurface.home);
        await svc.bindForUid('uid_unprovisioned');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('dm-access-unavailable')),
          findsOneWidget,
        );

        svc.dispose();
        osCtrl.dispose();
        repo.dispose();
      },
    );

    testWidgets(
      '4. Responsive layouts (Desktop 1440x900, Tablet 1280x800, Phone 390x844) render cleanly with zero overflow & phone Back navigation',
      (tester) async {
        final repo = InMemoryDirectMessageRepository(
          grants: {'uid_claire': claireGrant, 'uid_mei': meiGrant},
          directories: {
            'school-a': [claireDir, meiDir],
          },
        );
        final claireSvc =
            DirectMessageService(repository: repo, useCloudBackend: true);
        final osCtrl = GradeFlowOSController();
        await claireSvc.bindForUid('uid_claire');
        final thread = await claireSvc.openOrCreateDirectThread(meiDir);
        await claireSvc.sendMessage('Lab safety check at 1440/1280/390.');

        for (final size in const [
          Size(1440, 900),
          Size(1280, 800),
          Size(390, 844),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<DirectMessageService>.value(
                  value: claireSvc,
                ),
                ChangeNotifierProvider<GradeFlowOSController>.value(
                  value: osCtrl,
                ),
              ],
              child: const MaterialApp(
                home: Scaffold(body: DirectMessagesWorkspace()),
              ),
            ),
          );
          await tester.pumpAndSettle();

          if (size.width < 720) {
            // Compact phone view starts on thread list; tapping thread opens detail with Back button.
            expect(find.text('Mei Chen'), findsOneWidget);
            await tester.tap(find.text('Mei Chen'));
            await tester.pumpAndSettle();
            expect(find.byTooltip('Back to threads'), findsOneWidget);
            expect(find.text('Send to Mei Chen'), findsOneWidget);
            await tester.tap(find.byTooltip('Back to threads'));
            await tester.pumpAndSettle();
            expect(find.byKey(const ValueKey('dm-new-message-btn')), findsOneWidget);
          } else {
            // Desktop & tablet render split view cleanly with both list and composer visible.
            expect(find.byKey(const ValueKey('dm-new-message-btn')), findsOneWidget);
            expect(find.byKey(const ValueKey('dm-audience-badge')), findsOneWidget);
            expect(find.text('Send to Mei Chen'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        }

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        expect(thread, isNotNull);
        claireSvc.dispose();
        osCtrl.dispose();
        repo.dispose();
      },
    );

    testWidgets(
      '5. OSNotificationShade surfaces unread 1:1 DM without leaking body and redacts sender in Teach Mode',
      (tester) async {
        final repo = InMemoryDirectMessageRepository(
          grants: {'uid_claire': claireGrant, 'uid_mei': meiGrant},
          directories: {
            'school-a': [claireDir, meiDir],
          },
        );
        final claireSvc =
            DirectMessageService(repository: repo, useCloudBackend: true);
        final meiSvc =
            DirectMessageService(repository: repo, useCloudBackend: true);
        final osCtrl = GradeFlowOSController();
        final commSvc = CommunicationService();
        final shellCtrl = GlobalSystemShellController();

        await tester.runAsync(() async {
          await claireSvc.bindForUid('uid_claire');
          await meiSvc.bindForUid('uid_mei');
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await claireSvc.openOrCreateDirectThread(meiDir);
          await claireSvc.sendMessage(
            'Confidential student note do not show in shade',
          );
          await Future<void>.delayed(const Duration(milliseconds: 30));
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<DirectMessageService>.value(value: meiSvc),
              ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
              ChangeNotifierProvider<CommunicationService>.value(value: commSvc),
              ChangeNotifierProvider<GlobalSystemShellController>.value(
                value: shellCtrl,
              ),
            ],
            child: MaterialApp(
              home: Scaffold(body: OSNotificationShade(onDismiss: () {})),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Message from Claire Lin'), findsOneWidget);
        expect(
          find.textContaining('Confidential student note'),
          findsNothing,
        );

        // In Teach Mode, even sender name is redacted.
        osCtrl.setSurface(OSSurface.teach);
        await tester.pumpAndSettle();
        expect(find.text('New staff message'), findsOneWidget);
        expect(find.text('Message from Claire Lin'), findsNothing);

        claireSvc.dispose();
        meiSvc.dispose();
        osCtrl.dispose();
        commSvc.dispose();
        shellCtrl.dispose();
        repo.dispose();
      },
    );
  });
}
