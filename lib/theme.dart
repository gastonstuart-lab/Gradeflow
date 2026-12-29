import 'package:flutter/material.dart';
import 'package:gradeflow/config/instructos_design.dart';

class AppSpacing {
  // Spacing values
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 16.0;
  static const double lg = 24.0;
  static const double xl = 32.0;
  static const double xxl = 48.0;

  // Edge insets shortcuts
  static const EdgeInsets paddingXs = EdgeInsets.all(xs);
  static const EdgeInsets paddingSm = EdgeInsets.all(sm);
  static const EdgeInsets paddingMd = EdgeInsets.all(md);
  static const EdgeInsets paddingLg = EdgeInsets.all(lg);
  static const EdgeInsets paddingXl = EdgeInsets.all(xl);

  // Horizontal padding
  static const EdgeInsets horizontalXs = EdgeInsets.symmetric(horizontal: xs);
  static const EdgeInsets horizontalSm = EdgeInsets.symmetric(horizontal: sm);
  static const EdgeInsets horizontalMd = EdgeInsets.symmetric(horizontal: md);
  static const EdgeInsets horizontalLg = EdgeInsets.symmetric(horizontal: lg);
  static const EdgeInsets horizontalXl = EdgeInsets.symmetric(horizontal: xl);

  // Vertical padding
  static const EdgeInsets verticalXs = EdgeInsets.symmetric(vertical: xs);
  static const EdgeInsets verticalSm = EdgeInsets.symmetric(vertical: sm);
  static const EdgeInsets verticalMd = EdgeInsets.symmetric(vertical: md);
  static const EdgeInsets verticalLg = EdgeInsets.symmetric(vertical: lg);
  static const EdgeInsets verticalXl = EdgeInsets.symmetric(vertical: xl);
}

/// Border radius constants for consistent rounded corners
class AppRadius {
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 24.0;
}

// =============================================================================
// TEXT STYLE EXTENSIONS
// =============================================================================

/// Extension to add text style utilities to BuildContext
/// Access via context.textStyles
extension TextStyleContext on BuildContext {
  TextTheme get textStyles => Theme.of(this).textTheme;
}

/// Helper methods for common text style modifications
extension TextStyleExtensions on TextStyle {
  /// Make text bold
  TextStyle get bold => copyWith(fontWeight: FontWeight.bold);

  /// Make text semi-bold
  TextStyle get semiBold => copyWith(fontWeight: FontWeight.w600);

  /// Make text medium weight
  TextStyle get medium => copyWith(fontWeight: FontWeight.w500);

  /// Make text normal weight
  TextStyle get normal => copyWith(fontWeight: FontWeight.w400);

  /// Make text light
  TextStyle get light => copyWith(fontWeight: FontWeight.w300);

  /// Add custom color
  TextStyle withColor(Color color) => copyWith(color: color);

  /// Add custom size
  TextStyle withSize(double size) => copyWith(fontSize: size);
}

// =============================================================================
// COLORS
// =============================================================================

/// Sophisticated monochrome palette for professional grading app
class LightModeColors {
  // Primary: Professional indigo for trust and reliability
  static const lightPrimary = Color(0xFF187F79);
  static const lightOnPrimary = Color(0xFFFFFFFF);
  static const lightPrimaryContainer = Color(0xFFE5F3EF);
  static const lightOnPrimaryContainer = Color(0xFF124E4B);

  // Secondary: Neutral gray
  static const lightSecondary = Color(0xFF64748B);
  static const lightOnSecondary = Color(0xFFFFFFFF);

  // Tertiary: Success green for positive feedback
  static const lightTertiary = Color(0xFF10B981);
  static const lightOnTertiary = Color(0xFFFFFFFF);

  // Error colors
  static const lightError = Color(0xFFEF4444);
  static const lightOnError = Color(0xFFFFFFFF);
  static const lightErrorContainer = Color(0xFFFEE2E2);
  static const lightOnErrorContainer = Color(0xFF7F1D1D);

  // Surface and background: Pure white with soft grays
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightOnSurface = Color(0xFF173B63);
  static const lightBackground = Color(0xFFF0F5FA);
  static const lightSurfaceVariant = Color(0xFFF1F5F9);
  static const lightOnSurfaceVariant = Color(0xFF475569);

