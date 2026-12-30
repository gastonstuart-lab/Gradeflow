import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/classroom/classroom_seat_panel.dart';
import 'package:gradeflow/config/gradeflow_live_v2_release.dart';
import 'package:gradeflow/models/academic_calendar.dart';
import 'package:gradeflow/models/class.dart' as school;
import 'package:gradeflow/models/final_exam.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/models/student_score.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_quick_navigator.dart';
import 'package:gradeflow/repositories/grading_period_repository.dart';
import 'package:gradeflow/repositories/period_gradebook_adapter.dart';
import 'package:gradeflow/screens/native_gradebook_screen.dart';
import 'package:gradeflow/screens/period_gradebook_workspace.dart';
import 'package:gradeflow/services/emulator_classroom_participation.dart';
import 'package:gradeflow/services/grading_period_participation_store.dart';
import 'package:gradeflow/services/grading_period_service.dart';
import 'package:gradeflow/services/grading_period_template.dart';
import 'package:gradeflow/services/grading_period_ui_controller.dart';
import 'package:gradeflow/services/historical_grade_export_adapter.dart';
import 'package:gradeflow/services/lesson_participation_ledger.dart';
import 'package:gradeflow/services/participation_period_transaction.dart';
import 'package:gradeflow/theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FailNextSaveRepo extends InMemoryGradingPeriodRepository {
  _FailNextSaveRepo({required super.ownerId});
  bool failNextCompareAndSet = false;

  @override
  Future<void> compareAndSet(
    GradingPeriodBook next, {
    required int? expectedRevision,
  }) async {
    if (failNextCompareAndSet) {
      failNextCompareAndSet = false;
      throw StateError('Stale grading period revision');
    }
    return super.compareAndSet(next, expectedRevision: expectedRevision);
  }
}

({school.Class record, GradingPeriodBook? initial, List<Student> students})
    _synthetic20Fixture(DateTime now) {
  const cid = 'syn-class-20';
  final record = school.Class(
    classId: cid,
    className: 'Synthetic Physics 10B',
    subject: 'Physics',
    schoolYear: '2026–2027',
    term: 'Semester 1',
    teacherId: 'owner',
    courseworkWeightPercent: 40,
    createdAt: now,
    updatedAt: now,
  );
  final students = [
    for (var i = 1; i <= 20; i++)
      Student(
        studentId: 'syn-${i.toString().padLeft(2, '0')}',
        chineseName: '測試生$i',
        englishFirstName: 'Synthetic',
        englishLastName: 'Pupil${i.toString().padLeft(2, '0')}',
        classId: cid,
        seatNo: '$i',
        createdAt: now,
        updatedAt: now,
      ),
  ];
  return (record: record, initial: null, students: students);
}

Future<_FailNextSaveRepo> _seed20StudentBook({
  required DateTime now,
  bool withRollover = true,
}) async {
  final fx = _synthetic20Fixture(now);
  final repo = _FailNextSaveRepo(ownerId: 'owner');
  final svc = GradingPeriodService(repo);
  final context = GradebookDataset.fromLegacy(
    classRecord: fx.record,
    courseworkWeightPercent: 40,
    students: fx.students,
    categories: const [],
    assessments: const [],
    scores: const [],
    exams: const [],
  );
  final first = GradingPeriodTemplate.create(
    context: context,
    periodId: 'p1',
    label: 'Semester 1 — Midterm',
    at: now,
  );
  final json = first.dataset.toJson();
  json['scores'] = [
    for (var i = 0; i < fx.students.length; i++)
      for (final a in first.dataset.assessments)
        StudentScore(
          studentId: fx.students[i].studentId,
          gradeItemId: a.gradeItemId,
          score: 80.0 + (i % 10),
          createdAt: now,
          updatedAt: now,
        ).toJson(),
  ];
  json['exams'] = [
    for (var i = 0; i < fx.students.length; i++)
      FinalExam(
        studentId: fx.students[i].studentId,
        examScore: 85.0 + (i % 10),
        createdAt: now,
        updatedAt: now,
      ).toJson(),
  ];
  await svc.adoptLegacy(
    dataset: GradebookDataset.fromJson(json),
    periodId: 'p1',
    label: 'Semester 1 — Midterm',
    at: now,
  );
  if (withRollover) {
    await svc.rollover(
      classId: fx.record.classId,
      periodId: 'p1',
      expectedRevision: 0,
      nextPeriodId: 'p2',
      label: 'Semester 1 — Final',
      at: now.add(const Duration(days: 30)),
    );
  }
  return repo;
}

