import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/firebase_service.dart';

/// Account-scoped persistence transport for teacher appearance, custom
/// wallpaper framing, reduced motion, and screensaver settings.
abstract class UserAppearanceCloudStore {
  Future<Map<String, dynamic>?> load(String userId);
  Future<void> save(String userId, Map<String, dynamic> payload);
}

class FirestoreUserAppearanceCloudStore implements UserAppearanceCloudStore {
  const FirestoreUserAppearanceCloudStore();

  @override
  Future<Map<String, dynamic>?> load(String userId) async {
    if (!FirebaseService.isAvailable) return null;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != userId) return null;
    final snap = await FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('preferences')
        .doc('appearance')
        .get();
    final data = snap.data();
    if (!snap.exists || data == null) return null;
    final card = await snap.reference.parent.doc('appearance_home_card').get();
    return {...data, 'homeHeroImageBase64': card.data()?['imageBase64']};
  }

  @override
  Future<void> save(String userId, Map<String, dynamic> payload) async {
    if (!FirebaseService.isAvailable) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != userId) return;
    final firestore = FirebaseFirestore.instance;
    final preferences = firestore.collection('users').doc(userId)
        .collection('preferences');
    final root = Map<String, dynamic>.of(payload);
    final cardImage = root.remove('homeHeroImageBase64');
    // The extra image has its own private document, avoiding a 1 MiB
    // combined wallpaper/card payload. Both writes are atomic.
    final batch = firestore.batch();
    batch.set(preferences.doc('appearance'), root);
    batch.set(preferences.doc('appearance_home_card'),
        <String, dynamic>{'imageBase64': cardImage});
    await batch.commit();
  }
}

/// Account-scoped appearance, custom background, reduced-motion, and
/// screensaver preferences. Never stores classroom or student records.
class TeacherAppearanceController extends ChangeNotifier {
  TeacherAppearanceController({UserAppearanceCloudStore? cloudStore})
      : _cloudStore = cloudStore ?? const FirestoreUserAppearanceCloudStore();

  static const int schemaVersion = 2;
  static const int maxCustomImageBytes = 600 * 1024;
  static const int defaultScreensaverDelayMinutes = 3;

  final UserAppearanceCloudStore _cloudStore;

  String? _userId;
  String _background = 'minimal';
  String _accent = 'indigo';
  Color _customAccent = const Color(0xFFAD7EF7);
  double _intensity = 0.40;
  bool _enabled = true;
  bool _showInTeachMode = false;

  // Independent decorative choices; existing accounts keep their current look.
  String _homeHeroStyle = 'original';
  String? _homeHeroImageBase64;
  Uint8List? _homeHeroImageBytes;
  String _homeCardsStyle = 'original';
  String _homeToolbarStyle = 'original';
  String _navigatorStyle = 'original';
  String _dockStyle = 'original';
  final Map<String, Color> _surfaceTints = {};
  final Map<String, double> _surfaceOpacities = {};
  final Map<String, double> _surfaceBlurs = {};

  // Custom photo background + crop/position + readability controls.
  String? _customImageBase64;
  Uint8List? _customImageBytes;
  double _imageAlignmentX = 0.0;
  double _imageAlignmentY = 0.0;
  double _imageZoom = 1.0;
  double _imageBlur = 0.0;
  double _overlayOpacity = 0.34;
  bool _contrastProtection = true;
  bool _reducedMotion = false;

  // Connected screensaver preferences (per-account & synced).
  bool _screensaverEnabled = true;
  int _screensaverDelayMinutes = defaultScreensaverDelayMinutes;
  String _screensaverStyle = 'Aurora';
  bool _screensaverShowClock = true;
  bool _screensaverShowDate = true;
  String _screensaverMessage = '';
  double _screensaverSpeed = 1.0;
  String? _screensaverCustomImageBase64;
  Uint8List? _screensaverCustomImageBytes;

  DateTime? _updatedAt;
  int _loadGeneration = 0;

  static const backgrounds = <String, String>{
    'minimal': 'Minimal',
    'boxes': 'Neon boxes',
    'aurora': 'Aurora',
    'dots': 'Soft dots',
  };
  static const allBackgrounds = <String, String>{
    'minimal': 'Minimal',
    'boxes': 'Neon boxes',
    'aurora': 'Aurora',
    'dots': 'Soft dots',
    'sky': 'Soft sky',
    'meadow': 'Sage meadow',
    'custom': 'Custom photo',
  };
  static const screensaverStyles = <String>[
    'Aurora',
    'Space',
    'Ocean',
    'Sunset',
    'Minimal',
    'Grid',
    'Custom photo',
  ];
  static const accents = <String, Color>{
    'indigo': Color(0xFF818CF8),
    'cyan': Color(0xFF22D3EE),
    'emerald': Color(0xFF34D399),
    'rose': Color(0xFFFB7185),
    'amber': Color(0xFFFBBF24),
    'orange': Color(0xFFFB923C),
    'violet': Color(0xFFA78BFA),
    'blue': Color(0xFF60A5FA),
    'teal': Color(0xFF2DD4BF),
    'pink': Color(0xFFF472B6),
  };

