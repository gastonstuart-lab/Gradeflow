import 'package:flutter/material.dart';

/// InstructOS V2 Administration design tokens, matching the approved
/// V2 visual specifications (My Workspace, Office Inbox, Academic Affairs).
class AdminV2Palette {
  const AdminV2Palette._({
    required this.dark,
    required this.canvasTop,
    required this.canvasBottom,
    required this.topBarBg,
    required this.sidebarBg,
    required this.cardBg,
    required this.surfaceMuted,
    required this.border,
    required this.borderStrong,
    required this.ink,
    required this.inkSecondary,
    required this.inkMuted,
    required this.teal,
    required this.tealSoft,
    required this.tealInk,
    required this.amber,
    required this.amberBg,
    required this.amberInk,
    required this.blue,
    required this.blueBg,
    required this.blueInk,
    required this.green,
    required this.greenBg,
    required this.greenInk,
    required this.danger,
    required this.dangerBg,
    required this.dangerInk,
    required this.shadow,
  });

  final bool dark;
  final Color canvasTop;
  final Color canvasBottom;
  final Color topBarBg;
  final Color sidebarBg;
  final Color cardBg;
  final Color surfaceMuted;
  final Color border;
  final Color borderStrong;
  final Color ink;
  final Color inkSecondary;
  final Color inkMuted;
  final Color teal;
  final Color tealSoft;
  final Color tealInk;
  final Color amber;
  final Color amberBg;
  final Color amberInk;
  final Color blue;
  final Color blueBg;
  final Color blueInk;
  final Color green;
  final Color greenBg;
  final Color greenInk;
  final Color danger;
  final Color dangerBg;
  final Color dangerInk;
  final Color shadow;

  static const light = AdminV2Palette._(
    dark: false,
    canvasTop: Color(0xFFD5ECE5),
    canvasBottom: Color(0xFFEEF7F4),
    topBarBg: Color(0xFFFFFFFF),
    sidebarBg: Color(0xFFFAFDFC),
    cardBg: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF3F8F6),
    border: Color(0xFFD4E6E0),
    borderStrong: Color(0xFFBBD6CE),
    ink: Color(0xFF103244),
    inkSecondary: Color(0xFF3E5B6B),
    inkMuted: Color(0xFF607B89),
    teal: Color(0xFF0D6E6E),
    tealSoft: Color(0xFFE1F3EE),
    tealInk: Color(0xFF0B5757),
    amber: Color(0xFFD97706),
    amberBg: Color(0xFFFEF3D6),
    amberInk: Color(0xFF925209),
    blue: Color(0xFF3B5CCC),
    blueBg: Color(0xFFEAF0FF),
    blueInk: Color(0xFF284299),
    green: Color(0xFF0F9D68),
    greenBg: Color(0xFFE2F7EE),
    greenInk: Color(0xFF0A6643),
    danger: Color(0xFFDC2626),
    dangerBg: Color(0xFFFDE8E8),
    dangerInk: Color(0xFF991B1B),
    shadow: Color(0x12103244),
  );

  static const darkTheme = AdminV2Palette._(
    dark: true,
    canvasTop: Color(0xFF0C1D26),
    canvasBottom: Color(0xFF102730),
    topBarBg: Color(0xFF112530),
    sidebarBg: Color(0xFF132A36),
    cardBg: Color(0xFF16313E),
    surfaceMuted: Color(0xFF1C3A48),
    border: Color(0xFF284B5B),
    borderStrong: Color(0xFF386478),
    ink: Color(0xFFE7F2F5),
    inkSecondary: Color(0xFFBDD4DC),
    inkMuted: Color(0xFF8FB0BC),
    teal: Color(0xFF2BB6A8),
    tealSoft: Color(0xFF18484A),
    tealInk: Color(0xFF9CECE2),
    amber: Color(0xFFFBBF24),
    amberBg: Color(0x33FBBF24),
    amberInk: Color(0xFFFDE68A),
    blue: Color(0xFF93B4FF),
    blueBg: Color(0x2E6088FF),
    blueInk: Color(0xFFC8DAFF),
    green: Color(0xFF34D399),
    greenBg: Color(0x2E34D399),
    greenInk: Color(0xFF86EFAC),
    danger: Color(0xFFF87171),
    dangerBg: Color(0x2EF87171),
    dangerInk: Color(0xFFFECACA),
    shadow: Color(0x3D000000),
  );

  static AdminV2Palette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkTheme : light;
}

