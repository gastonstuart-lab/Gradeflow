import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/gradeflow_os_shell.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/screens/admin_workspace_screen.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/communication_service.dart';
import 'package:gradeflow/services/global_system_shell_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';

class _DelayedGrantRepo extends InMemoryAttendanceFollowUpRepository {
  _DelayedGrantRepo({super.grants});

  final Map<String, Completer<NoticeAccessGrant?>> completers = {};
  final Set<String> failingUids = {};

  @override
  Future<NoticeAccessGrant?> loadAccessGrant(String uid) async {
    if (failingUids.contains(uid)) {
      throw StateError('Simulated grant lookup failure');
    }
    final c = completers[uid];
    if (c != null) return c.future;
    return super.loadAccessGrant(uid);
  }
}

class _TestAuthService extends AuthService {
  User? _user;
  final bool _init = true;

  @override
  User? get currentUser => _user;

  @override
  bool get isAuthenticated => _user != null;

  @override
  bool get isInitialized => _init;

  void signInAs(String uid, String name) {
    _user = User(
      userId: uid,
      email: '$uid@staging.gradeflow.invalid',
      fullName: name,
      createdAt: DateTime(2026, 12, 29),
      updatedAt: DateTime(2026, 12, 29),
    );
    notifyListeners();
  }