  static const homeHeroStyles = <String, String>{
    'original': 'Match workspace wallpaper',
    'default': 'InstructOS gradient',
    'sky': 'Sky',
    'meadow': 'Meadow',
    'aurora': 'Aurora',
    'solid': 'Solid midnight',
    'glass': 'Frosted midnight',
    'crystal': 'Crystal glass',
    'warm': 'Warm frost',
    'midnight': 'Midnight',
    'slate': 'Slate',
    'clear': 'Clear glass',
    'custom': 'Your card photo',
    'translucent': 'Clear glass',
  };
  static const workspaceSurfaceStyles = <String, String>{
    'original': 'Original',
    'solid': 'Solid',
    'glass': 'Frosted glass',
    'translucent': 'Translucent',
    'crystal': 'Crystal glass',
    'warm': 'Warm frost',
    'midnight': 'Midnight glass',
    'slate': 'Slate',
    'clear': 'Clear glass',
  };

  static const workspacePresets = <String, String>{
    'crystal': 'Crystal Glass',
    'warm': 'Warm Frost',
    'midnight': 'Midnight',
    'classic': 'Classic',
    'slate': 'Slate',
    'clear': 'Clear Glass',
  };

  static String presetHero(String preset) =>
      preset == 'classic' ? 'default' : preset;
  static String presetSurface(String preset) =>
      preset == 'classic' ? 'solid' : preset;

  String? get selectedWorkspacePreset {
    if (_surfaceTints.isNotEmpty || _surfaceOpacities.isNotEmpty ||
        _surfaceBlurs.isNotEmpty) return null;
    for (final preset in workspacePresets.keys) {
      final surface = presetSurface(preset);
      if (_homeHeroStyle == presetHero(preset) &&
          _homeCardsStyle == surface && _homeToolbarStyle == surface &&
          _navigatorStyle == surface && _dockStyle == surface) return preset;
    }
    return null;
  }

  void applyWorkspacePreset(String preset) {
    if (!workspacePresets.containsKey(preset)) return;
    _surfaceTints.clear();
    _surfaceOpacities.clear();
    _surfaceBlurs.clear();
    _homeHeroStyle = presetHero(preset);
    _homeCardsStyle = _homeToolbarStyle = _navigatorStyle =
        _dockStyle = presetSurface(preset);
    _commitMutation();
  }

  void resetWorkspaceStyles() {
    _surfaceTints.clear();
    _surfaceOpacities.clear();
    _surfaceBlurs.clear();
    _homeHeroStyle = _homeCardsStyle = _homeToolbarStyle =
        _navigatorStyle = _dockStyle = 'original';
    _commitMutation();
  }

  static const surfaceParts = <String, String>{
    'hero': 'Teacher Home card',
    'cards': 'Home content panels',
    'toolbar': 'Top toolbar',
    'navigator': 'Slide-in navigation',
    'dock': 'Floating dock',
  };

  String styleFor(String part) => switch (part) {
    'hero' => _homeHeroStyle,
    'cards' => _homeCardsStyle,
    'toolbar' => _homeToolbarStyle,
    'navigator' => _navigatorStyle,
    'dock' => _dockStyle,
    _ => 'original',
  };

  Color? surfaceTint(String part) => _surfaceTints[part];
  String surfaceFinish(String part) {
    final style = styleFor(part);
    if (style == 'custom' && part == 'hero') return 'photo';
    if (style == 'clear' || style == 'translucent') return 'clear';
    if (isGlassStyle(style)) return 'glass';
    return 'solid';
  }

  double surfaceOpacity(String part, {required bool dark}) =>
      _surfaceOpacities[part] ?? (surfaceFinish(part) == 'solid'
          ? 1 : surfaceFinish(part) == 'clear' ? .76 : .86);

  double surfaceBlur(String part, {double fallback = 12}) =>
      _surfaceBlurs[part] ?? fallback;

  void setSurfaceFinish(String part, String finish) {
    if (!surfaceParts.containsKey(part) ||
        !const {'solid', 'glass', 'clear'}.contains(finish)) return;
    final style = finish == 'clear' ? 'translucent' : finish;
    switch (part) {
      case 'hero': _homeHeroStyle = style; break;
      case 'cards': _homeCardsStyle = style; break;
      case 'toolbar': _homeToolbarStyle = style; break;
      case 'navigator': _navigatorStyle = style; break;
      case 'dock': _dockStyle = style; break;
    }
    _surfaceOpacities[part] = finish == 'solid' ? 1 : finish == 'glass' ? .86 : .76;
    _surfaceBlurs[part] = finish == 'glass' ? 12 : 0;
    _commitMutation();
  }

  void setSurfaceTint(String part, Color? tint) {
    if (!surfaceParts.containsKey(part)) return;
    if (tint == null) {
      _surfaceTints.remove(part);
    } else {
      _surfaceTints[part] = tint.withValues(alpha: 1);
      // A card photo remains stored but a colour becomes the displayed finish.
      if (part == 'hero' && const {'custom','original'}.contains(_homeHeroStyle)) {
        _homeHeroStyle = 'solid';
      }
    }
    _commitMutation();
  }

  void setSurfaceOpacity(String part, double value) {
    if (!surfaceParts.containsKey(part) || !value.isFinite) return;
    _surfaceOpacities[part] = value.clamp(.75, 1.0);
    _commitMutation();
  }

  void setSurfaceBlur(String part, double value) {
    if (!surfaceParts.containsKey(part) || !value.isFinite) return;
    _surfaceBlurs[part] = value.clamp(0.0, 24.0);
    _commitMutation();
  }