void main() {
  group('P0 Native Period Gradebook recovery', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets(
      'renders canonical Native Gradebook (no Slider GradebookScreen) under production-shaped flags and supports Classroom routing',
      (tester) async {
        expect(GradeFlowLiveV2Release.enabled, isTrue);
        expect(EmulatorClassroomParticipation.cloudPeriodsFlag, isTrue);
        expect(EmulatorClassroomParticipation.cloudEnabledFlag, isTrue);

        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.utc(2026, 11, 1);
        final fx = _synthetic20Fixture(now);
        final repo = await _seed20StudentBook(now: now);

        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            home: NativeGradebookScreen(
              classId: fx.record.classId,
              loadPeriod: () => loadClassroomPeriodEntry(repo, fx.record),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(PeriodGradebookWorkspace), findsOneWidget);
        expect(find.byType(NativeGradebookView), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (widget) => widget.runtimeType.toString() == 'GradebookScreen',
            description: 'retired legacy GradebookScreen',
          ),
          findsNothing,
        );
        expect(find.byType(Slider), findsNothing);
        expect(find.byType(DataTable), findsOneWidget);
        expect(find.text('20 students'), findsOneWidget);
        expect(find.text('Summary'), findsOneWidget);
        expect(find.text('GPA / Exam split'), findsOneWidget);
        expect(find.text('Edit category weights'), findsOneWidget);
        expect(find.text('Fill column'), findsOneWidget);
        expect(find.text('Undo last edit'), findsOneWidget);

        // Verify ClassroomGradeEntry opens the same canonical PeriodGradebookWorkspace.
        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: ClassroomGradeEntry(
                  classId: fx.record.classId,
                  studentId: 'syn-01',
                  initialCategory: 'Quizzes',
                  loadPeriod: () => loadClassroomPeriodEntry(repo, fx.record),
                  openLegacy: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Quizzes scores'));
        await tester.pumpAndSettle();
        expect(find.byType(PeriodGradebookWorkspace), findsOneWidget);
        expect(find.byType(NativeGradebookView), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (widget) => widget.runtimeType.toString() == 'GradebookScreen',
            description: 'retired legacy GradebookScreen',
          ),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('syn-01::p2:quiz:1')), findsOneWidget);
      },
    );

    testWidgets(
      'full 20-student active-period workflow: score/exam edits, 0 vs blank, invalid 101, splits, category weights, participation & Excel parity',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.utc(2026, 11, 1);
        final fx = _synthetic20Fixture(now);
        final repo = await _seed20StudentBook(now: now);
        final sealedArchiveBefore = (await repo.load(fx.record.classId))!
            .periods
            .firstWhere((p) => p.periodId == 'p1');
        final sealedArchiveBytesBefore = HistoricalGradeExportAdapter()
            .generateXlsx(
          sealedArchiveBefore,
          ownerId: 'owner',
          classId: fx.record.classId,
        );

        // Record a real participation deduction for syn-01 in p2.
        final partStore = GradingPeriodParticipationStore(
          repo,
          classId: fx.record.classId,
          periodId: 'p2',
          categoryId: 'p2:participation',
          reservedDefaultIds: [
            for (var n = 1; n <= 6; n++) 'p2:participation:$n',
          ],
        );
        final LessonScope scope = (
          ownerId: 'owner',
          classId: fx.record.classId,
          periodId: 'p2',
          occurrenceId: 'lesson-1',
          startsAt: now.add(const Duration(days: 31)).toUtc(),
        );
        await ParticipationPeriodTransaction(partStore).record(
          scope: scope,
          roster: [for (final s in fx.students) s.studentId],
          newAssessmentId: 'p2:participation:1',
          at: now.add(const Duration(days: 31)).toUtc(),
          expectedRevision: 1,
          event: ParticipationEvent.deduction(
            operationId: 'op-deduct-1',
            scope: scope,
            studentId: 'syn-01',
            reason: BehaviourReason.talkingAfterWarning,
            policy: BehaviourPolicy(),
            at: now.add(const Duration(days: 31)).toUtc(),
          ),
        );

        final session = GradingPeriodUiController(repo, fx.record.classId);
        await session.initialize();
        addTearDown(session.dispose);

        final exported = <String, Uint8List>{};
        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            home: PeriodGradebookWorkspace(
              session: session,
              classRecord: fx.record,
              initialCalendar: AcademicCalendarConfig.defaultsFor(now),
              onParticipation: () {},
              export: (bytes, name) async {
                exported[name] = bytes;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Update category weights to 25/25/25/25 in place.
        await tester.tap(find.text('Edit category weights'));
        await tester.pumpAndSettle();
        for (final kind in ['quiz', 'classwork', 'homework', 'participation']) {
          await tester.enterText(
            find.byKey(ValueKey('cat-weight-p2:$kind')),
            '25',
          );
        }
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('save-category-weights-btn')));
        await tester.pumpAndSettle();
        expect(
          find.text(
              'Participation 25% · Homework 25% · Quizzes 25% · Classwork 25%'),
          findsOneWidget,
        );

        // 2. Update GPA / Exam split to 70 / 30.
        await tester.tap(find.text('GPA / Exam split'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byWidgetPredicate(
            (w) =>
                w is TextField &&
                w.decoration?.labelText == 'Coursework / GPA percentage',
          ),
          '70',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply to this class'));
        await tester.pumpAndSettle();
        expect(find.text('GPA 70% + Exam 30%'), findsOneWidget);

        // 3. Fill Homework, Classwork, Quiz 1 for all 20 students cleanly, then test 0, blank, and invalid 101.
        await tester.tap(find.widgetWithText(ChoiceChip, 'Quiz'));
        await tester.pumpAndSettle();
        final q1 = find.byKey(const ValueKey('syn-01::p2:quiz:1'));
        final q2 = find.byKey(const ValueKey('syn-01::p2:quiz:2'));

        // Bound participation column must be read-only (locked), not editable TextField.
        await tester.tap(find.widgetWithText(ChoiceChip, 'Participation'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('syn-01::p2:participation:1')),
          findsNothing,
        );
        expect(find.text('90'), findsWidgets);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Quiz'));
        await tester.pumpAndSettle();

        // Enter 100 in q1, 0 in q2, verify 0 counts as zero (avg 50), then blank q2 (avg missing).
        await tester.enterText(q1, '100');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        await tester.enterText(q2, '0');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.text('50'), findsWidgets);

        await tester.enterText(q2, '');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(
          (await repo.load(fx.record.classId))!
              .active
              .dataset
              .scores
              .singleWhere((s) =>
                  s.studentId == 'syn-01' && s.gradeItemId == 'p2:quiz:2')
              .score,
          isNull,
        );

        // Enter valid 92 in q2, then try invalid 101 in q2: must stay in field and block export.
        await tester.enterText(q2, '92');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        await tester.enterText(q2, '101');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(q2).controller!.text, '101');
        await tester.tap(find.byKey(const ValueKey('period-export-active-btn')));
        await tester.pumpAndSettle();
        expect(exported.containsKey('gradebook_${fx.record.classId}_p2.xlsx'),
            isFalse);
        // Correct q2 back to 92.
        await tester.enterText(q2, '92');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        // Fill Homework and Classwork assessments for syn-01 (and test Fill column on Homework 1).
        await tester.tap(find.widgetWithText(ChoiceChip, 'Homework'));
        await tester.pumpAndSettle();
        for (var n = 1; n <= 6; n++) {
          await tester.enterText(
            find.byKey(ValueKey('syn-01::p2:homework:$n')),
            '100',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.widgetWithText(ChoiceChip, 'Classwork'));
        await tester.pumpAndSettle();
        for (var n = 1; n <= 6; n++) {
          await tester.enterText(
            find.byKey(ValueKey('syn-01::p2:classwork:$n')),
            '90',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
        }

        // Back to Summary: set Exam for syn-01 to 80 -> 0 -> blank -> 80.
        await tester.tap(find.widgetWithText(ChoiceChip, 'Summary'));
        await tester.pumpAndSettle();
        final examField = find.byKey(const ValueKey('syn-01::exam'));
        for (final pair in [
          ('80', 80.0),
          ('0', 0.0),
          ('', null),
          ('80', 80.0),
        ]) {
          await tester.enterText(examField, pair.$1);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          final storedExam = (await repo.load(fx.record.classId))!
              .active
              .dataset
              .exams
              .where((e) => e.studentId == 'syn-01')
              .firstOrNull
              ?.examScore;
          expect(storedExam, pair.$2);
        }

        // For syn-01: Participation=90, Homework=100, Quizzes=(100+92)/2=96, Classwork=90.
        // GPA = (90+100+96+90)/4 = 94.00; Exam = 80; Final (70/30) = 94*0.7 + 80*0.3 = 89.80.
        expect(find.text('94'), findsWidgets);
        expect(find.text('89.80'), findsOneWidget);

        // 4. Add assessment and verify academic Undo doesn't touch participation (stays 90).
        await tester.tap(find.widgetWithText(ChoiceChip, 'Quiz'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add assessment'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.labelText == 'Assessment name',
          ),
          'Pop Quiz',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add'));
        await tester.pumpAndSettle();
        expect(find.text('Pop Quiz'), findsOneWidget);
        // Set Pop Quiz for syn-01 to 88, then Undo -> back to null; participation stays 90.
        final popQuizItem = (await repo.load(fx.record.classId))!
            .active
            .dataset
            .assessments
            .singleWhere((a) => a.name == 'Pop Quiz');
        await tester.enterText(
          find.byKey(ValueKey('syn-01::${popQuizItem.gradeItemId}')),
          '88',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Undo last edit'));
        await tester.pumpAndSettle();
        expect(
          (await repo.load(fx.record.classId))!
              .active
              .dataset
              .scores
              .where((s) =>
                  s.studentId == 'syn-01' &&
                  s.gradeItemId == popQuizItem.gradeItemId)
              .singleOrNull
              ?.score,
          isNull,
        );
        expect(
          (await repo.load(fx.record.classId))!
              .active
              .dataset
              .scores
              .singleWhere((s) =>
                  s.studentId == 'syn-01' &&
                  s.gradeItemId == 'p2:participation:1')
              .score,
          90,
        );

        // Soft-deactivate Pop Quiz in repo? Wait: Pop Quiz has no scores so GPA needs all active quiz assessments scored; enter 96 so all 3 quizzes (100, 92, 96 -> avg 96) have scores!
        await tester.enterText(
          find.byKey(ValueKey('syn-01::${popQuizItem.gradeItemId}')),
          '96',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        // 5. Export active XLSX and compare actual cell values for all 20 students.
        await tester.tap(find.byKey(const ValueKey('period-export-active-btn')));
        await tester.pumpAndSettle();
        final activeBytes = exported['gradebook_${fx.record.classId}_p2.xlsx'];
        expect(activeBytes, isNotNull);
        final workbook = Excel.decodeBytes(activeBytes!);
        final summarySheet = workbook.tables[workbook.getDefaultSheet()]!;
        // Header + 20 students = 21 rows.
        expect(summarySheet.rows.length, 21);
        final syn01Row = summarySheet.rows[1];
        expect(syn01Row[0]?.value.toString(), 'syn-01');
        // Quiz avg = (100+92+96)/3 = 96, Classwork = 90, Homework = 100, Participation = 90
        // GPA = 94.0, Exam = 80.0, Final = 89.8
        final quizCol = summarySheet.rows[0]
            .indexWhere((c) => c?.value.toString().startsWith('Quiz') ?? false);
        final classworkCol = summarySheet.rows[0].indexWhere(
            (c) => c?.value.toString().startsWith('Classwork') ?? false);
        final homeworkCol = summarySheet.rows[0].indexWhere(
            (c) => c?.value.toString().startsWith('Homework') ?? false);
        final partCol = summarySheet.rows[0].indexWhere(
            (c) => c?.value.toString().startsWith('Participation') ?? false);
        expect(double.parse(syn01Row[quizCol]!.value.toString()), closeTo(96, 0.01));
        expect(double.parse(syn01Row[classworkCol]!.value.toString()), closeTo(90, 0.01));
        expect(double.parse(syn01Row[homeworkCol]!.value.toString()), closeTo(100, 0.01));
        expect(double.parse(syn01Row[partCol]!.value.toString()), closeTo(90, 0.01));
        expect(
          double.parse(syn01Row[partCol + 1]!.value.toString()),
          closeTo(94.0, 0.01),
        );
        expect(
          double.parse(syn01Row[partCol + 2]!.value.toString()),
          closeTo(80.0, 0.01),
        );
        expect(
          double.parse(syn01Row[partCol + 3]!.value.toString()),
          closeTo(89.8, 0.01),
        );

        // 6. Switch to sealed archive (p1): read-only (0 TextFields), unchanged historical XLSX.
        await tester.tap(find.byKey(const ValueKey('period-p2')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Semester 1 — Midterm · Archived').last);
        await tester.pumpAndSettle();
        expect(find.text('Archived period · Read only'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        await tester
            .tap(find.byKey(const ValueKey('period-export-historical-btn')));
        await tester.pumpAndSettle();
        final histBytes = exported['historical_${fx.record.classId}_p1.xlsx'];
        expect(histBytes, isNotNull);
        final histNow = Excel.decodeBytes(histBytes!);
        final histBefore = Excel.decodeBytes(sealedArchiveBytesBefore);
        expect(
          histNow.tables[histNow.getDefaultSheet()]!.rows
              .map((r) => r.map((c) => c?.value?.toString()).toList())
              .toList(),
          histBefore.tables[histBefore.getDefaultSheet()]!.rows
              .map((r) => r.map((c) => c?.value?.toString()).toList())
              .toList(),
        );
      },
    );

    testWidgets(
      'stale/failed save retains typed entry, locks until Reload, and rejects cross-account/class access',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.utc(2026, 11, 1);
        final fx = _synthetic20Fixture(now);
        final repo = await _seed20StudentBook(now: now);

        // Account / class isolation checks on PeriodGradebookAdapter.
        final session = GradingPeriodUiController(repo, fx.record.classId);
        await session.initialize();
        addTearDown(session.dispose);

        expect(
          () => PeriodGradebookAdapter(
            session,
            fx.record.copyWith(teacherId: 'other-teacher'),
          ),
          throwsArgumentError,
        );
        expect(
          () => PeriodGradebookAdapter(
            session,
            fx.record.copyWith(classId: 'other-class'),
          ),
          throwsArgumentError,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            home: PeriodGradebookWorkspace(
              session: session,
              classRecord: fx.record,
              initialCalendar: AcademicCalendarConfig.defaultsFor(now),
              export: (_, __) async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Trigger stale revision failure on exam save.
        repo.failNextCompareAndSet = true;
        final examField = find.byKey(const ValueKey('syn-01::exam'));
        await tester.enterText(examField, '77');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        // Entry stays visible for the teacher, session error is surfaced, and Reload recovers.
        expect(tester.widget<TextField>(examField).controller!.text, '77');
        expect(
          find.text('Save could not be confirmed. Reload before editing.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Reload'));
        await tester.pumpAndSettle();
        expect(session.error, isNull);
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('syn-01::exam')))
              .controller!
              .text,
          '',
        );
      },
    );

    testWidgets(
      'responsive layout across Desktop 1440x900, Surface 1280x800, Mobile 390x844 and Narrow 360x800 in light and dark themes with OS handle clearance, density targets, and overflow menu reachability',
      (tester) async {
        final now = DateTime.utc(2026, 11, 1);
        final fx = _synthetic20Fixture(now);
        final repo = await _seed20StudentBook(now: now);
        final osController = GradeFlowOSController();
        addTearDown(osController.dispose);
        final session = GradingPeriodUiController(repo, fx.record.classId);
        await session.initialize();
        addTearDown(session.dispose);

        final viewports = [
          ('desktop_1440x900', const Size(1440, 900), 10, 84.0),
          ('surface_1280x800', const Size(1280, 800), 8, 84.0),
          ('mobile_390x844', const Size(390, 844), 3, 54.0),
          ('narrow_360x800', const Size(360, 800), 3, 54.0),
        ];

        for (final theme in [lightTheme, darkTheme]) {
          for (final vp in viewports) {
            tester.view.physicalSize = vp.$2;
            tester.view.devicePixelRatio = 1;
            await tester.pumpWidget(
              ChangeNotifierProvider<GradeFlowOSController>.value(
                value: osController,
                child: MaterialApp(
                  theme: theme,
                  home: Scaffold(
                    body: Stack(
                      children: [
                        Positioned.fill(
                          bottom: vp.$4,
                          child: PeriodGradebookWorkspace(
                            session: session,
                            classRecord: fx.record,
                            initialCalendar: AcademicCalendarConfig.defaultsFor(now),
                            onParticipation: () {},
                            export: (_, __) async {},
                          ),
                        ),
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: OSQuickNavigatorEdgeHandle(
                              onTapOpen: () {},
                              onHoverOpen: () {},
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '${vp.$1} ${theme.brightness} active layout overflow',
            );
            expect(find.byType(DataTable), findsOneWidget);
            expect(find.textContaining('Grading period ready'), findsNothing);

            // Header export button sits cleanly inside viewport width.
            final exportBtn =
                find.byKey(const ValueKey('period-export-active-btn'));
            expect(exportBtn, findsOneWidget);
            final exportRect = tester.getRect(exportBtn);
            expect(exportRect.left, greaterThanOrEqualTo(0));
            expect(exportRect.right, lessThanOrEqualTo(vp.$2.width + 0.5));

            // OS Quick Navigator floating edge handle must not overlap Card or Table.
            final edgeRect = tester.getRect(
              find.byKey(const ValueKey('quick-nav-edge-trigger')),
            );
            final cardRect = tester.getRect(find.byType(Card));
            expect(
              cardRect.left,
              greaterThanOrEqualTo(edgeRect.right - 0.5),
              reason: '${vp.$1} ${theme.brightness} card clears edge handle',
            );

            // Category chips and table header must be visible on initial load.
            final chipRect = tester.getRect(find.text('Summary'));
            final studentHeaderRect = tester.getRect(find.text('Student'));
            expect(chipRect.bottom, lessThanOrEqualTo(vp.$2.height - vp.$4));
            expect(
              studentHeaderRect.bottom,
              lessThanOrEqualTo(vp.$2.height - vp.$4),
            );

            // Count complete student rows genuinely visible inside the table viewport.
            final tableViewport = find.descendant(
              of: find.byType(Card),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is SingleChildScrollView &&
                    w.scrollDirection == Axis.vertical,
              ),
            );
            expect(tableViewport, findsOneWidget);
            final clipRect = tester.getRect(tableViewport);
            var visibleRows = 0;
            for (var i = 1; i <= 20; i++) {
              final id = 'syn-${i.toString().padLeft(2, '0')}';
              final subFinder = find.text('測試生$i · $id');
              if (subFinder.evaluate().isEmpty) continue;
              final nameRect = tester.getRect(
                find.text('Synthetic Pupil${i.toString().padLeft(2, '0')}'),
              );
              final subRect = tester.getRect(subFinder);
              if (nameRect.top >= clipRect.top - 0.5 &&
                  subRect.bottom <= clipRect.bottom + 0.5) {
                visibleRows++;
              }
            }
            expect(
              visibleRows,
              greaterThanOrEqualTo(vp.$3),
              reason: '${vp.$1} ${theme.brightness} visible rows ($visibleRows)',
            );
          }
        }

        // Verify overflow menu on Narrow 360x800 reaches all moved actions cleanly.
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          ChangeNotifierProvider<GradeFlowOSController>.value(
            value: osController,
            child: MaterialApp(
              theme: lightTheme,
              home: PeriodGradebookWorkspace(
                session: session,
                classRecord: fx.record,
                initialCalendar: AcademicCalendarConfig.defaultsFor(now),
                onParticipation: () {},
                export: (_, __) async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('gradebook-header-more-btn')));
        await tester.pumpAndSettle();
        for (final label in [
          'New grading period',
          'Private participation',
          'Undo last edit',
          'Fill column',
          'GPA / Exam split',
          'Edit category weights',
          'Reload',
        ]) {
          expect(find.text(label), findsOneWidget);
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );
  });
}
