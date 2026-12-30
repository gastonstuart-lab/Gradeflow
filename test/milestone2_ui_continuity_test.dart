import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_dock.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/os/surfaces/teach_surface.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Minimal valid 1x1 transparent PNG.
const _onePixelPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('phone OSDock includes Apps and has zero overflow at 390x844',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = GradeFlowOSController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<GradeFlowOSController>.value(
            value: controller,
          ),
          ChangeNotifierProvider<ThemeModeNotifier>(
            create: (_) => ThemeModeNotifier(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                height: OSSpacing.phoneDockHeight + 16,
                child: const OSDock(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Apps'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TeachSurface hides custom photo wallpaper during Presenter Mode',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = GradeFlowOSController();
    final appearance = TeacherAppearanceController();
    appearance.setCustomBackgroundBytes(base64Decode(_onePixelPngBase64));
    controller.enterPresenterMode(returnRoute: '/os/home');
    addTearDown(() {
      controller.dispose();
      appearance.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>(create: (_) => AuthService()),
          ChangeNotifierProvider<ClassService>(create: (_) => ClassService()),
          ChangeNotifierProvider<GradeFlowOSController>.value(
            value: controller,
          ),
          ChangeNotifierProvider<TeacherAppearanceController>.value(
            value: appearance,
          ),
          ChangeNotifierProvider<ThemeModeNotifier>(
            create: (_) => ThemeModeNotifier(),
          ),
        ],
        child: const MaterialApp(
          home: TeachSurface(openActivities: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('teach-workspace-wallpaper')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
