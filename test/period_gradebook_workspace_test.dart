import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/repositories/grading_period_repository.dart';
import 'package:gradeflow/screens/period_gradebook_workspace.dart';
import 'package:gradeflow/services/grading_period_participation_store.dart';
import 'package:gradeflow/services/grading_period_service.dart';
import 'package:gradeflow/services/grading_period_ui_controller.dart';
import 'package:gradeflow/services/historical_grade_export_adapter.dart';
import 'package:gradeflow/services/lesson_participation_ledger.dart';
import 'package:gradeflow/services/participation_period_transaction.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'grading_period_test.dart' as fixture;

void main() {
  testWidgets('archived gradebook is read only and exports the frozen data',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
    final service = GradingPeriodService(repo);
    await service.adoptLegacy(dataset: fixture.legacy(), periodId: 'old',
        label: 'Old period', at: fixture.at);
    final before = await service.rollover(classId: 'class', periodId: 'old',
        expectedRevision: 0, nextPeriodId: 'new', label: 'New period',
        at: fixture.at.add(const Duration(days: 1)));
    final session = GradingPeriodUiController(repo, 'class');
    addTearDown(session.dispose);
    await session.initialize();
    session.select('old');
    Uint8List? downloaded;
    String? filename;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: PeriodGradebookWorkspace(
        session: session,
        classRecord: fixture.classRecord(),
        export: (bytes, name) async { downloaded = bytes; filename = name; },
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'desktop archive layout');
    expect(find.text('Archived period · Read only'), findsOneWidget);
    expect(find.text('Export historical Excel'), findsOneWidget);
    expect(find.text('New grading period'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(DataTable), findsOneWidget);
    await tester.tap(find.text('Export historical Excel'));
    await tester.pumpAndSettle();
    expect(filename, 'historical_class_old.xlsx');
    expect(downloaded, isNotNull);
    expect(fixture.cells(downloaded!), fixture.cells(
      HistoricalGradeExportAdapter().generateXlsx(before.periods.first,
          ownerId: 'owner', classId: 'class'),
    ));
    expect((await repo.load('class'))!.toJson(), before.toJson());
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'phone archive layout');
    expect(find.text('Archived period · Read only'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    downloaded = null;
    await tester.tap(find.text('Export historical Excel'));
    await tester.pumpAndSettle();
    expect(downloaded, isNotNull);
    expect(fixture.cells(downloaded!), fixture.cells(
      HistoricalGradeExportAdapter().generateXlsx(before.periods.first,
          ownerId: 'owner', classId: 'class'),
    ));
    expect((await repo.load('class'))!.toJson(), before.toJson());
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('active period accepts scores and switching periods preserves both datasets',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
    final service = GradingPeriodService(repo);
    await service.adoptLegacy(dataset: fixture.legacy(), periodId: 'old',
        label: 'Old period', at: fixture.at);
    final before = await service.rollover(classId: 'class', periodId: 'old',
        expectedRevision: 0, nextPeriodId: 'new', label: 'New period',
        at: fixture.at.add(const Duration(days: 1)));
    final session = GradingPeriodUiController(repo, 'class');
    addTearDown(session.dispose);
    await session.initialize();
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: PeriodGradebookWorkspace(
        session: session,
        classRecord: fixture.classRecord(),
        export: (bytes, filename) async {},
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'active gradebook layout');
    expect(find.byType(Slider), findsNothing);
    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('Summary'), findsOneWidget);
    expect(find.text('New grading period'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Quiz'));
    await tester.pumpAndSettle();
    final scoreField = find.byKey(const ValueKey('one::new:quiz:1'));
    expect(scoreField, findsOneWidget);
    await tester.enterText(scoreField, '76');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    final after = (await repo.load('class'))!;
    expect(after.active.dataset.assessments, hasLength(20));
    expect(after.active.dataset.scores.singleWhere((s) =>
        s.studentId == 'one' && s.gradeItemId == 'new:quiz:1').score, 76);
    expect(after.periods.first.toJson(), before.periods.first.toJson());
    await tester.tap(find.byKey(const ValueKey('period-new')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Old period · Archived').last);
    await tester.pumpAndSettle();
    expect(find.text('Archived period · Read only'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byKey(const ValueKey('period-old')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New period · Active').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Quiz'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(scoreField).controller!.text, '76');
    expect((await repo.load('class'))!.periods.first.toJson(), before.periods.first.toJson());
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('ensureInitial bootstraps missing book and onClose handles leave',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
    final service = GradingPeriodService(repo);
    var closed = false;
    final session = GradingPeriodUiController(
      repo,
      'class',
      ensureInitial: () => service.adoptLegacy(
        dataset: fixture.legacy(),
        periodId: 'initial',
        label: 'Current period',
        at: fixture.at,
      ),
    );
    addTearDown(session.dispose);
    await session.initialize();
    expect(session.book?.activePeriodId, 'initial');
    await tester.pumpWidget(MaterialApp(
      home: PeriodGradebookWorkspace(
        session: session,
        classRecord: fixture.classRecord(),
        onClose: () => closed = true,
        export: (bytes, filename) async {},
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('period-new-btn')), findsOneWidget);
    await tester.tap(find.byTooltip('Back to class workspace'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
  });

  testWidgets(
      'active period reload, Excel export, and academic Undo stay separate from archived scores and participation Undo',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
    final service = GradingPeriodService(repo);
    final legacyData = fixture.legacy().toJson()
      ..['courseworkWeightPercent'] = 40
      ..['categories'] = [
        for (final name in ['Quiz', 'Classwork', 'Homework', 'Participation'])
          fixture.category(name, 25).toJson(),
      ];
    await service.adoptLegacy(
        dataset: GradebookDataset.fromJson(legacyData),
        periodId: 'old',
        label: 'Old period',
        at: fixture.at);
    final rolled = await service.rollover(
        classId: 'class',
        periodId: 'old',
        expectedRevision: 0,
        nextPeriodId: 'new',
        label: 'New period',
        at: fixture.at.add(const Duration(days: 1)));
    final sealedOldBytes = HistoricalGradeExportAdapter()
        .generateXlsx(rolled.periods.first, ownerId: 'owner', classId: 'class');

    // Record a separate participation event in the participation store.
    final partStore = GradingPeriodParticipationStore(
      repo,
      classId: 'class',
      periodId: 'new',
      categoryId: 'new:participation',
      reservedDefaultIds: [
        for (var n = 1; n <= 6; n++) 'new:participation:$n',
      ],
    );
    final recorder = ParticipationPeriodTransaction(partStore);
    final LessonScope scope = (
      ownerId: 'owner',
      classId: 'class',
      periodId: 'new',
      occurrenceId: 'lesson-1',
      startsAt: fixture.at.add(const Duration(days: 2)).toUtc(),
    );
    await recorder.record(
      scope: scope,
      roster: const ['one', 'two'],
      newAssessmentId: 'new:participation:1',
      at: fixture.at.add(const Duration(days: 2)).toUtc(),
      expectedRevision: 1,
      event: ParticipationEvent.deduction(
        operationId: 'op-1',
        scope: scope,
        studentId: 'one',
        reason: BehaviourReason.talkingAfterWarning,
        policy: BehaviourPolicy(),
        at: fixture.at.add(const Duration(days: 2)).toUtc(),
      ),
    );

    final session = GradingPeriodUiController(repo, 'class');
    addTearDown(session.dispose);
    await session.initialize();
    Uint8List? exported;
    String? exportedName;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: PeriodGradebookWorkspace(
        session: session,
        classRecord: fixture.classRecord(),
        export: (bytes, name) async {
          exported = bytes;
          exportedName = name;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'Quiz'));
    await tester.pumpAndSettle();
    final scoreField = find.byKey(const ValueKey('one::new:quiz:1'));
    await tester.enterText(scoreField, '88');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();

    // Active period Excel exports the new mark, while sealed period Excel stays identical.
    await tester.tap(find.byKey(const ValueKey('period-export-active-btn')));
    await tester.pumpAndSettle();
    expect(exportedName, 'gradebook_class_new.xlsx');
    expect(exported, isNotNull);
    final currentBook = (await repo.load('class'))!;
    expect(
      fixture.cells(HistoricalGradeExportAdapter().generateXlsx(
        currentBook.periods.first,
        ownerId: 'owner',
        classId: 'class',
      )),
      fixture.cells(sealedOldBytes),
    );

    // Academic grade Undo reverts the quiz score without undoing participation deduction.
    await tester.tap(find.text('Undo last edit'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(scoreField).controller!.text, '');
    final afterUndo = (await repo.load('class'))!;
    expect(
      afterUndo.active.dataset.scores
          .singleWhere(
              (s) => s.studentId == 'one' && s.gradeItemId == 'new:quiz:1')
          .score,
      isNull,
    );
    expect(
      afterUndo.active.dataset.scores
          .singleWhere((s) =>
              s.studentId == 'one' && s.gradeItemId == 'new:participation:1')
          .score,
      90,
    );

    // Enter a mark again and verify it survives a fresh controller reload.
    await tester.enterText(scoreField, '91');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    final reloadedSession = GradingPeriodUiController(repo, 'class');
    addTearDown(reloadedSession.dispose);
    await reloadedSession.initialize();
    expect(
      reloadedSession.book!.active.dataset.scores
          .singleWhere(
              (s) => s.studentId == 'one' && s.gradeItemId == 'new:quiz:1')
          .score,
      91,
    );
  });
}