  void resetSurface(String part) {
    if (!surfaceParts.containsKey(part)) return;
    _surfaceTints.remove(part);
    _surfaceOpacities.remove(part);
    _surfaceBlurs.remove(part);
    switch (part) {
      case 'hero': _homeHeroStyle = 'original'; break;
      case 'cards': _homeCardsStyle = 'original'; break;
      case 'toolbar': _homeToolbarStyle = 'original'; break;
      case 'navigator': _navigatorStyle = 'original'; break;
      case 'dock': _dockStyle = 'original'; break;
    }
    _commitMutation();
  }

  /// Keep existing foreground colours usable even over a busy wallpaper.
  /// A requested tint is adjusted toward the current display mode only when
  /// necessary; functional button and grade palettes are never modified.
  static Color readableTint(Color requested, {required bool dark}) {
    final target = dark ? Colors.black : Colors.white;
    var fill = requested.withValues(alpha: 1);
    final limit = dark ? .075 : .73;
    for (var i = 0; i < 24; i++) {
      final lum = fill.computeLuminance();
      if (dark ? lum <= limit : lum >= limit) break;
      fill = Color.lerp(fill, target, .13)!;
    }
    return fill;
  }

  static Color surfaceFill(TeacherAppearanceController? choices, String part,
      Color original, String style, {required bool dark}) {
    final base = styledSurface(original, style, dark: dark);
    if (choices == null) return base;
    final tint = choices.surfaceTint(part);
    final opacity = choices._surfaceOpacities[part];
    if (tint == null && opacity == null) return base;
    return readableTint(tint ?? base, dark: dark)
        .withValues(alpha: choices.surfaceFinish(part) == 'solid'
            ? 1 : opacity ?? base.a.clamp(.75, 1.0));
  }

  List<Color> renderedHeroGradient(String style) {
    final base = heroGradient(style);
    final tint = surfaceTint('hero');
    final opacity = _surfaceOpacities['hero'];
    if (tint == null && opacity == null) return base;
    return base.map((c) => readableTint(tint ?? c, dark: true)
        .withValues(alpha: surfaceFinish('hero') == 'solid' ? 1 :
          opacity ?? c.a.clamp(.75, 1.0))).toList();
  }

  static bool isGlassStyle(String style) =>
      const {'glass', 'crystal', 'warm', 'midnight', 'clear'}.contains(style);

  static List<Color> heroGradient(String style) {
    switch (style) {
      case 'solid':
        return const [Color(0xff183347), Color(0xff183347)];
      case 'glass':
        return const [Color(0xe6163045), Color(0xe61b414d)];
      case 'translucent':
        return const [Color(0xc51a3f59), Color(0xc5306076)];
      case 'crystal':
        return const [Color(0xe02c5877), Color(0xd6407795)];
      case 'warm':
        return const [Color(0xf04c5559), Color(0xe0776855)];
      case 'midnight':
        return const [Color(0xf010263b), Color(0xf0224159)];
      case 'slate':
        return const [Color(0xff3e5269), Color(0xff63758b)];
      case 'clear':
        return const [Color(0xc51a3f59), Color(0xc5306076)];
      case 'sky':
        return const [Color(0xff183855), Color(0xff245b80), Color(0xff247b91)];
      case 'meadow':
        return const [Color(0xff173c38), Color(0xff225e50), Color(0xff28735b)];
      case 'aurora':
        return const [Color(0xff282748), Color(0xff45406d), Color(0xff376478)];
      default:
        return const [Color(0xff103553), Color(0xff1a5875), Color(0xff148b88)];
    }
  }

  Uint8List? get homeHeroImageBytes => _homeHeroImageBytes;
  bool get hasHomeHeroImage => _homeHeroImageBytes != null;

  void setHomeHeroImageBytes(Uint8List bytes) {
    if (bytes.length > maxCustomImageBytes || !looksLikeSupportedImage(bytes)) {
      throw const FormatException('Choose a PNG, JPEG, GIF or WebP card photo under 600 KB.');
    }
    _homeHeroImageBytes = Uint8List.fromList(bytes);
    _homeHeroImageBase64 = base64Encode(_homeHeroImageBytes!);
    _homeHeroStyle = 'custom';
    _commitMutation();
  }

  void clearHomeHeroImage() {
    _homeHeroImageBytes = null;
    _homeHeroImageBase64 = null;
    if (_homeHeroStyle == 'custom') _homeHeroStyle = 'default';
    _commitMutation();
  }

  // Isolated editing session: mutations notify the preview but cannot persist.
  TeacherAppearanceController createDraft() =>
      TeacherAppearanceController().._applyJson(toJson());

  /// Commit only edited fields, preserving unrelated changes on another device.
  /// Never let a draft created by another signed-in teacher write this account.
  bool applyDraft(TeacherAppearanceController draft,
      Map<String, dynamic> baseline, String? owner) {
    if (_userId != owner) return false;
    final edited = draft.toJson();
    final merged = toJson();
    var changed = false;
    for (final entry in edited.entries) {
      if (entry.key == 'updatedAt' || entry.key == 'schemaVersion') continue;
      if (entry.value != baseline[entry.key]) {
        merged[entry.key] = entry.value;
        changed = true;
      }
    }
    if (changed) {
      _applyJson(merged);
      _commitMutation();
    }
    return true;
  }

  String get homeHeroStyle => _homeHeroStyle;
  String get homeCardsStyle => _homeCardsStyle;
  String get homeToolbarStyle => _homeToolbarStyle;
  String get navigatorStyle => _navigatorStyle;
  String get dockStyle => _dockStyle;

  static String _validStyle(Object? value, Map<String, String> options) =>
      value is String && options.containsKey(value) ? value : 'original';

