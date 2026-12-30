import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/home/teacher_home_presentation.dart';
import 'package:gradeflow/os/gradeflow_os_shell.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_dock.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/theme.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/services/communication_service.dart';
import 'package:gradeflow/services/global_system_shell_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('only Home fills the space behind the floating OS dock',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = GradeFlowOSController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>(create: (_) => AuthService()),
          ChangeNotifierProvider<ClassService>(create: (_) => ClassService()),
          ChangeNotifierProvider<StudentService>(
              create: (_) => StudentService()),
          ChangeNotifierProvider<CommunicationService>(
              create: (_) => CommunicationService()),
          ChangeNotifierProvider<GlobalSystemShellController>(
              create: (_) => GlobalSystemShellController()),
          ChangeNotifierProvider<GradeFlowOSController>.value(
              value: controller),
          ChangeNotifierProvider<ThemeModeNotifier>(
            create: (_) => ThemeModeNotifier(),
          ),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: GradeFlowOSShell(
            child: const Scaffold(
              body: SizedBox.expand(key: ValueKey('full-page-probe')),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(OSDock), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('full-page-probe'))).height,
        closeTo(900, 1));

    // Other routed surfaces keep their established content reservation.
    controller.setSurface(OSSurface.planner);
    await tester.pump();
    expect(find.byType(OSDock), findsOneWidget);
    expect(
        tester.getSize(find.byKey(const ValueKey('full-page-probe'))).height,
        closeTo(
          900 - OSSpacing.dockHeight - OSSpacing.dockBottomMargin,
          1,
        ));

    // The account menu now lives only in the approved Home header, so
    // Classroom and detail pages no longer reserve its old 64px top band.
    // All non-Home surfaces still reserve space for the floating dock.
    for (final surface in [OSSurface.classWorkspace, OSSurface.other]) {
      controller.setSurface(surface);
      await tester.pump();
      expect(find.byType(OSDock), findsOneWidget);
      expect(
          tester.getSize(find.byKey(const ValueKey('full-page-probe'))).height,
          closeTo(
            900 - OSSpacing.dockHeight - OSSpacing.dockBottomMargin,
            1,
          ));
    }
  });

  testWidgets('approved Home scroll inset clears the floating OS dock',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: lightTheme,
      home: Scaffold(
        body: TeacherHomePresentation(
          teacherName: 'Test teacher',
          now: DateTime(2026, 11, 11),
          header: const Text('Header'),
          classCard: const SizedBox(height: 400, child: Text('Class')),
          shortcuts: const SizedBox(height: 400, child: Text('Tools')),
          calendar: (_) => const Text('Calendar'),
          reminders: (_) => const Text('Reminders'),
          footer: const Text('End of Home'),
        ),
      ),
    ));
    await tester.scrollUntilVisible(find.text('End of Home'), 150);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(
      tester.getBottomLeft(find.text('End of Home')).dy,
      closeTo(600 - 24 - OSSpacing.dockHeight - OSSpacing.dockBottomMargin, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop planning column aligns and stays put when shelf closes',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const hero = ValueKey('hero');
    const shelf = ValueKey('shelf');
    const calendar = ValueKey('calendar');
    const week = ValueKey('week');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TeacherHomePresentation(
          teacherName: 'Test teacher',
          now: DateTime(2026, 11, 11),
          header: const SizedBox(height: 64),
          classCard: const SizedBox(key: hero, height: 330),
          shortcuts: const _CollapsibleShelf(key: shelf),
          calendar: (_) => const SizedBox(key: calendar, height: 230),
          reminders: (_) => const SizedBox(key: week),
          footer: const Text('End of Home'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final weekBounds = tester.getRect(find.byKey(week));
    expect(tester.getTopLeft(find.byKey(calendar)).dy,
        tester.getTopLeft(find.byKey(hero)).dy);
    expect(weekBounds.bottom, tester.getBottomLeft(find.byKey(shelf)).dy);
    expect(weekBounds.bottom,
        lessThan(900 - OSSpacing.dockHeight - OSSpacing.dockBottomMargin));

    await tester.tap(find.text('Toggle shortcuts'));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byKey(shelf)).dy,
        lessThan(weekBounds.bottom));
    expect(tester.getRect(find.byKey(week)), weekBounds);
    await tester.tap(find.text('Toggle shortcuts'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1440, 680);
    await tester.pumpAndSettle();
    // When the left column runs out of vertical room above the dock, the
    // page switches to the usable stacked layout and scrolls cleanly above it.
    expect(tester.getTopLeft(find.byKey(calendar)).dy,
        greaterThan(tester.getBottomLeft(find.byKey(shelf)).dy));
    expect(tester.getTopLeft(find.byKey(week)).dy,
        greaterThan(tester.getBottomLeft(find.byKey(calendar)).dy));
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.text('End of Home')).dy,
      closeTo(680 - 12 - OSSpacing.dockHeight - OSSpacing.dockBottomMargin, 1),
    );
    // Resizing back up without reloading restores the aligned two-column layout.
    scroll.position.jumpTo(0);
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(calendar)).dy,
        tester.getTopLeft(find.byKey(hero)).dy);
    expect(tester.getBottomLeft(find.byKey(week)).dy,
        closeTo(tester.getBottomLeft(find.byKey(shelf)).dy, 1));
    expect(tester.takeException(), isNull);
  });
}

class _CollapsibleShelf extends StatefulWidget {
  const _CollapsibleShelf({super.key});

  @override
  State<_CollapsibleShelf> createState() => _CollapsibleShelfState();
}

class _CollapsibleShelfState extends State<_CollapsibleShelf> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: _expanded ? 145 : 50,
        child: TextButton(
          onPressed: () => setState(() {
            _expanded = !_expanded;
            HomeShelfCollapseNotification(!_expanded).dispatch(context);
          }),
          child: const Text('Toggle shortcuts'),
        ),
      );
}
