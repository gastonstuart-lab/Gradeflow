import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/gradeflow_os_shell.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_dock.dart';
import 'package:gradeflow/os/os_quick_navigator.dart';
import 'package:gradeflow/os/os_quick_navigator_state.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/communication_service.dart';
import 'package:gradeflow/services/global_system_shell_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestSignedInAuth extends AuthService {
  _TestSignedInAuth(this.user);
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

Widget _shellHarness(
  Widget child, {
  GradeFlowOSController? controller,
  AuthService? auth,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthService>.value(value: auth ?? AuthService()),
      ChangeNotifierProvider<ClassService>(create: (_) => ClassService()),
      ChangeNotifierProvider<StudentService>(create: (_) => StudentService()),
      ChangeNotifierProvider<CommunicationService>(
        create: (_) => CommunicationService(),
      ),
      ChangeNotifierProvider<GlobalSystemShellController>(
        create: (_) => GlobalSystemShellController(),
      ),
      ChangeNotifierProvider<GradeFlowOSController>.value(
        value: controller ?? GradeFlowOSController(),
      ),
      ChangeNotifierProvider<ThemeModeNotifier>(
        create: (_) => ThemeModeNotifier(),
      ),
    ],
    child: MaterialApp(
      theme: ThemeData.light(useMaterial3: true),
      home: child,
    ),
  );
}

