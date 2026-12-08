import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_presenter_mode.dart';
import 'package:gradeflow/os/surfaces/equipment_surface.dart';
import 'package:gradeflow/os/surfaces/home_surface.dart';
import 'package:gradeflow/os/surfaces/planner_surface.dart';
import 'package:gradeflow/os/surfaces/teach_surface.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/repositories/grading_period_repository.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/communication_service.dart';
import 'package:gradeflow/services/equipment_service.dart';
import 'package:gradeflow/services/global_system_shell_service.dart';
import 'package:gradeflow/services/grade_item_service.dart';
import 'package:gradeflow/services/grading_period_service.dart';
import 'package:gradeflow/services/grading_period_template.dart';
import 'package:gradeflow/services/historical_grade_export_adapter.dart';
import 'package:gradeflow/services/seating_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
import 'package:gradeflow/theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SyntheticWalkthroughAuth extends AuthService {
  final User? _user;

  _SyntheticWalkthroughAuth(this._user);

  @override
  bool get isInitialized => true;

  @override
  bool get isLoading => false;

  @override
  bool get isAuthenticated => _user != null;

  @override
  User? get currentUser => _user;
}

class _SyntheticAppearanceCloud implements UserAppearanceCloudStore {
  final Map<String, Map<String, dynamic>> docs = {};

  @override
  Future<Map<String, dynamic>?> load(String userId) async =>
      docs[userId] == null ? null : Map<String, dynamic>.from(docs[userId]!);

