import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/home/teacher_home_presentation.dart';
import 'package:gradeflow/os/gradeflow_os_shell.dart';
import 'package:gradeflow/os/surfaces/class_directory_surface.dart';
import 'package:gradeflow/os/surfaces/classroom_presentation_view.dart';
import 'package:gradeflow/os/surfaces/classroom_surface.dart';
import 'package:gradeflow/os/surfaces/equipment_surface.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_idle_screen.dart';
import 'package:gradeflow/os/surfaces/home_surface.dart';
import 'package:gradeflow/os/surfaces/planner_surface.dart';
import 'package:gradeflow/os/surfaces/teach_surface.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/screens/native_gradebook_screen.dart';
import 'package:gradeflow/screens/school_data_inbox_screen.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/communication_service.dart';
import 'package:gradeflow/services/equipment_service.dart';
import 'package:gradeflow/services/global_system_shell_service.dart';
import 'package:gradeflow/services/grade_item_service.dart';
import 'package:gradeflow/services/seating_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
import 'package:gradeflow/theme.dart';
import 'package:gradeflow/widgets/teacher_appearance_overlay.dart';
import 'package:gradeflow/widgets/teacher_appearance_studio.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryAppearanceCloudStore implements UserAppearanceCloudStore {
  final Map<String, Map<String, dynamic>> docs = {};

  @override
  Future<Map<String, dynamic>?> load(String userId) async {
    final hit = docs[userId];
    return hit == null ? null : Map<String, dynamic>.from(hit);
  }

  @override
  Future<void> save(String userId, Map<String, dynamic> payload) async {
    docs[userId] = Map<String, dynamic>.from(payload);
  }
}

class _FakeTeacherAuth extends AuthService {
  User? _teacher;

  @override
  bool get isAuthenticated => _teacher != null;

  @override
  User? get currentUser => _teacher;

  void signInAs(String uid, String name) {
    final now = DateTime(2026, 12, 8, 9, 0);
    _teacher = User(
      userId: uid,
      email: '$uid@school.edu.tw',
      fullName: name,
      createdAt: now,
      updatedAt: now,
    );
    notifyListeners();
  }

  void signOutLocal() {
    _teacher = null;
    notifyListeners();
  }
}

Uint8List _samplePngBytes() {
  return Uint8List.fromList(base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  ));
}

