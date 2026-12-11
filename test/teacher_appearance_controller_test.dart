import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';

void main() {
  test('component colour, opacity and blur are independent and draft-scoped', () {
    final live = TeacherAppearanceController()..setBackground('sky');
    final baseline = live.toJson();
    final draft = live.createDraft()
      ..setSurfaceFinish('cards', 'glass')
      ..setSurfaceTint('cards', const Color(0xff96b9ac))
      ..setSurfaceOpacity('cards', .81)
      ..setSurfaceBlur('cards', 18)
      ..setSurfaceTint('toolbar', const Color(0xffc7d4eb));
    expect(live.surfaceTint('cards'), isNull);
    expect(draft.surfaceTint('hero'), isNull);
    expect(draft.surfaceOpacity('cards', dark: false), .81);
    expect(draft.surfaceBlur('cards'), 18);
    final fill = TeacherAppearanceController.surfaceFill(draft, 'cards',
        Colors.white, 'glass', dark: false);
    expect(fill.a, closeTo(.81, .001));
    expect(fill.computeLuminance(), greaterThanOrEqualTo(.73));
    expect(live.applyDraft(draft, baseline, null), isTrue);
    expect(live.surfaceTint('cards'), const Color(0xff96b9ac));
    expect(live.surfaceTint('toolbar'), const Color(0xffc7d4eb));
    live.resetSurface('cards');
    expect(live.surfaceTint('cards'), isNull);
    expect(live.surfaceTint('toolbar'), isNotNull);
    expect(live.background, 'sky');
    final restored = live.createDraft();
    expect(restored.surfaceTint('toolbar'), live.surfaceTint('toolbar'));
    restored.dispose();
    draft.dispose();
    live.dispose();
  });

  test('presets and draft edits preserve two independent uploaded photos', () {
    final appearance = TeacherAppearanceController();
    final wallpaper = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNwzO4BAAIpATkfxV4KAAAAAElFTkSuQmCC');
    final cardPhoto = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOILsgGAAJgATfahbrCAAAAAElFTkSuQmCC');
    appearance.setCustomBackgroundBytes(wallpaper);
    final baseline = appearance.toJson();
    final draft = appearance.createDraft();
    draft.applyWorkspacePreset('warm');
    expect(draft.selectedWorkspacePreset, 'warm');
    draft.setHomeHeroImageBytes(cardPhoto);
    expect(draft.selectedWorkspacePreset, isNull);
    expect(appearance.hasHomeHeroImage, isFalse);
    expect(appearance.homeHeroStyle, 'original');
    expect(draft.customImageBytes, orderedEquals(wallpaper));
    expect(appearance.applyDraft(draft, baseline, null), isTrue);
    expect(appearance.homeHeroImageBytes, orderedEquals(cardPhoto));
    expect(appearance.customImageBytes, orderedEquals(wallpaper));
    expect(appearance.homeCardsStyle, 'warm');
    appearance.applyWorkspacePreset('classic');
    expect(appearance.hasHomeHeroImage, isTrue);
    expect(appearance.customImageBytes, orderedEquals(wallpaper));
    appearance.setHomeHeroStyle('custom');
    appearance.clearHomeHeroImage();
    expect(appearance.hasHomeHeroImage, isFalse);
    expect(appearance.customImageBytes, orderedEquals(wallpaper));
    final cancelled = appearance.createDraft()..clearCustomBackground();
    cancelled.dispose();
    expect(appearance.hasCustomImage, isTrue);
    draft.dispose();
    appearance.dispose();
  });

  test('draft apply rejects an owner mismatch and preserves unrelated edits', () {
    final appearance = TeacherAppearanceController();
    final baseline = appearance.toJson();
    final draft = appearance.createDraft()..applyWorkspacePreset('slate');
    appearance.setBackground('sky');
    expect(appearance.applyDraft(draft, baseline, 'another-account'), isFalse);
    expect(appearance.homeHeroStyle, 'original');
    expect(appearance.applyDraft(draft, baseline, null), isTrue);
    expect(appearance.background, 'sky');
    expect(appearance.homeHeroStyle, 'slate');
    draft.dispose();
    appearance.dispose();
  });

  test('Home card and workspace surfaces never mutate wallpaper choices', () {
    final appearance = TeacherAppearanceController()
      ..setBackground('aurora')
      ..setAccent('rose')
      ..setIntensity(.65);
    final before = appearance.toJson();
    appearance.setHomeHeroStyle('glass');
    appearance.setWorkspaceSurfaceStyles(homeCards: 'glass', navigator: 'solid');
    appearance.setWorkspaceSurfaceStyles(homeToolbar: 'translucent', dock: 'solid');
    appearance.setHomeHeroStyle('invalid');
    appearance.setWorkspaceSurfaceStyles(navigator: 'invalid');
    expect(appearance.homeHeroStyle, 'glass');
    expect(appearance.homeCardsStyle, 'glass');
    expect(appearance.navigatorStyle, 'solid');
    expect(appearance.homeToolbarStyle, 'translucent');
    expect(appearance.dockStyle, 'solid');
    for (final field in ['background', 'accent', 'intensity', 'customImageBase64',
        'screensaverStyle', 'overlayOpacity']) {
      expect(appearance.toJson()[field], before[field]);
    }
    expect(appearance.toJson()['homeHeroStyle'], 'glass');
    expect(appearance.toJson()['homeCardsStyle'], 'glass');
    appearance.reset();
    expect(appearance.homeHeroStyle, 'original');
    expect(appearance.homeCardsStyle, 'original');
    expect(appearance.homeToolbarStyle, 'original');
    expect(appearance.navigatorStyle, 'original');
    expect(appearance.dockStyle, 'original');
    appearance.dispose();
  });

  test('appearance starts disabled visually by its minimal default', () {
    final appearance = TeacherAppearanceController();
    expect(appearance.background, 'minimal');
    expect(appearance.enabled, isTrue);
    expect(appearance.showInTeachMode, isFalse);
    expect(appearance.intensity, 0.40);
    appearance.dispose();
  });

  test('teachers can choose any RGB background glow colour', () {
    final appearance = TeacherAppearanceController();
    const lemon = Color(0xFFFFEB3B);
    appearance.setCustomAccent(lemon);
    expect(appearance.accent, 'custom');
    expect(appearance.accentColor, lemon);
    expect(TeacherAppearanceController.toHex(lemon), '#FFEB3B');
    expect(TeacherAppearanceController.fromHex('#ffeb3b'), lemon);
    expect(TeacherAppearanceController.fromHex('not a colour'), isNull);
    expect(appearance.backgroundGlowColor, lemon);
    appearance.setAccent('teal');
    expect(appearance.accent, 'teal');
    appearance.reset();
    expect(appearance.accent, 'indigo');
    appearance.dispose();
  });

  test('background options reject unknown values and can be reset', () {
    final appearance = TeacherAppearanceController();
    appearance.setBackground('boxes');
    expect(appearance.background, 'boxes');
    appearance.setBackground('not-a-background');
    expect(appearance.background, 'boxes');
    appearance.setAccent('rose');
    appearance.setIntensity(2);
    expect(appearance.intensity, 1);
    appearance.setEnabled(false);
    appearance.setShowInTeachMode(true);
    expect(appearance.showInTeachMode, isTrue);
    appearance.reset();
    expect(appearance.background, 'minimal');
    expect(appearance.accent, 'indigo');
    expect(appearance.showInTeachMode, isFalse);
    expect(appearance.enabled, isTrue);
    expect(appearance.intensity, 0.40);
    appearance.dispose();
  });
}