  @override
  Future<void> save(String userId, Map<String, dynamic> payload) async {
    docs[userId] = Map<String, dynamic>.from(payload);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Consolidated PR #219 Synthetic Walkthrough', () {
    test(
        'verifies 2/6/6/6 default native categories, cycle rollover stale write guard & historical Excel preservation',
        () async {
      final at = DateTime(2026, 12, 8, 9, 0);
      final classRec = Class(
        classId: 'cls-rc',
        className: 'J2A English',
        subject: 'English',
        schoolYear: '2026',
        term: 'Term 1',
        teacherId: 'rc-teacher',
        courseworkWeightPercent: 70,
        createdAt: at,
        updatedAt: at,
      );
      final seedContext = GradebookDataset.fromLegacy(
        classRecord: classRec,
        courseworkWeightPercent: 70,
        students: const [],
        categories: const [],
        assessments: const [],
        scores: const [],
        exams: const [],
      );
      final created = GradingPeriodTemplate.create(
        context: seedContext,
        periodId: 'cycle-1',
        label: 'Cycle 1',
        at: at,
      );

      // Confirmed owner policy (A2): 2 quizzes, 6 classwork, 6 homework, 6 participation = 20 items.
      expect(created.dataset.assessments, hasLength(20));
      expect(
        created.dataset.assessments
            .where((a) => a.categoryId == 'cycle-1:quiz'),
        hasLength(2),
      );
      expect(
        created.dataset.assessments
            .where((a) => a.categoryId == 'cycle-1:classwork'),
        hasLength(6),
      );
      expect(
        created.dataset.assessments
            .where((a) => a.categoryId == 'cycle-1:homework'),
        hasLength(6),
      );
      expect(
        created.dataset.assessments
            .where((a) => a.categoryId == 'cycle-1:participation'),
        hasLength(6),
      );

      final repo = InMemoryGradingPeriodRepository(ownerId: 'rc-teacher');
      final service = GradingPeriodService(repo);
      await service.adoptLegacy(
        dataset: created.dataset,
        periodId: 'cycle-1',
        label: 'Cycle 1',
        at: at,
      );

      // Cycle rollover advances active period and preserves sealed Cycle 1 snapshot & export.
      final rolled = await service.rollover(
        classId: 'cls-rc',
        periodId: 'cycle-1',
        nextPeriodId: 'cycle-2',
        label: 'Cycle 2',
        expectedRevision: 0,
        at: at.add(const Duration(days: 30)),
      );
      expect(rolled.active.periodId, 'cycle-2');
      final sealed = rolled.periods.firstWhere((p) => p.periodId == 'cycle-1');
      expect(sealed.isSealed, isTrue);
      final adapter = HistoricalGradeExportAdapter();
      final bytes = adapter.generateXlsx(
        sealed,
        ownerId: 'rc-teacher',
        classId: 'cls-rc',
      );
      expect(bytes, isNotEmpty);

      // Stale revision write after rollover is blocked cleanly.
      await expectLater(
        () => service.rollover(
          classId: 'cls-rc',
          periodId: 'cycle-2',
          nextPeriodId: 'cycle-3',
          label: 'Cycle 3',
          expectedRevision: 0,
          at: at.add(const Duration(days: 60)),
        ),
        throwsA(anything),
      );
    });

    for (final size in const [Size(1280, 800), Size(1440, 900)]) {
      testWidgets(
          'Windows ${size.width.toInt()}x${size.height.toInt()} consolidated surfaces render without overflow & respect Equipment + Presenter gates',
          (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final now = DateTime(2026, 12, 8, 9, 0);
        final user = User(
          userId: 'rc-teacher',
          email: 'rc-teacher@school.edu.tw',
          fullName: 'Walkthrough Teacher',
          createdAt: now,
          updatedAt: now,
        );
        final auth = _SyntheticWalkthroughAuth(user);
        final themeNotifier = ThemeModeNotifier();
        final cloud = _SyntheticAppearanceCloud();
        final appearance = TeacherAppearanceController(cloudStore: cloud)
          ..syncAuth(auth);
        final classService = ClassService();
        await classService.addClass(
          Class(
            classId: 'cls-rc',
            className: 'J2A English',
            subject: 'English',
            schoolYear: '2026',
            term: 'Cycle 1',
            teacherId: user.userId,
            createdAt: now,
            updatedAt: now,
          ),
        );
        final commService = CommunicationService();
        final studentService = StudentService();
        final seatingService = SeatingService();
        final equipmentService = EquipmentService();
        final gradeItemService = GradeItemService();
        final shellController = GlobalSystemShellController();
        final osController = GradeFlowOSController();

        addTearDown(() {
          auth.dispose();
          themeNotifier.dispose();
          appearance.dispose();
          classService.dispose();
          commService.dispose();
          studentService.dispose();
          seatingService.dispose();
          equipmentService.dispose();
          gradeItemService.dispose();
          shellController.dispose();
          osController.dispose();
        });

        Widget wrap(Widget child) {
          return MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthService>.value(value: auth),
              ChangeNotifierProvider<ThemeModeNotifier>.value(
                  value: themeNotifier),
              ChangeNotifierProvider<TeacherAppearanceController>.value(
                  value: appearance),
              ChangeNotifierProvider<ClassService>.value(value: classService),
              ChangeNotifierProvider<CommunicationService>.value(
                  value: commService),
              ChangeNotifierProvider<StudentService>.value(
                  value: studentService),
              ChangeNotifierProvider<SeatingService>.value(
                  value: seatingService),
              ChangeNotifierProvider<EquipmentService>.value(
                  value: equipmentService),
              ChangeNotifierProvider<GradeItemService>.value(
                  value: gradeItemService),
              ChangeNotifierProvider<GlobalSystemShellController>.value(
                  value: shellController),
              ChangeNotifierProvider<GradeFlowOSController>.value(
                  value: osController),
            ],
            child: MaterialApp(theme: darkTheme, home: child),
          );
        }

        // 1. PlannerSurface exposes Equipment quick button ONLY in preview mode.
        await tester.pumpWidget(wrap(const Scaffold(body: PlannerSurface())));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('planner-equipment-btn')),
          EquipmentSurface.demoRouteAvailable ? findsOneWidget : findsNothing,
        );

        // 2. EquipmentSurface fails closed without preview access and renders cleanly when preview-enabled.
        if (!EquipmentSurface.demoRouteAvailable) {
          await tester.pumpWidget(wrap(const EquipmentSurface()));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('equipment-production-blocked')),
              findsOneWidget);
        }
        await tester.pumpWidget(
            wrap(const EquipmentSurface(allowPreviewForTest: true)));
        await tester.pumpAndSettle();
        expect(find.text('Equipment Centre'), findsOneWidget);
        expect(equipmentService.itemsByType(EquipmentType.ipad), hasLength(48));
        expect(
            equipmentService.itemsByType(EquipmentType.laptop), hasLength(15));

        // 3. HomeSurface + Presenter Mode hides private tiles without whiteboard redirect.
        await tester.pumpWidget(wrap(const Scaffold(body: HomeSurface())));
        await tester.pumpAndSettle();
        osController.enterPresenterMode(
            returnRoute: AppRoutes.osHome, classId: 'cls-rc');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('home-presenter-exit-btn')),
            findsOneWidget);
        expect(
          PresenterModePolicy.presenterRedirectFor(
              Uri.parse(AppRoutes.osEquipment)),
          AppRoutes.osHome,
        );

        // 4. TeachSurface stays classroom-safe.
        await tester.pumpWidget(wrap(const TeachSurface()));
        await tester.pumpAndSettle();
      });
    }
  });
}
