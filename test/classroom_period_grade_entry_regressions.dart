import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/classroom/classroom_seat_panel.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/repositories/grading_period_repository.dart';
import 'package:gradeflow/repositories/repository_factory.dart';
import 'package:gradeflow/screens/native_gradebook_screen.dart';
import 'package:gradeflow/screens/period_gradebook_workspace.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/grading_period_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'grading_period_test.dart' as fixture;

void classroomPeriodGradeEntryTests() {
  group('active grading period entry', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      RepositoryFactory.useLocal();
    });

    Future<InMemoryGradingPeriodRepository> repository(
        {bool native = false}) async {
      final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
      final service = GradingPeriodService(repo);
      final data = fixture.legacy().toJson();
      if (native) {
        data['courseworkWeightPercent'] = 40;
        data['categories'] = [
          for (final name in ['Quiz', 'Classwork', 'Homework', 'Participation'])
            fixture.category(name, 25).toJson(),
        ];
      }
      await service.adoptLegacy(
          dataset: GradebookDataset.fromJson(data),
          periodId: 'old',
          label: 'Original',
          at: fixture.at);
      if (native) {
        await service.rollover(
            classId: 'class',
            periodId: 'old',
            expectedRevision: 0,
            nextPeriodId: 'new',
            label: 'New term',
            at: fixture.at.add(const Duration(days: 1)));
      }
      return repo;
    }

    test('unadopted and original periods retain legacy entry without writes',
        () async {
      final empty = InMemoryGradingPeriodRepository(ownerId: 'owner');
      expect(
          await loadClassroomPeriodEntry(empty, fixture.classRecord()), isNull);
      expect(await empty.load('class'), isNull);
      final repo = await repository();
      final before = jsonEncode((await repo.load('class'))!.toJson());
      expect(
          await loadClassroomPeriodEntry(repo, fixture.classRecord()), isNull);
      expect(jsonEncode((await repo.load('class'))!.toJson()), before);
    });

    test('native entry uses active period and preserves the sealed original',
        () async {
      final repo = await repository(native: true);
      final before = jsonEncode((await repo.load('class'))!.toJson());
      final entry =
          (await loadClassroomPeriodEntry(repo, fixture.classRecord()))!;
      addTearDown(entry.$1.dispose);
      expect(entry.$1.selectedId, 'new');
      expect(entry.$1.selected.dataset.assessments.length, 20);
      expect(jsonEncode((await repo.load('class'))!.toJson()), before);
      await expectLater(
          loadClassroomPeriodEntry(
              repo, fixture.classRecord(owner: 'another-owner')),
          throwsStateError);
      await expectLater(
          loadClassroomPeriodEntry(
              repo, fixture.classRecord().copyWith(isArchived: true)),
          throwsStateError);
    });

    test(
        'unresolved rollover blocks entry instead of falling back to old grades',
        () async {
      final repo = await repository(native: true);
      SharedPreferences.setMockInitialValues({
        'grading-period-preview:v1:owner:class': '{invalid pending intent',
      });
      await expectLater(loadClassroomPeriodEntry(repo, fixture.classRecord()),
          throwsStateError);
    });

    testWidgets(
        'native classroom action opens the existing period editor, not the old gradebook',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = await repository(native: true);
      final before = jsonEncode((await repo.load('class'))!.toJson());
      var legacyOpened = false;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SizedBox(
                  width: 360,
                  child: ClassroomGradeEntry(
                      classId: 'class',
                      studentId: 'one',
                      loadPeriod: () =>
                          loadClassroomPeriodEntry(repo, fixture.classRecord()),
                      openLegacy: () => legacyOpened = true)))));
      await tester.pumpAndSettle();
      expect(find.byType(ClassroomQuickGradeEditor), findsNothing);
      expect(find.textContaining('New term'), findsOneWidget);
      expect(find.textContaining('No assessments yet'), findsNothing);
      await tester.tap(find.text('Add score / Gradebook'));
      await tester.pumpAndSettle();
      expect(legacyOpened, isFalse);
      expect(find.byType(PeriodGradebookWorkspace), findsOneWidget);
      expect(find.text('Grading period'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Opening and closing the editor must not create marks or alter the vault.
      await tester.tap(find.byTooltip('Back to class workspace'));
      await tester.pumpAndSettle();
      expect(jsonEncode((await repo.load('class'))!.toJson()), before);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'original classroom action retains quick entry and its original callback',
        (tester) async {
      var opened = false;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ClassroomGradeEntry(
                  classId: 'class',
                  studentId: 'one',
                  loadPeriod: () async => null,
                  openLegacy: () => opened = true))));
      await tester.pumpAndSettle();
      expect(find.byType(ClassroomQuickGradeEditor), findsOneWidget);
      await tester.tap(find.text('Add score / Gradebook'));
      await tester.pumpAndSettle();
      expect(opened, isTrue);
      expect(find.byType(PeriodGradebookWorkspace), findsNothing);
    });

    testWidgets(
        'period created elsewhere after opening the panel is rechecked before navigation',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final source = await repository(native: true);
      final data = (await source.load('class'))!.active.dataset;
      final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
      var legacyOpened = false;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SizedBox(
                  width: 360,
                  child: ClassroomGradeEntry(
                      classId: 'class',
                      studentId: 'one',
                      loadPeriod: () =>
                          loadClassroomPeriodEntry(repo, fixture.classRecord()),
                      openLegacy: () => legacyOpened = true)))));
      await tester.pumpAndSettle();
      expect(find.byType(ClassroomQuickGradeEditor), findsOneWidget);
      await GradingPeriodService(repo).create(
          context: data,
          periodId: 'later',
          label: 'Created elsewhere',
          at: fixture.at.add(const Duration(days: 2)));
      await tester.tap(find.text('Add score / Gradebook'));
      await tester.pumpAndSettle();
      expect(legacyOpened, isFalse);
      final workspace = tester.widget<PeriodGradebookWorkspace>(
          find.byType(PeriodGradebookWorkspace));
      expect(workspace.session.selectedId, 'later');
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Back to class workspace'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('lookup failure never offers legacy writes', (tester) async {
      var legacyOpened = false;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ClassroomGradeEntry(
                  classId: 'class',
                  studentId: 'one',
                  loadPeriod: () async => throw StateError('offline'),
                  openLegacy: () => legacyOpened = true))));
      await tester.pumpAndSettle();
      expect(find.byType(ClassroomQuickGradeEditor), findsNothing);
      expect(find.textContaining('Could not check'), findsOneWidget);
      expect(
          tester
              .widget<FilledButton>(
                  find.byWidgetPredicate((w) => w is FilledButton))
              .onPressed,
          isNull);
      expect(legacyOpened, isFalse);
    });

    testWidgets(
        'main NativeGradebookScreen opens active period for native classes and blocks on failure without legacy fallback',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = await repository(native: true);
      await tester.pumpWidget(MaterialApp(
        home: NativeGradebookScreen(
          classId: 'class',
          loadPeriod: () =>
              loadClassroomPeriodEntry(repo, fixture.classRecord()),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(PeriodGradebookWorkspace), findsOneWidget);
      final workspace = tester.widget<PeriodGradebookWorkspace>(
          find.byType(PeriodGradebookWorkspace));
      expect(workspace.session.selectedId, 'new');
      expect(find.byType(Slider), findsNothing);
      expect(find.byType(DataTable), findsOneWidget);
      expect(find.text('Summary'), findsOneWidget);

      await tester.pumpWidget(MaterialApp(
        home: NativeGradebookScreen(
          classId: 'class',
          loadPeriod: () async => throw StateError('network failed'),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(PeriodGradebookWorkspace), findsNothing);
      expect(find.textContaining('Could not load the active grading period'),
          findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Export Excel'), findsNothing);
    });

    testWidgets(
        'main NativeGradebookScreen preserves legacy flow when no native period is adopted',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await RepositoryFactory.instance.saveClasses([fixture.classRecord()]);
      await RepositoryFactory.instance
          .saveStudents('class', fixture.legacy().students);
      final classes = ClassService();
      await classes.loadClasses('owner');
      await tester.pumpWidget(
        ChangeNotifierProvider<ClassService>.value(
          value: classes,
          child: MaterialApp(
            home: NativeGradebookScreen(
              classId: 'class',
              loadPeriod: () async => null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PeriodGradebookWorkspace), findsNothing);
      expect(find.text('Gradebook'), findsOneWidget);
      expect(find.text('Export Excel'), findsOneWidget);
    });
  });
}
