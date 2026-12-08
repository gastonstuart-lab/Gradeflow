import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/communication/communication_centre_view.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/components/planner/planner_teaching_workspace.dart';
import 'package:gradeflow/components/seating/seating_canvas.dart';
import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/components/tool_first_app_surface.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/seating_layout.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/gradeflow_os_shell.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_dock.dart';
import 'package:gradeflow/os/os_quick_navigator.dart';
import 'package:gradeflow/os/surfaces/classroom_presentation_view.dart';
import 'package:gradeflow/os/surfaces/classroom_surface.dart';
import 'package:gradeflow/os/surfaces/planner_surface.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/repositories/repository_factory.dart';
import 'package:gradeflow/repositories/school_notice_repository.dart';
import 'package:gradeflow/screens/communication_hub_screen.dart';
import 'package:gradeflow/screens/teacher_whiteboard_screen.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/communication_service.dart';
import 'package:gradeflow/services/global_system_shell_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';
import 'package:gradeflow/services/seating_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
import 'package:gradeflow/theme.dart';
import 'package:gradeflow/widgets/teacher_appearance_overlay.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _sampleWallpaperPng() => Uint8List.fromList(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
    ));

class _FakeAuth extends AuthService {
  _FakeAuth(this._user);
  final User _user;

  @override
  bool get isInitialized => true;

  @override
  bool get isLoading => false;

  @override
  bool get isAuthenticated => true;

  @override
  User? get currentUser => _user;
}

