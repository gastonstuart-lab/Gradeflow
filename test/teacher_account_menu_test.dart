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

Future<void> _tapInStudio(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 160,
      scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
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
    await _tapInStudio(tester, find.byKey(const ValueKey('appearance-preset-warm')));
    expect(appearance.homeHeroStyle, 'original'); // not applied yet

    await _tapInStudio(tester, find.byKey(const ValueKey('appearance-tab-Wallpaper')));
    await _tapInStudio(tester, find.text('Neon boxes'));
    expect(appearance.background, 'minimal');
    await _tapInStudio(tester, find.text('Advanced options'));
    await tester.scrollUntilVisible(
      find.textContaining('Background intensity:'), 160,
      scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Background intensity:'), findsOneWidget);
    expect(find.text('Sign out'), findsNothing);

    await _tapInStudio(tester, find.byKey(const ValueKey('appearance-tab-Customise')));
    await _tapInStudio(tester,
        find.byKey(const ValueKey('inspector-finish-cards-glass')));
    await _tapInStudio(tester,
        find.byKey(const ValueKey('inspector-colour-cards-#C5E1CC')));
    expect(appearance.surfaceTint('cards'), isNull);
    expect(appearance.homeCardsStyle, 'original');

    // Actual preview pointer selection must change the inspector target.
    await _tapInStudio(tester,
        find.byKey(const ValueKey('appearance-preview-toolbar')));
    expect(find.byKey(const ValueKey('inspector-toolbar')), findsOneWidget);
    expect(find.byKey(const ValueKey('inspector-cards')), findsNothing);
    await _tapInStudio(tester,
        find.byKey(const ValueKey('inspector-colour-toolbar-#DCEEF8')));
    expect(appearance.surfaceTint('toolbar'), isNull);

    // The Apply action uses the unmodified Material palette, not glow colours.
    final doneFinder = find.byKey(const Key('teacher-appearance-done'));
    final palette = Theme.of(tester.element(doneFinder)).colorScheme;
    final done = tester.widget<FilledButton>(doneFinder);
    expect(done.style?.foregroundColor?.resolve(<WidgetState>{}), palette.onPrimary);
    expect(tester.widget<Text>(
      find.descendant(of: doneFinder, matching: find.text('Apply')),
    ).style?.color, palette.onPrimary);
    await _tapInStudio(tester, doneFinder);
    expect(appearance.background, 'boxes');
    expect(appearance.homeHeroStyle, 'warm');
    expect(appearance.homeCardsStyle, 'glass');
    expect(appearance.surfaceTint('cards'), const Color(0xffc5e1cc));
    expect(appearance.surfaceTint('toolbar'), const Color(0xffdceef8));
    expect(find.byKey(const Key('teacher-account-modal-panel')), findsNothing);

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

    await _tapInStudio(tester, find.byKey(const ValueKey('appearance-tab-Display')));
    await _tapInStudio(tester, find.text('Dark'));
    expect(theme.themeMode, ThemeMode.light);
    expect(plannerTaps, 0);

    await _tapInStudio(tester, find.byKey(const ValueKey('appearance-tab-Wallpaper')));
    await _tapInStudio(tester, find.text('Neon boxes'));
    expect(appearance.background, 'minimal');
    expect(plannerTaps, 0);

    await _tapInStudio(tester, find.bySemanticsLabel('Use cyan colour'));
    expect(appearance.accent, 'indigo');
    expect(plannerTaps, 0);

    final doneFinder = find.byKey(const Key('teacher-appearance-done'));
    final before = Theme.of(tester.element(doneFinder)).colorScheme;
    expect(tester.widget<FilledButton>(doneFinder).style?.foregroundColor
        ?.resolve(<WidgetState>{}), before.onPrimary);
    await _tapInStudio(tester, doneFinder);
    expect(theme.themeMode, ThemeMode.dark);
    expect(appearance.background, 'boxes');
    expect(appearance.accent, 'cyan');
    expect(find.byKey(const Key('teacher-account-modal-panel')), findsNothing);
    expect(plannerTaps, 0);

    // A second editing session can be cancelled without touching saved choices.
    await tester.tap(find.byKey(const Key('teacher-account-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appearance & colours'));
    await tester.pumpAndSettle();
    await _tapInStudio(tester, find.byKey(const ValueKey('appearance-preset-slate')));
    await _tapInStudio(tester, find.byKey(const ValueKey('appearance-cancel')));
    expect(appearance.homeHeroStyle, 'original');
    expect(appearance.background, 'boxes');
    expect(theme.themeMode, ThemeMode.dark);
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
