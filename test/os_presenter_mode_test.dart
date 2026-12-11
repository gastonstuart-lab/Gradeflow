import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/gradeflow_os_shell.dart';
import 'package:gradeflow/os/os_assistant.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_dock.dart';
import 'package:gradeflow/os/os_notification_shade.dart';
import 'package:gradeflow/os/os_presenter_mode.dart';
import 'package:gradeflow/os/os_quick_navigator_state.dart';
import 'package:gradeflow/os/surfaces/class_surface.dart';
import 'package:gradeflow/os/surfaces/classroom_presentation_view.dart';
import 'package:gradeflow/os/surfaces/classroom_surface.dart';
import 'package:gradeflow/os/surfaces/teach_surface.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/repositories/repository_factory.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/communication_service.dart';
import 'package:gradeflow/services/global_system_shell_service.dart';
import 'package:gradeflow/services/seating_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PresenterTestAuth extends AuthService {
  _PresenterTestAuth(this.user);
  final User user;

  @override
  bool get isInitialized => true;
  @override
  bool get isLoading => false;
  @override
  bool get isAuthenticated => true;
  @override
  User? get currentUser => user;
}

class _PresenterTestClassService extends ClassService {
  _PresenterTestClassService(this._items);
  final List<Class> _items;

  @override
  List<Class> get classes => _items;
  @override
  List<Class> get activeClasses => _items.where((c) => !c.isArchived).toList();
  @override
  Class? getClassById(String classId) {
    for (final c in _items) {
      if (c.classId == classId) return c;
    }
    return null;
  }

  @override
  Future<void> loadClasses(String teacherId) async {}
}

class _PresenterTestStudentService extends StudentService {
  @override
  Future<void> loadStudents(String classId) async {}
}

class _PresenterTestSeatingService extends SeatingService {
  @override
  Future<void> loadLayouts(String classId, {int studentCount = 0}) async {}
}

User _teacher(String uid) => User(
      userId: uid,
      email: '$uid@example.invalid',
      fullName: 'Teacher $uid',
      createdAt: DateTime(2026, 9, 1),
      updatedAt: DateTime(2026, 9, 1),
    );

Class _sampleClass(String classId, String teacherId) => Class(
      classId: classId,
      className: 'Grade 7 Science',
      subject: 'Science',
      schoolYear: '2026-2027',
      term: 'Semester 1',
      teacherId: teacherId,
      createdAt: DateTime(2026, 9, 1),
      updatedAt: DateTime(2026, 9, 1),
    );

