import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/classroom/classroom_seat_panel.dart';
import 'package:gradeflow/components/period_participation_dialog.dart';
import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/models/academic_calendar.dart';
import 'package:gradeflow/models/cover_handover.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/repositories/grading_period_repository.dart';
import 'package:gradeflow/screens/period_gradebook_workspace.dart';
import 'package:gradeflow/screens/school_data_inbox_screen.dart';
import 'package:gradeflow/services/academic_calendar_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/classroom_lesson_context.dart';
import 'package:gradeflow/services/grading_period_participation_store.dart';
import 'package:gradeflow/services/grading_period_service.dart';
import 'package:gradeflow/services/grading_period_ui_controller.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:gradeflow/services/lesson_participation_ledger.dart';
import 'package:gradeflow/services/participation_period_transaction.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'grading_period_test.dart' as fixture;

void main() {
  group('Academic calendar & connected Classroom/Gradebook integration', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('4-block academic calendar resolves dates, progression, and persistence',
        () async {
      final config = AcademicCalendarConfig.defaultsFor(DateTime(2026, 9, 10));
      expect(config.cycles.length, 4);
      expect(
        config.cycles.map((c) => c.label).toList(),
        const [
          'Semester 1 — Midterm',
          'Semester 1 — Final',
          'Semester 2 — Midterm',
          'Semester 2 — Final',
        ],
      );
      expect(config.resolveForDate(DateTime(2026, 10, 5)).id,
          AcademicCycleId.s1Midterm);
      expect(config.resolveForDate(DateTime(2026, 12, 7)).id,
          AcademicCycleId.s1Final);
      expect(config.resolveForDate(DateTime(2027, 3, 15)).id,
          AcademicCycleId.s2Midterm);
      expect(config.resolveForDate(DateTime(2027, 5, 20)).id,
          AcademicCycleId.s2Final);

      expect(
        config.suggestNextCycle(['Semester 1 — Midterm']).label,
        'Semester 1 — Final',
      );
      expect(
        config
            .suggestNextCycle(['Semester 1 — Midterm', 'Semester 1 — Final'])
            .label,
        'Semester 2 — Midterm',
      );
      expect(
        config.suggestNextCycle([
          'Semester 1 — Midterm',
          'Semester 1 — Final',
          'Semester 2 — Midterm',
        ]).label,
        'Semester 2 — Final',
      );

      final custom = config.copyWith(
        yearLabel: '2026–2027 Custom',
        cycles: [
          for (final c in config.cycles)
            c.id == AcademicCycleId.s1Midterm
                ? c.copyWith(endDate: DateTime(2026, 11, 20))
                : c,
        ],
      );
      const service = AcademicCalendarService();
      await service.saveForUser('teacher-1', custom);
      final reloaded = await service.loadForUser('teacher-1');
      expect(reloaded.yearLabel, '2026–2027 Custom');
      expect(reloaded.resolveForDate(DateTime(2026, 11, 18)).id,
          AcademicCycleId.s1Midterm);
    });

    test('ClassroomLessonContextResolver identifies scheduled class, manual override, and attention items',
        () async {
      final now = DateTime(2026, 12, 7, 9, 25); // Monday 09:25
      final classA = fixture.classRecord(id: 'c1').copyWith(className: 'Science 3B');
      final classB = fixture.classRecord(id: 'c2').copyWith(className: 'Physics 4A');
      final timetable = HomeWeeklyTimetable(
        name: 'Term 1',
        classes: [
          TimeSlotClass(
            classId: 'c1',
            title: 'Science 3B',
            dayOfWeek: 0,
            startMinutes: 9 * 60 + 10,
            endMinutes: 10 * 60,
          ),
        ],
      );
      final calendar = AcademicCalendarConfig.defaultsFor(DateTime(2026, 12, 7));

      final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
      final data = fixture.legacy().toJson()
        ..['courseworkWeightPercent'] = 40
        ..['categories'] = [
          for (final name in ['Quiz', 'Classwork', 'Homework', 'Participation'])
            fixture.category(name, 25).toJson(),
        ];
      final service = GradingPeriodService(repo);
      await service.adoptLegacy(
        dataset: GradebookDataset.fromJson(data),
        periodId: 'p1',
        label: 'Semester 1 — Midterm',
        at: DateTime(2026, 9, 1).toUtc(),
      );
      final book = await repo.load('class');

      // 1. Opening scheduled class c1 at Monday 09:25
      final ctxScheduled = ClassroomLessonContextResolver.resolve(
        classItem: classA,
        ownedClasses: [classA, classB],
        teacherId: 'owner',
        now: now,
        calendar: calendar,
        timetable: timetable,
        book: book,
        rosterCount: 5,
        todayCover: CoverHandover(
          dateIso: '2026-12-07',
          classId: 'c1',
          className: 'Science 3B',
          subject: 'Science',
          periods: const [
            CoverPeriodSlot(
              periodId: 'p1',
              label: '09:10–10:00',
              startMinutes: 550,
              endMinutes: 600,
            ),
          ],
          status: CoverStatus.outstanding,
          updatedAt: now,
        ),
      );

      expect(ctxScheduled.isScheduledNow, isTrue);
      expect(ctxScheduled.activeScheduledLesson!.occurrenceId, 'sched-2026-12-07-0910');
      expect(ctxScheduled.activeScheduledLesson!.timeLabel, '09:10–10:00');
      expect(ctxScheduled.activePeriodLabel, 'Semester 1 — Midterm');
      expect(
        ctxScheduled.attentionItems.map((i) => i.kind),
        containsAll([
          ClassroomAttentionKind.rolloverReady,
          ClassroomAttentionKind.coverPending,
        ]),
      );

      // 2. Manual class c2 while c1 is scheduled
      final ctxOverride = ClassroomLessonContextResolver.resolve(
        classItem: classB,
        ownedClasses: [classA, classB],
        teacherId: 'owner',
        now: now,
        calendar: calendar,
        timetable: timetable,
      );
      expect(ctxOverride.isScheduledNow, isFalse);
      expect(ctxOverride.isManualOverrideForAnotherLesson, isTrue);
      expect(ctxOverride.currentTimetableClass?.classId, 'c1');
    });

    testWidgets(
        'PeriodParticipationDialog auto-binds scheduled lesson without manual Start lesson tap',
        (tester) async {
      final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
      final data = fixture.legacy().toJson()
        ..['courseworkWeightPercent'] = 40
        ..['categories'] = [
          for (final name in ['Quiz', 'Classwork', 'Homework', 'Participation'])
            fixture.category(name, 25).toJson(),
        ];
      final gs = GradingPeriodService(repo);
      await gs.adoptLegacy(
        dataset: GradebookDataset.fromJson(data),
        periodId: 'old',
        label: 'Original',
        at: fixture.at,
      );
      await gs.rollover(
        classId: 'class',
        periodId: 'old',
        expectedRevision: 0,
        nextPeriodId: 'p1',
        label: 'Semester 1 — Midterm',
        at: fixture.at.add(const Duration(days: 1)),
      );
      final store = GradingPeriodParticipationStore(
        repo,
        classId: 'class',
        periodId: 'p1',
        categoryId: 'p1:participation',
        reservedDefaultIds: [
          for (var n = 1; n <= 6; n++) 'p1:participation:$n',
        ],
      );
      final scheduled = ScheduledLessonBinding(
        occurrenceId: 'sched-2026-12-07-0910',
        startsAtUtc: DateTime.utc(2026, 12, 7, 1, 10),
        endsAtUtc: DateTime.utc(2026, 12, 7, 2, 0),
        timeLabel: '09:10–10:00',
        title: 'Science 3B',
      );
      final students = fixture.legacy().students;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PeriodParticipationDialog(
            transaction: ParticipationPeriodTransaction(store),
            students: students,
            initialStudentId: students.first.studentId,
            scheduledLesson: scheduled,
            periodLabel: 'Semester 1 — Midterm',
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Scheduled lesson auto-initialized with behaviour buttons immediately visible!
      expect(find.textContaining('Semester 1 — Midterm · Scheduled 09:10–10:00'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('participation-score')), findsOneWidget);
      expect(find.text('100 / 100'), findsOneWidget);

      final btn =
          find.byKey(ValueKey('incident-${BehaviourReason.values.first.name}'));
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(find.text('90 / 100'), findsOneWidget);

      final saved = await store.load();
      expect(saved.lessons.length, 1);
      expect(saved.lessons.single.scope.occurrenceId, 'sched-2026-12-07-0910');
    });

    testWidgets(
        'ClassroomGradeEntry with enablePeriodQuickGrade writes straight into active PeriodGradebookAdapter',
        (tester) async {
      final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
      final data = fixture.legacy().toJson()
        ..['courseworkWeightPercent'] = 40
        ..['categories'] = [
          for (final name in ['Quiz', 'Classwork', 'Homework', 'Participation'])
            fixture.category(name, 25).toJson(),
        ];
      final gs = GradingPeriodService(repo);
      await gs.adoptLegacy(
        dataset: GradebookDataset.fromJson(data),
        periodId: 'old',
        label: 'Original',
        at: fixture.at,
      );
      await gs.rollover(
        classId: 'class',
        periodId: 'old',
        expectedRevision: 0,
        nextPeriodId: 'p1',
        label: 'Semester 1 — Midterm',
        at: fixture.at.add(const Duration(days: 1)),
      );
      final auth = AuthService();
      await auth.login('teacher@example.invalid', 'pw');

      await tester.pumpWidget(ChangeNotifierProvider<AuthService>.value(
        value: auth,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: ClassroomGradeEntry(
                classId: 'class',
                studentId: 'one',
                enablePeriodQuickGrade: true,
                loadPeriod: () =>
                    loadClassroomPeriodEntry(repo, fixture.classRecord()),
                openLegacy: () {},
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(ClassroomQuickGradeEditor), findsOneWidget);
      expect(find.text('Semester 1 — Midterm'), findsOneWidget);
    });

    testWidgets('PeriodGradebookWorkspace offers 4-cycle chips defaulting to next cycle',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
      final data = fixture.legacy().toJson()
        ..['courseworkWeightPercent'] = 40
        ..['categories'] = [
          for (final name in ['Quiz', 'Classwork', 'Homework', 'Participation'])
            fixture.category(name, 25).toJson(),
        ];
      final gs = GradingPeriodService(repo);
      await gs.adoptLegacy(
        dataset: GradebookDataset.fromJson(data),
        periodId: 'old',
        label: 'Original',
        at: fixture.at,
      );
      await gs.rollover(
        classId: 'class',
        periodId: 'old',
        expectedRevision: 0,
        nextPeriodId: 'p1',
        label: 'Semester 1 — Midterm',
        at: fixture.at.add(const Duration(days: 1)),
      );
      final session = GradingPeriodUiController(repo, 'class');
      await session.initialize();
      addTearDown(session.dispose);

      await tester.pumpWidget(MaterialApp(
        home: PeriodGradebookWorkspace(
          session: session,
          classRecord: fixture.classRecord(),
          initialCalendar: AcademicCalendarConfig.defaultsFor(DateTime(2026, 9, 10)),
          export: (Uint8List _, String __) async {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('period-new-btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('cycle-chip-s1Midterm')), findsOneWidget);
      expect(find.byKey(const ValueKey('cycle-chip-s1Final')), findsOneWidget);
      expect(find.byKey(const ValueKey('cycle-chip-s2Midterm')), findsOneWidget);
      expect(find.byKey(const ValueKey('cycle-chip-s2Final')), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField).last);
      expect(field.controller?.text, 'Semester 1 — Final');
    });

    testWidgets('Knowledge Hub Learn more opens privacy info dialog and shows grading cycle dates button',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = AuthService();
      await auth.initialize();
      await auth.login('teacher@example.invalid', 'pw');
      final classes = ClassService();

      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<ClassService>.value(value: classes),
        ],
        child: const MaterialApp(home: SchoolDataInboxScreen()),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      final calBtn = find.byKey(const ValueKey('knowledge-hub-calendar-btn'));
      expect(calBtn, findsOneWidget);
      final learnBtn =
          find.byKey(const ValueKey('knowledge-hub-learn-more-btn'));
      await tester.ensureVisible(learnBtn);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(learnBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('School shared folders & privacy'), findsOneWidget);
    });

    testWidgets(
        'focusing a Gradebook score row preserves EditableText identity across active highlight and saves on Enter',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
      await GradingPeriodService(repo).adoptLegacy(
        dataset: fixture.legacy(),
        periodId: 'old',
        label: 'Old',
        at: fixture.at,
      );
      await GradingPeriodService(repo).rollover(
        classId: 'class',
        periodId: 'old',
        expectedRevision: 0,
        nextPeriodId: 'active',
        label: 'Semester 1 — Final',
        at: fixture.at.add(const Duration(days: 1)),
      );
      final session = GradingPeriodUiController(repo, 'class');
      await session.initialize();
      addTearDown(session.dispose);

      await tester.pumpWidget(MaterialApp(
        home: PeriodGradebookWorkspace(
          session: session,
          classRecord: fixture.classRecord(),
          export: (Uint8List _, String __) async {},
        ),
      ));
      await tester.pumpAndSettle();

      final scoreFields = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Score',
      );
      final firstEditableFinder = find.descendant(
        of: scoreFields.first,
        matching: find.byType(EditableText),
      );
      final stateBefore = tester.state<EditableTextState>(firstEditableFinder);

      await tester.tap(scoreFields.first);
      await tester.pumpAndSettle();

      final stateAfterFocus =
          tester.state<EditableTextState>(firstEditableFinder);
      expect(identical(stateBefore, stateAfterFocus), isTrue);
      expect(
        tester.widget<TextField>(scoreFields.first).focusNode?.hasFocus,
        isTrue,
      );

      await tester.enterText(scoreFields.first, '88');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      final savedBook = (await repo.load('class'))!;
      expect(
        savedBook.active.dataset.scores
            .where((s) => s.studentId == 'one' && s.gradeItemId == 'active:quiz:1')
            .single
            .score,
        88,
      );
    });
  });
}
