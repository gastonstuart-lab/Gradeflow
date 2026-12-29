import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/screens/admin_workspace_screen.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';

void main() {
  const claireGrant = NoticeAccessGrant(
    uid: 'uid_claire',
    schoolKey: 'school-a',
    displayName: 'Claire Lin',
    role: NoticeStaffRole.teacher,
    audienceIds: ['school_all', 'science-dept'],
    canPublishAudiences: [],
  );
  const graceOfficeOnlyGrant = NoticeAccessGrant(
    uid: 'uid_grace',
    schoolKey: 'school-a',
    displayName: 'Grace Office',
    role: NoticeStaffRole.teacher,
    audienceIds: ['school_all', 'attendance-office'],
    canPublishAudiences: [],
  );
  const dualRoleGrant = NoticeAccessGrant(
    uid: 'uid_dual',
    schoolKey: 'school-a',
    displayName: 'Alex Dual',
    role: NoticeStaffRole.teacher,
    audienceIds: ['school_all', 'attendance-office', 'class-7b'],
    canPublishAudiences: [],
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('InstructOS V2 Administration Shell — Routing, Role Gates & 3 Surfaces', () {
    test('1. Post-auth routing sends Office users to /admin and preserves Teacher Home for normal teachers', () async {
      expect(
        AppRouter.postAuthDestination(null, isOfficeUser: true),
        AppRoutes.admin,
      );
      expect(
        AppRouter.postAuthDestination(null, isOfficeUser: false),
        AppRoutes.osHome,
      );

      final repo = InMemoryAttendanceFollowUpRepository(
        grants: {
          'uid_claire': claireGrant,
          'uid_grace': graceOfficeOnlyGrant,
          'uid_dual': dualRoleGrant,
        },
      );
      final claireSvc =
          AttendanceFollowUpService(repository: repo, useCloudBackend: true);
      final graceSvc =
          AttendanceFollowUpService(repository: repo, useCloudBackend: true);
      final dualSvc =
          AttendanceFollowUpService(repository: repo, useCloudBackend: true);
      await claireSvc.bindForUid('uid_claire');
      await graceSvc.bindForUid('uid_grace');
      await dualSvc.bindForUid('uid_dual');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(
        AppRouter.isOfficeOnlyUser(
          attendanceService: graceSvc,
          classService: null,
        ),
        isTrue,
      );
      expect(
        AppRouter.isOfficeOnlyUser(
          attendanceService: dualSvc,
          classService: null,
        ),
        isFalse,
      );
      expect(
        AppRouter.isOfficeOnlyUser(
          attendanceService: claireSvc,
          classService: null,
        ),
        isFalse,
      );

      claireSvc.dispose();
      graceSvc.dispose();
      dualSvc.dispose();
      repo.dispose();
    });

    testWidgets(
      '2. Office user navigates My Workspace -> Office Inbox (live reply + handled) -> Academic Affairs -> Unavailable nav + EN/ZH + 390px mobile',
      (tester) async {
        final repo = InMemoryAttendanceFollowUpRepository(
          grants: {
            'uid_claire': claireGrant,
            'uid_grace': graceOfficeOnlyGrant,
          },
        );
        final claireSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final graceSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final osCtrl = GradeFlowOSController();

        await tester.runAsync(() async {
          await claireSvc.bindForUid('uid_claire');
          await graceSvc.bindForUid('uid_grace');
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await claireSvc.recordLessonAttendance(
            classId: 'j2a-sci',
            className: 'J2A Science',
            dateIso: '2026-12-29',
            period: 'P6',
            studentCode: 'STU14',
            studentDisplayName: 'Maya Lin',
            status: LessonAttendanceStatus.late,
            privateTeacherNote: 'Private teacher note only.',
          );
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AttendanceFollowUpService>.value(
                value: graceSvc,
              ),
              ChangeNotifierProvider<GradeFlowOSController>.value(
                value: osCtrl,
              ),
            ],
            child: MaterialApp(
              home: AdminWorkspaceScreen(
                nowOverride: DateTime(2026, 12, 29, 14, 15),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Surface 1: My Workspace
        expect(find.text('Good afternoon, Grace.'), findsOneWidget);
        expect(find.text('My planner'), findsOneWidget);
        expect(find.text('My to-do list'), findsOneWidget);
        expect(find.textContaining('Maya Lin'), findsOneWidget);
        // Never renders legacy School Support
        expect(find.text('School support'), findsNothing);

        // Navigate to Surface 2: Office Inbox
        await tester.tap(find.byKey(const ValueKey('admin-nav-inbox')));
        await tester.pumpAndSettle();
        expect(find.text('Office Inbox'), findsWidgets);
        expect(find.textContaining('Maya Lin'), findsWidgets);

        // Send live reply and mark handled inside V2 Office Inbox
        final detailScroll = find.descendant(
          of: find.byKey(const ValueKey('office-detail-list')),
          matching: find.byType(Scrollable),
        ).first;
        final replyFinder = find.byKey(const ValueKey('office-reply-input'));
        await tester.scrollUntilVisible(
          replyFinder,
          120,
          scrollable: detailScroll,
        );
        await tester.enterText(replyFinder, 'Confirmed in V2 Office Inbox.');
        await tester.ensureVisible(
          find.byKey(const ValueKey('office-reply-send-btn')),
        );
        await tester.tap(find.byKey(const ValueKey('office-reply-send-btn')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.textContaining('Confirmed in V2 Office Inbox.'),
          120,
          scrollable: detailScroll,
        );
        expect(
          find.textContaining('Confirmed in V2 Office Inbox.'),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('Mark as handled'),
          -120,
          scrollable: detailScroll,
        );
        await tester.tap(find.text('Mark as handled'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.textContaining('Handled by Grace Office'),
          120,
          scrollable: detailScroll,
        );
        expect(
          find.textContaining('Handled by Grace Office'),
          findsOneWidget,
        );
        // Verify Teacher A sees the persisted reply & handled status on reload
        final claireReloaded =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        await tester.runAsync(() async {
          await claireReloaded.bindForUid('uid_claire');
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        expect(
          claireReloaded.records.single.followUpStatus,
          OfficeFollowUpStatus.handled,
        );
        expect(
          claireReloaded.selectedMessages.single.body,
          'Confirmed in V2 Office Inbox.',
        );
        claireReloaded.dispose();

        // Navigate to Surface 3: Academic Affairs
        await tester.tap(find.byKey(const ValueKey('admin-nav-academic')));
        await tester.pumpAndSettle();
        expect(find.text('School timetable · today'), findsOneWidget);
        expect(
          find.textContaining('Teachers arrange cover by default'),
          findsOneWidget,
        );
        expect(
          find.textContaining('School-wide timetable feed not enabled'),
          findsOneWidget,
        );

        // Unavailable nav item stays inside shell with honest state
        await tester.tap(find.byKey(const ValueKey('admin-nav-people')));
        await tester.pumpAndSettle();
        expect(find.text('Not enabled in Phase 1'), findsOneWidget);

        // Bilingual EN -> 繁中 toggle
        await tester.tap(find.byKey(const ValueKey('admin-locale-toggle')));
        await tester.pumpAndSettle();
        expect(find.text('第一階段尚未啟用'), findsOneWidget);

        // Mobile viewport (390x844) renders drawer menu button without overflow
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('admin-mobile-menu-btn')),
          findsOneWidget,
        );

        claireSvc.dispose();
        graceSvc.dispose();
        osCtrl.dispose();
        repo.dispose();
      },
    );

    testWidgets(
      '3. Normal teacher is denied /admin (no legacy School Support) and Teach Mode redacts completely',
      (tester) async {
        final repo = InMemoryAttendanceFollowUpRepository(
          grants: {
            'uid_claire': claireGrant,
            'uid_grace': graceOfficeOnlyGrant,
          },
        );
        final claireSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final graceSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final osCtrl = GradeFlowOSController();

        await tester.runAsync(() async {
          await claireSvc.bindForUid('uid_claire');
          await graceSvc.bindForUid('uid_grace');
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await claireSvc.recordLessonAttendance(
            classId: 'j2a-sci',
            className: 'J2A Science',
            dateIso: '2026-12-29',
            period: 'P6',
            studentCode: 'STU14',
            studentDisplayName: 'Maya Lin',
            status: LessonAttendanceStatus.absent,
          );
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        // Teacher A denied /admin
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AttendanceFollowUpService>.value(
                value: claireSvc,
              ),
              ChangeNotifierProvider<GradeFlowOSController>.value(
                value: osCtrl,
              ),
            ],
            child: const MaterialApp(home: AdminWorkspaceScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('office-access-denied')), findsOneWidget);
        expect(find.text('School support'), findsNothing);
        expect(find.textContaining('Maya Lin'), findsNothing);

        // Teach Mode redacts Office user
        osCtrl.setSurface(OSSurface.teach);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AttendanceFollowUpService>.value(
                value: graceSvc,
              ),
              ChangeNotifierProvider<GradeFlowOSController>.value(
                value: osCtrl,
              ),
            ],
            child: const MaterialApp(home: AdminWorkspaceScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('office-teach-mode-redacted')),
          findsOneWidget,
        );
        expect(find.textContaining('Maya Lin'), findsNothing);

        claireSvc.dispose();
        graceSvc.dispose();
        osCtrl.dispose();
        repo.dispose();
      },
    );
  });
}