Future<void> _flushAsync() async {
  await Future<void>.delayed(const Duration(milliseconds: 30));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 3 Settings > Appearance, custom media & cloud sync', () {
    test('rejects oversized or non-image custom uploads and accepts valid PNG',
        () async {
      final cloud = _InMemoryAppearanceCloudStore();
      final controller = TeacherAppearanceController(cloudStore: cloud);
      await _flushAsync();

      expect(
        () => controller.setCustomBackgroundBytes(
          Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(controller.hasCustomImage, isFalse);

      final bigPng =
          Uint8List(TeacherAppearanceController.maxCustomImageBytes + 1);
      bigPng.setAll(0, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      expect(
        () => controller.setCustomBackgroundBytes(bigPng),
        throwsA(isA<FormatException>()),
      );
      expect(controller.hasCustomImage, isFalse);

      final validPng = _samplePngBytes();
      controller.setCustomBackgroundBytes(validPng);
      await _flushAsync();

      expect(controller.hasCustomImage, isTrue);
      expect(controller.background, 'custom');
      expect(controller.enabled, isTrue);

      controller.setImageFraming(
        alignmentX: -0.5,
        alignmentY: 0.4,
        zoom: 1.45,
      );
      controller.setImageBlur(8);
      controller.setOverlayOpacity(0.55);
      controller.setContrastProtection(false);
      controller.setReducedMotion(true);

      expect(controller.imageAlignmentX, closeTo(-0.5, 0.001));
      expect(controller.imageAlignmentY, closeTo(0.4, 0.001));
      expect(controller.imageZoom, closeTo(1.45, 0.001));
      expect(controller.imageBlur, closeTo(8.0, 0.001));
      expect(controller.overlayOpacity, closeTo(0.55, 0.001));
      expect(controller.contrastProtection, isFalse);
      expect(controller.reducedMotion, isTrue);

      controller.clearCustomBackground();
      await _flushAsync();
      expect(controller.hasCustomImage, isFalse);
      expect(controller.background, isNot('custom'));
      controller.dispose();
    });

    test(
        'cloud sync propagates appearance and screensaver across two browsers for same user and isolates other users',
        () async {
      final cloud = _InMemoryAppearanceCloudStore();
      final authA1 = _FakeTeacherAuth()..signInAs('teacher-alpha', 'Alpha');
      final deviceA = TeacherAppearanceController(cloudStore: cloud);
      deviceA.syncAuth(authA1);
      await _flushAsync();

      deviceA.setCustomBackgroundBytes(_samplePngBytes());
      deviceA.setHomeHeroImageBytes(_samplePngBytes());
      deviceA.setImageFraming(alignmentX: 0.25, alignmentY: -0.35, zoom: 1.3);
      deviceA.setImageBlur(6);
      deviceA.setOverlayOpacity(0.5);
      deviceA.setReducedMotion(true);
      deviceA.setScreensaver(
        enabled: true,
        delayMinutes: 5,
        style: 'Ocean',
        showClock: false,
        showDate: false,
        message: 'Quiet Exam Setup',
        speed: 1.4,
      );
      await _flushAsync();

      expect(cloud.docs['teacher-alpha'], isNotNull);

      // Simulate second browser / Surface Pro with fresh local storage signing into same UID.
      SharedPreferences.setMockInitialValues({});
      final authA2 = _FakeTeacherAuth()..signInAs('teacher-alpha', 'Alpha');
      final deviceB = TeacherAppearanceController(cloudStore: cloud);
      deviceB.syncAuth(authA2);
      await _flushAsync();
      await deviceB.reloadForCurrentUser();

      expect(deviceB.hasCustomImage, isTrue);
      expect(deviceB.background, 'custom');
      expect(deviceB.hasHomeHeroImage, isTrue);
      expect(deviceB.homeHeroStyle, 'custom');
      expect(deviceB.imageAlignmentX, closeTo(0.25, 0.001));
      expect(deviceB.imageAlignmentY, closeTo(-0.35, 0.001));
      expect(deviceB.imageZoom, closeTo(1.3, 0.001));
      expect(deviceB.imageBlur, closeTo(6, 0.001));
      expect(deviceB.overlayOpacity, closeTo(0.5, 0.001));
      expect(deviceB.reducedMotion, isTrue);
      expect(deviceB.screensaverDelayMinutes, 5);
      expect(deviceB.screensaverStyle, 'Ocean');
      expect(deviceB.screensaverShowClock, isFalse);
      expect(deviceB.screensaverShowDate, isFalse);
      expect(deviceB.screensaverMessage, 'Quiet Exam Setup');

      // Separate user remains isolated with clean defaults.
      final authBeta = _FakeTeacherAuth()..signInAs('teacher-beta', 'Beta');
      deviceB.syncAuth(authBeta);
      await _flushAsync();
      expect(deviceB.hasCustomImage, isFalse);
      expect(deviceB.background, 'minimal');
      expect(deviceB.reducedMotion, isFalse);
      expect(deviceB.hasHomeHeroImage, isFalse);
      expect(deviceB.screensaverDelayMinutes, 3);
      expect(deviceB.screensaverStyle, 'Aurora');

      // Reset works cleanly on signed-in account.
      deviceB.syncAuth(authA2);
      await _flushAsync();
      expect(deviceB.hasCustomImage, isTrue);
      deviceB.reset();
      await _flushAsync();
      expect(deviceB.hasCustomImage, isFalse);
      expect(deviceB.background, 'minimal');
      expect(deviceB.screensaverDelayMinutes, 3);

      authA1.dispose();
      authA2.dispose();
      authBeta.dispose();
      deviceA.dispose();
      deviceB.dispose();
    });

    testWidgets(
        'TeacherAppearanceOverlay renders custom framing and suppresses visuals in presenterMode',
        (tester) async {
      final cloud = _InMemoryAppearanceCloudStore();
      final controller = TeacherAppearanceController(cloudStore: cloud);
      await tester.pump();
      controller.setCustomBackgroundBytes(_samplePngBytes());
      controller.setImageBlur(6);
      controller.setContrastProtection(true);
      controller.setReducedMotion(true);

      final pointer = ValueNotifier<Offset?>(null);
      addTearDown(pointer.dispose);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<TeacherAppearanceController>.value(
          value: controller,
          child: MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  TeacherAppearanceOverlay(
                    pointer: pointer,
                    presenterMode: false,
                  ),
                  const Center(child: Text('Workspace Body')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(Image), findsOneWidget);
      expect(find.byType(ImageFiltered), findsOneWidget);
      expect(find.text('Workspace Body'), findsOneWidget);

      await tester.pumpWidget(
        ChangeNotifierProvider<TeacherAppearanceController>.value(
          value: controller,
          child: MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  TeacherAppearanceOverlay(
                    pointer: pointer,
                    presenterMode: true,
                  ),
                  const Center(child: Text('Presenter Body')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsNothing);
      expect(find.text('Presenter Body'), findsOneWidget);
    });

    testWidgets(
        'TeacherSettingsAppearancePanel updates presets, reduced motion, connected screensaver & reset',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final cloud = _InMemoryAppearanceCloudStore();
      final auth = _FakeTeacherAuth()..signInAs('teacher-panel', 'Panel');
      final themeNotifier = ThemeModeNotifier();
      final appearance = TeacherAppearanceController(cloudStore: cloud);
      appearance.syncAuth(auth);
      await tester.pump();
      final os = GradeFlowOSController();
      addTearDown(() {
        auth.dispose();
        themeNotifier.dispose();
        appearance.dispose();
        os.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<ThemeModeNotifier>.value(
                value: themeNotifier),
            ChangeNotifierProvider<TeacherAppearanceController>.value(
                value: appearance),
            ChangeNotifierProvider<GradeFlowOSController>.value(value: os),
          ],
          child: MaterialApp(
            theme: darkTheme,
            home: const Scaffold(
              body: TeacherSettingsAppearancePanel(embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('appearance-tab-Wallpaper')));
      await tester.pumpAndSettle();
      final targetSky = find.text('Soft sky');
      await tester.scrollUntilVisible(targetSky, 160, scrollable: find.byType(Scrollable).first);
      await Scrollable.ensureVisible(
        tester.element(targetSky),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(targetSky);
      await tester.pumpAndSettle();
      expect(appearance.background, 'minimal');
      await tester.tap(find.byKey(const ValueKey('teacher-appearance-done')));
      await tester.pumpAndSettle();
      expect(appearance.background, 'sky');
      expect(appearance.enabled, isTrue);

      await tester.tap(find.byKey(const ValueKey('appearance-tab-Display')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-reduced-motion-switch')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(
            find.byKey(const ValueKey('settings-reduced-motion-switch'))),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('settings-reduced-motion-switch')));
      await tester.pumpAndSettle();
      expect(appearance.reducedMotion, isFalse);
      await tester.tap(find.byKey(const ValueKey('teacher-appearance-done')));
      await tester.pumpAndSettle();
      expect(appearance.reducedMotion, isTrue);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-reset-appearance-btn')),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(
            find.byKey(const ValueKey('settings-reset-appearance-btn'))),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('settings-reset-appearance-btn')));
      await tester.pumpAndSettle();
      expect(appearance.background, 'sky');
      await tester.tap(find.byKey(const ValueKey('teacher-appearance-done')));
      await tester.pumpAndSettle();

      expect(appearance.background, 'minimal');
      expect(appearance.reducedMotion, isFalse);
      expect(appearance.enabled, isTrue);

      // Cancel pending idle timer triggered by reset() before post-test invariant check.
      os.setIdleTimeout(0);
    });

    test(
        'Screensaver respects preferences and never activates while teaching or paused',
        () {
      final os = GradeFlowOSController(startDefaultIdleTimerInTests: false);
      addTearDown(os.dispose);

      expect(os.idleTimeoutMinutes, 3);
      expect(os.idleActive, isFalse);

      os.setSurface(OSSurface.teach);
      os.syncScreensaverFromAppearance(enabled: true, delayMinutes: 3);
      expect(os.idleActive, isFalse);

      os.setSurface(OSSurface.home);
      os.setTeachingActivityPaused(true);
      expect(os.teachingActivityPaused, isTrue);
      expect(os.idleActive, isFalse);
      os.setTeachingActivityPaused(false);

      os.syncScreensaverFromAppearance(enabled: false, delayMinutes: 3);
      expect(os.idleTimeoutMinutes, 0);

      os.syncScreensaverFromAppearance(enabled: true, delayMinutes: 5);
      expect(os.idleTimeoutMinutes, 5);
    });

    testWidgets(
        '3-minute default screensaver triggers on idle Home and stays suppressed in Presenter Mode',
        (tester) async {
      final os = GradeFlowOSController(startDefaultIdleTimerInTests: true);
      addTearDown(os.dispose);

      os.setSurface(OSSurface.home);
      expect(os.idleTimeoutMinutes, 3);
      expect(os.idleActive, isFalse);

      await tester.pump(const Duration(minutes: 2, seconds: 59));
      expect(os.idleActive, isFalse);

      await tester.pump(const Duration(seconds: 2));
      expect(os.idleActive, isTrue);

      os.dismissIdle();
      expect(os.idleActive, isFalse);

      os.enterPresenterMode(returnRoute: '/os/home');
      await tester.pump(const Duration(minutes: 4));
      expect(os.idleActive, isFalse);
    });

    testWidgets(
        'TeachSurface defaults to Timer instead of auto-opening legacy Whiteboard, and Home Presenter View shows clean projector shell',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final auth = _FakeTeacherAuth()..signInAs('teacher-pres', 'Presenter');
      final themeNotifier = ThemeModeNotifier();
      final classService = ClassService();
      await classService.addClass(
        Class(
          classId: 'cls-p3',
          className: 'J2 Science',
          subject: 'Science',
          schoolYear: '2026',
          term: 'Cycle 1',
          teacherId: 'teacher-pres',
          createdAt: DateTime(2026, 9, 1),
          updatedAt: DateTime(2026, 9, 1),
        ),
      );
      final commService = CommunicationService();
      final os = GradeFlowOSController();
      os.enterPresenterMode(returnRoute: '/os/home');

      addTearDown(() {
        auth.dispose();
        themeNotifier.dispose();
        classService.dispose();
        commService.dispose();
        os.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<ThemeModeNotifier>.value(
                value: themeNotifier),
            ChangeNotifierProvider<ClassService>.value(value: classService),
            ChangeNotifierProvider<CommunicationService>.value(
                value: commService),
            ChangeNotifierProvider<GradeFlowOSController>.value(value: os),
            ChangeNotifierProvider<GradeItemService>(
                create: (_) => GradeItemService()),
            ChangeNotifierProvider<GlobalSystemShellController>(
                create: (_) => GlobalSystemShellController()),
          ],
          child: MaterialApp(
            theme: darkTheme,
            home: const Scaffold(body: HomeSurface()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('home-presenter-exit-btn')),
          findsOneWidget);
      expect(find.text('Exit presenter'), findsOneWidget);
      expect(find.text('Your week'), findsNothing);

      // TeachSurface opens Timer by default when a class is active (no embedded WhiteboardScreen).
      os.enterPresenterMode(returnRoute: '/os/home', classId: 'cls-p3');
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<ClassService>.value(value: classService),
            ChangeNotifierProvider<StudentService>(
                create: (_) => StudentService()),
            ChangeNotifierProvider<GradeFlowOSController>.value(value: os),
          ],
          child: MaterialApp(
            theme: darkTheme,
            home: const Scaffold(body: TeachSurface()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ClassroomTimer), findsOneWidget);
    });

    testWidgets(
        'TeachSurface renders Timer without a selected class and without toolbar overlap or clipping',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final auth = _FakeTeacherAuth()..signInAs('teacher-noclass', 'Teacher');
      final os = GradeFlowOSController();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<ClassService>(create: (_) => ClassService()),
            ChangeNotifierProvider<StudentService>(
                create: (_) => StudentService()),
            ChangeNotifierProvider<GradeFlowOSController>.value(value: os),
          ],
          child: MaterialApp(
            theme: darkTheme,
            home: const Scaffold(body: TeachSurface()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ClassroomTimer), findsOneWidget);
      expect(find.text('No class selected'), findsNothing);
      final timerRect = tester.getRect(find.byType(ClassroomTimer));
      expect(timerRect.top, greaterThanOrEqualTo(52));
      expect(timerRect.bottom, lessThanOrEqualTo(640));
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('Groups'));
      await tester.tap(find.text('Groups'));
      await tester.pumpAndSettle();
      expect(find.text('No class selected'), findsOneWidget);

      await tester.ensureVisible(find.text('Timer'));
      await tester.tap(find.text('Timer'));
      await tester.pumpAndSettle();
      expect(find.byType(ClassroomTimer), findsOneWidget);
      expect(find.text('No class selected'), findsNothing);
    });

    testWidgets(
        'OSIdleScreen renders custom screensaver background, shows Settings button, and suppresses photo in presenter mode',
        (tester) async {
      final auth = _FakeTeacherAuth()..signInAs('teacher-saver', 'Saver');
      final appearance = TeacherAppearanceController();
      appearance.syncAuth(auth);
      await tester.pump();
      appearance.setScreensaverBackgroundBytes(_samplePngBytes());
      expect(appearance.screensaverStyle, 'Custom photo');
      expect(appearance.hasCustomScreensaverImage, isTrue);

      final os = GradeFlowOSController();
      addTearDown(() {
        auth.dispose();
        appearance.dispose();
        os.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<TeacherAppearanceController>.value(
                value: appearance),
            ChangeNotifierProvider<GradeFlowOSController>.value(value: os),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: OSIdleScreen(
                preferences: const ScreensaverPreferences(
                  style: 'Custom photo',
                  clock: true,
                  date: false,
                  message: 'Break time',
                ),
                onDismiss: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
          find.byKey(const ValueKey('idle-screensaver-settings-btn')),
          findsOneWidget);
      expect(find.byType(Image), findsOneWidget);

      os.enterPresenterMode(returnRoute: '/os/home');
      await tester.pump();
      expect(find.byType(Image), findsNothing);
    });

    testWidgets(
        'TeacherHomePresentation omits milky 0.78 tint veil when custom photo is selected so Home matches Planner clarity',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final appearance = TeacherAppearanceController();
      appearance.setCustomBackgroundBytes(_samplePngBytes());
      addTearDown(appearance.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<TeacherAppearanceController>.value(
          value: appearance,
          child: MaterialApp(
            theme: lightTheme,
            home: Scaffold(
              body: TeacherHomePresentation(
                teacherName: 'Alice',
                now: DateTime(2026, 12, 8, 9),
                header: const SizedBox(height: 56),
                classCard: const SizedBox(height: 180),
                teachingDay: const SizedBox(height: 120),
                shortcuts: const SizedBox(height: 120),
                calendar: (_) => const SizedBox(height: 120),
                reminders: (_) => const SizedBox(height: 120),
                footer: const SizedBox(height: 24),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final box = tester.widget<DecoratedBox>(find.byType(DecoratedBox).first);
      final decoration = box.decoration as BoxDecoration;
      final gradient = decoration.gradient! as LinearGradient;
      expect(gradient.colors, everyElement(Colors.transparent));
    });

    testWidgets(
        'Unified workspace wallpaper exposes backdrop across Home, Planner, Classroom, Classes, Gradebook, Knowledge Hub & demo Equipment while Present/Minimal stay neutral',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final auth = _FakeTeacherAuth()..signInAs('teacher-wp', 'Wallpaper');
      final classService = ClassService();
      await classService.addClass(
        Class(
          classId: 'cls-wp',
          className: 'J2 Science',
          subject: 'Science',
          schoolYear: '2026',
          term: 'Cycle 1',
          teacherId: 'teacher-wp',
          createdAt: DateTime(2026, 9, 1),
          updatedAt: DateTime(2026, 9, 1),
        ),
      );
      final studentService = StudentService();
      final seatingService = SeatingService();
      await seatingService.loadLayouts('cls-wp', studentCount: 4);
      final appearance = TeacherAppearanceController()
        ..setCustomBackgroundBytes(_samplePngBytes());
      final os = GradeFlowOSController()
        ..setSurface(OSSurface.classWorkspace, classId: 'cls-wp');
      final commService = CommunicationService();
      final gradeItemService = GradeItemService();
      final equipmentService = EquipmentService();
      final shellController = GlobalSystemShellController();
      final themeNotifier = ThemeModeNotifier();

      addTearDown(() {
        auth.dispose();
        classService.dispose();
        studentService.dispose();
        seatingService.dispose();
        appearance.dispose();
        os.dispose();
        commService.dispose();
        gradeItemService.dispose();
        equipmentService.dispose();
        shellController.dispose();
        themeNotifier.dispose();
      });

      Widget wrapInShell(Widget child) => MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthService>.value(value: auth),
              ChangeNotifierProvider<ClassService>.value(value: classService),
              ChangeNotifierProvider<StudentService>.value(
                  value: studentService),
              ChangeNotifierProvider<SeatingService>.value(
                  value: seatingService),
              ChangeNotifierProvider<TeacherAppearanceController>.value(
                  value: appearance),
              ChangeNotifierProvider<GradeFlowOSController>.value(value: os),
              ChangeNotifierProvider<CommunicationService>.value(
                  value: commService),
              ChangeNotifierProvider<GradeItemService>.value(
                  value: gradeItemService),
              ChangeNotifierProvider<EquipmentService>.value(
                  value: equipmentService),
              ChangeNotifierProvider<GlobalSystemShellController>.value(
                  value: shellController),
              ChangeNotifierProvider<ThemeModeNotifier>.value(
                  value: themeNotifier),
            ],
            child: MaterialApp(
              theme: darkTheme,
              home: GradeFlowOSShell(child: child),
            ),
          );

      for (final surface in <Widget>[
        const HomeSurface(),
        const PlannerSurface(),
        ClassDirectoryDashboard(
          classes: classService.classes,
          loading: false,
          onRefresh: () {},
          onHome: () {},
          onImport: () {},
          onClassroom: (_) {},
          onGradebook: (_) {},
          onStudents: (_) {},
        ),
        const ClassroomSurface(
            classId: 'cls-wp', plannerV2: true, cleanCanvas: true),
        const NativeGradebookScreen(classId: 'cls-wp'),
        const SchoolDataInboxScreen(),
        const EquipmentSurface(allowPreviewForTest: true),
      ]) {
        await tester.pumpWidget(wrapInShell(surface));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));

        expect(
          find.descendant(
            of: find.byType(TeacherAppearanceOverlay),
            matching: find.byType(Image),
          ),
          findsOneWidget,
          reason: '${surface.runtimeType} should render shell wallpaper',
        );
        final pageScaffold = tester
            .widgetList<Scaffold>(find.byType(Scaffold))
            .last;
        expect(
          pageScaffold.backgroundColor,
          Colors.transparent,
          reason:
              '${surface.runtimeType} should use transparent Scaffold so wallpaper shows outside content',
        );
      }

      // Disabled / minimal appearance restores opaque fallback surface background cleanly.
      appearance.setBackground('minimal');
      await tester.pumpWidget(wrapInShell(const SchoolDataInboxScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      os.setIdleTimeout(0);
      expect(
        tester.widgetList<Scaffold>(find.byType(Scaffold)).last.backgroundColor,
        isNot(Colors.transparent),
      );
      expect(
        find.descendant(
          of: find.byType(TeacherAppearanceOverlay),
          matching: find.byType(Image),
        ),
        findsNothing,
      );
    });
  });
}