  /// Only decorative surface fills change, never the foreground colour scheme.
  static Color styledSurface(Color original, String style, {required bool dark}) {
    switch (style) {
      case 'solid':
        return original.withValues(alpha: 1);
      case 'glass':
        return original.withValues(alpha: dark ? .88 : .84);
      case 'translucent':
        return original.withValues(alpha: .90);
      case 'crystal':
        return (dark ? const Color(0xff24455c) : const Color(0xffdceef8))
            .withValues(alpha: .86);
      case 'warm':
        return (dark ? const Color(0xff463d35) : const Color(0xfffff0dc))
            .withValues(alpha: .91);
      case 'midnight':
        return (dark ? const Color(0xff18364e) : const Color(0xffdce8f2))
            .withValues(alpha: .93);
      case 'slate':
        return dark ? const Color(0xff34465a) : const Color(0xffe6ebf1);
      case 'clear':
        return (dark ? const Color(0xff19374a) : const Color(0xffe9f5fc))
            .withValues(alpha: dark ? .85 : .76);
      default:
        return original;
    }
  }

  void setHomeHeroStyle(String value) {
    if (!homeHeroStyles.containsKey(value) || value == _homeHeroStyle ||
        (value == 'custom' && !hasHomeHeroImage)) return;
    _homeHeroStyle = value;
    _commitMutation();
  }

  void setWorkspaceSurfaceStyles({
    String? homeCards,
    String? homeToolbar,
    String? navigator,
    String? dock,
  }) {
    final nextCards = workspaceSurfaceStyles.containsKey(homeCards)
        ? homeCards! : _homeCardsStyle;
    final nextToolbar = workspaceSurfaceStyles.containsKey(homeToolbar)
        ? homeToolbar! : _homeToolbarStyle;
    final nextNavigator = workspaceSurfaceStyles.containsKey(navigator)
        ? navigator! : _navigatorStyle;
    final nextDock = workspaceSurfaceStyles.containsKey(dock)
        ? dock! : _dockStyle;
    if (nextCards == _homeCardsStyle && nextToolbar == _homeToolbarStyle &&
        nextNavigator == _navigatorStyle && nextDock == _dockStyle) return;
    _homeCardsStyle = nextCards;
    _homeToolbarStyle = nextToolbar;
    _navigatorStyle = nextNavigator;
    _dockStyle = nextDock;
    _commitMutation();
  }

  String get background => _background;
  String get accent => _accent;
  Color get accentColor => _accent == 'custom'
      ? _customAccent
      : (accents[_accent] ?? accents['indigo']!);
  Color get customAccent => _customAccent;
  String? get currentUserId => _userId;

