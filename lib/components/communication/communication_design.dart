import 'package:flutter/material.dart';
import 'package:gradeflow/config/instructos_design.dart';

/// Exact Light & Dark design tokens from the approved A3 Communication Centre
/// prototype, mapped directly onto [InstructOSDesign].
class CommPalette {
  const CommPalette._({
    required this.dark,
    required this.ink,
    required this.teal,
    required this.tealSoft,
    required this.tealOnSoft,
    required this.canvas,
    required this.surface,
    required this.surfaceMuted,
    required this.surfaceHover,
    required this.line,
    required this.lineStrong,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.headerGrad,
    required this.officeGrad,
    required this.backdrop,
    required this.success,
    required this.successBg,
    required this.successText,
    required this.warn,
    required this.warnBg,
    required this.warnText,
    required this.danger,
    required this.dangerBg,
    required this.dangerText,
    required this.indigo,
    required this.indigoBg,
    required this.indigoText,
    required this.purple,
    required this.purpleBg,
    required this.purpleText,
    required this.shadowColor,
  });

  final bool dark;
  final Color ink;
  final Color teal;
  final Color tealSoft;
  final Color tealOnSoft;
  final Color canvas;
  final Color surface;
  final Color surfaceMuted;
  final Color surfaceHover;
  final Color line;
  final Color lineStrong;
  final Color text;
  final Color textSecondary;
  final Color textMuted;
  final LinearGradient headerGrad;
  final LinearGradient officeGrad;
  final LinearGradient backdrop;
  final Color success;
  final Color successBg;
  final Color successText;
  final Color warn;
  final Color warnBg;
  final Color warnText;
  final Color danger;
  final Color dangerBg;
  final Color dangerText;
  final Color indigo;
  final Color indigoBg;
  final Color indigoText;
  final Color purple;
  final Color purpleBg;
  final Color purpleText;
  final Color shadowColor;

  static const light = CommPalette._(
    dark: false,
    ink: InstructOSDesign.ink,
    teal: InstructOSDesign.teal,
    tealSoft: Color(0xFFE5F3EF),
    tealOnSoft: Color(0xFF124E4B),
    canvas: InstructOSDesign.canvas,
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF4F7FB),
    surfaceHover: Color(0xFFEDF3F9),
    line: InstructOSDesign.line,
    lineStrong: Color(0xFFC4D4E0),
    text: InstructOSDesign.ink,
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF5C6F84),
    headerGrad: InstructOSDesign.header,
    officeGrad: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF27376E), Color(0xFF3B5998), Color(0xFF187F79)],
    ),
    backdrop: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFE7EFF7), Color(0xFFF6F9FC), Color(0xFFEAF5F2)],
    ),
    success: Color(0xFF10B981),
    successBg: Color(0xFFE7F8F1),
    successText: Color(0xFF065F46),
    warn: Color(0xFFD97706),
    warnBg: Color(0xFFFEF3C7),
    warnText: Color(0xFF854D0E),
    danger: Color(0xFFDC2626),
    dangerBg: Color(0xFFFEE2E2),
    dangerText: Color(0xFF991B1B),
    indigo: Color(0xFF4355B9),
    indigoBg: Color(0xFFEEF1FF),
    indigoText: Color(0xFF2E3B88),
    purple: Color(0xFF6D28D9),
    purpleBg: Color(0xFFF3E8FF),
    purpleText: Color(0xFF5B21B6),
    shadowColor: Color(0x12173B63),
  );

  static const darkTheme = CommPalette._(
    dark: true,
    ink: Color(0xFFE2E8F0),
    teal: InstructOSDesign.tealLight,
    tealSoft: Color(0xFF164B48),
    tealOnSoft: Color(0xFFC4EFE8),
    canvas: InstructOSDesign.night,
    surface: InstructOSDesign.surfaceDark,
    surfaceMuted: Color(0xFF172D3C),
    surfaceHover: Color(0xFF1E384A),
    line: InstructOSDesign.lineDark,
    lineStrong: Color(0xFF395A70),
    text: Color(0xFFE2E8F0),
    textSecondary: Color(0xFFCBD5E1),
    textMuted: Color(0xFF9DB1C4),
    headerGrad: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF12314F), Color(0xFF165E5A)],
    ),
    officeGrad: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF1D2B57), Color(0xFF244675), Color(0xFF165E5A)],
    ),
    backdrop: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF07131F), Color(0xFF0B1C28), Color(0xFF102C32)],
    ),
    success: Color(0xFF34D399),
    successBg: Color(0x2934D399),
    successText: Color(0xFF6EE7B7),
    warn: Color(0xFFFBBF24),
    warnBg: Color(0x2BFBBF24),
    warnText: Color(0xFFFDE68A),
    danger: Color(0xFFF87171),
    dangerBg: Color(0x2BF87171),
    dangerText: Color(0xFFFECACA),
    indigo: Color(0xFF93A8FF),
    indigoBg: Color(0x2993A8FF),
    indigoText: Color(0xFFC7D2FE),
    purple: Color(0xFFC4B5FD),
    purpleBg: Color(0x2EA78BFA),
    purpleText: Color(0xFFDDD6FE),
    shadowColor: Color(0x47000000),
  );

  static CommPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkTheme : light;

  Color get primaryButtonBg => dark ? const Color(0xFF187F79) : const Color(0xFF125A5D);
  Color get primaryButtonFg => Colors.white;
}

