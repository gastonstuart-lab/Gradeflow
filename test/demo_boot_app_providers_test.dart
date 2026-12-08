import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gradeflow/main.dart' show MyApp;
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'AppProviders + MyApp boots cleanly, opens demo workspace, navigates across OS routes & Presenter Mode without grey/error screen',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const MyApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    expect(find.byType(AppProviders), findsOneWidget);
    final demoBtn = find.text('Open demo workspace');
    expect(demoBtn, findsOneWidget);

    await tester.ensureVisible(demoBtn);
    await tester.tap(demoBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.byType(ErrorWidget), findsNothing);
    expect(find.text('Open demo workspace'), findsNothing);

    final navCtx = tester.element(find.byType(Navigator).last);
    final router = GoRouter.of(navCtx);
    final os = Provider.of<GradeFlowOSController>(navCtx, listen: false);

    // Navigate through Planner -> Equipment -> Settings -> Knowledge Hub -> Teach -> Home Presenter Mode
    for (final route in [
      AppRoutes.osPlanner,
      AppRoutes.osEquipment,
      AppRoutes.osSettings,
      AppRoutes.osInbox,
      AppRoutes.osTeach,
      AppRoutes.osHome,
    ]) {
      router.go(route);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(ErrorWidget), findsNothing, reason: 'Failed on $route');
    }

    // Presenter Mode on Home hides private tiles cleanly and stays off ErrorWidget
    os.enterPresenterMode(returnRoute: AppRoutes.osHome);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(ErrorWidget), findsNothing);
    expect(find.byKey(const ValueKey('home-presenter-exit-btn')), findsOneWidget);
    os.exitPresenterMode();
    await tester.pumpAndSettle();
    expect(find.byType(ErrorWidget), findsNothing);

    // Cancel pending idle timer cleanly before teardown.
    os.setIdleTimeout(0);
  });
}