class _FakeNoticeRepo implements SchoolNoticeRepository {
  @override
  Future<dynamic> noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RepositoryFactory.useLocal();
  });

  testWidgets(
      'Classroom separates Class tools from Student tools and preserves Present privacy',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final classService = ClassService();
    final studentService = StudentService();
    final seatingService = SeatingService();
    final now = DateTime(2026, 12, 8);
    const classId = 'c-tools';

    await classService.addClass(Class(
      classId: classId,
      className: 'Grade 8 Science',
      subject: 'Science',
      schoolYear: '2026',
      term: 'Fall',
      teacherId: 'teacher-1',
      createdAt: now,
      updatedAt: now,
    ));
    await studentService.addStudent(Student(
      studentId: 's-1',
      chineseName: '林同學',
      englishFirstName: 'Alex',
      englishLastName: 'Lin',
      seatNo: '1',
      classId: classId,
      createdAt: now,
      updatedAt: now,
    ));
    await seatingService.loadRoomSetups();
    await seatingService.loadLayouts(classId, studentCount: 1);
    await seatingService.addTable(
      classId,
      SeatingTableType.singleDesk,
      seatCount: 1,
    );
    final seat = seatingService.activeLayout(classId)!.seats.first;
    await seatingService.assignStudentToSeat(classId, seat.seatId, 's-1');

    final os = GradeFlowOSController();
    addTearDown(os.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>(create: (_) => AuthService()),
          ChangeNotifierProvider<GradeFlowOSController>.value(value: os),
          ChangeNotifierProvider<ClassService>.value(value: classService),
          ChangeNotifierProvider<StudentService>.value(value: studentService),
          ChangeNotifierProvider<SeatingService>.value(value: seatingService),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: ClassroomSurface(
            classId: classId,
            plannerV2: true,
            cleanCanvas: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Header starts closed with "Show tools".
    expect(find.text('Show tools'), findsOneWidget);
    await tester.tap(find.text('Show tools'));
    await tester.pumpAndSettle();
    expect(find.text('Classroom tools'), findsOneWidget);
    expect(find.text('Student tools'), findsNothing);
    expect(find.text('Hide tools'), findsOneWidget);

    // 2. Tap a seat -> Student tools opens + header becomes "Class tools".
    final seatFinder = find
        .byWidgetPredicate((w) => w is SeatWidget && w.student != null)
        .first;
    await tester.tap(seatFinder);
    await tester.pumpAndSettle();
    expect(find.text('Student tools'), findsOneWidget);
    expect(find.text('Class tools'), findsOneWidget);

    // 3. Tap header "Class tools" -> switches directly to Class tools.
    await tester.tap(find.text('Class tools'));
    await tester.pumpAndSettle();
    expect(find.text('Classroom tools'), findsOneWidget);
    expect(find.text('Student tools'), findsNothing);
    expect(find.text('Hide tools'), findsOneWidget);

    // 4. Tap seat again -> switches directly back to Student tools.
    await tester.tap(seatFinder);
    await tester.pumpAndSettle();
    expect(find.text('Student tools'), findsOneWidget);
    expect(find.text('Class tools'), findsOneWidget);

    // 5. Close tools resets selection so next "Show tools" opens Classroom tools.
    await tester.tap(find.byTooltip('Close tools'));
    await tester.pumpAndSettle();
    expect(find.text('Show tools'), findsOneWidget);
    await tester.tap(find.text('Show tools'));
    await tester.pumpAndSettle();
    expect(find.text('Classroom tools'), findsOneWidget);
    expect(find.text('Student tools'), findsNothing);

    // 6. Present stays strictly projector-safe with no tools or student panel.
    await tester.tap(find.text('Present'));
    await tester.pumpAndSettle();
    expect(find.byType(ClassroomPresentationView), findsOneWidget);
    expect(find.text('Student tools'), findsNothing);
    expect(find.text('Classroom tools'), findsNothing);
    expect(find.text('Private participation'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'Communication exposes wallpaper margins and keeps panels opaque in $brightness',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final user = User(
        userId: 't-comm',
        email: 'comm@school.edu.tw',
        fullName: 'Claire Lin',
        schoolName: 'Pilot School',
        createdAt: DateTime(2026, 12, 8),
        updatedAt: DateTime(2026, 12, 8),
      );
      final auth = _FakeAuth(user);
      final appearance = TeacherAppearanceController();
      appearance.setCustomBackgroundBytes(_sampleWallpaperPng());
      final os = GradeFlowOSController();
      final commService = CommunicationService()..syncAuth(auth);
      await commService.load();
      final classService = ClassService();
      final studentService = StudentService();
      final shellController = GlobalSystemShellController();
      final themeMode = ThemeModeNotifier();

      addTearDown(() {
        auth.dispose();
        appearance.dispose();
        os.dispose();
        commService.dispose();
        classService.dispose();
        studentService.dispose();
        shellController.dispose();
        themeMode.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<TeacherAppearanceController>.value(
                value: appearance),
            ChangeNotifierProvider<GradeFlowOSController>.value(value: os),
            ChangeNotifierProvider<CommunicationService>.value(
                value: commService),
            ChangeNotifierProvider<ClassService>.value(value: classService),
            ChangeNotifierProvider<StudentService>.value(value: studentService),
            ChangeNotifierProvider<GlobalSystemShellController>.value(
                value: shellController),
            ChangeNotifierProvider<ThemeModeNotifier>.value(value: themeMode),
            ChangeNotifierProvider<SchoolNoticeService>(
              create: (_) => SchoolNoticeService(
                repository: _FakeNoticeRepo(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: brightness == Brightness.dark ? darkTheme : lightTheme,
            home: GradeFlowOSShell(
              child: const CommunicationHubScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final scaffolds = tester
          .widgetList<Scaffold>(find.descendant(
            of: find.byType(CommunicationHubScreen),
            matching: find.byType(Scaffold),
          ))
          .toList();
      expect(scaffolds, isNotEmpty);
      expect(scaffolds.first.backgroundColor, Colors.transparent);

      // No full-viewport backdrop gradient painted inside CommunicationHubScreen
      // when workspace wallpaper is active (the small segment tab pill uses radius 11).
      final opaqueBackdropInComm = find.descendant(
        of: find.byType(CommunicationHubScreen),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).borderRadius == null &&
              (w.decoration as BoxDecoration).gradient != null,
        ),
      );
      expect(opaqueBackdropInComm, findsNothing);
      expect(find.byType(CommunicationCentreView), findsOneWidget);

      // Inner panels remain opaque.
      final panelContainers = tester.widgetList<Container>(find.descendant(
        of: find.byType(CommSurfacePanel),
        matching: find.byType(Container),
      ));
      expect(
        panelContainers.any((c) {
          final dec = c.decoration;
          return dec is BoxDecoration &&
              dec.color != null &&
              (dec.color!.a * 255).round() == 255;
        }),
        isTrue,
      );

      // Unprovisioned ToolFirstAppSurface also keeps wallpaper visible cleanly.
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<TeacherAppearanceController>.value(
                value: appearance),
            ChangeNotifierProvider<GradeFlowOSController>.value(value: os),
            ChangeNotifierProvider<CommunicationService>.value(
                value: commService),
            ChangeNotifierProvider<ClassService>.value(value: classService),
            ChangeNotifierProvider<StudentService>.value(value: studentService),
            ChangeNotifierProvider<GlobalSystemShellController>.value(
                value: shellController),
            ChangeNotifierProvider<ThemeModeNotifier>.value(value: themeMode),
          ],
          child: MaterialApp(
            theme: brightness == Brightness.dark ? darkTheme : lightTheme,
            home: GradeFlowOSShell(
              child: const CommunicationHubScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ToolFirstAppSurface), findsOneWidget);
      final outerToolScaffold = tester.widget<Scaffold>(find.descendant(
        of: find.byType(ToolFirstAppSurface),
        matching: find.byType(Scaffold),
      ));
      expect(outerToolScaffold.backgroundColor, Colors.transparent);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Planner timetable and TimeSlotTimetable keep opaque contrasting surfaces over wallpaper in $brightness',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final appearance = TeacherAppearanceController();
      appearance.setCustomBackgroundBytes(_sampleWallpaperPng());
      final os = GradeFlowOSController();
      final classes = [
        Class(
          classId: 'c-eep',
          className: 'J1 EEP',
          subject: 'EEP',
          schoolYear: '2026',
          term: 'Fall',
          teacherId: 't-plan',
          createdAt: DateTime(2026, 12, 8),
          updatedAt: DateTime(2026, 12, 8),
        ),
      ];
      final lessons = [
        TimeSlotClass(
          title: 'J1 EEP',
          classId: 'c-eep',
          room: 'Lab 2',
          dayOfWeek: 0,
          startMinutes: 540,
          endMinutes: 630,
        ),
      ];

      addTearDown(() {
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
            theme: brightness == Brightness.dark ? darkTheme : lightTheme,
            home: Stack(
              children: [
                Positioned.fill(
                  child: TeacherAppearanceOverlay(
                    pointer: ValueNotifier<Offset?>(null),
                  ),
                ),
                Positioned.fill(
                  child: Scaffold(
                    backgroundColor: Colors.transparent,
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          PlannerTeachingWorkspace(
                            lessons: lessons,
                            classes: classes,
                            date: DateTime(2026, 12, 7),
                            todayView: false,
                            lunch: const PlannerLunch(720, 780),
                            periods: const [(start: 540, end: 585)],
                            onSelectDate: (_) {},
                            onUpload: () {},
                            onManage: () {},
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            height: 400,
                            child: TimeSlotTimetable(
                              classes: lessons,
                              weekStart: DateTime(2026, 12, 7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final workspaceSurface = tester.widget<Container>(find.byKey(
          const ValueKey('planner-teaching-workspace-surface')));
      final workspaceDecoration =
          workspaceSurface.decoration! as BoxDecoration;
      expect(workspaceDecoration.color!.a, greaterThanOrEqualTo(0.93));

      // Lesson blocks must be 100% opaque (composited over solid surface, never
      // letting vivid wallpaper bleed through the block).
      final blockMaterial = tester.widget<Material>(
          find.byKey(const ValueKey('planner-lesson-0-540')));
      expect(blockMaterial.color, isNotNull);
      expect(blockMaterial.color!.a, closeTo(1.0, 0.001));

      // TimeSlotTimetable outer container & lesson block must also be opaque.
      final slotMaterial = tester
          .widgetList<Material>(find.descendant(
            of: find.byType(TimeSlotTimetable),
            matching: find.byType(Material),
          ))
          .first;
      expect(slotMaterial.color, isNotNull);
      expect(slotMaterial.color!.a, closeTo(1.0, 0.001));

      final slotBlock = tester
          .widgetList<Container>(find.descendant(
            of: find.byType(TimeSlotTimetable),
            matching: find.byType(Container),
          ))
          .firstWhere((c) {
        final d = c.decoration;
        return d is BoxDecoration && d.borderRadius == BorderRadius.circular(6);
      });
      final slotBlockDec = slotBlock.decoration! as BoxDecoration;
      expect(slotBlockDec.color!.a, closeTo(1.0, 0.001));
    });
  }

  testWidgets(
      'PlannerSurface wraps action controls and calendar expansion in contrasting cards under wallpaper',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final user = User(
      userId: 't-planner-surface',
      email: 'planner@school.edu.tw',
      fullName: 'Alex Teacher',
      schoolName: 'Pilot School',
      createdAt: DateTime(2026, 12, 8),
      updatedAt: DateTime(2026, 12, 8),
    );
    final auth = _FakeAuth(user);
    final appearance = TeacherAppearanceController();
    appearance.setCustomBackgroundBytes(_sampleWallpaperPng());
    final os = GradeFlowOSController();
    final classService = ClassService();
    final studentService = StudentService();
    final commService = CommunicationService()..syncAuth(auth);
    final shellService = GlobalSystemShellController();

    addTearDown(() {
      auth.dispose();
      appearance.dispose();
      os.dispose();
      classService.dispose();
      studentService.dispose();
      commService.dispose();
      shellService.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<TeacherAppearanceController>.value(
              value: appearance),
          ChangeNotifierProvider<GradeFlowOSController>.value(value: os),
          ChangeNotifierProvider<ClassService>.value(value: classService),
          ChangeNotifierProvider<StudentService>.value(value: studentService),
          ChangeNotifierProvider<CommunicationService>.value(
              value: commService),
          ChangeNotifierProvider<GlobalSystemShellController>.value(
              value: shellService),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: GradeFlowOSShell(child: const PlannerSurface()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final plannerScaffold = tester.widget<Scaffold>(find.descendant(
      of: find.byType(PlannerSurface),
      matching: find.byType(Scaffold),
    ));
    expect(plannerScaffold.backgroundColor, Colors.transparent);

    final importBtn = find.text('Import calendar');
    expect(importBtn, findsOneWidget);
    final cardAncestor = find.ancestor(
      of: importBtn,
      matching: find.byWidgetPredicate((w) {
        if (w is! Container) return false;
        final d = w.decoration;
        return d is BoxDecoration &&
            d.color != null &&
            d.color!.a >= 0.93 &&
            d.borderRadius == BorderRadius.circular(22);
      }),
    );
    expect(cardAncestor, findsWidgets);
  });

  testWidgets(
      'Whiteboard route integrates inside GradeFlowOSShell with class return and presenter safety',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final user = User(
      userId: 't-wb',
      email: 'wb@school.edu.tw',
      fullName: 'Ms. Whiteboard',
      schoolName: 'Pilot School',
      createdAt: DateTime(2026, 12, 8),
      updatedAt: DateTime(2026, 12, 8),
    );
    final auth = _FakeAuth(user);
    final os = GradeFlowOSController();
    final classService = ClassService();
    await classService.addClass(Class(
      classId: 'c-wb',
      className: 'Grade 9 Physics',
      subject: 'Physics',
      schoolYear: '2026',
      term: 'Fall',
      teacherId: user.userId,
      createdAt: DateTime(2026, 12, 8),
      updatedAt: DateTime(2026, 12, 8),
    ));
    final studentService = StudentService();
    final seatingService = SeatingService();
    final commService = CommunicationService()..syncAuth(auth);
    final shellService = GlobalSystemShellController();
    final appearance = TeacherAppearanceController();
    final themeMode = ThemeModeNotifier();

    final router = AppRouter.router;
    addTearDown(() {
      auth.dispose();
      os.dispose();
      classService.dispose();
      studentService.dispose();
      seatingService.dispose();
      commService.dispose();
      shellService.dispose();
      appearance.dispose();
      themeMode.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<GradeFlowOSController>.value(value: os),
          ChangeNotifierProvider<ClassService>.value(value: classService),
          ChangeNotifierProvider<StudentService>.value(value: studentService),
          ChangeNotifierProvider<SeatingService>.value(value: seatingService),
          ChangeNotifierProvider<CommunicationService>.value(
              value: commService),
          ChangeNotifierProvider<GlobalSystemShellController>.value(
              value: shellService),
          ChangeNotifierProvider<TeacherAppearanceController>.value(
              value: appearance),
          ChangeNotifierProvider<ThemeModeNotifier>.value(value: themeMode),
        ],
        child: MaterialApp.router(
          theme: lightTheme,
          routerConfig: router,
        ),
      ),
    );
    router.go('${AppRoutes.whiteboard}?classId=c-wb');
    await tester.pumpAndSettle();

    expect(find.byType(GradeFlowOSShell), findsOneWidget);
    expect(find.byType(OSDock), findsOneWidget);
    expect(find.byType(OSQuickNavigatorRail), findsOneWidget);
    expect(find.byType(TeacherWhiteboardScreen), findsOneWidget);
    expect(find.text('Whiteboard & PDF Studio · Grade 9 Physics'), findsOneWidget);
    expect(find.text('Back to Grade 9 Physics'), findsOneWidget);

    // Presenter mode hides class-specific back navigation and dock on /whiteboard.
    os.enterPresenterMode(returnRoute: AppRoutes.osClassWorkspace('c-wb'), classId: 'c-wb');
    await tester.pumpAndSettle();
    expect(find.byType(OSDock), findsNothing);
    expect(find.text('Back to Grade 9 Physics'), findsNothing);
    expect(find.text('Whiteboard & PDF Studio'), findsOneWidget);

    // Exit presenter mode and tap Back -> returns cleanly to originating class.
    os.exitPresenterMode();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('whiteboard-back-btn')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path,
        AppRoutes.osClassWorkspace('c-wb'));
  });
}