Widget _appHarness({
  required GoRouter router,
  required GradeFlowOSController controller,
  required AuthService auth,
  ClassService? classService,
  StudentService? studentService,
  SeatingService? seatingService,
  TeacherAppearanceController? appearance,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthService>.value(value: auth),
      ChangeNotifierProvider<ClassService>.value(
        value: classService ?? _PresenterTestClassService(const []),
      ),
      ChangeNotifierProvider<StudentService>.value(
        value: studentService ?? _PresenterTestStudentService(),
      ),
      ChangeNotifierProvider<SeatingService>.value(
        value: seatingService ?? _PresenterTestSeatingService(),
      ),
      ChangeNotifierProvider<CommunicationService>(
        create: (_) => CommunicationService(),
      ),
      ChangeNotifierProvider<GlobalSystemShellController>(
        create: (_) => GlobalSystemShellController(),
      ),
      ChangeNotifierProvider<GradeFlowOSController>.value(value: controller),
      ChangeNotifierProvider<ThemeModeNotifier>(
        create: (_) => ThemeModeNotifier(),
      ),
      ChangeNotifierProvider<TeacherAppearanceController>.value(
        value: appearance ?? TeacherAppearanceController(),
      ),
    ],
    child: MaterialApp.router(
      theme: ThemeData.light(useMaterial3: true),
      routerConfig: router,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    for (final id in ['teacher-a', 'teacher-b', 'teacher-kbd', 'teacher-reload', 'fresh-launch']) {
      await const PresenterModeStore().saveForUser(id, active: false);
    }
    RepositoryFactory.useLocal();
  });

  group('PresenterModePolicy & PresenterModeStore', () {
    test('fresh launch ignores the legacy durable Presenter preference', () async {
      SharedPreferences.setMockInitialValues({
        'presenter_mode_state:v1:fresh-launch':
            '{"active":true,"returnRoute":"/os/home"}',
      });
      final controller = GradeFlowOSController();
      addTearDown(controller.dispose);
      await controller.ensurePresenterHydrated('fresh-launch');
      expect(controller.presenterMode, isFalse);
      expect(controller.presenterReturnRoute, isNull);
    });

    test('allows only classroom-safe routes and redirects private routes', () {
      expect(
        PresenterModePolicy.presenterRedirectFor(Uri.parse('/os/home')),
        isNull,
      );
      expect(
        PresenterModePolicy.presenterRedirectFor(Uri.parse('/os/teach')),
        isNull,
      );
      expect(
        PresenterModePolicy.presenterRedirectFor(Uri.parse('/whiteboard')),
        isNull,
      );
      expect(
        PresenterModePolicy.presenterRedirectFor(
          Uri.parse('/os/class/c1/classroom?presenter=1'),
        ),
        isNull,
      );
      expect(
        PresenterModePolicy.presenterRedirectFor(
          Uri.parse('/os/class/c1/classroom?setup=1'),
        ),
        '/os/class/c1/classroom?presenter=1',
      );
      expect(
        PresenterModePolicy.presenterRedirectFor(
          Uri.parse('/os/class/c1/seating'),
        ),
        '/os/class/c1/classroom?presenter=1',
      );
      for (final classRoute in const [
        '/os/class/c1',
        '/os/class/c1/gradebook',
        '/os/class/c1/students',
        '/os/class/c1/student/s1',
        '/os/class/c1/exams',
        '/os/class/c1/results',
        '/os/class/c1/export',
        '/os/class/c1/categories',
      ]) {
        expect(
          PresenterModePolicy.presenterRedirectFor(Uri.parse(classRoute)),
          '/os/class/c1/classroom?presenter=1',
          reason: '$classRoute must redirect to safe classroom presentation',
        );
      }

      for (final blocked in const [
        '/os/planner',
        '/os/classes',
        '/classes',
        '/os/inbox',
        '/communication',
        '/admin',
        '/class/c1/gradebook',
      ]) {
        expect(
          PresenterModePolicy.presenterRedirectFor(Uri.parse(blocked)),
          AppRoutes.osHome,
          reason: '$blocked must be blocked in Presenter Mode',
        );
      }

      // Entering from Home stays on Presenter Home (never legacy whiteboard).
      expect(
        PresenterModePolicy.entryDestinationFor(currentUri: Uri.parse('/os/home')),
        AppRoutes.osHome,
      );
      expect(
        PresenterModePolicy.entryDestinationFor(currentUri: Uri.parse('/')),
        AppRoutes.osHome,
      );
      expect(
        PresenterModePolicy.entryDestinationFor(
          currentUri: Uri.parse('/os/class/c1/gradebook'),
        ),
        '/os/class/c1/classroom?presenter=1',
      );
    });

    test('sanitizes return locations safely', () {
      expect(
        PresenterModePolicy.sanitizeReturnLocation(
          '/os/class/c1/classroom?presenter=1',
        ),
        '/os/class/c1/classroom',
      );
      expect(
        PresenterModePolicy.sanitizeReturnLocation('/os/planner?date=2026-12-08'),
        '/os/planner?date=2026-12-08',
      );
      expect(
        PresenterModePolicy.sanitizeReturnLocation('/os/teach'),
        AppRoutes.osHome,
      );
      expect(
        PresenterModePolicy.sanitizeReturnLocation('https://evil.example/steal'),
        AppRoutes.osHome,
      );
      expect(
        PresenterModePolicy.sanitizeReturnLocation('//evil.example/steal'),
        AppRoutes.osHome,
      );
    });

    test('QuickNavigatorRegistry hides private destinations in presenter mode', () {
      final prefs = QuickNavigatorPreferences.defaults();
      final visible = prefs.orderedDestinations(
        teachMode: true,
        presenterMode: true,
      );
      final ids = visible.map((d) => d.id).toSet();

      expect(
        ids,
        {
          QuickNavigatorId.home,
          QuickNavigatorId.classroom,
          QuickNavigatorId.whiteboard,
        },
      );
      expect(ids, isNot(contains(QuickNavigatorId.teach)));
      expect(ids, isNot(contains(QuickNavigatorId.planner)));
      expect(ids, isNot(contains(QuickNavigatorId.classes)));
      expect(ids, isNot(contains(QuickNavigatorId.gradebook)));
      expect(ids, isNot(contains(QuickNavigatorId.knowledgeHub)));
      expect(ids, isNot(contains(QuickNavigatorId.communication)));
    });

    test('controller closes private overlays, blocks reopen, and scopes per user',
        () async {
      final controller = GradeFlowOSController();
      addTearDown(controller.dispose);
      controller.bindSelectionToUser('teacher-a');
      controller.openShade();
      expect(controller.shadeOpen, isTrue);

      controller.enterPresenterMode(
        returnRoute: '/os/class/c1/gradebook',
        classId: 'c1',
      );

      expect(controller.presenterMode, isTrue);
      expect(controller.isInTeachMode, isTrue);
      expect(controller.shadeOpen, isFalse);
      expect(controller.launcherOpen, isFalse);
      expect(controller.assistantOpen, isFalse);
      expect(controller.navigatorPinned, isFalse);
      expect(controller.presenterReturnRoute, '/os/class/c1/gradebook');

      // Private overlays and triggers remain blocked while presenting.
      controller.openShade();
      controller.openLauncher();
      controller.openAssistant();
      controller.setNavigatorPinned(true);
      expect(controller.shadeOpen, isFalse);
      expect(controller.launcherOpen, isFalse);
      expect(controller.assistantOpen, isFalse);
      expect(controller.navigatorPinned, isFalse);

      // Account switch clears presenter state for the new teacher.
      controller.bindSelectionToUser('teacher-b');
      expect(controller.presenterMode, isFalse);
      expect(controller.presenterReturnRoute, isNull);

      // Switching back to teacher-a restores Presenter in the same session.
      controller.bindSelectionToUser('teacher-a');
      await Future<void>.delayed(Duration.zero);
      expect(controller.presenterMode, isTrue);
      expect(controller.presenterReturnRoute, '/os/class/c1/gradebook');

      final restored = controller.exitPresenterMode();
      expect(restored, '/os/class/c1/gradebook');
      expect(controller.presenterMode, isFalse);
    });
  });

  group('Phase 2 Presenter Mode UI, navigation & deep-link guard', () {
    testWidgets(
        'Quick Navigator toggle enters Presenter Mode, hides private UI/wallpaper, blocks deep links, and restores workspace on exit',
        (tester) async {
      final user = _teacher('teacher-a');
      final auth = _PresenterTestAuth(user);
      final controller = GradeFlowOSController();
      controller.bindSelectionToUser(user.userId);
      final appearance = TeacherAppearanceController()
        ..setBackground('boxes')
        ..setShowInTeachMode(true);
      final classItem = _sampleClass('c1', user.userId);
      final classService = _PresenterTestClassService([classItem]);
      final studentService = _PresenterTestStudentService();
      final seatingService = _PresenterTestSeatingService();

      late GoRouter router;
      router = GoRouter(
        initialLocation: '/os/class/c1/gradebook',
        refreshListenable: controller,
        redirect: (context, state) {
          if (controller.presenterMode) {
            final redirectTarget =
                PresenterModePolicy.presenterRedirectFor(state.uri);
            if (redirectTarget != null &&
                redirectTarget != state.uri.toString()) {
              return redirectTarget;
            }
          }
          return null;
        },
        routes: [
          GoRoute(
            path: AppRoutes.osHome,
            builder: (_, __) => GradeFlowOSShell(
              child: const Scaffold(body: Center(child: Text('Private Home'))),
            ),
          ),
          GoRoute(
            path: AppRoutes.communication,
            builder: (_, __) => GradeFlowOSShell(
              child: const Scaffold(
                body: Center(child: Text('Private Staff Messages')),
              ),
            ),
          ),
          GoRoute(
            path: '${AppRoutes.osClass}/:classId/gradebook',
            builder: (_, state) => GradeFlowOSShell(
              child: Scaffold(
                body: Center(
                  child: Text('Gradebook ${state.pathParameters['classId']}'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '${AppRoutes.osClass}/:classId/classroom',
            builder: (_, state) => GradeFlowOSShell(
              teachMode: controller.presenterMode,
              child: ClassroomSurface(
                classId: state.pathParameters['classId']!,
                forcePresenterMode:
                    state.uri.queryParameters['presenter'] == '1',
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.osTeach,
            builder: (_, __) => const GradeFlowOSShell(
              teachMode: true,
              child: TeachSurface(),
            ),
          ),
        ],
      );

      addTearDown(() {
        router.dispose();
        controller.dispose();
        appearance.dispose();
        auth.dispose();
      });

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_appHarness(
        router: router,
        controller: controller,
        auth: auth,
        classService: classService,
        studentService: studentService,
        seatingService: seatingService,
        appearance: appearance,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Gradebook c1'), findsOneWidget);
      expect(find.byType(OSDock), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);

      // Open Quick Navigator and click Presenter mode toggle.
      await tester.tap(find.byKey(const ValueKey('quick-nav-edge-trigger')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quick-nav-edit-btn')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('quick-nav-presenter-toggle')));
      await tester.pumpAndSettle();

      expect(controller.presenterMode, isTrue);
      expect(
        router.routeInformationProvider.value.uri.toString(),
        '/os/class/c1/classroom?presenter=1',
      );
      expect(find.text('Gradebook c1'), findsNothing);
      expect(find.byType(OSDock), findsNothing);
      expect(find.byType(OSNotificationShade), findsNothing);
      expect(find.byType(OSAssistantPanel), findsNothing);
      expect(find.byType(ClassroomPresentationView), findsOneWidget);

      // Even inside Presenter Mode, Quick Navigator stays available with safe
      // tools only and edit mode hidden.
      await tester.tap(find.byKey(const ValueKey('quick-nav-edge-trigger')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quick-nav-edit-btn')), findsNothing);
      expect(
        find.byKey(ValueKey('quick-nav-item-${QuickNavigatorId.gradebook}')),
        findsNothing,
      );
      expect(
        find.byKey(ValueKey('quick-nav-item-${QuickNavigatorId.communication}')),
        findsNothing,
      );
      expect(
        find.byKey(ValueKey('quick-nav-item-${QuickNavigatorId.home}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('quick-nav-item-${QuickNavigatorId.classroom}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('quick-nav-item-${QuickNavigatorId.teach}')),
        findsNothing,
      );

      // Close navigator with Escape.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.navigatorOpen, isFalse);

      // Blocked private deep links redirect back to Presenter Home cleanly.
      router.go(AppRoutes.communication);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.osHome);
      expect(find.text('Private Staff Messages'), findsNothing);

      // Navigator to Classroom opens ClassroomPresentationView safely without legacy whiteboard.
      await tester.tap(find.byKey(const ValueKey('quick-nav-edge-trigger')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey('quick-nav-item-${QuickNavigatorId.classroom}')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ClassroomPresentationView), findsOneWidget);
      expect(find.text('Show tools'), findsNothing);
      expect(find.text('Arrange room'), findsNothing);

      // Exit presenter mode restores exact original Gradebook workspace.
      await tester.tap(
        find.byKey(const ValueKey('classroom-presentation-exit-btn')),
      );
      await tester.pumpAndSettle();
      expect(controller.presenterMode, isFalse);
      expect(
        router.routeInformationProvider.value.uri.toString(),
        '/os/class/c1/gradebook',
      );
      expect(find.text('Gradebook c1'), findsOneWidget);
      expect(find.byType(OSDock), findsOneWidget);
    });

    testWidgets(
        'Alt+P keyboard shortcut toggles Presenter Mode and ClassSurface exposes Presenter button',
        (tester) async {
      final user = _teacher('teacher-kbd');
      final auth = _PresenterTestAuth(user);
      final controller = GradeFlowOSController();
      controller.bindSelectionToUser(user.userId);
      final classItem = _sampleClass('c2', user.userId);
      final classService = _PresenterTestClassService([classItem]);

      final router = GoRouter(
        initialLocation: AppRoutes.osClassWorkspace('c2'),
        refreshListenable: controller,
        redirect: (context, state) {
          if (controller.presenterMode) {
            return PresenterModePolicy.presenterRedirectFor(state.uri);
          }
          return null;
        },
        routes: [
          GoRoute(
            path: '${AppRoutes.osClass}/:classId',
            builder: (_, state) => GradeFlowOSShell(
              child: ClassSurface(classId: state.pathParameters['classId']!),
            ),
          ),
          GoRoute(
            path: '${AppRoutes.osClass}/:classId/classroom',
            builder: (_, state) => GradeFlowOSShell(
              teachMode: controller.presenterMode,
              child: ClassroomSurface(
                classId: state.pathParameters['classId']!,
                forcePresenterMode:
                    state.uri.queryParameters['presenter'] == '1',
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.osTeach,
            builder: (_, __) => const GradeFlowOSShell(
              teachMode: true,
              child: TeachSurface(),
            ),
          ),
        ],
      );

      addTearDown(() {
        router.dispose();
        controller.dispose();
        auth.dispose();
      });

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_appHarness(
        router: router,
        controller: controller,
        auth: auth,
        classService: classService,
      ));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('class-header-presenter:c2')),
        findsOneWidget,
      );

      // Open shade before entering Presenter Mode via Alt+P to verify zero flash.
      controller.openShade();
      await tester.pump();
      expect(find.byType(OSNotificationShade), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();

      expect(controller.presenterMode, isTrue);
      expect(find.byType(OSNotificationShade), findsNothing);
      expect(
        router.routeInformationProvider.value.uri.toString(),
        '/os/class/c2/classroom?presenter=1',
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();

      expect(controller.presenterMode, isFalse);
      expect(
        router.routeInformationProvider.value.uri.path,
        AppRoutes.osClassWorkspace('c2'),
      );
    });

    testWidgets(
        'reloading in the same presenter session redirects away from private routes cleanly',
        (tester) async {
      final user = _teacher('teacher-reload');
      final auth = _PresenterTestAuth(user);
      await const PresenterModeStore().saveForUser(
        user.userId,
        active: true,
        returnRoute: AppRoutes.osPlanner,
      );

      final reloadedController = GradeFlowOSController();
      late GoRouter router;
      router = GoRouter(
        initialLocation: AppRoutes.osPlanner,
        refreshListenable: reloadedController,
        redirect: (context, state) {
          if (reloadedController.presenterMode) {
            return PresenterModePolicy.presenterRedirectFor(state.uri);
          }
          return null;
        },
        routes: [
          GoRoute(
            path: AppRoutes.osPlanner,
            builder: (_, __) => GradeFlowOSShell(
              child: reloadedController.isPresenterHydrating
                  ? const Scaffold(body: SizedBox.expand())
                  : const Scaffold(body: Center(child: Text('Private Planner'))),
            ),
          ),
          GoRoute(
            path: AppRoutes.osHome,
            builder: (_, __) => const GradeFlowOSShell(
              teachMode: true,
              child: Scaffold(body: Center(child: Text('PRESENTER HOME'))),
            ),
          ),
          GoRoute(
            path: AppRoutes.osTeach,
            builder: (_, __) => const GradeFlowOSShell(
              teachMode: true,
              child: TeachSurface(),
            ),
          ),
        ],
      );

      addTearDown(() {
        router.dispose();
        reloadedController.dispose();
        auth.dispose();
      });

      reloadedController.bindSelectionToUser(user.userId);
      expect(reloadedController.isPresenterHydrating, isTrue);
      await tester.pumpWidget(_appHarness(
        router: router,
        controller: reloadedController,
        auth: auth,
      ));
      // Even before hydration resolves on frame 1, private Planner must NOT flash.
      expect(find.text('Private Planner'), findsNothing);

      await tester.pumpAndSettle();

      expect(reloadedController.isPresenterHydrating, isFalse);
      expect(reloadedController.presenterMode, isTrue);
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.osHome);
      expect(find.text('Private Planner'), findsNothing);
      expect(find.text('PRESENTER HOME'), findsOneWidget);
    });
  });
  testWidgets('Activities entry uses one compact toolbar and respects workspace wallpaper', (tester) async {
    tester.view.physicalSize = const Size(1280,720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final user = _teacher('teacher-a');
    final auth = _PresenterTestAuth(user);
    final controller = GradeFlowOSController()..bindSelectionToUser(user.userId);
    controller.enterPresenterMode(returnRoute: AppRoutes.osHome, classId:'c1');
    final appearance = TeacherAppearanceController()..setBackground('boxes');
    final router = GoRouter(initialLocation: '${AppRoutes.osTeach}?tool=activities', routes: [
      GoRoute(path: AppRoutes.osTeach, builder: (_,state) => GradeFlowOSShell(
        teachMode:true, child: TeachSurface(openActivities:state.uri.queryParameters['tool']=='activities'))),
      GoRoute(path: AppRoutes.osHome, builder: (_,__) => const Scaffold(body:Text('Presenter Home landing'))),
    ]);
    addTearDown(() {router.dispose(); controller.dispose(); auth.dispose(); appearance.dispose();});
    await tester.pumpWidget(_appHarness(router:router, controller:controller, auth:auth,
      appearance:appearance, classService:_PresenterTestClassService([_sampleClass('c1',user.userId)])));
    await tester.pumpAndSettle();
    expect(find.text('Activities Centre'), findsOneWidget);
    expect(find.byKey(const ValueKey('teach-workspace-wallpaper')), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('teach-compact-toolbar'))).height,48);
    expect(tester.getBottomRight(find.byKey(const ValueKey('activities-background'))).dy,lessThanOrEqualTo(720));
    await tester.tap(find.byKey(const ValueKey('teach-tool-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('teach-menu-timer')));
    await tester.pumpAndSettle();
    expect(find.text('Classroom timer'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('teach-tool-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('teach-menu-groups')));
    await tester.pumpAndSettle();
    expect(find.text('Activities Centre'), findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.tap(find.byKey(const ValueKey('teach-toolbar-home-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Presenter Home landing'),findsOneWidget);
    expect(controller.presenterMode,isTrue);
  });

}