  // Outline and shadow
  static const lightOutline = Color(0xFFE2E8F0);
  static const lightShadow = Color(0xFF000000);
  static const lightInversePrimary = Color(0xFFA5B4FC);

  // Additional colors for grading app
  static const lightWarning = Color(0xFFF59E0B);
  static const lightSuccess = Color(0xFF10B981);
}

/// Dark mode with deep blue-charcoal aesthetic
class DarkModeColors {
  // Primary: Bright indigo for visibility
  static const darkPrimary = Color(0xFF82D5CC);
  static const darkOnPrimary = Color(0xFF073B38);
  static const darkPrimaryContainer = Color(0xFF164B48);
  static const darkOnPrimaryContainer = Color(0xFFC4EFE8);

  // Secondary
  static const darkSecondary = Color(0xFF94A3B8);
  static const darkOnSecondary = Color(0xFF1E293B);

  // Tertiary: Success green
  static const darkTertiary = Color(0xFF34D399);
  static const darkOnTertiary = Color(0xFF065F46);

  // Error colors
  static const darkError = Color(0xFFF87171);
  static const darkOnError = Color(0xFF7F1D1D);
  static const darkErrorContainer = Color(0xFF991B1B);
  static const darkOnErrorContainer = Color(0xFFFEE2E2);

  // Surface and background: Deep blue-charcoal
  static const darkSurface = Color(0xFF102332);
  static const darkOnSurface = Color(0xFFE2E8F0);
  static const darkSurfaceVariant = Color(0xFF172D3C);
  static const darkOnSurfaceVariant = Color(0xFFCBD5E1);

  // Outline and shadow
  static const darkOutline = Color(0xFF294252);
  static const darkShadow = Color(0xFF000000);
  static const darkInversePrimary = Color(0xFF187F79);

  // Additional colors for grading app
  static const darkWarning = Color(0xFFFBBF24);
  static const darkSuccess = Color(0xFF34D399);
}

/// Subtle animated glow gradient colors
class AppEffects {
  // Light mode glow (indigo -> blue -> cyan -> indigo)
  static const List<Color> glowLight = [
    LightModeColors.lightPrimary,
    Color(0xFF3B82F6),
    Color(0xFF06B6D4),
    LightModeColors.lightPrimary,
  ];

  // Dark mode glow (violet -> indigo -> blue -> violet)
  static const List<Color> glowDark = [
    Color(0xFFA78BFA),
    DarkModeColors.darkPrimary,
    Color(0xFF60A5FA),
    Color(0xFFA78BFA),
  ];

