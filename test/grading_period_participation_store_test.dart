import 'dart:convert';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:gradeflow/components/period_participation_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/repositories/grading_period_repository.dart';
import 'package:gradeflow/repositories/grading_period_storage.dart';
import 'package:gradeflow/repositories/local_repository.dart';
import 'package:gradeflow/services/gradebook_workspace.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/services/grading_period_participation_store.dart';
import 'package:gradeflow/services/grading_period_service.dart';
import 'package:gradeflow/services/historical_grade_export_adapter.dart';
import 'package:gradeflow/services/lesson_participation_ledger.dart';
import 'package:gradeflow/services/participation_period_transaction.dart';
import 'grading_period_test.dart' as fixture;

void main() {
  final at = fixture.at;
  late InMemoryGradingPeriodRepository repo;
  late GradingPeriodService service;
  GradingPeriodParticipationStore adapter({String period = 'p'}) =>
      GradingPeriodParticipationStore(repo,
          classId: 'class',
          periodId: period,
          categoryId: '$period:participation',
          reservedDefaultIds: [
            for (var n = 1; n <= 6; n++) '$period:participation:$n'
          ]);
  LessonScope scope(int lesson, {String period = 'p'}) => (
        ownerId: 'owner',
        classId: 'class',
        periodId: period,
        occurrenceId: 'lesson-$lesson',
        startsAt: at.add(Duration(days: lesson))
      );
  ParticipationEvent incident(int lesson) => ParticipationEvent.deduction(
      scope: scope(lesson),
      operationId: 'event-$lesson',
      studentId: 'one',
      at: scope(lesson).startsAt,
      reason: BehaviourReason.eating,
      policy: BehaviourPolicy());
  Future<ParticipationPeriodSnapshot> record(int lesson, int revision,
          {ParticipationEvent? event}) =>
      ParticipationPeriodTransaction(adapter()).record(
          scope: scope(lesson),
          roster: ['one', 'two'],
          newAssessmentId: 'extra-$lesson',
          at: scope(lesson).startsAt,
          expectedRevision: revision,
          event: event ?? incident(lesson));
  setUp(() async {
    repo = InMemoryGradingPeriodRepository(ownerId: 'owner');
    service = GradingPeriodService(repo);
    final json = fixture.legacy().toJson()
      ..['courseworkWeightPercent'] = 40
      ..['categories'] = []
      ..['assessments'] = []
      ..['scores'] = []
      ..['exams'] = [];
    await service.create(
        context: GradebookDataset.fromJson(json),
        periodId: 'p',
        label: 'Period',
        at: at);
  });

  testWidgets('private panel confirms a deduction and reopens the saved lesson',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 700);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final students = (await repo.load('class'))!.active.dataset.students;
    Widget dialog() => MaterialApp(
          home: PeriodParticipationDialog(
            transaction: ParticipationPeriodTransaction(adapter()),
            students: students,
          ),
        );
    await tester.pumpWidget(dialog());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start lesson'));
    await tester.pumpAndSettle();
    expect(find.text('100 / 100'), findsOneWidget);
    final eating = find.byKey(const ValueKey('incident-eating'));
    await tester.ensureVisible(eating);
    await tester.tap(eating);
    await tester.pumpAndSettle();
    expect(find.text('90 / 100'), findsOneWidget);
    expect(find.text('Change confirmed'), findsOneWidget);

    final stored = await adapter().load();
    expect(
        stored.scores
            .singleWhere((s) => s.studentId == students.first.studentId)
            .score,
        90);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(dialog());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('saved-participation-lessons')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Lesson 1').last);
    await tester.pumpAndSettle();
    expect(find.text('90 / 100'), findsOneWidget);
    final undo = find.text('Undo last change');
    await tester.ensureVisible(undo);
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(find.text('100 / 100'), findsOneWidget);
    expect(
        (await adapter().load())
            .scores
            .singleWhere((s) => s.studentId == students.first.studentId)
            .score,
        100);
  });

  test(
      'events and marks round-trip together and unopened defaults are not future lessons',
      () async {
    await record(1, 0);
    final book = (await repo.load('class'))!;
    expect(book.active.dataset.toJson()['schemaVersion'], 2);
    final reloaded = decodeStoredPeriod(encodeStoredPeriod(book.active));
    expect(reloaded.toJson(), book.active.toJson());
    final projection = await adapter().load();
    expect(projection.lessons.single.scoreFor('one'), 90);
    expect(
        projection.scores.where((s) => s.studentId == 'one').single.score, 90);
    expect(
        HistoricalGradeExportAdapter()
            .calculate(reloaded)['one']!['p:participation'],
        90);
    expect(projection.lessons.single.historyFor('one').single.reason,
        BehaviourReason.eating);
  });

  test(
      'eight lessons, undo, rollover and reopened historical Excel retain exact participation',
      () async {
    for (var lesson = 1; lesson <= 8; lesson++) {
      await record(lesson, lesson - 1);
    }
    final snapshot = await adapter().load();
    expect(snapshot.lessons, hasLength(8));
    expect(snapshot.bindings.map((b) => b.assessmentId).toSet(), hasLength(8));
    expect(snapshot.assessments.where((a) => a.categoryId == 'p:participation'),
        hasLength(8));
    final undo = ParticipationEvent.undo(
        scope: scope(8),
        operationId: 'undo-8',
        studentId: 'one',
        at: scope(8).startsAt,
        targetOperationId: 'event-8');
    await record(8, 8, event: undo);
    final rolled = await service.rollover(
        classId: 'class',
        periodId: 'p',
        expectedRevision: 9,
        nextPeriodId: 'next',
        label: 'Next',
        at: at.add(const Duration(days: 10)));
    final archived = rolled.periods.first;
    expect(archived.results!['one']!['p:participation'], 91.25);
    expect(rolled.active.dataset.participationJson, isNull);
    expect((await adapter().load()).sealed, isTrue);
    // An exact lost-acknowledgement retry can read its committed archive.
    expect((await record(8, 8, event: undo)).sealed, isTrue);
    await expectLater(record(9, rolled.revision), throwsStateError);
    final bytes = HistoricalGradeExportAdapter()
        .generateXlsx(archived, ownerId: 'owner', classId: 'class');
    final excel = Excel.decodeBytes(bytes);
    final sheet = excel.sheets[excel.getDefaultSheet()]!;
    expect(sheet.rows[1][6]!.value.toString(), '91.25');
    expect(
        excel.sheets.values
            .expand((s) => s.rows)
            .expand((r) => r)
            .whereType<Data>()
            .map((c) => c.value.toString())
            .join(' '),
        isNot(contains('eating')));
    final newScope = scope(11, period: 'next');
    final next = await ParticipationPeriodTransaction(adapter(period: 'next'))
        .record(
            scope: newScope,
            roster: ['one', 'two'],
            newAssessmentId: 'next-extra',
            at: newScope.startsAt,
            expectedRevision: rolled.revision);
    expect(next.lessons.single.scoreFor('one'), 100);
    expect(
        (await repo.load('class'))!.periods.first.toJson(), archived.toJson());
  });

  test(
      'stale devices and wrong roster fail without partial history or grade writes',
      () async {
    await record(1, 0);
    final before = jsonEncode((await repo.load('class'))!.toJson());
    await expectLater(record(2, 0), throwsA(isA<Exception>()));
    await expectLater(
        ParticipationPeriodTransaction(adapter()).record(
            scope: scope(2),
            roster: ['one'],
            newAssessmentId: 'extra',
            at: scope(2).startsAt,
            expectedRevision: 1),
        throwsStateError);
    expect(jsonEncode((await repo.load('class'))!.toJson()), before);
  });

  test('saved participation and undo keep a completed regular gradebook intact',
      () async {
    SharedPreferences.setMockInitialValues({});
    final records = LocalRepository();
    await records
        .saveStudents('class', [fixture.pupil('one'), fixture.pupil('two')]);
    final regular = GradebookWorkspace(records, 'class');
    addTearDown(regular.dispose);
    await regular.load();
    await regular.setUpCategories();
    for (final category in regular.categories) {
      await regular.addAssessment(
          category.categoryId, '${category.name} 1', 100);
    }
    for (final item in regular.items) {
      await regular.saveScore('one', item, 80, 'owner');
    }
    await regular.saveExam('one', 90);

    final existingScores = Map.of(regular.values);
    final existingItems = regular.items.map((item) => item.toJson()).toList();
    Future<void> expectUnchanged() async {
      final reopened = GradebookWorkspace(records, 'class');
      try {
        await reopened.load();
        expect(reopened.values, existingScores);
        expect(reopened.items.map((item) => item.toJson()), existingItems);
        expect(reopened.exam('one'), 90);
        expect(reopened.process('one'), closeTo(80, 1e-9));
        expect(reopened.finalGrade('one'), closeTo(86, 1e-9));
        expect(reopened.finalGrade('two'), isNull);
      } finally {
        reopened.dispose();
      }
    }

    await record(1, 0);
    final deducted = (await repo.load('class'))!.active;
    final restored = decodeStoredPeriod(Map<String, dynamic>.from(
        jsonDecode(jsonEncode(encodeStoredPeriod(deducted))) as Map));
    expect(restored.toJson(), deducted.toJson());
    expect((await adapter().load()).lessons.single.scoreFor('one'), 90);
    await expectUnchanged();

    await record(1, 1,
        event: ParticipationEvent.undo(
          scope: scope(1),
          operationId: 'undo-preservation',
          studentId: 'one',
          at: scope(1).startsAt,
          targetOperationId: 'event-1',
        ));
    expect((await adapter().load()).lessons.single.scoreFor('one'), 100);
    await expectUnchanged();
  });

  test('tampered grades, history removal and incorrect schema fail closed',
      () async {
    await record(1, 0);
    final before = (await repo.load('class'))!;
    final corrupted = before.active.dataset.toJson();
    (corrupted['scores'] as List).first['score'] = 0;
    expect(() => GradebookDataset.fromJson(corrupted), throwsStateError);
    final wrongSchema = before.active.dataset.toJson()..['schemaVersion'] = 1;
    expect(() => GradebookDataset.fromJson(wrongSchema), throwsFormatException);
    final oldClient = before.active.toJson();
    (oldClient['dataset'] as Map).remove('participationJson');
    oldClient['dataset']['schemaVersion'] = 1;
    final lost = GradingPeriod.fromJson(oldClient);
    await expectLater(
        repo.compareAndSet(
            GradingPeriodBook(
                ownerId: 'owner',
                classId: 'class',
                revision: 2,
                activePeriodId: 'p',
                periods: [lost]),
            expectedRevision: 1),
        throwsStateError);
    expect((await repo.load('class'))!.toJson(), before.toJson());
  });
}