void main() {
  group('QuickNavigatorPreferences & canonical registry', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('canonical registry includes Knowledge Hub and excludes legacy/stubs',
        () {
      final ids = QuickNavigatorRegistry.all.map((d) => d.id).toSet();
      final labels = QuickNavigatorRegistry.all.map((d) => d.label).toSet();
      final routes =
          QuickNavigatorRegistry.all.map((d) => d.route).whereType<String>();

      expect(ids, contains(QuickNavigatorId.knowledgeHub));
      expect(ids, isNot(contains(QuickNavigatorId.teach)));
      expect(routes, contains(AppRoutes.osInbox));
      expect(routes.any((r) => r.startsWith('${AppRoutes.classDetail}/')),
          isFalse);
      expect(routes, isNot(contains(AppRoutes.admin)));
      expect(labels, isNot(contains('Teach stage')));
      expect(labels, isNot(contains('Files')));
      expect(labels, isNot(contains('Reports')));
      expect(labels, isNot(contains('Settings')));
    });

    test('sanitizes unknown IDs, toggles favourites, reorders within bounds',
        () {
      final dirty = QuickNavigatorPreferences(
        order: const [
          'ghost',
          QuickNavigatorId.teach,
          QuickNavigatorId.planner,
          QuickNavigatorId.home,
        ],
        favourites: const {
          'ghost',
          QuickNavigatorId.teach,
          QuickNavigatorId.gradebook,
        },
        pinned: true,
      ).sanitized();

      expect(dirty.order, isNot(contains(QuickNavigatorId.teach)));
      expect(dirty.favourites, isNot(contains(QuickNavigatorId.teach)));

      expect(dirty.order.first, QuickNavigatorId.planner);
      expect(dirty.order[1], QuickNavigatorId.home);
      expect(dirty.order, hasLength(QuickNavigatorRegistry.all.length));
      expect(dirty.favourites, {QuickNavigatorId.gradebook});

      final toggled = dirty.toggleFavourite(QuickNavigatorId.home);
      expect(
        toggled.favourites,
        {QuickNavigatorId.gradebook, QuickNavigatorId.home},
      );
      final untoggled = toggled.toggleFavourite(QuickNavigatorId.home);
      expect(untoggled.favourites, {QuickNavigatorId.gradebook});

      // Moving first item up or last item down is a no-op; moving up swaps cleanly.
      final clampedUp = dirty.moveItem(QuickNavigatorId.planner, -1);
      expect(clampedUp.order, dirty.order);
      final movedUp = dirty.moveItem(QuickNavigatorId.home, -1);
      expect(movedUp.order.first, QuickNavigatorId.home);
      expect(movedUp.order[1], QuickNavigatorId.planner);
    });

    test('preferences persist isolated per user account', () async {
      const store = QuickNavigatorPreferencesStore();
      final userAPrefs = QuickNavigatorPreferences.defaults()
          .toggleFavourite(QuickNavigatorId.planner)
          .setPinned(true);
      final userBPrefs = QuickNavigatorPreferences.defaults()
          .toggleFavourite(QuickNavigatorId.knowledgeHub)
          .moveItem(QuickNavigatorId.knowledgeHub, -2);

      await store.saveForUser('teacher-a', userAPrefs);
      await store.saveForUser('teacher-b', userBPrefs);

      final loadedA = await store.loadForUser('teacher-a');
      final loadedB = await store.loadForUser('teacher-b');
      final loadedAnon = await store.loadForUser(null);

      expect(loadedA.favourites, {QuickNavigatorId.planner});
      expect(loadedA.pinned, isTrue);
      expect(loadedB.favourites, {QuickNavigatorId.knowledgeHub});
      expect(loadedB.pinned, isFalse);
      expect(loadedAnon.favourites, isEmpty);
      expect(loadedAnon.pinned, isFalse);
    });
  });

  group('GradeFlowOSShell Phase 1 Quick Navigator UI', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets(
        'overlay default preserves exact Home rect and interactive desktop child taps',
        (tester) async {
      final controller = GradeFlowOSController();
      addTearDown(controller.dispose);
      const bodyKey = ValueKey('quick-nav-home-body');
      var taps = 0;

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_shellHarness(
        GradeFlowOSShell(
          child: Scaffold(
            key: bodyKey,
            body: Center(
              child: FilledButton(
                onPressed: () => taps++,
                child: const Text('Tap center'),
              ),
            ),
          ),
        ),
        controller: controller,
      ));
      await tester.pump();

      final rectDesktop = tester.getRect(find.byKey(bodyKey));
      expect(rectDesktop.left, closeTo(0, 0.5));
      expect(rectDesktop.bottom, closeTo(900, 0.5));
      expect(find.byKey(const ValueKey('quick-nav-edge-trigger')),
          findsOneWidget);

      await tester.tap(find.text('Tap center'));
      await tester.pump();
      expect(taps, 1);

      tester.view.physicalSize = const Size(681, 468);
      await tester.pump();
      final rectCompact = tester.getRect(find.byKey(bodyKey));
      expect(rectCompact.left, closeTo(0, 0.5));
      expect(rectCompact.bottom,
          lessThanOrEqualTo(tester.getRect(find.byType(OSDock)).top + 0.5));
    });

    testWidgets(
        'opens via edge handle and Alt+N, closes via Escape and scrim, stays mutually exclusive',
        (tester) async {
      final controller = GradeFlowOSController();
      addTearDown(controller.dispose);

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_shellHarness(
        GradeFlowOSShell(child: const Scaffold(body: SizedBox.expand())),
        controller: controller,
      ));
      await tester.pump();

      expect(controller.navigatorOpen, isFalse);

      // Edge trigger tap opens rail
      await tester.tap(find.byKey(const ValueKey('quick-nav-edge-trigger')));
      await tester.pumpAndSettle();
      expect(controller.navigatorOpen, isTrue);

      // Escape closes rail
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.navigatorOpen, isFalse);

      // Alt+N opens rail
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(controller.navigatorOpen, isTrue);

      // Launcher closes navigator (single overlay rule)
      controller.openLauncher();
      await tester.pumpAndSettle();
      expect(controller.launcherOpen, isTrue);
      expect(controller.navigatorOpen, isFalse);

      // Opening navigator closes launcher, and scrim closes navigator
      controller.openNavigator();
      await tester.pumpAndSettle();
      expect(controller.launcherOpen, isFalse);
      expect(controller.navigatorOpen, isTrue);

      await tester.tap(find.byKey(const ValueKey('quick-nav-scrim')));
      await tester.pumpAndSettle();
      expect(controller.navigatorOpen, isFalse);
    });

    testWidgets(
        'pin shifts desktop body cleanly and collapses back to overlay on narrow screens',
        (tester) async {
      final controller = GradeFlowOSController();
      addTearDown(controller.dispose);
      const bodyKey = ValueKey('pin-layout-body');

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_shellHarness(
        GradeFlowOSShell(child: const Scaffold(key: bodyKey, body: SizedBox())),
        controller: controller,
      ));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('quick-nav-edge-trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-nav-pin-btn')));
      await tester.pumpAndSettle();

      expect(controller.navigatorPinned, isTrue);
      expect(tester.getRect(find.byKey(bodyKey)).left,
          closeTo(kQuickNavigatorWidth, 0.5));
      expect(tester.getRect(find.byType(OSDock)).left,
          greaterThanOrEqualTo(kQuickNavigatorWidth));

      // Shrink below pin breakpoint -> body returns full width cleanly as overlay
      tester.view.physicalSize = const Size(820, 760);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(bodyKey)).left, closeTo(0, 0.5));
      expect(find.byKey(const ValueKey('quick-nav-edge-trigger')),
          findsOneWidget);
    });

    testWidgets(
        'favourites & reorder controls persist per user across shell rebuilds',
        (tester) async {
      final user = User(
        userId: 'teacher-nav-1',
        email: 'nav@example.invalid',
        fullName: 'Navigator Teacher',
        createdAt: DateTime(2026, 9, 1),
        updatedAt: DateTime(2026, 9, 1),
      );
      final auth = _TestSignedInAuth(user);
      addTearDown(auth.dispose);

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ctrl1 = GradeFlowOSController();
      addTearDown(ctrl1.dispose);
      await tester.pumpWidget(_shellHarness(
        GradeFlowOSShell(child: const Scaffold(body: SizedBox())),
        controller: ctrl1,
        auth: auth,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('quick-nav-edge-trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-nav-edit-btn')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(ValueKey('quick-nav-fav-${QuickNavigatorId.knowledgeHub}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey('quick-nav-up-${QuickNavigatorId.planner}')),
      );
      await tester.pumpAndSettle();

      // Dispose first shell tree cleanly before mounting fresh controller under same account
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      final ctrl2 = GradeFlowOSController();
      addTearDown(ctrl2.dispose);
      await tester.pumpWidget(_shellHarness(
        GradeFlowOSShell(
          key: const ValueKey('rebuilt-shell'),
          child: const Scaffold(body: SizedBox()),
        ),
        controller: ctrl2,
        auth: auth,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('quick-nav-edge-trigger')));
      await tester.pumpAndSettle();

      expect(find.text('FAVOURITES'), findsOneWidget);
      final saved =
          await const QuickNavigatorPreferencesStore().loadForUser(user.userId);
      expect(saved.favourites, {QuickNavigatorId.knowledgeHub});
      expect(saved.order.first, QuickNavigatorId.planner);
    });

    test('teachMode filters hideInTeachMode destinations like Communication',
        () {
      final prefs = QuickNavigatorPreferences.defaults();
      final visibleTeach = prefs.orderedDestinations(teachMode: true);
      final visibleNormal = prefs.orderedDestinations(teachMode: false);

      expect(visibleNormal.any((d) => d.id == QuickNavigatorId.communication),
          isTrue);
      expect(visibleTeach.any((d) => d.id == QuickNavigatorId.communication),
          isFalse);
    });
  });
}
