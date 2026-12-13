import 'package:flutter/material.dart';
import 'package:gradeflow/os/os_palette.dart';

/// Shared visual building blocks for the Equipment Centre booking, custody,
/// and administrator panels. Safe to use standalone without Provider ancestors.
IconData equipmentCategoryIcon(String categoryId) {
  final id = categoryId.toLowerCase();
  if (id.contains('ipad') || id.contains('tablet')) {
    return Icons.tablet_mac_rounded;
  }
  if (id.contains('laptop') || id.contains('mac') || id.contains('chrome')) {
    return Icons.laptop_mac_rounded;
  }
  if (id.contains('pencil') || id.contains('pen') || id.contains('art')) {
    return Icons.edit_rounded;
  }
  if (id.contains('camera') || id.contains('photo') || id.contains('video')) {
    return Icons.photo_camera_outlined;
  }
  if (id.contains('audio') || id.contains('mic') || id.contains('head')) {
    return Icons.headphones_outlined;
  }
  return Icons.inventory_2_outlined;
}

Widget equipmentCard({
  required bool dark,
  required Widget child,
  EdgeInsetsGeometry padding = const EdgeInsets.all(16),
  Color? borderColor,
  Color? backgroundColor,
  Gradient? gradient,
  double radius = OSRadius.lg,
}) =>
    Container(
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? (backgroundColor ?? OSColors.surface(dark)) : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? OSColors.border(dark)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.22 : 0.05),
            blurRadius: dark ? 14 : 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );

Widget equipmentStatusPill(
  String label,
  Color color, {
  required bool dark,
  IconData? icon,
}) =>
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.18 : 0.12),
        borderRadius: BorderRadius.circular(OSRadius.pill),
        border: Border.all(color: color.withValues(alpha: dark ? 0.48 : 0.36)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: dark ? color : Color.lerp(color, Colors.black, 0.28),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

Widget equipmentMetricTile({
  required String label,
  required IconData icon,
  required Color accent,
  required bool dark,
  bool highlight = false,
}) =>
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: highlight
            ? accent.withValues(alpha: dark ? 0.16 : 0.10)
            : OSColors.panelSurface(dark),
        borderRadius: BorderRadius.circular(OSRadius.md),
        border: Border.all(
          color: highlight
              ? accent.withValues(alpha: 0.6)
              : OSColors.border(dark),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: dark ? 0.22 : 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: accent),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: OSColors.text(dark),
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

Widget equipmentSectionHeader({
  required String title,
  String? subtitle,
  required IconData icon,
  required Color accent,
  required bool dark,
  Widget? trailing,
}) =>
    Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: dark ? 0.20 : 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
          ),
          child: Icon(icon, size: 18, color: accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: OSColors.text(dark),
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle,
                  style: TextStyle(
                    color: OSColors.textSecondary(dark),
                    fontSize: 12.5,
                  ),
                ),
            ],
          ),
        ),
        if (trailing != null) trailing,
      ],
    );

Widget equipmentWorkflowStrip({
  required int activeStep,
  required bool dark,
}) {
  const steps = [
    (1, 'Book by timetable', Icons.calendar_today_rounded),
    (2, 'Collect at cart', Icons.qr_code_scanner_rounded),
    (3, 'Assign in class', Icons.school_outlined),
    (4, 'Scan back to slot', Icons.assignment_turned_in_outlined),
  ];

  return equipmentCard(
    dark: dark,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    backgroundColor: OSColors.panelSurface(dark),
    radius: OSRadius.md,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (var i = 0; i < steps.length; i++)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: i == activeStep
                      ? OSColors.cyan.withValues(alpha: dark ? 0.20 : 0.14)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(OSRadius.pill),
                  border: Border.all(
                    color: i == activeStep
                        ? OSColors.cyan.withValues(alpha: 0.65)
                        : OSColors.border(dark),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      steps[i].$3,
                      size: 14,
                      color: i == activeStep
                          ? OSColors.cyan
                          : OSColors.textSecondary(dark),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${steps[i].$1}. ${steps[i].$2}',
                      style: TextStyle(
                        color: i == activeStep
                            ? OSColors.text(dark)
                            : OSColors.textSecondary(dark),
                        fontSize: 12,
                        fontWeight:
                            i == activeStep ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Pupil assignment is optional in class and never required at pickup or return.',
          style: TextStyle(
            color: OSColors.textSecondary(dark),
            fontSize: 11.5,
          ),
        ),
      ],
    ),
  );
}
