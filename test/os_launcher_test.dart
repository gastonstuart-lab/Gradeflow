import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_launcher.dart';
import 'package:gradeflow/os/os_quick_navigator_state.dart';
import 'package:provider/provider.dart';

void main() {
  for (final size in [const Size(1440, 900), const Size(390, 640)]) {
    testWidgets('search and shared favourites work at ${size.width}',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_harness(GradeFlowOSController()));
      final search = find.byKey(const ValueKey('all-apps-search'));
      await tester.enterText(search, 'school docs');
      await tester.pumpAndSettle();
      expect(find.text('Knowledge Hub'), findsOneWidget);
      expect(find.text('Planner'), findsNothing);
      await tester.tap(find.byTooltip('Add Knowledge Hub to favourites'));
      await tester.pumpAndSettle();
      expect(find.text('Favourites'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove Knowledge Hub from favourites'));
      await tester.pumpAndSettle();
      expect(find.text('Favourites'), findsNothing);
      await tester.enterText(search, 'not-found-item');
      await tester.pumpAndSettle();
      expect(find.text('No matching apps'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'search opens the in-app whiteboard and preserves the classic route',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (_, state) => _LaunchHost()),
        GoRoute(
            path: AppRoutes.whiteboard,
            builder: (_, state) => const Text('Current Studio')),
        GoRoute(
            path: AppRoutes.osHome,
            builder: (_, state) =>
                Text(state.uri.queryParameters['tools'] ?? 'normal home')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => GradeFlowOSController(),
      child: MaterialApp.router(routerConfig: router),
    ));
    final search = find.byKey(const ValueKey('all-apps-search'));
    await tester.enterText(search, 'whiteboard');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Current Studio'), findsOneWidget);
    router.go('/');
    await tester.pumpAndSettle();
    await tester.enterText(search, 'classic');
    await tester.tap(find.text('Classic Home tools'));
    await tester.pumpAndSettle();
    expect(find.text('classic'), findsOneWidget);
  });
  testWidgets('uses the remembered class or asks rather than guessing',
      (tester) async {
    final controller = GradeFlowOSController();
    final classes = _LauncherTestClasses();
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (_, state) => _LaunchHost()),
        GoRoute(
          path: '${AppRoutes.osClass}/:id/gradebook',
          builder: (_, state) =>
              Text('Gradebook for ${state.pathParameters['id']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: controller),
        ChangeNotifierProvider<ClassService>.value(value: classes),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    final search = find.byKey(const ValueKey('all-apps-search'));
    await tester.enterText(search, 'gradebook');
    await tester.tap(find.text('Gradebook'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a class for Gradebook'), findsOneWidget);
    await tester.tap(find.text('Sample A'));
    await tester.pumpAndSettle();
    expect(find.text('Gradebook for a'), findsOneWidget);
    controller.rememberSelectedClass('b');
    router.go('/');
    await tester.pumpAndSettle();
    await tester.enterText(search, 'gradebook');
    await tester.tap(find.text('Gradebook'));
    await tester.pumpAndSettle();
    expect(find.text('Gradebook for b'), findsOneWidget);
  });
}

Widget _harness(GradeFlowOSController controller) =>
    ChangeNotifierProvider.value(
      value: controller,
      child: MaterialApp(home: _LaunchHost()),
    );

class _LaunchHost extends StatefulWidget {
  @override
  State<_LaunchHost> createState() => _LaunchHostState();
}

class _LaunchHostState extends State<_LaunchHost> {
  var preferences = QuickNavigatorPreferences.defaults();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: OSLauncher(
          onClose: () {},
          preferences: preferences,
          onPreferencesChanged: (next) => setState(() => preferences = next),
        ),
      );
}

class _LauncherTestClasses extends ClassService {
  @override
  List<Class> get activeClasses => [
        for (final id in ['a', 'b'])
          Class(
            classId: id,
            className: 'Sample ${id.toUpperCase()}',
            subject: 'Science',
            schoolYear: '2026',
            term: '1',
            teacherId: 'test',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
      ];
}
