import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/home/approved_teacher_home.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/services/teacher_workspace_snapshot_service.dart';

TeacherWorkspaceReminderSnapshot _item(
  String text,
  DateTime date, {
  String kind = 'legacy',
  DateTime? endDate,
}) =>
    TeacherWorkspaceReminderSnapshot(
      text: text,
      timestamp: date,
      endDate: endDate,
      kind: kind,
      done: false,
      classIds: const [],
    );

void main() {
  testWidgets('approved Home marks imported dates and does not list old events',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final today = DateTime.now();
    final todayKey = '${today.year.toString().padLeft(4, '0')}-'
        '${today.month.toString().padLeft(2, '0')}-'
        '${today.day.toString().padLeft(2, '0')}';
    final items = [
      _item('Old orientation', today.subtract(const Duration(days: 50))),
      _item(
          'Current school event', DateTime(today.year, today.month, today.day),
          kind: 'school_event'),
      _item('Teacher task', DateTime(today.year, today.month, today.day),
          kind: 'task'),
    ];
    await _pumpHome(tester, items);

    expect(
        find.byKey(ValueKey('home-calendar-marker-$todayKey')), findsOneWidget);
    expect(find.text('Your week'), findsOneWidget);
    expect(find.text('Current school event'), findsOneWidget);
    expect(find.text('Teacher task'), findsOneWidget);
    expect(find.text('Old orientation'), findsNothing);
  });

  testWidgets('desktop planning lists scroll independently inside Your week',
      (tester) async {
    _setViewport(tester, const Size(1440, 800));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var plannerOpened = false;
    await _pumpHome(
        tester,
        [
          for (var i = 0; i < 24; i++)
            _item('Task $i', today.add(Duration(minutes: i)), kind: 'task'),
          for (var i = 0; i < 24; i++)
            _item('School event $i', today, kind: 'school_event'),
        ],
        onOpenPlanner: () => plannerOpened = true);

    final week = find.byKey(const ValueKey('home-your-week'));
    final tasks = find.byKey(const ValueKey('home-needs-attention-list'));
    final events = find.byKey(const ValueKey('home-coming-up-list'));
    final planner = find.text('See full Planner');
    final pinned = [
      find.text('Your week'),
      find.text('Needs attention'),
      find.text('Coming up · next 14 days'),
      planner,
    ];
    final initialBounds = tester.getRect(week);
    final pinnedBounds = pinned.map(tester.getRect).toList();

    double offset(Finder list) => tester
        .state<ScrollableState>(find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        ))
        .position
        .pixels;
    expect(offset(tasks), 0);
    expect(offset(events), 0);
    final taskCenter = tester.getCenter(tasks);
    await tester.sendEventToBinding(PointerScrollEvent(
      kind: PointerDeviceKind.mouse,
      position: taskCenter,
      scrollDelta: const Offset(0, 210),
    ));
    await tester.pumpAndSettle();
    final tasksOffset = offset(tasks);
    expect(tasksOffset, greaterThan(0));
    expect(offset(events), 0);

    await tester.drag(events, const Offset(0, -45));
    await tester.pumpAndSettle();
    expect(offset(events), greaterThan(0));
    expect(offset(tasks), tasksOffset);
    expect(tester.getRect(week), initialBounds);
    expect(pinned.map(tester.getRect).toList(), pinnedBounds);
    expect(tester.takeException(), isNull);
    await tester.tap(planner);
    expect(plannerOpened, isTrue);
  });

  testWidgets('narrow Home keeps empty planning sections in the page scroll',
      (tester) async {
    _setViewport(tester, const Size(390, 800));
    await _pumpHome(tester, const []);
    final planner = find.text('See full Planner', skipOffstage: false);
    await tester.scrollUntilVisible(
      planner,
      240,
      scrollable: find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(
        find.text('No urgent tasks. Add to-dos in Planner.'), findsOneWidget);
    expect(find.text('No upcoming school events or other dated reminders.'),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('home-needs-attention-list')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Your week uses side-by-side triage and timeline with status badges on desktop',
      (tester) async {
    _setViewport(tester, const Size(1440, 900));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await _pumpHome(tester, [
      _item('Overdue cover', today.subtract(const Duration(days: 2)),
          kind: 'task'),
      _item('Club Time', today.add(const Duration(days: 1)),
          kind: 'school_event'),
    ]);

    expect(find.text('1 overdue'), findsOneWidget);
    expect(find.text('1 upcoming'), findsOneWidget);
    final tasks = find.byKey(const ValueKey('home-needs-attention-list'));
    final events = find.byKey(const ValueKey('home-coming-up-list'));
    expect(tester.getTopLeft(events).dx,
        greaterThan(tester.getTopLeft(tasks).dx));
    expect(tester.takeException(), isNull);
  });
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpHome(
  WidgetTester tester,
  List<TeacherWorkspaceReminderSnapshot> items, {
  VoidCallback onOpenPlanner = _noop,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ApprovedTeacherHome(
          teacherName: 'Test Teacher',
          schoolName: 'Test School',
          primaryClass: null,
          classes: const <Class>[],
          studentCounts: const {},
          reminders: items,
          loading: false,
          remindersAvailable: true,
          onSelectClass: (_) {},
          onOpenClassroom: () {},
          onOpenPlanner: onOpenPlanner,
          onOpenGrades: () {},
          onOpenStudents: () {},
          onOpenIedStudio: () {},
          onOpenScience: () {},
          onMoreHomeTools: () {},
          onToggleTheme: () {},
          onAttention: () {},
          onAssistant: () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _noop() {}