/// Elevated rounded card matching A3 prototype panels.
class CommSurfacePanel extends StatelessWidget {
  const CommSurfacePanel({
    super.key,
    required this.child,
    this.padding,
    this.radius = 16,
    this.topAccentColor,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final Color? topAccentColor;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? p.line),
        boxShadow: [
          BoxShadow(
            color: p.shadowColor,
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (topAccentColor != null)
              Container(height: 3, color: topAccentColor),
            if (padding != null)
              Padding(padding: padding!, child: child)
            else
              child,
          ],
        ),
      ),
    );
  }
}

/// Full-height expanding version of [CommSurfacePanel] for 2-pane split layouts.
class CommExpandedPanel extends StatelessWidget {
  const CommExpandedPanel({
    super.key,
    required this.child,
    this.radius = 16,
    this.borderColor,
  });

  final Widget child;
  final double radius;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? p.line),
        boxShadow: [
          BoxShadow(
            color: p.shadowColor,
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: child,
      ),
    );
  }
}

/// Compact pill badge used for status, audience, unread counts, and confidentiality.
class CommPill extends StatelessWidget {
  const CommPill({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    this.borderColor,
    this.icon,
    this.fontSize = 11.5,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  });

  final String label;
  final Color background;
  final Color foreground;
  final Color? borderColor;
  final IconData? icon;
  final double fontSize;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: borderColor != null ? Border.all(color: borderColor!) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: fontSize + 1.5, color: foreground),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                color: foreground,
                height: 1.15,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Circular numeric badge (e.g. red attention counter on Notices or teal unread counter).
class CommCountBadge extends StatelessWidget {
  const CommCountBadge({
    super.key,
    required this.count,
    required this.background,
    required this.foreground,
  });

  final int count;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      alignment: Alignment.center,
      child: Text(
        '$count',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: foreground,
          height: 1,
        ),
      ),
    );
  }
}

/// Interactive bordered list item card with a semantic left accent stripe
/// (exact A3 sidebar card geometry for Notices, Messages, Spaces, and Office queue).
class CommSelectableCard extends StatelessWidget {
  const CommSelectableCard({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
    this.leftAccentColor,
    this.padding = const EdgeInsets.all(12),
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final Color? leftAccentColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    final accent = leftAccentColor ?? p.teal;
    return Material(
      color: selected ? p.tealSoft.withValues(alpha: p.dark ? 0.55 : 0.72) : p.surface,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        hoverColor: p.surfaceHover,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected ? accent : p.line,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (leftAccentColor != null)
                    Container(width: 4, color: leftAccentColor),
                  Expanded(
                    child: Padding(padding: padding, child: child),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Styled search input used in Notices, Messages, and Documents sidebars.
class CommSearchField extends StatelessWidget {
  const CommSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.label,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hintText;
  final String? label;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Text(
            label!,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: p.textMuted,
            ),
          ),
          const SizedBox(height: 6),
        ],
        TextField(
          controller: controller,
          onChanged: onChanged,
          style: TextStyle(fontSize: 13.5, color: p.text),
          decoration: InputDecoration(
            hintText: hintText,
            hintStyle: TextStyle(color: p.textMuted, fontSize: 13),
            prefixIcon: Icon(Icons.search_rounded, size: 18, color: p.textMuted),
            filled: true,
            fillColor: p.surfaceMuted,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: p.line),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: p.teal, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}

/// Styled filter chip matching A3's compact rounded pill buttons.
class CommFilterPill extends StatelessWidget {
  const CommFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return Material(
      color: selected ? p.tealSoft : p.surfaceMuted,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? p.teal : p.line,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected ? p.tealOnSoft : p.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Square soft-tinted avatar with user initials (exact A3 message bubble avatar).
class CommInitialsAvatar extends StatelessWidget {
  const CommInitialsAvatar({
    super.key,
    required this.name,
    this.highlighted = false,
    this.size = 34,
  });

  final String name;
  final bool highlighted;
  final double size;

  static String initialsFor(String raw) {
    final parts = raw
        .trim()
        .replaceAll(RegExp(r'^(Ms\.|Mr\.|Mrs\.|Dr\.|Principal)\s+', caseSensitive: false), '')
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: highlighted ? p.primaryButtonBg : p.tealSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlighted ? p.primaryButtonBg : p.line,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initialsFor(name),
        style: TextStyle(
          fontSize: size * 0.34,
          fontWeight: FontWeight.w800,
          color: highlighted ? Colors.white : p.tealOnSoft,
          letterSpacing: -0.2,
        ),
      ),
    );
  }
}

/// Consistent Teach Mode redaction and Access Unavailable empty states.
class CommRestrictedStateCard extends StatelessWidget {
  const CommRestrictedStateCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: CommSurfacePanel(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: p.tealSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: p.tealOnSoft, size: 24),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: p.textSecondary,
                    height: 1.45,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(height: 16),
                  action!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Formats a timestamp cleanly as `Today · HH:MM` or `YYYY-MM-DD · HH:MM`.
String formatCommTimestamp(DateTime dt) {
  final now = DateTime.now();
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
    return 'Today · $hh:$mm';
  }
  final mo = dt.month.toString().padLeft(2, '0');
  final da = dt.day.toString().padLeft(2, '0');
  return '${dt.year}-$mo-$da · $hh:$mm';
}
