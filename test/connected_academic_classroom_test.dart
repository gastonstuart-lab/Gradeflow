import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/classroom/classroom_seat_panel.dart';
import 'package:gradeflow/components/period_participation_dialog.dart';
import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/models/academic_calendar.dart';
import 'package:gradeflow/models/cover_handover.dart';
import 'package:gradeflow/models/grade_item.dart';
import 'package:gradeflow/models/grading_category.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/repositories/grading_period_repository.dart';
import 'package:gradeflow/repositories/period_gradebook_adapter.dart';
import 'package:gradeflow/screens/period_gradebook_workspace.dart';
import 'package:gradeflow/screens/school_data_inbox_screen.dart';
import 'package:gradeflow/services/academic_calendar_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/classroom_lesson_context.dart';
import 'package:gradeflow/services/gradebook_workspace.dart';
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
      await tester.scrollUntilVisible(
        learnBtn,
        260,
        scrollable: find.byType(Scrollable).first,
      );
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

      await tester.tap(find.widgetWithText(ChoiceChip, 'Quiz'));
      await tester.pumpAndSettle();
      final firstScoreField = find.byKey(const ValueKey('one::active:quiz:1'));
      final firstEditableFinder = find.descendant(
        of: firstScoreField,
        matching: find.byType(EditableText),
      );
      final stateBefore = tester.state<EditableTextState>(firstEditableFinder);

      await tester.tap(firstScoreField);
      await tester.pumpAndSettle();

      final stateAfterFocus =
          tester.state<EditableTextState>(firstEditableFinder);
      expect(identical(stateBefore, stateAfterFocus), isTrue);
      expect(
        tester.widget<TextField>(firstScoreField).focusNode?.hasFocus,
        isTrue,
      );

      await tester.enterText(firstScoreField, '88');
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

    testWidgets(
        'blocks silent writes across cycle rollover until confirmed, keeps Undo separate, and exports verified old vs active Excel values',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
      final baseData = fixture.legacy();
      final legacyWithMark = GradebookDataset(
        ownerId: baseData.ownerId,
        classId: baseData.classId,
        className: baseData.className,
        subject: baseData.subject,
        groupNumber: baseData.groupNumber,
        schoolYear: baseData.schoolYear,
        term: baseData.term,
        courseworkWeightPercent: 40,
        students: baseData.students,
        categories: [
          for (final name in ['Quiz', 'Classwork', 'Homework', 'Participation'])
            fixture.category(name, 25),
        ],
        assessments: baseData.assessments,
        scores: [
          for (final s in baseData.scores)
            s.studentId == 'one' && s.gradeItemId == 'quiz1'
                ? s.copyWith(score: 80)
                : s,
        ],
        exams: baseData.exams,
      );

      final gs = GradingPeriodService(repo);
      await gs.adoptLegacy(
        dataset: legacyWithMark,
        periodId: 'old',
        label: 'Original',
        at: DateTime.utc(2026, 8, 25),
      );
      await gs.rollover(
        classId: 'class',
        periodId: 'old',
        expectedRevision: 0,
        nextPeriodId: 'p1',
        label: 'Semester 1 — Midterm',
        at: DateTime.utc(2026, 9, 1),
      );
      // Seed an explicit known old mark (80) in Semester 1 — Midterm.
      final p1Session = GradingPeriodUiController(repo, 'class');
      await p1Session.initialize();
      addTearDown(p1Session.dispose);
      final p1Adapter =
          PeriodGradebookAdapter(p1Session, fixture.classRecord());
      final p1Workspace = GradebookWorkspace(p1Adapter, 'class');
      await p1Workspace.load();
      addTearDown(p1Workspace.dispose);
      final p1Quiz1 =
          p1Workspace.items.firstWhere((a) => a.gradeItemId == 'p1:quiz:1');
      for (final item in p1Workspace.categoryItems(p1Quiz1.categoryId)) {
        await p1Workspace.saveScore('one', item, 80, 'teacher@example.invalid');
      }

      final calendar = AcademicCalendarConfig.defaultsFor(DateTime(2026, 9, 10));
      final newCycleNow =
          DateTime(2026, 11, 16, 9, 25); // Mon in Semester 1 — Final (starts Nov 14)
      final pending = ClassroomLessonContextResolver.pendingCycleRollover(
        calendar: calendar,
        book: (await repo.load('class'))!,
        now: newCycleNow,
      );
      expect(pending, isNotNull);
      expect(pending!.currentPeriodLabel, 'Semester 1 — Midterm');
      expect(pending.nextCycle.label, 'Semester 1 — Final');

      // 1. Opening scheduled participation in new cycle while Midterm is open must NOT auto-start or roll over.
      final p1Store = GradingPeriodParticipationStore(
        repo,
        classId: 'class',
        periodId: 'p1',
        categoryId: 'p1:participation',
        reservedDefaultIds: [
          for (var n = 1; n <= 6; n++) 'p1:participation:$n',
        ],
      );
      final scheduled = ScheduledLessonBinding(
        occurrenceId: 'sched-2026-11-02-0910',
        startsAtUtc: DateTime.utc(2026, 11, 2, 1, 10),
        endsAtUtc: DateTime.utc(2026, 11, 2, 2, 0),
        timeLabel: '09:10–10:00',
        title: 'Science 3B',
      );
      final students = legacyWithMark.students;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PeriodParticipationDialog(
            transaction: ParticipationPeriodTransaction(p1Store),
            students: students,
            initialStudentId: 'one',
            scheduledLesson: scheduled,
            periodLabel: 'Semester 1 — Midterm',
            pendingRolloverCycleLabel: pending.nextCycle.label,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('participation-rollover-guard')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('participation-score')), findsNothing);
      expect((await p1Store.load()).lessons, isEmpty);
      expect((await repo.load('class'))!.activePeriodId, 'p1');

      // 2. Classroom quick-grade entry must also block silent writes into the expired-cycle period.
      final auth = AuthService();
      await auth.login('teacher@example.invalid', 'pw');
      await tester.pumpWidget(ChangeNotifierProvider<AuthService>.value(
        value: auth,
        child: MaterialApp(
          home: Scaffold(
            body: ClassroomGradeEntry(
              classId: 'class',
              studentId: 'one',
              enablePeriodQuickGrade: true,
              pendingRolloverCycleLabel: pending.nextCycle.label,
              loadPeriod: () =>
                  loadClassroomPeriodEntry(repo, fixture.classRecord()),
              openLegacy: () {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('classroom-grade-rollover-guard')),
          findsOneWidget);
      expect(find.byType(ClassroomQuickGradeEditor), findsNothing);

      // 3. Confirm rollover explicitly into Semester 1 — Final (p2).
      final preRollBook = (await repo.load('class'))!;
      await gs.rollover(
        classId: 'class',
        periodId: 'p1',
        expectedRevision: preRollBook.revision,
        nextPeriodId: 'p2',
        label: 'Semester 1 — Final',
        at: newCycleNow.toUtc(),
      );

      // 4. Scheduled lesson now writes participation into p2; deduction + undo only affect p2.
      final p2Store = GradingPeriodParticipationStore(
        repo,
        classId: 'class',
        periodId: 'p2',
        categoryId: 'p2:participation',
        reservedDefaultIds: [
          for (var n = 1; n <= 6; n++) 'p2:participation:$n',
        ],
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PeriodParticipationDialog(
            transaction: ParticipationPeriodTransaction(p2Store),
            students: students,
            initialStudentId: 'one',
            scheduledLesson: scheduled,
            periodLabel: 'Semester 1 — Final',
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final dedBtn =
          find.byKey(ValueKey('incident-${BehaviourReason.values.first.name}'));
      await tester.ensureVisible(dedBtn);
      await tester.pumpAndSettle();
      await tester.tap(dedBtn);
      await tester.pumpAndSettle();
      expect(find.text('90 / 100'), findsOneWidget);

      // 5. Enter academic Quiz 1 = 94 in p2 via GradebookWorkspace on PeriodGradebookAdapter, reload, and verify academic Undo leaves participation (90) intact.
      final p2Session = GradingPeriodUiController(repo, 'class');
      await p2Session.initialize();
      addTearDown(p2Session.dispose);
      final adapter = PeriodGradebookAdapter(p2Session, fixture.classRecord());
      final p2Workspace = GradebookWorkspace(adapter, 'class');
      await p2Workspace.load();
      addTearDown(p2Workspace.dispose);
      final quiz1 =
          p2Workspace.items.firstWhere((a) => a.gradeItemId == 'p2:quiz:1');
      for (final item in p2Workspace.categoryItems(quiz1.categoryId)) {
        await p2Workspace.saveScore('one', item, 94, 'teacher@example.invalid');
      }
      // Reload fresh session and confirm 94 + participation 90 persisted in p2 while p1 kept 80.
      final reloadedSession = GradingPeriodUiController(repo, 'class');
      await reloadedSession.initialize();
      addTearDown(reloadedSession.dispose);
      expect(
        reloadedSession.book!.active.dataset.scores
            .where((s) => s.studentId == 'one' && s.gradeItemId == 'p2:quiz:1')
            .single
            .score,
        94,
      );
      expect(
        reloadedSession.book!.active.dataset.scores
            .where((s) =>
                s.studentId == 'one' && s.gradeItemId == 'p2:participation:1')
            .single
            .score,
        90,
      );
      expect(
        reloadedSession.book!.periods
            .firstWhere((p) => p.periodId == 'p1')
            .dataset
            .scores
            .where((s) => s.studentId == 'one' && s.gradeItemId == 'p1:quiz:1')
            .single
            .score,
        80,
      );

      // Academic Undo in p2 reverts the last quiz score only; p2 participation stays 90 and p1 stays 80.
      expect(p2Workspace.canUndo, isTrue);
      final undoneQuizId = p2Workspace.categoryItems(quiz1.categoryId).last.gradeItemId;
      await p2Workspace.undoLastEdit();
      final afterUndo = (await repo.load('class'))!;
      expect(
        afterUndo.active.dataset.scores
            .where((s) => s.studentId == 'one' && s.gradeItemId == undoneQuizId)
            .firstOrNull
            ?.score,
        isNull,
      );
      expect(
        afterUndo.active.dataset.scores
            .where((s) =>
                s.studentId == 'one' && s.gradeItemId == 'p2:participation:1')
            .single
            .score,
        90,
      );
      // Re-enter 94 for active period Excel verification.
      await p2Workspace.saveScore(
          'one',
          p2Workspace.categoryItems(quiz1.categoryId).last,
          94,
          'teacher@example.invalid');

      // Re-open participation after academic edits, deduct -> 80, then tap participation Undo -> 90; academic 94 and p1 stay intact.
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PeriodParticipationDialog(
            key: const ValueKey('participation-reopened'),
            transaction: ParticipationPeriodTransaction(p2Store),
            students: students,
            initialStudentId: 'one',
            scheduledLesson: scheduled,
            periodLabel: 'Semester 1 — Final',
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final dedBtnAgain =
          find.byKey(ValueKey('incident-${BehaviourReason.values.first.name}'));
      await tester.ensureVisible(dedBtnAgain);
      await tester.pumpAndSettle();
      await tester.tap(dedBtnAgain);
      await tester.pumpAndSettle();
      expect(find.text('80 / 100'), findsOneWidget);

      final undoParticipationBtn = find.text('Undo last change');
      await tester.ensureVisible(undoParticipationBtn);
      await tester.pumpAndSettle();
      await tester.tap(undoParticipationBtn);
      await tester.pumpAndSettle();
      expect(find.text('90 / 100'), findsOneWidget);

      final afterParticipationUndo = (await repo.load('class'))!;
      expect(
        afterParticipationUndo.active.dataset.scores
            .where((s) => s.studentId == 'one' && s.gradeItemId == 'p2:quiz:1')
            .single
            .score,
        94,
      );
      expect(
        afterParticipationUndo.active.dataset.scores
            .where((s) =>
                s.studentId == 'one' && s.gradeItemId == 'p2:participation:1')
            .single
            .score,
        90,
      );
      expect(
        afterParticipationUndo.periods
            .firstWhere((p) => p.periodId == 'p1')
            .dataset
            .scores
            .where((s) => s.studentId == 'one' && s.gradeItemId == 'p1:quiz:1')
            .single
            .score,
        80,
      );

      // 6. Export both active (p2) and historical (p1) Excel files and inspect actual cell values.
      final exported = <String, Uint8List>{};
      final exportSession = GradingPeriodUiController(repo, 'class');
      await exportSession.initialize();
      addTearDown(exportSession.dispose);

      await tester.pumpWidget(MaterialApp(
        home: PeriodGradebookWorkspace(
          session: exportSession,
          classRecord: fixture.classRecord(),
          export: (bytes, name) async {
            exported[name] = bytes;
          },
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('period-export-active-btn')));
      await tester.pumpAndSettle();
      expect(exported.containsKey('gradebook_class_p2.xlsx'), isTrue);

      await tester.tap(find.byKey(const ValueKey('period-p2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Semester 1 — Midterm · Archived').last);
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('period-export-historical-btn')));
      await tester.pumpAndSettle();
      expect(exported.containsKey('historical_class_p1.xlsx'), isTrue);

      String cellDump(Uint8List bytes) {
        final book = Excel.decodeBytes(bytes);
        final values = <String>[];
        for (final sheet in book.tables.values) {
          for (final row in sheet.rows) {
            for (final cell in row) {
              if (cell?.value != null) values.add('${cell!.value}');
            }
          }
        }
        return values.join('|');
      }

      final activeCells = cellDump(exported['gradebook_class_p2.xlsx']!);
      final historicalCells = cellDump(exported['historical_class_p1.xlsx']!);

      expect(activeCells, contains('94'));
      expect(activeCells, contains('90'));
      expect(activeCells, isNot(contains('|80|')));

      expect(historicalCells, contains('80'));
      expect(historicalCells, isNot(contains('94')));
    });

    test(
        'pendingCycleRollover guards Current period, custom names after boundary, and stale same-name periods',
        () async {
      final calendar = AcademicCalendarConfig.defaultsFor(DateTime(2026, 9, 10));
      final base = fixture.legacy();
      final nativeDataset = GradebookDataset(
        ownerId: base.ownerId,
        classId: base.classId,
        className: base.className,
        subject: base.subject,
        groupNumber: base.groupNumber,
        schoolYear: base.schoolYear,
        term: base.term,
        courseworkWeightPercent: 40,
        students: base.students,
        categories: [
          for (final name in ['Quiz', 'Classwork', 'Homework', 'Participation'])
            fixture.category(name, 25),
        ],
        assessments: base.assessments,
        scores: base.scores,
        exams: base.exams,
      );

      // 1. Standard label from a prior academic year cannot rely on name alone.
      final staleSameNameRepo = InMemoryGradingPeriodRepository(ownerId: 'owner');
      await GradingPeriodService(staleSameNameRepo).adoptLegacy(
        dataset: nativeDataset,
        periodId: 'stale-2025',
        label: 'Semester 1 — Midterm',
        at: DateTime.utc(2025, 9, 10),
      );
      final stalePending = ClassroomLessonContextResolver.pendingCycleRollover(
        calendar: calendar,
        book: (await staleSameNameRepo.load('class'))!,
        now: DateTime(2026, 10, 5, 9, 25),
      );
      expect(stalePending, isNotNull);
      expect(stalePending!.isAmbiguous, isTrue);

      // 2. Adopted generic "Current period" is guarded even inside active dates.
      final adoptedRepo = InMemoryGradingPeriodRepository(ownerId: 'owner');
      await GradingPeriodService(adoptedRepo).adoptLegacy(
        dataset: nativeDataset,
        periodId: 'adopted',
        label: 'Current period',
        at: DateTime.utc(2026, 11, 15),
      );
      final adoptedPending = ClassroomLessonContextResolver.pendingCycleRollover(
        calendar: calendar,
        book: (await adoptedRepo.load('class'))!,
        now: DateTime(2026, 11, 16, 9, 25),
      );
      expect(adoptedPending, isNotNull);
      expect(adoptedPending!.isAmbiguous, isTrue);
      expect(adoptedPending.nextCycle.label, 'Semester 1 — Final');

      // 3. Custom-named period works inside its creation cycle, then blocks after boundary.
      final customRepo = InMemoryGradingPeriodRepository(ownerId: 'owner');
      await GradingPeriodService(customRepo).adoptLegacy(
        dataset: nativeDataset,
        periodId: 'custom-1',
        label: 'Unit 1 Physics',
        at: DateTime.utc(2026, 9, 10),
      );
      final customBook = (await customRepo.load('class'))!;
      expect(
        ClassroomLessonContextResolver.pendingCycleRollover(
          calendar: calendar,
          book: customBook,
          now: DateTime(2026, 10, 5, 9, 25),
        ),
        isNull,
      );
      final customAfterBoundary =
          ClassroomLessonContextResolver.pendingCycleRollover(
        calendar: calendar,
        book: customBook,
        now: DateTime(2026, 11, 16, 9, 25),
      );
      expect(customAfterBoundary, isNotNull);
      expect(customAfterBoundary!.nextCycle.label, 'Semester 1 — Final');
      expect(
        calendar
            .suggestNextCycle(
              ['Unit 1 Physics'],
              now: DateTime(2026, 11, 16),
            )
            .label,
        'Semester 1 — Final',
      );
    });

    final rollbackScenarios = [
      (
        periodId: 'legacy_cur',
        label: 'Current period',
        createdAt: DateTime.utc(2026, 9, 1),
        oldQuizMark: 76.0,
        oldParticipationMark: 95.0,
        expectAmbiguousCopy: true,
      ),
      (
        periodId: 'custom_1',
        label: 'Unit 1 Physics',
        createdAt: DateTime.utc(2026, 9, 10),
        oldQuizMark: 82.0,
        oldParticipationMark: 85.0,
        expectAmbiguousCopy: false,
      ),
    ];

    for (final scenario in rollbackScenarios) {
      testWidgets(
          'guards ${scenario.label} after boundary until Gradebook archival, then writes only to new period',
          (tester) async {
        tester.view.physicalSize = const Size(1440, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        String cellDump(Uint8List bytes) {
          final book = Excel.decodeBytes(bytes);
          final values = <String>[];
          for (final sheet in book.tables.values) {
            for (final row in sheet.rows) {
              for (final cell in row) {
                if (cell?.value != null) values.add('${cell!.value}');
              }
            }
          }
          return values.join('|');
        }

        final calendar =
            AcademicCalendarConfig.defaultsFor(DateTime(2026, 9, 10));
        final boundaryNow = DateTime(2026, 11, 16, 9, 25); // Mon in S1 Final
        final scheduled = ScheduledLessonBinding(
          occurrenceId: 'sched-2026-11-16-0910',
          startsAtUtc: DateTime.utc(2026, 11, 16, 1, 10),
          endsAtUtc: DateTime.utc(2026, 11, 16, 2, 0),
          timeLabel: '09:10–10:00',
          title: 'Science 3B',
        );
        final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
        final base = fixture.legacy();
        final seeded = GradebookDataset(
          ownerId: base.ownerId,
          classId: base.classId,
          className: base.className,
          subject: base.subject,
          groupNumber: base.groupNumber,
          schoolYear: base.schoolYear,
          term: base.term,
          courseworkWeightPercent: 40,
          students: base.students,
          categories: [
            for (final entry in [
              ('quiz', 'Quiz'),
              ('classwork', 'Classwork'),
              ('homework', 'Homework'),
              ('participation', 'Participation'),
            ])
              GradingCategory(
                categoryId: '${scenario.periodId}:${entry.$1}',
                classId: 'class',
                name: entry.$2,
                weightPercent: 25,
                aggregationMethod: AggregationMethod.average,
                isActive: true,
                createdAt: scenario.createdAt,
                updatedAt: scenario.createdAt,
              ),
          ],
          assessments: [
            GradeItem(
              gradeItemId: '${scenario.periodId}:quiz:1',
              classId: 'class',
              categoryId: '${scenario.periodId}:quiz',
              name: 'Quiz 1',
              maxScore: 100,
              isActive: true,
              createdAt: scenario.createdAt,
              updatedAt: scenario.createdAt,
            ),
            GradeItem(
              gradeItemId: '${scenario.periodId}:participation:1',
              classId: 'class',
              categoryId: '${scenario.periodId}:participation',
              name: 'Lesson 1',
              maxScore: 100,
              isActive: true,
              createdAt: scenario.createdAt,
              updatedAt: scenario.createdAt,
            ),
          ],
          scores: [
            fixture.score(
              '${scenario.periodId}:quiz:1',
              scenario.oldQuizMark,
            ),
            fixture.score(
              '${scenario.periodId}:participation:1',
              scenario.oldParticipationMark,
            ),
          ],
          exams: const [],
        );

        await GradingPeriodService(repo).adoptLegacy(
          dataset: seeded,
          periodId: scenario.periodId,
          label: scenario.label,
          at: scenario.createdAt,
        );

        final ctx = ClassroomLessonContextResolver.resolve(
          classItem: fixture.classRecord(),
          ownedClasses: [fixture.classRecord()],
          teacherId: 'owner',
          now: boundaryNow,
          calendar: calendar,
          book: (await repo.load('class'))!,
          rosterCount: seeded.students.length,
        );
        expect(ctx.pendingRollover, isNotNull);
        expect(ctx.pendingRollover!.nextCycle.label, 'Semester 1 — Final');
        expect(ctx.pendingRollover!.isAmbiguous, scenario.expectAmbiguousCopy);
        expect(
          ctx.attentionItems.map((i) => i.kind),
          contains(ClassroomAttentionKind.rolloverReady),
        );

        // 1. Scheduled participation must NOT start or write into old period.
        final oldStore = GradingPeriodParticipationStore(
          repo,
          classId: 'class',
          periodId: scenario.periodId,
          categoryId: '${scenario.periodId}:participation',
          reservedDefaultIds: [
            for (var n = 2; n <= 6; n++) '${scenario.periodId}:participation:$n',
          ],
        );
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: PeriodParticipationDialog(
              key: ValueKey('guard-part-${scenario.periodId}'),
              transaction: ParticipationPeriodTransaction(oldStore),
              students: seeded.students,
              initialStudentId: 'one',
              scheduledLesson: scheduled,
              periodLabel: scenario.label,
              pendingRolloverCycleLabel: ctx.pendingRollover!.nextCycle.label,
              pendingRolloverIsAmbiguous: ctx.pendingRollover!.isAmbiguous,
            ),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('participation-rollover-guard')),
            findsOneWidget);
        expect(find.byKey(const ValueKey('participation-score')), findsNothing);
        expect((await oldStore.load()).lessons, isEmpty);

        // 2. Quick Grade must also block silent writes into the old period.
        final auth = AuthService();
        await auth.login('teacher@example.invalid', 'pw');
        await tester.pumpWidget(ChangeNotifierProvider<AuthService>.value(
          value: auth,
          child: MaterialApp(
            home: Scaffold(
              body: ClassroomGradeEntry(
                key: ValueKey('guard-grade-${scenario.periodId}'),
                classId: 'class',
                studentId: 'one',
                enablePeriodQuickGrade: true,
                periodLabel: scenario.label,
                pendingRolloverCycleLabel: ctx.pendingRollover!.nextCycle.label,
                pendingRolloverIsAmbiguous: ctx.pendingRollover!.isAmbiguous,
                loadPeriod: () =>
                    loadClassroomPeriodEntry(repo, fixture.classRecord()),
                openLegacy: () {},
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('classroom-grade-rollover-guard')),
            findsOneWidget);
        expect(find.byType(ClassroomQuickGradeEditor), findsNothing);

        // 3. Explicit Gradebook finalisation & archival via PeriodGradebookWorkspace.
        final exported = <String, Uint8List>{};
        final session = GradingPeriodUiController(repo, 'class');
        await session.initialize();
        await tester.pumpWidget(MaterialApp(
          home: PeriodGradebookWorkspace(
            key: ValueKey('workspace-${scenario.periodId}'),
            session: session,
            classRecord: fixture.classRecord(),
            initialCalendar: calendar,
            export: (bytes, name) async {
              exported[name] = bytes;
            },
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('period-new-btn')));
        await tester.pumpAndSettle();
        final nameField = tester.widget<TextField>(find.byType(TextField).last);
        expect(nameField.controller?.text, 'Semester 1 — Final');
        await tester.tap(find.byKey(const ValueKey('confirm-new-period-btn')));
        await tester.pumpAndSettle();

        final afterRollover = (await repo.load('class'))!;
        final archivedOld = afterRollover.periods
            .firstWhere((p) => p.periodId == scenario.periodId);
        expect(archivedOld.isSealed, isTrue);
        expect(afterRollover.active.label, 'Semester 1 — Final');
        final newPeriodId = afterRollover.activePeriodId;
        expect(
          ClassroomLessonContextResolver.pendingCycleRollover(
            calendar: calendar,
            book: afterRollover,
            now: boundaryNow,
          ),
          isNull,
        );

        // 4. New lesson participation & academic marks write ONLY to the new period.
        final newStore = GradingPeriodParticipationStore(
          repo,
          classId: 'class',
          periodId: newPeriodId,
          categoryId: '$newPeriodId:participation',
          reservedDefaultIds: [
            for (var n = 1; n <= 6; n++) '$newPeriodId:participation:$n',
          ],
        );
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: PeriodParticipationDialog(
              key: ValueKey('new-part-$newPeriodId'),
              transaction: ParticipationPeriodTransaction(newStore),
              students: seeded.students,
              initialStudentId: 'one',
              scheduledLesson: scheduled,
              periodLabel: 'Semester 1 — Final',
            ),
          ),
        ));
        await tester.pumpAndSettle();

        final dedBtn = find
            .byKey(ValueKey('incident-${BehaviourReason.values.first.name}'));
        await tester.ensureVisible(dedBtn);
        await tester.pumpAndSettle();
        await tester.tap(dedBtn);
        await tester.pumpAndSettle();
        expect(find.text('90 / 100'), findsOneWidget);

        final activeSession = GradingPeriodUiController(repo, 'class');
        await activeSession.initialize();
        final activeAdapter =
            PeriodGradebookAdapter(activeSession, fixture.classRecord());
        final activeWorkspace = GradebookWorkspace(activeAdapter, 'class');
        await activeWorkspace.load();
        final newQuiz = activeWorkspace.items
            .firstWhere((a) => a.gradeItemId == '$newPeriodId:quiz:1');
        for (final item in activeWorkspace.categoryItems(newQuiz.categoryId)) {
          await activeWorkspace.saveScore(
              'one', item, 93, 'teacher@example.invalid');
        }
        activeWorkspace.dispose();
        activeSession.dispose();

        // 5. Verify old marks preserved and active vs historical Excel outputs differ accurately.
        final exportSession = GradingPeriodUiController(repo, 'class');
        await exportSession.initialize();
        await tester.pumpWidget(MaterialApp(
          home: PeriodGradebookWorkspace(
            key: ValueKey('export-$newPeriodId'),
            session: exportSession,
            classRecord: fixture.classRecord(),
            initialCalendar: calendar,
            export: (bytes, name) async {
              exported[name] = bytes;
            },
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('period-export-active-btn')));
        await tester.pumpAndSettle();
        expect(exported.containsKey('gradebook_class_$newPeriodId.xlsx'), isTrue);

        await tester.tap(find.byKey(ValueKey('period-$newPeriodId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('${scenario.label} · Archived').last);
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey('period-export-historical-btn')));
        await tester.pumpAndSettle();
        expect(
            exported.containsKey('historical_class_${scenario.periodId}.xlsx'),
            isTrue);

        final activeCells =
            cellDump(exported['gradebook_class_$newPeriodId.xlsx']!);
        final historicalCells =
            cellDump(exported['historical_class_${scenario.periodId}.xlsx']!);

        expect(activeCells, contains('|93.00|'));
        expect(activeCells, contains('|90.00|'));
        expect(
            activeCells,
            isNot(contains('|${scenario.oldQuizMark.toStringAsFixed(2)}|')));
        expect(
            activeCells,
            isNot(contains(
                '|${scenario.oldParticipationMark.toStringAsFixed(2)}|')));

        expect(
            historicalCells,
            contains('|${scenario.oldQuizMark.toStringAsFixed(2)}|'));
        expect(
            historicalCells,
            contains('|${scenario.oldParticipationMark.toStringAsFixed(2)}|'));
        expect(historicalCells, isNot(contains('|93.00|')));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        session.dispose();
        exportSession.dispose();
      });
    }
  });
}
