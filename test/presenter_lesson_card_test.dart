import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/home/presenter_lesson_card.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';

void main() {
  final start = DateTime(2026, 12, 10, 13, 50);
  final end = DateTime(2026, 12, 10, 14, 40);
  final nextStart = DateTime(2026, 12, 10, 14, 50);
  Class sample(String id, String name, String subject) => Class(
        classId: id, className: name, subject: subject,
        teacherId: 'synthetic-teacher', schoolYear: '2026-2027',
        term: 'Semester 1', createdAt: start, updatedAt: start,
      );
  final a = sample('a', 'Grade 10A', 'Mathematics');
  final b = sample('b', 'Grade 11B', 'Science');
  final current = HomeTeachingMoment(
      title: 'Grade 10A', classId: 'a', startAt: start, endAt: end);
  final next = HomeTeachingMoment(title: 'Grade 11B', classId: 'b',
      startAt: nextStart, endAt: nextStart.add(const Duration(minutes: 50)));

  Future<void> show(WidgetTester tester, {
    required DateTime now, required HomeTeachingSequence sequence,
    Class? selected, DateTime? previous, ValueChanged<String>? onSelect,
    double width = 520,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Center(
            child: SizedBox(
              width: width,
              child: PresenterLessonCard(
                now: now, sequence: sequence,
                scheduledClass: sequence.current == null ? null : a,
                nextClass: sequence.next == null ? null : b,
                previousLessonEnd: previous, selectedClass: selected ?? a,
                classes: [a, b], onSelectClass: onSelect ?? (_) {},
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  testWidgets('actual scheduled time and lesson progress', (tester) async {
    await show(tester, now: start.add(const Duration(minutes: 26)),
        sequence: HomeTeachingSequence(current: current, next: next));
    expect(find.text('TEACHING NOW'), findsOneWidget);
    expect(find.text('24'), findsOneWidget);
    expect(find.text('Ends 14:40'), findsOneWidget);
    expect(find.text('UP NEXT · 14:50'), findsOneWidget);
    final progress = tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('presenter-lesson-progress')));
    expect(progress.value, closeTo(0.52, 0.001));
  });

  testWidgets('five minute warning and end boundary', (tester) async {
    final sequence = HomeTeachingSequence(current: current, next: next);
    await show(tester, now: end.subtract(const Duration(minutes: 5)),
        sequence: sequence);
    expect(find.text('FINISHING SOON'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    await show(tester, now: end, sequence: sequence, previous: end);
    expect(find.text('BETWEEN LESSONS'), findsOneWidget);
    expect(find.text('10'), findsOneWidget);
    expect(find.byKey(const ValueKey('presenter-lesson-progress')), findsNothing);
  });

  testWidgets('before class and unscheduled states', (tester) async {
    await show(tester, now: nextStart.subtract(const Duration(minutes: 12)),
        sequence: HomeTeachingSequence(next: next));
    expect(find.text('NEXT LESSON AHEAD'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    await show(tester, now: start, sequence: const HomeTeachingSequence());
    expect(find.text('PRESENTER READY'), findsOneWidget);
    expect(find.text('No upcoming lesson'), findsOneWidget);
    expect(find.byKey(const ValueKey('presenter-lesson-minutes')), findsNothing);
    expect(find.byKey(const ValueKey('presenter-lesson-progress')), findsNothing);
  });

  testWidgets('manual selection preserves scheduled lesson on narrow screen',
      (tester) async {
    String? tapped;
    await show(tester, now: start, width: 304,
        sequence: HomeTeachingSequence(current: current, next: next),
        selected: b, onSelect: (id) => tapped = id);
    expect(find.text('Tools selected: Grade 11B'), findsOneWidget);
    expect(find.text('CURRENT LESSON'), findsOneWidget);
    expect(find.text('Grade 10A'), findsNWidgets(2));
    await tester.tap(find.text('Grade 10A').last);
    expect(tapped, 'a');
    expect(tester.takeException(), isNull);
  });

  testWidgets('later day never invents same-day countdown', (tester) async {
    await show(tester, now: start.subtract(const Duration(days: 1)),
        sequence: HomeTeachingSequence(next: next));
    expect(find.text('PRESENTER READY'), findsOneWidget);
    expect(find.text('Grade 11B · Science'), findsOneWidget);
    expect(find.byKey(const ValueKey('presenter-lesson-minutes')), findsNothing);
  });
}