class AdminV2Card extends StatelessWidget {
  const AdminV2Card({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 16,
    this.borderColor,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? borderColor;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? p.cardBg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? p.border),
        boxShadow: [
          BoxShadow(
            color: p.shadow,
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }
}

class AdminV2Pill extends StatelessWidget {
  const AdminV2Pill({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    this.icon,
    this.borderColor,
    this.fontSize = 11.5,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
  });

  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;
  final Color? borderColor;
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
            Icon(icon, size: fontSize + 2, color: foreground),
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
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AdminV2KpiCard extends StatelessWidget {
  const AdminV2KpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.badgeBg,
    required this.badgeColor,
    this.badgeIcon = Icons.priority_high_rounded,
    this.compact = false,
  });

  final String title;
  final String value;
  final String subtitle;
  final Color badgeBg;
  final Color badgeColor;
  final IconData badgeIcon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    return AdminV2Card(
      radius: 14,
      padding: EdgeInsets.fromLTRB(
        compact ? 12 : 16,
        compact ? 10 : 13,
        compact ? 12 : 16,
        compact ? 10 : 13,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 11.5 : 12.5,
                    fontWeight: FontWeight.w600,
                    color: p.inkSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                width: compact ? 20 : 22,
                height: compact ? 20 : 22,
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(
                  badgeIcon,
                  size: compact ? 12 : 13,
                  color: badgeColor,
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 4 : 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 22 : 26,
              fontWeight: FontWeight.w800,
              color: p.ink,
              height: 1.05,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: p.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class AdminV2PageHeader extends StatelessWidget {
  const AdminV2PageHeader({
    super.key,
    required this.breadcrumb,
    required this.title,
    required this.subtitle,
    required this.dateLabel,
    required this.subDateLabel,
  });

  final String breadcrumb;
  final String title;
  final String subtitle;
  final String dateLabel;
  final String subDateLabel;

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 600;
        final heading = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              breadcrumb,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
                color: p.teal,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              title,
              style: TextStyle(
                fontSize: narrow ? 22 : 28,
                fontWeight: FontWeight.w800,
                color: p.ink,
                letterSpacing: -0.5,
                height: 1.12,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 13,
                color: p.inkSecondary,
                height: 1.35,
              ),
            ),
          ],
        );

        final dateChip = Column(
          crossAxisAlignment:
              narrow ? CrossAxisAlignment.start : CrossAxisAlignment.end,
          children: [
            AdminV2Pill(
              label: dateLabel,
              background: p.cardBg,
              foreground: p.ink,
              borderColor: p.border,
              fontSize: 11.5,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
            const SizedBox(height: 4),
            Text(
              subDateLabel,
              style: TextStyle(fontSize: 11, color: p.inkMuted),
            ),
          ],
        );

        if (narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading,
              const SizedBox(height: 8),
              dateChip,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: heading),
            const SizedBox(width: 16),
            dateChip,
          ],
        );
      },
    );
  }
}

String formatAdminDateBadge(DateTime dt, {required bool zh}) {
  const enDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const enMonths = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  const zhDays = ['週一', '週二', '週三', '週四', '週五', '週六', '週日'];
  if (zh) {
    return '${dt.month}月${dt.day}日・${zhDays[dt.weekday - 1]}';
  }
  return '${enDays[dt.weekday - 1]} · ${dt.day} ${enMonths[dt.month - 1]}';
}

String formatAdminMonthYear(DateTime dt, {required bool zh}) {
  const enMonths = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  if (zh) return '${dt.year}年${dt.month}月';
  return '${enMonths[dt.month - 1]} ${dt.year}';
}