  void signOutNow() {
    _user = null;
    notifyListeners();
  }
}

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
          find.textContaining('No school master timetable published yet'),
          findsOneWidget,
        );

        // People & classes renders live directory view inside shell
        await tester.tap(find.byKey(const ValueKey('admin-nav-people')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('admin-people-classes-view')), findsOneWidget);
        expect(find.text('Not enabled in Phase 1'), findsNothing);

        // Bilingual EN -> 繁中 toggle
        await tester.tap(find.byKey(const ValueKey('admin-locale-toggle')));
        await tester.pumpAndSettle();
        expect(find.text('人員與班級'), findsWidgets);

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

    testWidgets(
      '4. Real GoRouter delayed-grant race: holds on login until resolved (zero Teacher Home flash), discards stale UID callback, fails closed on error, and preserves dual-role switch',
      (tester) async {
        final repo = _DelayedGrantRepo(
          grants: {
            'uid_claire': claireGrant,
            'uid_grace': graceOfficeOnlyGrant,
            'uid_dual': dualRoleGrant,
          },
        );
        final graceCompleter = Completer<NoticeAccessGrant?>();
        repo.completers['uid_grace'] = graceCompleter;

        final auth = _TestAuthService();
        final attSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final refresh = Listenable.merge([auth, attSvc]);
        final visitedPaths = <String>[];

        final router = GoRouter(
          initialLocation: AppRoutes.home,
          refreshListenable: refresh,
          redirect: AppRouter.resolveRedirect,
          routes: [
            GoRoute(
              path: AppRoutes.home,
              builder: (_, __) {
                visitedPaths.add(AppRoutes.home);
                return const Scaffold(body: Text('LOGIN_PAGE'));
              },
            ),
            GoRoute(
              path: AppRoutes.osHome,
              builder: (_, __) {
                visitedPaths.add(AppRoutes.osHome);
                return const Scaffold(body: Text('TEACHER_HOME_PAGE'));
              },
            ),
            GoRoute(
              path: AppRoutes.admin,
              builder: (_, __) {
                visitedPaths.add(AppRoutes.admin);
                return const Scaffold(body: Text('ADMIN_V2_PAGE'));
              },
            ),
          ],
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthService>.value(value: auth),
              ChangeNotifierProvider<AttendanceFollowUpService>.value(
                value: attSvc,
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('LOGIN_PAGE'), findsOneWidget);

        // 1) Sign in as Grace while her grant is still in-flight: must NOT flash Teacher Home!
        auth.signInAs('uid_grace', 'Grace Office');
        attSvc.syncAuth(auth);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(visitedPaths, isNot(contains(AppRoutes.osHome)));
        expect(find.text('LOGIN_PAGE'), findsOneWidget);

        // 2) Delayed grant resolves -> GoRouter refreshes automatically to /admin!
        graceCompleter.complete(graceOfficeOnlyGrant);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pumpAndSettle();
        expect(find.text('ADMIN_V2_PAGE'), findsOneWidget);
        expect(visitedPaths, isNot(contains(AppRoutes.osHome)));

        // 3) Office-only Grace manually navigating to /os/home is redirected back to /admin
        router.go(AppRoutes.osHome);
        await tester.pumpAndSettle();
        expect(find.text('ADMIN_V2_PAGE'), findsOneWidget);

        // 4) Stale UID callback + sign-out/switch: start slow Grace, switch to Claire before Grace resolves
        auth.signOutNow();
        attSvc.syncAuth(auth);
        await tester.pumpAndSettle();
        expect(find.text('LOGIN_PAGE'), findsOneWidget);

        final staleGraceCompleter = Completer<NoticeAccessGrant?>();
        repo.completers['uid_grace'] = staleGraceCompleter;
        auth.signInAs('uid_grace', 'Grace Office');
        attSvc.syncAuth(auth);
        await tester.pump();

        // Switch immediately to Teacher A (Claire)
        auth.signInAs('uid_claire', 'Claire Lin');
        attSvc.syncAuth(auth);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pumpAndSettle();
        expect(find.text('TEACHER_HOME_PAGE'), findsOneWidget);

        // Stale Grace grant arrives late -> MUST be discarded!
        staleGraceCompleter.complete(graceOfficeOnlyGrant);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pumpAndSettle();
        expect(attSvc.canAccessOfficeView, isFalse);
        expect(find.text('TEACHER_HOME_PAGE'), findsOneWidget);

        // 5) Fail closed on grant error (routes to Teacher Home with canAccessOfficeView=false, never hangs)
        repo.failingUids.add('uid_err');
        auth.signOutNow();
        attSvc.syncAuth(auth);
        await tester.pumpAndSettle();
        auth.signInAs('uid_err', 'Error User');
        attSvc.syncAuth(auth);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pumpAndSettle();
        expect(attSvc.isGrantResolvedFor('uid_err'), isTrue);
        expect(attSvc.canAccessOfficeView, isFalse);
        expect(find.text('TEACHER_HOME_PAGE'), findsOneWidget);

        // 6) Dual-role user lands on /admin by default, and can explicitly switch to /os/home?workspace=teacher
        auth.signOutNow();
        attSvc.syncAuth(auth);
        await tester.pumpAndSettle();
        auth.signInAs('uid_dual', 'Alex Dual');
        attSvc.syncAuth(auth);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pumpAndSettle();
        expect(find.text('ADMIN_V2_PAGE'), findsOneWidget);
        router.go('${AppRoutes.osHome}?workspace=teacher');
        await tester.pumpAndSettle();
        expect(find.text('TEACHER_HOME_PAGE'), findsOneWidget);

        router.dispose();
        attSvc.dispose();
        auth.dispose();
        repo.dispose();
      },
    );

    testWidgets(
      '5. GradeFlowOSShell shows persistent Back to Office control ONLY for authorized Office users (hidden for teachers and Teach Mode)',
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
        final appearance = TeacherAppearanceController();
        final shellCtrl = GlobalSystemShellController();
        final commSvc = CommunicationService();
        final classSvc = ClassService();

        await tester.runAsync(() async {
          await claireSvc.bindForUid('uid_claire');
          await graceSvc.bindForUid('uid_grace');
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        Widget wrapShell({
          required AttendanceFollowUpService svc,
          bool teachMode = false,
        }) {
          return MultiProvider(
            providers: [
              ChangeNotifierProvider<AttendanceFollowUpService>.value(
                value: svc,
              ),
              ChangeNotifierProvider<GradeFlowOSController>.value(
                value: osCtrl,
              ),
              ChangeNotifierProvider<TeacherAppearanceController>.value(
                value: appearance,
              ),
              ChangeNotifierProvider<GlobalSystemShellController>.value(
                value: shellCtrl,
              ),
              ChangeNotifierProvider<CommunicationService>.value(
                value: commSvc,
              ),
              ChangeNotifierProvider<ClassService>.value(value: classSvc),
            ],
            child: MaterialApp(
              home: GradeFlowOSShell(
                teachMode: teachMode,
                child: const Scaffold(body: Text('EQUIPMENT_OR_COMMS')),
              ),
            ),
          );
        }

        // Ordinary teacher: NO Back to Office button
        await tester.pumpWidget(wrapShell(svc: claireSvc));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('os-shell-back-to-office-btn')),
          findsNothing,
        );

        // Authorized Office user: persistent Back to Office button shown
        await tester.pumpWidget(wrapShell(svc: graceSvc));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('os-shell-back-to-office-btn')),
          findsOneWidget,
        );

        // Teach Mode hides Back to Office button
        await tester.pumpWidget(wrapShell(svc: graceSvc, teachMode: true));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('os-shell-back-to-office-btn')),
          findsNothing,
        );

        claireSvc.dispose();
        graceSvc.dispose();
        osCtrl.dispose();
        appearance.dispose();
        shellCtrl.dispose();
        commSvc.dispose();
        classSvc.dispose();
        repo.dispose();
      },
    );

    testWidgets(
      '6. Admin V2 School Today is distinct from Academic Affairs, My Workspace has month nav, and sidebar aliases highlight actively',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = InMemoryAttendanceFollowUpRepository(
          grants: {'uid_grace': graceOfficeOnlyGrant},
        );
        final graceSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        await tester.runAsync(() async {
          await graceSvc.bindForUid('uid_grace');
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AttendanceFollowUpService>.value(
                value: graceSvc,
              ),
            ],
            child: MaterialApp(
              home: AdminWorkspaceScreen(
                nowOverride: DateTime(2027, 1, 6, 14, 10),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // My Workspace month nav moves Jan 2027 -> Feb 2027
        expect(find.text('January 2027'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('workspace-cal-next-month')));
        await tester.pumpAndSettle();
        expect(find.text('February 2027'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('workspace-cal-prev-month')));
        await tester.pumpAndSettle();
        expect(find.text('January 2027'), findsOneWidget);

        // School Today renders distinct dashboard view (not Academic Affairs clone)
        await tester.tap(find.byKey(const ValueKey('admin-nav-today')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('admin-school-today-view')),
          findsOneWidget,
        );
        expect(find.text('Lessons covered'), findsOneWidget);
        expect(find.text('Needs attention'), findsOneWidget);
        expect(find.text("Today's timetable"), findsOneWidget);

        // Office Inbox renders search bar
        await tester.tap(find.byKey(const ValueKey('admin-nav-inbox')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('inbox-search-input')),
          findsOneWidget,
        );

        graceSvc.dispose();
        repo.dispose();
      },
    );
  });
}