  static String toHex(Color color) {
    final hex = color.toARGB32() & 0xFFFFFF;
    return '#${hex.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  static Color? fromHex(String? value) {
    if (value == null ||
        !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value)) {
      return null;
    }
    return Color(0xFF000000 | int.parse(value.substring(1), radix: 16));
  }

  bool get isCustomAccent => _accent == 'custom';

  /// RGB selected by the teacher for the decorative background ONLY.
  /// Never feed this value into MaterialApp.theme or a control's colorScheme.
  Color get backgroundGlowColor => accentColor;

  double get intensity => _intensity;
  bool get enabled => _enabled;
  bool get showInTeachMode => _showInTeachMode;

  Uint8List? get customImageBytes => _customImageBytes;
  bool get hasCustomImage => _customImageBytes != null;
  double get imageAlignmentX => _imageAlignmentX;
  double get imageAlignmentY => _imageAlignmentY;
  double get imageZoom => _imageZoom;
  double get imageBlur => _imageBlur;
  double get overlayOpacity => _overlayOpacity;
  bool get contrastProtection => _contrastProtection;
  bool get reducedMotion => _reducedMotion;

  bool get screensaverEnabled => _screensaverEnabled;
  int get screensaverDelayMinutes => _screensaverDelayMinutes;
  int get effectiveScreensaverDelayMinutes =>
      _screensaverEnabled ? _screensaverDelayMinutes : 0;
  String get screensaverStyle => _screensaverStyle;
  bool get screensaverShowClock => _screensaverShowClock;
  bool get screensaverShowDate => _screensaverShowDate;
  String get screensaverMessage => _screensaverMessage;
  double get screensaverSpeed => _screensaverSpeed;
  Uint8List? get screensaverCustomImageBytes => _screensaverCustomImageBytes;
  bool get hasCustomScreensaverImage => _screensaverCustomImageBytes != null;
  Uint8List? get effectiveScreensaverImageBytes =>
      _screensaverCustomImageBytes ?? _customImageBytes;
  DateTime? get updatedAt => _updatedAt;

  String _payloadKey(String uid) => 'teacher_appearance_payload_v2_$uid';

  static bool looksLikeSupportedImage(Uint8List bytes) {
    if (bytes.length < 4) return false;
    // PNG
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return true;
    }
    // JPEG
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return true;
    }
    // GIF
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
      return true;
    }
    // WEBP (RIFF....WEBP)
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    return false;
  }

  static Uint8List? _decodeImage(String? b64) {
    if (b64 == null || b64.trim().isEmpty) return null;
    try {
      final decoded = base64Decode(b64);
      return decoded.isEmpty ? null : decoded;
    } catch (_) {
      return null;
    }
  }

  void _resetFieldsToDefault() {
    _background = 'minimal';
    _accent = 'indigo';
    _customAccent = const Color(0xFFAD7EF7);
    _intensity = 0.40;
    _enabled = true;
    _showInTeachMode = false;
    _homeHeroStyle = 'original';
    _homeHeroImageBase64 = null;
    _homeHeroImageBytes = null;
    _homeCardsStyle = 'original';
    _homeToolbarStyle = 'original';
    _navigatorStyle = 'original';
    _dockStyle = 'original';
    _surfaceTints.clear();
    _surfaceOpacities.clear();
    _surfaceBlurs.clear();
    _customImageBase64 = null;
    _customImageBytes = null;
    _imageAlignmentX = 0.0;
    _imageAlignmentY = 0.0;
    _imageZoom = 1.0;
    _imageBlur = 0.0;
    _overlayOpacity = 0.34;
    _contrastProtection = true;
    _reducedMotion = false;
    _screensaverEnabled = true;
    _screensaverDelayMinutes = defaultScreensaverDelayMinutes;
    _screensaverStyle = 'Aurora';
    _screensaverShowClock = true;
    _screensaverShowDate = true;
    _screensaverMessage = '';
    _screensaverSpeed = 1.0;
    _screensaverCustomImageBase64 = null;
    _screensaverCustomImageBytes = null;
    _updatedAt = null;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'schemaVersion': schemaVersion,
        'background': _background,
        'accent': _accent,
        'customAccent': toHex(_customAccent),
        'intensity': _intensity,
        'enabled': _enabled,
        'showInTeachMode': _showInTeachMode,
        'homeHeroStyle': _homeHeroStyle,
        'homeHeroImageBase64': _homeHeroImageBase64,
        'homeCardsStyle': _homeCardsStyle,
        'homeToolbarStyle': _homeToolbarStyle,
        'navigatorStyle': _navigatorStyle,
        'dockStyle': _dockStyle,
        for (final part in surfaceParts.keys) ...{
          '${part}Tint': _surfaceTints[part] == null ? null : toHex(_surfaceTints[part]!),
          '${part}Opacity': _surfaceOpacities[part],
          '${part}Blur': _surfaceBlurs[part],
        },
        'customImageBase64': _customImageBase64,
        'imageAlignmentX': _imageAlignmentX,
        'imageAlignmentY': _imageAlignmentY,
        'imageZoom': _imageZoom,
        'imageBlur': _imageBlur,
        'overlayOpacity': _overlayOpacity,
        'contrastProtection': _contrastProtection,
        'reducedMotion': _reducedMotion,
        'screensaverEnabled': _screensaverEnabled,
        'screensaverDelayMinutes': _screensaverDelayMinutes,
        'screensaverStyle': _screensaverStyle,
        'screensaverShowClock': _screensaverShowClock,
        'screensaverShowDate': _screensaverShowDate,
        'screensaverMessage': _screensaverMessage,
        'screensaverSpeed': _screensaverSpeed,
        'screensaverCustomImageBase64': _screensaverCustomImageBase64,
        'updatedAt': (_updatedAt ?? DateTime.now().toUtc()).toIso8601String(),
      };

  void _applyJson(Map<String, dynamic> map) {
    final bg = map['background'] as String?;
    final color = map['accent'] as String?;
    final customColor = fromHex(map['customAccent'] as String?);
    final rawImg = map['customImageBase64'] as String?;
    final decodedImg = _decodeImage(rawImg);

    _customImageBase64 = decodedImg != null ? rawImg : null;
    _customImageBytes = decodedImg;
    _background = allBackgrounds.containsKey(bg)
        ? (bg == 'custom' && decodedImg == null ? 'minimal' : bg!)
        : 'minimal';
    _customAccent = customColor ?? const Color(0xFFAD7EF7);
    _accent = color == 'custom' && customColor != null
        ? 'custom'
        : accents.containsKey(color)
            ? color!
            : 'indigo';
    _intensity = ((map['intensity'] as num?)?.toDouble() ?? 0.40).clamp(0.0, 1.0);
    _enabled = map['enabled'] as bool? ?? true;
    _showInTeachMode = map['showInTeachMode'] as bool? ?? false;
    _homeHeroImageBase64 = map['homeHeroImageBase64'] as String?;
    _homeHeroImageBytes = _decodeImage(_homeHeroImageBase64);
    if (_homeHeroImageBytes == null) _homeHeroImageBase64 = null;
    _homeHeroStyle = _validStyle(map['homeHeroStyle'], homeHeroStyles);
    if (_homeHeroStyle == 'custom' && !hasHomeHeroImage) {
      _homeHeroStyle = 'default';
    }
    _homeCardsStyle = _validStyle(map['homeCardsStyle'], workspaceSurfaceStyles);
    _homeToolbarStyle = _validStyle(map['homeToolbarStyle'], workspaceSurfaceStyles);
    _navigatorStyle = _validStyle(map['navigatorStyle'], workspaceSurfaceStyles);
    _dockStyle = _validStyle(map['dockStyle'], workspaceSurfaceStyles);
    _surfaceTints.clear();
    _surfaceOpacities.clear();
    _surfaceBlurs.clear();
    for (final part in surfaceParts.keys) {
      final raw = map['${part}Tint'];
      final tint = raw is String ? fromHex(raw) : null;
      if (tint != null) _surfaceTints[part] = tint;
      final opacity = map['${part}Opacity'];
      if (opacity is num && opacity.isFinite) _surfaceOpacities[part] = opacity.toDouble().clamp(.75, 1.0);
      final blur = map['${part}Blur'];
      if (blur is num && blur.isFinite) _surfaceBlurs[part] = blur.toDouble().clamp(0.0, 24.0);
    }

    _imageAlignmentX =
        ((map['imageAlignmentX'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0);
    _imageAlignmentY =
        ((map['imageAlignmentY'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0);
    _imageZoom =
        ((map['imageZoom'] as num?)?.toDouble() ?? 1.0).clamp(1.0, 1.8);
    _imageBlur =
        ((map['imageBlur'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 18.0);
    _overlayOpacity =
        ((map['overlayOpacity'] as num?)?.toDouble() ?? 0.34).clamp(0.0, 0.85);
    _contrastProtection = map['contrastProtection'] as bool? ?? true;
    _reducedMotion = map['reducedMotion'] as bool? ?? false;

    _screensaverEnabled = map['screensaverEnabled'] as bool? ?? true;
    _screensaverDelayMinutes =
        ((map['screensaverDelayMinutes'] as num?)?.toInt() ??
                defaultScreensaverDelayMinutes)
            .clamp(0, 30);
    final style = map['screensaverStyle'] as String?;
    _screensaverStyle =
        screensaverStyles.contains(style) ? style! : 'Aurora';
    _screensaverShowClock = map['screensaverShowClock'] as bool? ?? true;
    _screensaverShowDate = map['screensaverShowDate'] as bool? ?? true;
    _screensaverMessage =
        ((map['screensaverMessage'] as String?) ?? '').trim();
    _screensaverSpeed =
        ((map['screensaverSpeed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0);
    final rawSaverImg = map['screensaverCustomImageBase64'] as String?;
    final decodedSaverImg = _decodeImage(rawSaverImg);
    _screensaverCustomImageBase64 = decodedSaverImg != null ? rawSaverImg : null;
    _screensaverCustomImageBytes = decodedSaverImg;
    _updatedAt = DateTime.tryParse('${map['updatedAt'] ?? ''}')?.toUtc();
  }

  void syncAuth(AuthService auth) {
    final next =
        auth.isAuthenticated ? (auth.currentUser?.userId ?? 'local') : null;
    if (next == _userId) return;
    _userId = next;
    final generation = ++_loadGeneration;
    _resetFieldsToDefault();
    notifyListeners();
    if (next != null) unawaited(_load(next, generation));
  }

  /// Explicit async helper used by tests & startup hydration.
  Future<void> reloadForCurrentUser() async {
    final user = _userId;
    if (user == null) return;
    await _load(user, ++_loadGeneration);
  }

  Future<void> _load(String user, int generation) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payloadRaw = prefs.getString(_payloadKey(user));

      if (payloadRaw != null && payloadRaw.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(payloadRaw);
          if (decoded is Map<String, dynamic>) {
            if (generation != _loadGeneration || _userId != user) return;
            _applyJson(decoded);
          }
        } catch (_) {
          // Fall back cleanly to legacy keys if v2 cache is corrupt.
        }
      } else {
        // Safely migrate legacy per-key TeacherAppearanceController +
        // Home wallpaper + flat screensaver settings without overwriting them.
        final bg = prefs.getString('teacher_appearance_v1_${user}_background');
        final color = prefs.getString('teacher_appearance_v1_${user}_accent');
        final customColour =
            fromHex(prefs.getString('teacher_appearance_v1_${user}_custom_accent'));
        final intensity =
            prefs.getDouble('teacher_appearance_v1_${user}_intensity');
        final enabled = prefs.getBool('teacher_appearance_v1_${user}_enabled');
        final teaching =
            prefs.getBool('teacher_appearance_v1_${user}_teach_mode');

        final legacyHomeStyle =
            prefs.getString('os_home_wallpaper_style_v1:$user');
        final legacyHomeImg =
            prefs.getString('os_home_wallpaper_image_v1:$user');
        final legacyImgBytes = _decodeImage(legacyHomeImg);
        final saverAlreadyScoped =
            prefs.getBool('teacher_appearance_screensaver_migrated_v2') == true;
        final legacySaverDelay =
            saverAlreadyScoped ? null : prefs.getInt('screensaver.delay');
        final legacySaverStyle =
            saverAlreadyScoped ? null : prefs.getString('screensaver.style');
        final legacySaverClock =
            saverAlreadyScoped ? null : prefs.getBool('screensaver.clock');
        final legacySaverDate =
            saverAlreadyScoped ? null : prefs.getBool('screensaver.date');
        final legacySaverMsg =
            saverAlreadyScoped ? null : prefs.getString('screensaver.message');
        final legacySaverSpeed =
            saverAlreadyScoped ? null : prefs.getDouble('screensaver.speed');

        if (generation != _loadGeneration || _userId != user) return;
        if (legacyImgBytes != null) {
          _customImageBase64 = legacyHomeImg;
          _customImageBytes = legacyImgBytes;
        }
        if (allBackgrounds.containsKey(bg) && bg != 'minimal') {
          _background = bg!;
        } else if (legacyHomeStyle == 'customImage' && legacyImgBytes != null) {
          _background = 'custom';
        } else if (legacyHomeStyle == 'sky' ||
            legacyHomeStyle == 'meadow' ||
            legacyHomeStyle == 'aurora') {
          _background = legacyHomeStyle!;
        } else {
          _background = allBackgrounds.containsKey(bg) ? bg! : 'minimal';
        }
        _customAccent = customColour ?? const Color(0xFFAD7EF7);
        _accent = color == 'custom' && customColour != null
            ? 'custom'
            : accents.containsKey(color)
                ? color!
                : 'indigo';
        _intensity = (intensity ?? 0.40).clamp(0.0, 1.0);
        _enabled = enabled ?? true;
        _showInTeachMode = teaching ?? false;
        if (legacySaverDelay != null) {
          _screensaverEnabled = legacySaverDelay > 0;
          _screensaverDelayMinutes =
              legacySaverDelay == 0 ? defaultScreensaverDelayMinutes : legacySaverDelay.clamp(0, 30);
        }
        if (legacySaverStyle != null &&
            screensaverStyles.contains(legacySaverStyle)) {
          _screensaverStyle = legacySaverStyle;
        }
        if (legacySaverClock != null) _screensaverShowClock = legacySaverClock;
        if (legacySaverDate != null) _screensaverShowDate = legacySaverDate;
        if (legacySaverMsg != null) _screensaverMessage = legacySaverMsg;
        if (legacySaverSpeed != null) {
          _screensaverSpeed = legacySaverSpeed.clamp(0.5, 2.0).toDouble();
        }
      }

      if (generation != _loadGeneration || _userId != user) return;
      notifyListeners();

      // Reconcile against cloud per-user account preferences when newer.
      try {
        final remote = await _cloudStore.load(user);
        if (remote != null &&
            generation == _loadGeneration &&
            _userId == user) {
          final remoteUpdated =
              DateTime.tryParse('${remote['updatedAt'] ?? ''}')?.toUtc();
          // A teacher can pick a new look while the account read is in flight.
          // Compare against the current selection, not the cache read at startup.
          final currentUpdatedAt = _updatedAt;
          final shouldAdoptRemote = remoteUpdated == null
              ? currentUpdatedAt == null
              : (currentUpdatedAt == null ||
                  remoteUpdated.isAfter(currentUpdatedAt));
          if (shouldAdoptRemote) {
            _applyJson(remote);
            await prefs.setString(_payloadKey(user), jsonEncode(toJson()));
            await _writeLegacyKeys(prefs, user);
            notifyListeners();
          }
        }
      } catch (_) {
        // Offline / unauthenticated tests retain local state gracefully.
      }
    } catch (_) {
      // Default appearance remains available even when storage is blocked.
    }
  }

  void setBackground(String value) {
    if (!allBackgrounds.containsKey(value)) return;
    if (value == 'custom' && _customImageBytes == null) return;
    if (value == _background) return;
    _background = value;
    _commitMutation();
  }

  void setAccent(String value) {
    if (!accents.containsKey(value) || value == _accent) return;
    _accent = value;
    _commitMutation();
  }

  void setCustomAccent(Color colour) {
    // Normalise user choices to opaque RGB; the appearance never affects data.
    final normalised = Color(0xFF000000 | (colour.toARGB32() & 0xFFFFFF));
    if (_accent == 'custom' && _customAccent == normalised) return;
    _customAccent = normalised;
    _accent = 'custom';
    _commitMutation();
  }

  void setIntensity(double value) {
    final next = value.clamp(0.0, 1.0);
    if (next == _intensity) return;
    _intensity = next;
    _commitMutation();
  }

  void setEnabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    _commitMutation();
  }

  /// Opt-in only: protect a projected classroom screen by default.
  void setShowInTeachMode(bool value) {
    if (_showInTeachMode == value) return;
    _showInTeachMode = value;
    _commitMutation();
  }

  /// Whether a surface outside protected presenter/teach views actually
  /// renders a visible ambient effect or custom background photo.
  static bool hasVisibleAmbient(
    TeacherAppearanceController? settings, {
    bool teachMode = false,
    bool presenterMode = false,
  }) {
    if (presenterMode || settings == null || !settings.enabled) return false;
    if (teachMode && !settings.showInTeachMode) return false;
    if (settings.background == 'minimal') return false;
    final isCustomPhoto =
        settings.background == 'custom' && settings.customImageBytes != null;
    return isCustomPhoto || settings.intensity > 0;
  }

  void setCustomBackgroundBytes(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const FormatException('The selected image file was empty.');
    }
    if (bytes.length > maxCustomImageBytes) {
      throw const FormatException(
        'Choose an image under 600 KB so your background syncs cleanly across devices.',
      );
    }
    if (!looksLikeSupportedImage(bytes)) {
      throw const FormatException(
        'Choose a PNG, JPEG, GIF, or WebP image file.',
      );
    }
    _customImageBytes = Uint8List.fromList(bytes);
    _customImageBase64 = base64Encode(_customImageBytes!);
    _background = 'custom';
    _enabled = true;
    _commitMutation();
  }

  void clearCustomBackground() {
    if (_customImageBytes == null && _background != 'custom') return;
    _customImageBase64 = null;
    _customImageBytes = null;
    if (_background == 'custom') {
      _background = 'minimal';
    }
    _imageAlignmentX = 0.0;
    _imageAlignmentY = 0.0;
    _imageZoom = 1.0;
    _imageBlur = 0.0;
    _commitMutation();
  }

  void setScreensaverBackgroundBytes(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const FormatException('The selected image file was empty.');
    }
    if (bytes.length > maxCustomImageBytes) {
      throw const FormatException(
        'Choose an image under 600 KB so your screensaver photo syncs cleanly across devices.',
      );
    }
    if (!looksLikeSupportedImage(bytes)) {
      throw const FormatException(
        'Unsupported image format. Choose a PNG, JPG, GIF, or WEBP file.',
      );
    }
    _screensaverCustomImageBytes = Uint8List.fromList(bytes);
    _screensaverCustomImageBase64 = base64Encode(_screensaverCustomImageBytes!);
    _screensaverStyle = 'Custom photo';
    _screensaverEnabled = true;
    _commitMutation();
  }

  void clearScreensaverBackground() {
    if (_screensaverCustomImageBytes == null &&
        _screensaverStyle != 'Custom photo') {
      return;
    }
    _screensaverCustomImageBase64 = null;
    _screensaverCustomImageBytes = null;
    if (_screensaverStyle == 'Custom photo' && _customImageBytes == null) {
      _screensaverStyle = 'Aurora';
    }
    _commitMutation();
  }

  void setImageFraming({
    double? alignmentX,
    double? alignmentY,
    double? zoom,
  }) {
    final nextX = (alignmentX ?? _imageAlignmentX).clamp(-1.0, 1.0);
    final nextY = (alignmentY ?? _imageAlignmentY).clamp(-1.0, 1.0);
    final nextZoom = (zoom ?? _imageZoom).clamp(1.0, 1.8);
    if (nextX == _imageAlignmentX &&
        nextY == _imageAlignmentY &&
        nextZoom == _imageZoom) {
      return;
    }
    _imageAlignmentX = nextX;
    _imageAlignmentY = nextY;
    _imageZoom = nextZoom;
    _commitMutation();
  }

  void setImageBlur(double value) {
    final next = value.clamp(0.0, 18.0);
    if (next == _imageBlur) return;
    _imageBlur = next;
    _commitMutation();
  }

  void setOverlayOpacity(double value) {
    final next = value.clamp(0.0, 0.85);
    if (next == _overlayOpacity) return;
    _overlayOpacity = next;
    _commitMutation();
  }

  void setContrastProtection(bool value) {
    if (value == _contrastProtection) return;
    _contrastProtection = value;
    _commitMutation();
  }

  void setReducedMotion(bool value) {
    if (value == _reducedMotion) return;
    _reducedMotion = value;
    _commitMutation();
  }

  void setScreensaver({
    bool? enabled,
    int? delayMinutes,
    String? style,
    bool? showClock,
    bool? showDate,
    String? message,
    double? speed,
  }) {
    final nextEnabled = enabled ?? _screensaverEnabled;
    final nextDelay =
        (delayMinutes ?? _screensaverDelayMinutes).clamp(0, 30);
    final nextStyle = (style != null && screensaverStyles.contains(style))
        ? style
        : _screensaverStyle;
    final nextClock = showClock ?? _screensaverShowClock;
    final nextDate = showDate ?? _screensaverShowDate;
    final nextMessage = (message ?? _screensaverMessage).trim();
    final nextSpeed = (speed ?? _screensaverSpeed).clamp(0.5, 2.0).toDouble();

    if (nextEnabled == _screensaverEnabled &&
        nextDelay == _screensaverDelayMinutes &&
        nextStyle == _screensaverStyle &&
        nextClock == _screensaverShowClock &&
        nextDate == _screensaverShowDate &&
        nextMessage == _screensaverMessage &&
        nextSpeed == _screensaverSpeed) {
      return;
    }
    _screensaverEnabled = nextEnabled;
    _screensaverDelayMinutes = nextDelay == 0 && !nextEnabled
        ? _screensaverDelayMinutes
        : (nextDelay == 0 ? defaultScreensaverDelayMinutes : nextDelay);
    if (delayMinutes == 0) {
      _screensaverEnabled = false;
    }
    _screensaverStyle = nextStyle;
    _screensaverShowClock = nextClock;
    _screensaverShowDate = nextDate;
    _screensaverMessage = nextMessage;
    _screensaverSpeed = nextSpeed;
    _commitMutation();
  }

  void reset() {
    _resetFieldsToDefault();
    _commitMutation();
  }

  void _commitMutation() {
    _updatedAt = DateTime.now().toUtc();
    notifyListeners();
    unawaited(_persistAll());
  }

  Future<void> _writeLegacyKeys(SharedPreferences prefs, String user) async {
    await prefs.setString('teacher_appearance_v1_${user}_background', _background);
    await prefs.setString('teacher_appearance_v1_${user}_accent', _accent);
    await prefs.setString(
        'teacher_appearance_v1_${user}_custom_accent', toHex(_customAccent));
    await prefs.setDouble('teacher_appearance_v1_${user}_intensity', _intensity);
    await prefs.setBool('teacher_appearance_v1_${user}_enabled', _enabled);
    await prefs.setBool(
        'teacher_appearance_v1_${user}_teach_mode', _showInTeachMode);
    await prefs.setBool('teacher_appearance_screensaver_migrated_v2', true);
    await prefs.setInt('screensaver.delay', effectiveScreensaverDelayMinutes);
    await prefs.setString('screensaver.style', _screensaverStyle);
    await prefs.setBool('screensaver.clock', _screensaverShowClock);
    await prefs.setBool('screensaver.date', _screensaverShowDate);
    await prefs.setString('screensaver.message', _screensaverMessage);
    await prefs.setDouble('screensaver.speed', _screensaverSpeed);
  }

  Future<void> _persistAll() async {
    final user = _userId;
    if (user == null) return;
    final payload = toJson();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_payloadKey(user), jsonEncode(payload));
      await _writeLegacyKeys(prefs, user);
    } catch (_) {
      // Keep the user's immediate in-memory selection if storage is unavailable.
    }
    try {
      await _cloudStore.save(user, payload);
    } catch (_) {
      // Offline / permission errors retain local cache until connectivity resumes.
    }
  }
}
