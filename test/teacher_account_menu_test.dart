import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
import 'package:gradeflow/widgets/teacher_account_menu.dart';

class _SampleAuth extends AuthService {
  @override
  bool get isAuthenticated => true;

  @override
  User? get currentUser => User(
    userId: 'fictional-test',
    email: 'demo@example.test',
    fullName: 'Sample Teacher',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
}

void main() {
  testWidgets('top account menu offers appearance, sign out and identity',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = _SampleAuth();
    final appearance = TeacherAppearanceController();
    final theme = ThemeModeNotifier();

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthService>.value(value: auth),
        ChangeNotifierProvider<TeacherAppearanceController>.value(
            value: appearance),
        ChangeNotifierProvider<ThemeModeNotifier>.value(value: theme),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: Center(child: TeacherAccountMenu()),
        ),
      ),
    ));

    await tester.tap(find.byKey(const Key('teacher-account-settings-button')));
    await tester.pumpAndSettle();
    expect(find.text('Sample Teacher'), findsOneWidget);
    expect(find.text('Appearance & colours'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);

    await tester.tap(find.text('Appearance & colours'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Neon boxes'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Neon boxes'), findsOneWidget);
    await tester.tap(find.text('Neon boxes'));
    await tester.pumpAndSettle();
    expect(appearance.background, 'boxes');

    await tester.scrollUntilVisible(
      find.text('Background glow colour'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Background glow colour'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Advanced options'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Advanced options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Advanced options'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Background intensity:'), findsOneWidget);
    expect(find.text('Sign out'), findsNothing);

    final surfaces = find.byKey(const ValueKey('workspace-surface-styles'));
    // ListView builds distant children lazily; scroll to build the section
    // before calling ensureVisible or interacting with its controls.
    await tester.scrollUntilVisible(
      surfaces, 200, scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(surfaces);
    await tester.pumpAndSettle();
    expect(surfaces, findsOneWidget);
    await tester.tap(find.text('Home and workspace surfaces').hitTestable());
    await tester.pumpAndSettle();
    final glass = find.byKey(const ValueKey('surface-style-Home content cards-glass'));
    await tester.scrollUntilVisible(
      glass, 150, scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(glass);
    await tester.pumpAndSettle();
    expect(glass.hitTestable(), findsOneWidget);
    await tester.tap(glass.hitTestable());
    await tester.pumpAndSettle();
    expect(appearance.homeCardsStyle, 'glass');
    expect(appearance.background, 'boxes');

    // The Done label must stay readable and use the ORIGINAL Material UI
    // palette, regardless of the teacher's background glow colour.
    final doneFinder = find.byKey(const Key('teacher-appearance-done'));
    await tester.scrollUntilVisible(
      doneFinder,
      -260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(doneFinder);
    await tester.pumpAndSettle();
    final donePalette = Theme.of(tester.element(doneFinder)).colorScheme;
    OutlinedButton done = tester.widget<OutlinedButton>(doneFinder);
    expect(done.style?.foregroundColor?.resolve(<WidgetState>{}),
        donePalette.onSurface);
    expect(tester.widget<Text>(
      find.descendant(of: doneFinder, matching: find.text('Done')),
    ).style?.color, donePalette.onSurface);

    appearance.setCustomAccent(const Color(0xFFFF7700));
    await tester.pumpAndSettle();
    done = tester.widget<OutlinedButton>(doneFinder);
    expect(done.style?.foregroundColor?.resolve(<WidgetState>{}),
        donePalette.onSurface);
    expect(tester.widget<Text>(
      find.descendant(of: doneFinder, matching: find.text('Done')),
    ).style?.color, donePalette.onSurface);

    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
    appearance.dispose();
    theme.dispose();
  });

  testWidgets('outside taps close the account menu without activating navigation',
      (tester) async {
    var plannerTaps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          Align(
            alignment: Alignment.bottomCenter,
            child: FilledButton(
              onPressed: () => plannerTaps++,
              child: const Text('Navigate to Planner'),
            ),
          ),
          const Positioned(
            right: 12,
            top: 12,
            child: TeacherAccountMenu(),
          ),
        ]),
      ),
    ));
    await tester.tap(find.byKey(const Key('teacher-account-settings-button')));
    await tester.pumpAndSettle();
    expect(find.text('Appearance & colours'), findsOneWidget);
    expect(find.byKey(const Key('teacher-account-modal-panel')), findsOneWidget);

    // A real modal barrier must absorb the underlying Planner click instead
    // of letting it reach the dock while appearance settings are visible.
    final plannerButton = find.text('Navigate to Planner');
    await tester.tapAt(tester.getCenter(plannerButton));
    await tester.pumpAndSettle();
    expect(plannerTaps, 0);
    expect(find.text('Appearance & colours'), findsNothing);

    await tester.tap(plannerButton);
    await tester.pumpAndSettle();
    expect(plannerTaps, 1);
  });

  testWidgets('every appearance choice stays in the modal and cannot navigate',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = _SampleAuth();
    final appearance = TeacherAppearanceController();
    final theme = ThemeModeNotifier();
    var plannerTaps = 0;
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthService>.value(value: auth),
        ChangeNotifierProvider<TeacherAppearanceController>.value(
            value: appearance),
        ChangeNotifierProvider<ThemeModeNotifier>.value(value: theme),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Stack(children: [
            Align(
              alignment: Alignment.bottomCenter,
              child: FilledButton(
                onPressed: () => plannerTaps++,
                child: const Text('Planner'),
              ),
            ),
            const Positioned(
              top: 12, right: 12, child: TeacherAccountMenu(),
            ),
          ]),
        ),
      ),
    ));

    await tester.tap(find.byKey(const Key('teacher-account-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appearance & colours'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('teacher-account-modal-panel')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Dark'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(theme.themeMode, ThemeMode.dark);
    expect(plannerTaps, 0);

    await tester.scrollUntilVisible(
      find.text('Neon boxes'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Neon boxes'));
    await tester.pumpAndSettle();
    expect(appearance.background, 'boxes');
    expect(plannerTaps, 0);

    await tester.scrollUntilVisible(
      find.text('Background glow colour'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Background glow colour'), findsOneWidget);

    final cyanChoice = find.bySemanticsLabel('Use cyan colour');
    await tester.ensureVisible(cyanChoice);
    await tester.pumpAndSettle();
    await tester.tap(cyanChoice);
    await tester.pumpAndSettle();
    expect(appearance.accent, 'cyan');
    expect(plannerTaps, 0);

    final doneFinder = find.byKey(const Key('teacher-appearance-done'));
    await tester.scrollUntilVisible(
      doneFinder,
      -260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(doneFinder);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('teacher-account-modal-panel')), findsNothing);
    expect(plannerTaps, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
    appearance.dispose();
    theme.dispose();
  });

  testWidgets('signing out requires confirmation and allows cancellation',
      (tester) async {
    final auth = _SampleAuth();
    await tester.pumpWidget(ChangeNotifierProvider<AuthService>.value(
      value: auth,
      child: const MaterialApp(
        home: Scaffold(body: Center(child: TeacherAccountMenu())),
      ),
    ));

    await tester.tap(find.byKey(const Key('teacher-account-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out of GradeFlow?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out of GradeFlow?'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
  });
}
