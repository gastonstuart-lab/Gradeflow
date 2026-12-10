import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gradeflow/components/home/personal_link_shelf.dart';
import 'package:gradeflow/components/home/teacher_home_integration_panel.dart';
import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:gradeflow/services/teacher_workspace_snapshot_service.dart';
import 'package:gradeflow/theme.dart';

Class _class(String id, String name) => Class(
      classId: id,
      className: name,
      subject: 'Synthetic Biology',
      schoolYear: '2026-2027',
      term: 'Fall',
      teacherId: 'synthetic-teacher',
      createdAt: DateTime(2026, 10, 29),
      updatedAt: DateTime(2026, 10, 29),
    );

void main() {

  for (final dimensions in [const Size(1280, 900), const Size(1440, 1000)]) {
    for (final dark in [false, true]) {
      testWidgets('approved Home opens Studio at $dimensions with dark=$dark', (tester) async {
        tester.view.physicalSize = dimensions;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final router = GoRouter(initialLocation: '/home-test', routes: [
          GoRoute(path: '/home-test', builder: (_, __) => const Scaffold(
            body: TeacherHomeIntegrationPanel(
              approvedAppearance: true, primaryClass: null,
              classes: [], primaryReminder: null,
            ),
          )),
          GoRoute(path: AppRoutes.whiteboard, builder: (_, __) => const Scaffold(
            body: Text('Teaching Studio destination'),
          )),
        ]);
        addTearDown(router.dispose);
        await tester.pumpWidget(MaterialApp.router(
          theme: dark ? darkTheme : lightTheme, routerConfig: router,
        ));
        await tester.pumpAndSettle();
        expect(find.text('Check Planner'), findsOneWidget);
        final studio = find.text('Whiteboard & PDF');
        expect(studio, findsOneWidget);
        await tester.ensureVisible(studio);
        await tester.tap(studio);
        await tester.pumpAndSettle();
        expect(find.text('Teaching Studio destination'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  void size(WidgetTester tester, [Size value = const Size(1440, 960)]) {
    tester.view.physicalSize = value;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('the full timetable Home stays aligned after leaving fullscreen',
      (tester) async {
    size(tester, const Size(1920, 1080));
    final classes = List.generate(9, (i) => _class('class-$i', 'Class $i'));
    final day = (DateTime.now().weekday - 1 + 1) % 7;
    await tester.pumpWidget(MaterialApp(
      theme: darkTheme,
      home: Scaffold(
        body: TeacherHomeIntegrationPanel(
          approvedAppearance: true,
          primaryClass: classes.first,
          classes: classes,
          primaryReminder: null,
          onCustomiseHome: () {},
          timetable: HomeWeeklyTimetable(name: 'Test timetable', classes: [
            TimeSlotClass(dayOfWeek: day, startMinutes: 480, endMinutes: 530,
                title: 'Class 0', classId: 'class-0'),
            TimeSlotClass(dayOfWeek: day, startMinutes: 540, endMinutes: 590,
                title: 'Class 1', classId: 'class-1'),
          ]),
        ),
      ),
    ));

    final week = find.byKey(const ValueKey('home-your-week'));
    final shelf = find.byType(PersonalLinkShelf);
    for (final viewport in [const Size(1920, 1080), const Size(1864, 892)]) {
      tester.view.physicalSize = viewport;
      await tester.pumpAndSettle();
      final weekBottom = tester.getBottomLeft(week).dy;
      expect(weekBottom, closeTo(tester.getBottomLeft(shelf).dy, 1));
      expect(weekBottom,
          lessThan(viewport.height - OSSpacing.dockHeight - OSSpacing.dockBottomMargin));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'normal Chrome desktop windows align Your week and Within reach above dock with populated timetable',
      (tester) async {
    final classes = List.generate(9, (i) => _class('class-$i', 'Class $i'));
    final now = DateTime.now();
    final today = now.weekday - 1;
    final nowMinutes = now.hour * 60 + now.minute;
    final start1 = (nowMinutes - 15).clamp(0, 1300);
    final end1 = start1 + 45;
    final start2 = end1 + 10;
    final end2 = start2 + 45;
    final timetable = HomeWeeklyTimetable(name: 'Test timetable', classes: [
      TimeSlotClass(
          dayOfWeek: today,
          startMinutes: start1,
          endMinutes: end1,
          title: 'Class 0',
          classId: 'class-0'),
      TimeSlotClass(
          dayOfWeek: today,
          startMinutes: start2,
          endMinutes: end2,
          title: 'Class 1',
          classId: 'class-1'),
      TimeSlotClass(
          dayOfWeek: (today + 1) % 7,
          startMinutes: 480,
          endMinutes: 530,
          title: 'Class 2',
          classId: 'class-2'),
    ]);

    final week = find.byKey(const ValueKey('home-your-week'));
    final shelf = find.byType(PersonalLinkShelf);
    final calendar = find.byKey(const ValueKey('home-school-calendar'));

    for (final override in [false, true]) {
      for (final viewport in [
        const Size(1440, 990),
        const Size(1440, 989),
        const Size(1440, 970),
        const Size(1440, 900),
        const Size(1440, 820),
        const Size(1440, 800),
        const Size(1280, 800),
        const Size(1864, 892),
      ]) {
        size(tester, viewport);
        await tester.pumpWidget(MaterialApp(
          theme: darkTheme,
          home: Scaffold(
            body: SafeArea(
              child: TeacherHomeIntegrationPanel(
                approvedAppearance: true,
                primaryClass: override ? classes[1] : classes.first,
                classes: classes,
                primaryReminder: null,
                onCustomiseHome: () {},
                scheduledClassId: 'class-0',
                onFollowTimetable: () {},
                timetable: timetable,
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        final weekBottom = tester.getBottomLeft(week).dy;
        final shelfBottom = tester.getBottomLeft(shelf).dy;
        final dockTop =
            viewport.height - OSSpacing.dockHeight - OSSpacing.dockBottomMargin;

        expect(weekBottom, closeTo(shelfBottom, 1),
            reason: 'override=$override viewport=$viewport');
        expect(shelfBottom, lessThan(dockTop),
            reason: 'override=$override viewport=$viewport');
        final footer = find.textContaining('Home follows your timetable');
        expect(tester.getBottomLeft(footer).dy, lessThanOrEqualTo(dockTop),
            reason: 'footer clears dock at override=$override viewport=$viewport');
        expect(tester.getSize(calendar).height, greaterThanOrEqualTo(260),
            reason: 'calendar spacing preserved at $viewport');
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
      'live resize and manual class switch without reload preserve alignment or switch cleanly to stacked',
      (tester) async {
    final classes = List.generate(9, (i) => _class('class-$i', 'Class $i'));
    final now = DateTime.now();
    final today = now.weekday - 1;
    final nowMinutes = now.hour * 60 + now.minute;
    final start1 = (nowMinutes - 15).clamp(0, 1300);
    final end1 = start1 + 45;
    final start2 = end1 + 10;
    final end2 = start2 + 45;
    final timetable = HomeWeeklyTimetable(name: 'Test timetable', classes: [
      TimeSlotClass(
          dayOfWeek: today,
          startMinutes: start1,
          endMinutes: end1,
          title: 'Class 0',
          classId: 'class-0'),
      TimeSlotClass(
          dayOfWeek: today,
          startMinutes: start2,
          endMinutes: end2,
          title: 'Class 1',
          classId: 'class-1'),
    ]);

    var selected = classes.first;
    final week = find.byKey(const ValueKey('home-your-week'));
    final shelf = find.byType(PersonalLinkShelf);
    final calendar = find.byKey(const ValueKey('home-school-calendar'));

    size(tester, const Size(1440, 900));
    await tester.pumpWidget(MaterialApp(
      theme: darkTheme,
      home: Scaffold(
        body: SafeArea(
          child: StatefulBuilder(
            builder: (context, setState) => TeacherHomeIntegrationPanel(
              approvedAppearance: true,
              primaryClass: selected,
              classes: classes,
              primaryReminder: null,
              onCustomiseHome: () {},
              scheduledClassId: 'class-0',
              onSelectClass: (id) => setState(() =>
                  selected = classes.singleWhere((c) => c.classId == id)),
              onFollowTimetable: () =>
                  setState(() => selected = classes.first),
              timetable: timetable,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Installed-app height aligns both columns above the dock.
    expect(tester.getBottomLeft(week).dy,
        closeTo(tester.getBottomLeft(shelf).dy, 1));
    expect(tester.getBottomLeft(shelf).dy,
        lessThan(900 - OSSpacing.dockHeight - OSSpacing.dockBottomMargin));

    // Resize down to normal Chrome without reloading, then manually select
    // a different class via the rail and return to scheduled class.
    tester.view.physicalSize = const Size(1440, 820);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-rail-class-class-1')));
    await tester.pumpAndSettle();
    expect(find.text('Return to scheduled class'), findsOneWidget);
    expect(tester.getBottomLeft(week).dy,
        closeTo(tester.getBottomLeft(shelf).dy, 1));
    expect(tester.getBottomLeft(shelf).dy,
        lessThan(820 - OSSpacing.dockHeight - OSSpacing.dockBottomMargin));
    expect(tester.getSize(calendar).height, greaterThanOrEqualTo(260));

    // Resize down to where the left column runs out of room: switches to the
    // usable stacked layout (calendar & Your week below Within reach).
    tester.view.physicalSize = const Size(1440, 690);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(calendar).dy,
        greaterThan(tester.getBottomLeft(shelf).dy));
    expect(tester.getTopLeft(week).dy,
        greaterThan(tester.getBottomLeft(calendar).dy));
    expect(tester.getSize(calendar).height, greaterThanOrEqualTo(280));

    // Return to scheduled class and resize back up through 970, 989, 990, 1080
    // without reloading: stays aligned two-column with footer clearing the dock.
    await tester.tap(find.text('Return to scheduled class'));
    await tester.pumpAndSettle();
    for (final height in [820.0, 970.0, 989.0, 990.0, 1080.0]) {
      tester.view.physicalSize = Size(1440, height);
      await tester.pumpAndSettle();
      final dockTop = height - OSSpacing.dockHeight - OSSpacing.dockBottomMargin;
      expect(tester.getTopLeft(calendar).dy,
          lessThan(tester.getBottomLeft(shelf).dy),
          reason: 'two-column at height=$height');
      expect(tester.getBottomLeft(week).dy,
          closeTo(tester.getBottomLeft(shelf).dy, 1),
          reason: 'aligned at height=$height');
      expect(tester.getBottomLeft(shelf).dy, lessThan(dockTop),
          reason: 'shelf clears dock at height=$height');
      expect(
        tester.getBottomLeft(find.textContaining('Home follows your timetable')).dy,
        lessThanOrEqualTo(dockTop),
        reason: 'footer clears dock at height=$height',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'approved Home sends the selected existing class to each class destination',
      (tester) async {
    size(tester);
    final classes = [
      _class('existing-a', 'First class'),
      _class('existing-b', 'Second class')
    ];
    var selected = classes.first;
    final router = GoRouter(initialLocation: '/home-test', routes: [
      GoRoute(
          path: '/home-test',
          builder: (context, state) => Scaffold(
              body: StatefulBuilder(
                  builder: (context, setState) => TeacherHomeIntegrationPanel(
                        approvedAppearance: true,
                        teacherName: 'Synthetic',
                        primaryClass: selected,
                        classes: classes,
                        primaryReminder: null,
                        studentCounts: const {
                          'existing-a': 7,
                          'existing-b': 29
                        },
                        onSelectClass: (id) => setState(() => selected =
                            classes.singleWhere((c) => c.classId == id)),
                      )))),
      for (final destination in ['classroom', 'gradebook', 'students'])
        GoRoute(
            path: '${AppRoutes.osClass}/:classId/$destination',
            builder: (context, state) => Scaffold(
                body: Text('$destination:${state.pathParameters['classId']}'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(
        MaterialApp.router(theme: lightTheme, routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second class').last);
    await tester.pumpAndSettle();
    expect(find.text('Synthetic Biology · 29 students'), findsOneWidget);
    for (final destination in {
      'Open Classroom': 'classroom',
      'Grades': 'gradebook',
      'Students': 'students'
    }.entries) {
      await tester.ensureVisible(find.text(destination.key));
      await tester.tap(find.text(destination.key));
      await tester.pumpAndSettle();
      expect(find.text('${destination.value}:existing-b'), findsOneWidget);
      router.go('/home-test');
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
      'approved Home uses actual context without unsupported lesson placeholders',
      (tester) async {
    size(tester);
    await tester.pumpWidget(MaterialApp(
        theme: lightTheme,
        home: Scaffold(
            body: TeacherHomeIntegrationPanel(
          approvedAppearance: true,
          primaryClass: null,
          classes: const [],
          primaryReminder: null,
          remindersAvailable: false,
          onOpenClassroom: () {},
          onOpenPlanner: () {},
        ))));
    expect(find.text('Unavailable on Home'), findsNothing);
    expect(find.text('0 active classes'), findsOneWidget);
    expect(find.text('Planner information unavailable'), findsOneWidget);
    expect(find.text('No urgent tasks. Add to-dos in Planner.'), findsNothing);
    expect(find.text('Dates with imported events or planned tasks'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('10:10'), findsNothing);
    expect(find.textContaining('J2 Science'), findsNothing);
    expect(find.textContaining('Food web'), findsNothing);
    expect(find.text('Choose class'), findsOneWidget);
  });

  testWidgets(
      'approved Home displays supplied reminders read-only and distinguishes loading',
      (tester) async {
    size(tester, const Size(825, 764));
    final item = _class('existing-a', 'First class');
    await tester.pumpWidget(MaterialApp(
        theme: darkTheme,
        home: Scaffold(
            body: TeacherHomeIntegrationPanel(
          approvedAppearance: true,
          primaryClass: item,
          classes: [item],
          primaryReminder: null,
          reminders: [
            TeacherWorkspaceReminderSnapshot(
                text: 'Saved reminder from repository',
                timestamp: DateTime.now().add(const Duration(days: 1)),
                done: false,
                kind: 'task',
                classIds: const ['existing-a'])
          ],
          onOpenPlanner: () {},
        ))));
    expect(find.text('Saved reminder from repository'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.pumpWidget(MaterialApp(
        theme: darkTheme,
        home: Scaffold(
            body: TeacherHomeIntegrationPanel(
          approvedAppearance: true,
          primaryClass: item,
          classes: [item],
          primaryReminder: null,
          loading: true,
        ))));
    expect(find.text('Loading your classes…'), findsOneWidget);
    expect(find.text('Loading your plan…'), findsOneWidget);
    final button = tester.widget<FilledButton>(find.ancestor(
      of: find.text('Open Classroom'),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton),
    ));
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Home calendar opens Planner on the day the teacher selected',
      (tester) async {
    size(tester);
    final now = DateTime.now();
    final date =
        DateTime(now.year, now.month, 15).toIso8601String().split('T').first;
    final router = GoRouter(initialLocation: '/home-test', routes: [
      GoRoute(
          path: '/home-test',
          builder: (_, __) => const Scaffold(
              body: TeacherHomeIntegrationPanel(
                  approvedAppearance: true,
                  primaryClass: null,
                  classes: [],
                  primaryReminder: null))),
      GoRoute(
          path: AppRoutes.osPlanner,
          builder: (_, state) => Scaffold(
              body:
                  Text('Selected date: ${state.uri.queryParameters['date']}'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(
        MaterialApp.router(theme: lightTheme, routerConfig: router));
    await tester.pumpAndSettle();
    final day = find.byKey(ValueKey('home-planner-date-$date'));
    await tester.ensureVisible(day);
    await tester.tap(day);
    await tester.pumpAndSettle();
    expect(find.text('Selected date: $date'), findsOneWidget);
  });

  testWidgets('Home carousel arrows, swipe and dropdown share class selection',
      (tester) async {
    size(tester);
    final classes = [
      _class('existing-a', 'First class'),
      _class('existing-b', 'Second class'),
      _class('existing-c', 'Third class'),
    ];
    var selected = classes.first;
    var customisationOpens = 0;
    await tester.pumpWidget(MaterialApp(
      theme: lightTheme,
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => TeacherHomeIntegrationPanel(
            approvedAppearance: true,
            teacherName: 'Synthetic',
            primaryClass: selected,
            classes: classes,
            primaryReminder: null,
            onSelectClass: (id) => setState(() =>
                selected = classes.singleWhere((c) => c.classId == id)),
            onCustomiseHome: () => customisationOpens++,
            onOpenClassroom: () {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-class-title-existing-a')),
        findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);

    await tester.tap(find.byTooltip('Next class'));
    await tester.pumpAndSettle();
    expect(selected.classId, 'existing-b');
    expect(find.text('2 / 3'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous class'));
    await tester.pumpAndSettle();
    expect(selected.classId, 'existing-a');

    await tester.fling(
      find.byKey(const ValueKey('home-class-title-existing-a')),
      const Offset(-260, 0),
      900,
    );
    await tester.pumpAndSettle();
    expect(selected.classId, 'existing-b');

    await tester.tap(find.text('Personalise'));
    await tester.pumpAndSettle();
    expect(customisationOpens, 1);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Third class').last);
    await tester.pumpAndSettle();
    expect(selected.classId, 'existing-c');
  });

  testWidgets(
      'Your week re-aligns when left column shrinks after render and stays stationary when Within reach collapses',
      (tester) async {
    size(tester, const Size(1440, 960));
    final classes = [
      _class('class-0', 'Short Class'),
      _class('class-1',
          'Very Long Override Class Name That Wraps Across Lines'),
    ];
    final now = DateTime.now();
    final today = now.weekday - 1;
    final start = (now.hour * 60 + now.minute - 10).clamp(0, 1300);
    final timetable = HomeWeeklyTimetable(name: 'Test timetable', classes: [
      TimeSlotClass(
        dayOfWeek: today,
        startMinutes: start,
        endMinutes: start + 50,
        title: 'Short Class',
        classId: 'class-0',
      ),
    ]);

    var selected = classes[1];
    await tester.pumpWidget(MaterialApp(
      theme: lightTheme,
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => TeacherHomeIntegrationPanel(
            approvedAppearance: true,
            primaryClass: selected,
            classes: classes,
            primaryReminder: null,
            timetable: timetable,
            scheduledClassId: 'class-0',
            onSelectClass: (id) => setState(
                () => selected = classes.singleWhere((c) => c.classId == id)),
            onFollowTimetable: () =>
                setState(() => selected = classes.first),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final week = find.byKey(const ValueKey('home-your-week'));
    final shelf = find.byType(PersonalLinkShelf);
    final tallShelfBottom = tester.getBottomLeft(shelf).dy;
    expect(tester.getBottomLeft(week).dy, closeTo(tallShelfBottom, 1));

    // Switching to the shorter scheduled class redistributes the freed height
    // across the left cards so both columns keep filling the available viewport
    // space and remain aligned.
    await tester.tap(find.text('Return to scheduled class'));
    await tester.pumpAndSettle();

    final shrunkShelfBottom = tester.getBottomLeft(shelf).dy;
    expect(shrunkShelfBottom, closeTo(tallShelfBottom, 1));
    expect(tester.getBottomLeft(week).dy, closeTo(shrunkShelfBottom, 1));

    // Collapsing Within reach keeps Your week stationary.
    await tester.tap(find.byTooltip('Collapse shortcuts for presentation'));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(shelf).dy, lessThan(shrunkShelfBottom));
    expect(tester.getBottomLeft(week).dy, closeTo(shrunkShelfBottom, 1));

    // Expanding Within reach restores alignment.
    await tester.tap(find.byTooltip('Show shortcuts'));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(week).dy,
        closeTo(tester.getBottomLeft(shelf).dy, 1));
    expect(tester.takeException(), isNull);
  });

}