  static List<Color> glowColors(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? glowDark : glowLight;
}

/// Font size constants
class FontSizes {
  static const double displayLarge = 57.0;
  static const double displayMedium = 45.0;
  static const double displaySmall = 36.0;
  static const double headlineLarge = 32.0;
  static const double headlineMedium = 28.0;
  static const double headlineSmall = 24.0;
  static const double titleLarge = 22.0;
  static const double titleMedium = 16.0;
  static const double titleSmall = 14.0;
  static const double labelLarge = 14.0;
  static const double labelMedium = 12.0;
  static const double labelSmall = 11.0;
  static const double bodyLarge = 16.0;
  static const double bodyMedium = 14.0;
  static const double bodySmall = 12.0;
}

// =============================================================================
// THEMES
// =============================================================================

/// The bundled family must also be used by component-specific styles: web
/// review builds intentionally disallow fetching fonts from another origin.
const appFontFamily = 'RobotoLocal';

/// System CJK & symbol fallbacks so Traditional Chinese names and Unicode
/// punctuation render crisply under strict CSP / `--no-web-resources-cdn`.
const appFontFallback = <String>[
  'Noto Sans TC',
  'PingFang TC',
  'Microsoft JhengHei',
  'Apple LiGothic',
  'sans-serif',
];

ThemeData get lightTheme => _productTheme(Brightness.light);
ThemeData get darkTheme => _productTheme(Brightness.dark);

ThemeData _productTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
          seedColor: InstructOSDesign.teal, brightness: brightness)
      .copyWith(
    primary: dark ? InstructOSDesign.tealLight : InstructOSDesign.teal,
    onPrimary: dark ? const Color(0xff073b38) : Colors.white,
    surface: dark ? InstructOSDesign.surfaceDark : Colors.white,
    onSurface: dark ? const Color(0xffe8f2f7) : InstructOSDesign.ink,
    onSurfaceVariant: dark ? const Color(0xffa8bdcb) : const Color(0xff586f82),
    outline: dark ? InstructOSDesign.lineDark : InstructOSDesign.line,
    outlineVariant: dark ? InstructOSDesign.lineDark : InstructOSDesign.line,
  );
  final buttonShape =
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  final textTheme = _buildTextTheme(brightness).apply(
    fontFamily: appFontFamily,
    fontFamilyFallback: appFontFallback,
  );
  final buttonLabel = textTheme.labelLarge!;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor:
        dark ? InstructOSDesign.night : InstructOSDesign.canvas,
    fontFamily: appFontFamily,
    fontFamilyFallback: appFontFallback,
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0),
    cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: scheme.outline))),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            minimumSize: const Size(44, 48),
            shape: buttonShape,
            textStyle: buttonLabel.copyWith(fontWeight: FontWeight.w700))),
    elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(textStyle: buttonLabel)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            minimumSize: const Size(44, 48),
            shape: buttonShape,
            textStyle: buttonLabel,
            side: BorderSide(color: scheme.outline))),
    textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
            minimumSize: const Size(44, 44), shape: buttonShape,
            textStyle: buttonLabel)),
    dropdownMenuTheme: DropdownMenuThemeData(textStyle: textTheme.bodyLarge),
    popupMenuTheme: PopupMenuThemeData(textStyle: buttonLabel),
    iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(44, 44))),
    inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xff0b1c28) : const Color(0xfff7fafc),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: scheme.outline)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: scheme.primary, width: 2))),
    dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
    snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    tooltipTheme:
        const TooltipThemeData(waitDuration: Duration(milliseconds: 450)),
  );
}

/// Build text theme without runtime font fetching so web debug remains stable.
TextTheme _buildTextTheme(Brightness brightness) {
  return TextTheme(
    displayLarge: const TextStyle(
      fontSize: FontSizes.displayLarge,
      fontWeight: FontWeight.w400,
      letterSpacing: -0.25,
    ),
    displayMedium: const TextStyle(
      fontSize: FontSizes.displayMedium,
      fontWeight: FontWeight.w400,
    ),
    displaySmall: const TextStyle(
      fontSize: FontSizes.displaySmall,
      fontWeight: FontWeight.w400,
    ),
    headlineLarge: const TextStyle(
      fontSize: FontSizes.headlineLarge,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.5,
    ),
    headlineMedium: const TextStyle(
      fontSize: FontSizes.headlineMedium,
      fontWeight: FontWeight.w600,
    ),
    headlineSmall: const TextStyle(
      fontSize: FontSizes.headlineSmall,
      fontWeight: FontWeight.w600,
    ),
    titleLarge: const TextStyle(
      fontSize: FontSizes.titleLarge,
      fontWeight: FontWeight.w600,
    ),
    titleMedium: const TextStyle(
      fontSize: FontSizes.titleMedium,
      fontWeight: FontWeight.w500,
    ),
    titleSmall: const TextStyle(
      fontSize: FontSizes.titleSmall,
      fontWeight: FontWeight.w500,
    ),
    labelLarge: const TextStyle(
      fontSize: FontSizes.labelLarge,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.1,
    ),
    labelMedium: const TextStyle(
      fontSize: FontSizes.labelMedium,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.5,
    ),
    labelSmall: const TextStyle(
      fontSize: FontSizes.labelSmall,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.5,
    ),
    bodyLarge: const TextStyle(
      fontSize: FontSizes.bodyLarge,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.15,
    ),
    bodyMedium: const TextStyle(
      fontSize: FontSizes.bodyMedium,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.25,
    ),
    bodySmall: const TextStyle(
      fontSize: FontSizes.bodySmall,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.4,
    ),
  );
}
