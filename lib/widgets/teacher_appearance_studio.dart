import 'dart:async';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_idle_screen.dart';
import 'package:gradeflow/widgets/teacher_colour_selector.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';

/// Unified Settings > Appearance, Custom Backgrounds & Screensaver entry point.
Future<void> showTeacherAppearanceStudio(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => const _AppearanceSheet(),
  );
}

class TeacherSettingsAppearancePanel extends StatefulWidget {
  const TeacherSettingsAppearancePanel({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<TeacherSettingsAppearancePanel> createState() =>
      _TeacherSettingsAppearancePanelState();
}

class _AppearanceSheet extends StatelessWidget {
  const _AppearanceSheet();

  @override
  Widget build(BuildContext context) {
    return const SafeArea(
      key: Key('teacher-account-modal-panel'),
      child: FractionallySizedBox(
        heightFactor: 0.90,
        child: TeacherSettingsAppearancePanel(),
      ),
    );
  }
}

class _TeacherSettingsAppearancePanelState
    extends State<TeacherSettingsAppearancePanel> {
  String? _uploadError;
  late TextEditingController _messageCtrl;
  String? _lastSyncedMessage;

  @override
  void initState() {
    super.initState();
    _messageCtrl = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final msg = context.read<TeacherAppearanceController>().screensaverMessage;
    if (_lastSyncedMessage != msg && _messageCtrl.text != msg) {
      _lastSyncedMessage = msg;
      _messageCtrl.text = msg;
    }
  }

  @override
  void dispose() {
    _messageCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCustomBackground(BuildContext context) async {
    final appearance = context.read<TeacherAppearanceController>();
    setState(() => _uploadError = null);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif'],
        withData: true,
      );
      final picked = result?.files.single;
      if (picked == null) return;
      final bytes = picked.bytes;
      if (bytes == null) {
        throw const FormatException('Could not read the selected image file.');
      }
      appearance.setCustomBackgroundBytes(bytes);
    } on FormatException catch (e) {
      if (mounted) setState(() => _uploadError = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _uploadError = 'Could not load that image. Try a PNG or JPG under 600 KB.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices = context.watch<TeacherAppearanceController>();
    final themeMode = context.watch<ThemeModeNotifier>();
    final os = Provider.of<GradeFlowOSController?>(context);
    final colors = Theme.of(context).colorScheme;
    final padding = widget.embedded
        ? const EdgeInsets.fromLTRB(24, 16, 24, 32)
        : const EdgeInsets.fromLTRB(22, 0, 22, 28);

    final delayValue = choices.screensaverEnabled
        ? ([1, 3, 5, 10, 15, 30].contains(choices.screensaverDelayMinutes)
            ? choices.screensaverDelayMinutes
            : 3)
        : 0;

    return ListView(
      padding: padding,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Settings · Appearance & Personalisation',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Personalise your workspace theme, custom background framing, motion, and projector-safe screensaver.',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (!widget.embedded) ...[
              const SizedBox(width: 12),
              OutlinedButton(
                key: const Key('teacher-appearance-done'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.onSurface,
                ),
                onPressed: () => Navigator.of(context).maybePop(),
                child: Text(
                  'Done',
                  style: TextStyle(color: colors.onSurface),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 18),
        Text('Live Home preview', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const _LiveWorkspacePreview(),
        const SizedBox(height: 18),
        Text('Theme', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, dimensions) {
            if (dimensions.maxWidth < 440) {
              return Wrap(spacing: 8, runSpacing: 8, children: [
                for (final mode in ThemeMode.values)
                  ChoiceChip(
                    label: Text(mode == ThemeMode.system
                        ? 'System'
                        : mode == ThemeMode.light
                            ? 'Light'
                            : 'Dark'),
                    selected: themeMode.themeMode == mode,
                    onSelected: (_) =>
                        context.read<ThemeModeNotifier>().setThemeMode(mode),
                  ),
              ]);
            }
            return SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                    value: ThemeMode.light,
                    label: Text('Light'),
                    icon: Icon(Icons.light_mode_outlined)),
                ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text('Dark'),
                    icon: Icon(Icons.dark_mode_outlined)),
                ButtonSegment(
                    value: ThemeMode.system,
                    label: Text('System'),
                    icon: Icon(Icons.settings_brightness)),
              ],
              selected: {themeMode.themeMode},
              onSelectionChanged: (values) =>
                  context.read<ThemeModeNotifier>().setThemeMode(values.first),
            );
          },
        ),
        const SizedBox(height: 20),
        Text('Curated presets — apply across your workspace',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth >= 520
              ? (constraints.maxWidth - 24) / 3
              : (constraints.maxWidth - 12) / 2;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final entry
                  in TeacherAppearanceController.allBackgrounds.entries)
                if (entry.key != 'custom' || choices.hasCustomImage)
                  SizedBox(
                    width: width,
                    child: _BackgroundChoice(
                      label: entry.value,
                      id: entry.key,
                      accent: choices.backgroundGlowColor,
                      selected: choices.background == entry.key,
                      onTap: () => context
                          .read<TeacherAppearanceController>()
                          .setBackground(entry.key),
                    ),
                  ),
            ],
          );
        }),
        const SizedBox(height: 20),
        Text('Custom background image',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('settings-upload-background-btn'),
              onPressed: () => unawaited(_pickCustomBackground(context)),
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(
                choices.hasCustomImage ? 'Replace custom photo' : 'Upload photo',
              ),
            ),
            if (choices.hasCustomImage)
              OutlinedButton.icon(
                key: const ValueKey('settings-clear-background-btn'),
                onPressed: choices.clearCustomBackground,
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Remove photo'),
              ),
          ],
        ),
        if (_uploadError != null) ...[
          const SizedBox(height: 8),
          Text(
            _uploadError!,
            style: TextStyle(color: colors.error, fontSize: 13),
          ),
        ],
        if (choices.hasCustomImage) ...[
          const SizedBox(height: 14),
          Text('Crop & position', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final pos in const [
                ('Top', 0.0, -0.75),
                ('Center', 0.0, 0.0),
                ('Bottom', 0.0, 0.75),
                ('Left', -0.75, 0.0),
                ('Right', 0.75, 0.0),
              ])
                ChoiceChip(
                  label: Text(pos.$1),
                  selected: (choices.imageAlignmentX - pos.$2).abs() < 0.2 &&
                      (choices.imageAlignmentY - pos.$3).abs() < 0.2,
                  onSelected: (_) => choices.setImageFraming(
                    alignmentX: pos.$2,
                    alignmentY: pos.$3,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text('Zoom: ${choices.imageZoom.toStringAsFixed(1)}×',
              style: Theme.of(context).textTheme.titleSmall),
          Slider(
            value: choices.imageZoom,
            min: 1.0,
            max: 1.8,
            divisions: 8,
            onChanged: (v) => choices.setImageFraming(zoom: v),
          ),
        ],
        const SizedBox(height: 18),
        Text('Background glow colour',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        const TeacherColourSelector(),
        const SizedBox(height: 14),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Advanced options'),
          subtitle: const Text(
            'Background intensity, blur, contrast overlay, reduced motion & teach visibility',
          ),
          children: [
            const SizedBox(height: 6),
            Text('Background intensity: ${(choices.intensity * 100).round()}%',
                style: Theme.of(context).textTheme.titleSmall),
            Slider(
              value: choices.intensity,
              min: 0,
              max: 1,
              divisions: 20,
              label: '${(choices.intensity * 100).round()}%',
              onChanged: choices.enabled ? choices.setIntensity : null,
            ),
            if (choices.hasCustomImage) ...[
              Text('Blur: ${choices.imageBlur.round()} px',
                  style: Theme.of(context).textTheme.titleSmall),
              Slider(
                value: choices.imageBlur,
                min: 0.0,
                max: 18.0,
                divisions: 18,
                onChanged: choices.setImageBlur,
              ),
              Text('Contrast overlay: ${(choices.overlayOpacity * 100).round()}%',
                  style: Theme.of(context).textTheme.titleSmall),
              Slider(
                value: choices.overlayOpacity,
                min: 0.0,
                max: 0.85,
                divisions: 17,
                onChanged: choices.setOverlayOpacity,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Contrast protection'),
                subtitle: const Text(
                  'Keeps score cells, cards, and headers readable over bright or busy photos.',
                ),
                value: choices.contrastProtection,
                onChanged: choices.setContrastProtection,
              ),
            ],
            SwitchListTile(
              key: const ValueKey('settings-enabled-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Show ambient backgrounds'),
              subtitle: const Text(
                  'Keeps classroom tools, score cells and controls readable'),
              value: choices.enabled,
              onChanged: choices.setEnabled,
            ),
            SwitchListTile(
              key: const ValueKey('settings-reduced-motion-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Reduced motion'),
              subtitle: const Text(
                'Stops hover glow animations and screensaver movement. Automatically active in Presenter Mode.',
              ),
              value: choices.reducedMotion,
              onChanged: choices.setReducedMotion,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show on Teaching Studio screens'),
              subtitle: const Text(
                'Optional and reduced in strength so the board and lesson controls stay clear. Always off in Presenter Mode.',
              ),
              value: choices.showInTeachMode,
              onChanged: choices.enabled ? choices.setShowInTeachMode : null,
            ),
          ],
        ),
        const Divider(height: 32),
        Text('Screensaver', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Starts automatically on Home only (default 3 minutes). Never interrupts active lessons, whiteboard, or Presenter Mode.',
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          key: const ValueKey('settings-screensaver-delay'),
          initialValue: delayValue,
          decoration: const InputDecoration(
            labelText: 'Start after inactivity on Home',
            border: OutlineInputBorder(),
          ),
          items: const [0, 1, 3, 5, 10, 15, 30]
              .map(
                (m) => DropdownMenuItem<int>(
                  value: m,
                  child: Text(m == 0 ? 'Off' : '$m minutes'),
                ),
              )
              .toList(),
          onChanged: (value) {
            if (value == null) return;
            choices.setScreensaver(
              enabled: value > 0,
              delayMinutes: value,
            );
            os?.setIdleTimeout(value);
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: const ValueKey('settings-screensaver-style'),
          initialValue: choices.screensaverStyle,
          decoration: const InputDecoration(
            labelText: 'Screensaver style',
            border: OutlineInputBorder(),
          ),
          items: TeacherAppearanceController.screensaverStyles
              .map((s) => DropdownMenuItem<String>(value: s, child: Text(s)))
              .toList(),
          onChanged: (value) {
            if (value == null) return;
            choices.setScreensaver(style: value);
          },
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('settings-upload-screensaver-btn'),
              onPressed: () async {
                final result = await FilePicker.platform.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
                  withData: true,
                );
                final bytes = result?.files.firstOrNull?.bytes;
                if (bytes == null) return;
                try {
                  choices.setScreensaverBackgroundBytes(bytes);
                  if (mounted) setState(() => _uploadError = null);
                } on FormatException catch (e) {
                  if (mounted) setState(() => _uploadError = e.message);
                }
              },
              icon: const Icon(Icons.wallpaper_outlined),
              label: Text(choices.hasCustomScreensaverImage
                  ? 'Replace screensaver photo'
                  : 'Upload screensaver photo'),
            ),
            if (choices.hasCustomScreensaverImage)
              TextButton.icon(
                key: const ValueKey('settings-clear-screensaver-btn'),
                onPressed: choices.clearScreensaverBackground,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove saver photo'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Show clock'),
          value: choices.screensaverShowClock,
          onChanged: (v) => choices.setScreensaver(showClock: v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Show date'),
          value: choices.screensaverShowDate,
          onChanged: (v) => choices.setScreensaver(showDate: v),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _messageCtrl,
          maxLength: 100,
          decoration: const InputDecoration(
            labelText: 'Projector-safe message',
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => choices.setScreensaver(message: v),
        ),
        Text(
          'Animation speed: ${choices.screensaverSpeed.toStringAsFixed(1)}×',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Slider(
          value: choices.screensaverSpeed,
          min: 0.5,
          max: 2.0,
          divisions: 6,
          onChanged: choices.reducedMotion
              ? null
              : (v) => choices.setScreensaver(speed: v),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            OutlinedButton.icon(
              onPressed: () {
                final prefs = ScreensaverPreferences(
                  style: choices.screensaverStyle,
                  clock: choices.screensaverShowClock,
                  date: choices.screensaverShowDate,
                  message: choices.screensaverMessage,
                  speed: choices.screensaverSpeed,
                );
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (routeContext) => Scaffold(
                      body: OSIdleScreen(
                        preferences: prefs,
                        onDismiss: () => Navigator.pop(routeContext),
                      ),
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.nights_stay_outlined),
              label: const Text('Preview screensaver'),
            ),
            OutlinedButton.icon(
              key: const ValueKey('settings-reset-appearance-btn'),
              onPressed: () {
                choices.reset();
                _messageCtrl.text = '';
                os?.setIdleTimeout(
                  TeacherAppearanceController.defaultScreensaverDelayMinutes,
                );
              },
              icon: const Icon(Icons.restart_alt),
              label: const Text('Restore defaults'),
            ),
          ],
        ),
        const Divider(height: 32),
        ExpansionTile(
          key: const ValueKey('workspace-surface-styles'),
          tilePadding: EdgeInsets.zero,
          title: const Text('Home and workspace surfaces'),
          subtitle: const Text('Card, toolbar, navigator and dock styles'),
          children: [
            const Text('Independent decorative styles. Wallpaper, lesson data and grading colours are unchanged.'),
            const SizedBox(height: 10),
            _surfaceStyleOptions(
              context, 'Teacher Home card', choices.homeHeroStyle,
              TeacherAppearanceController.homeHeroStyles, choices.setHomeHeroStyle,
            ),
            _surfaceStyleOptions(
              context, 'Home content cards', choices.homeCardsStyle,
              TeacherAppearanceController.workspaceSurfaceStyles,
              (v) => choices.setWorkspaceSurfaceStyles(homeCards: v),
            ),
            _surfaceStyleOptions(
              context, 'Home top toolbar', choices.homeToolbarStyle,
              TeacherAppearanceController.workspaceSurfaceStyles,
              (v) => choices.setWorkspaceSurfaceStyles(homeToolbar: v),
            ),
            _surfaceStyleOptions(
              context, 'Slide-in navigator', choices.navigatorStyle,
              TeacherAppearanceController.workspaceSurfaceStyles,
              (v) => choices.setWorkspaceSurfaceStyles(navigator: v),
            ),
            _surfaceStyleOptions(
              context, 'Floating dock', choices.dockStyle,
              TeacherAppearanceController.workspaceSurfaceStyles,
              (v) => choices.setWorkspaceSurfaceStyles(dock: v),
            ),
          ],
        ),
      ],
    );
  }
}

class _LiveWorkspacePreview extends StatelessWidget {
  const _LiveWorkspacePreview();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<TeacherAppearanceController>();
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final glow = settings.backgroundGlowColor;
    final uiAccent = theme.colorScheme.primary;
    final foreground = dark ? const Color(0xFFEDF3FF) : const Color(0xFF122136);
    final base = dark ? const Color(0xFF101827) : const Color(0xFFF4F7FC);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        height: 162,
        decoration: BoxDecoration(
          color: base,
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Stack(children: [
          if (settings.enabled &&
              settings.background == 'custom' &&
              settings.customImageBytes != null) ...[
            Positioned.fill(
              child: ClipRect(
                child: ImageFiltered(
                  enabled: settings.imageBlur > 0.25,
                  imageFilter: ui.ImageFilter.blur(
                    sigmaX: settings.imageBlur,
                    sigmaY: settings.imageBlur,
                  ),
                  child: Transform.scale(
                    scale: settings.imageZoom,
                    alignment: Alignment(
                      settings.imageAlignmentX,
                      settings.imageAlignmentY,
                    ),
                    child: Image.memory(
                      settings.customImageBytes!,
                      fit: BoxFit.cover,
                      alignment: Alignment(
                        settings.imageAlignmentX,
                        settings.imageAlignmentY,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: ColoredBox(
                color: (dark ? const Color(0xFF070D18) : Colors.white)
                    .withValues(
                  alpha: settings.contrastProtection
                      ? settings.overlayOpacity.clamp(0.18, 0.85)
                      : settings.overlayOpacity.clamp(0.0, 0.85),
                ),
              ),
            ),
          ] else if (settings.enabled && settings.background != 'minimal')
            Positioned.fill(
              child: Opacity(
                opacity: settings.intensity,
                child: CustomPaint(
                  painter: _PreviewPainter(settings.background, glow),
                ),
              ),
            ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Container(
                      width: 10, height: 10,
                      decoration: BoxDecoration(
                        color: uiAccent, borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('GradeFlow', style: TextStyle(
                      color: foreground, fontWeight: FontWeight.w800,
                    )),
                    const Spacer(),
                    Container(
                      width: 62, height: 12,
                      decoration: BoxDecoration(
                        color: uiAccent.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 18),
                  Row(children: [
                    Expanded(child: _PreviewPanel(color: foreground, accent: uiAccent)),
                    const SizedBox(width: 10),
                    Expanded(child: _PreviewPanel(color: foreground, accent: uiAccent)),
                    const SizedBox(width: 10),
                    Expanded(child: _PreviewPanel(color: foreground, accent: uiAccent)),
                  ]),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _PreviewPanel extends StatelessWidget {
  const _PreviewPanel({required this.color, required this.accent});
  final Color color;
  final Color accent;

  @override
  Widget build(BuildContext context) => Container(
    height: 76,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.83),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(width: 30, height: 5,
        decoration: BoxDecoration(color: accent,
          borderRadius: BorderRadius.circular(4))),
      const SizedBox(height: 11),
      Container(height: 5, decoration: BoxDecoration(
        color: color.withValues(alpha: 0.30),
        borderRadius: BorderRadius.circular(4))),
      const SizedBox(height: 6),
      FractionallySizedBox(widthFactor: 0.65,
        child: Container(height: 5, decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(4)))),
    ]),
  );
}

class _BackgroundChoice extends StatelessWidget {
  const _BackgroundChoice({
    required this.id, required this.label, required this.accent,
    required this.selected, required this.onTap,
  });

  final String id;
  final String label;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark ? const Color(0xFF0D172A) : const Color(0xFFF2F6FB);
    return Semantics(
      button: true,
      selected: selected,
      label: '$label background',
      child: Material(
        color: base,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 116,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outlineVariant,
                width: selected ? 2 : 1,
              ),
            ),
            child: Stack(children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: CustomPaint(painter: _PreviewPainter(id, accent)),
                ),
              ),
              Positioned(
                left: 10, right: 10, bottom: 9,
                child: Text(label,
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xFF172033),
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  )),
              ),
              if (selected)
                Positioned(right: 8, top: 8,
                  child: Icon(Icons.check_circle, color: Theme.of(context).colorScheme.primary, size: 21)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PreviewPainter extends CustomPainter {
  const _PreviewPainter(this.id, this.color);
  final String id;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color.withValues(alpha: 0.26);
    if (id == 'boxes') {
        paint.style = PaintingStyle.stroke;
        for (double x = 0; x < size.width; x += 20) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
        }
        for (double y = 0; y < size.height; y += 20) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
        }
        canvas.drawRect(const Rect.fromLTWH(60, 20, 20, 20),
          Paint()..color = color.withValues(alpha: 0.40));
    } else if (id == 'aurora') {
        canvas.drawOval(
          Rect.fromLTWH(size.width * 0.08, -20, size.width * 0.75, size.height),
          Paint()..shader = RadialGradient(colors: [
            color.withValues(alpha: 0.55),
            Colors.transparent,
          ]).createShader(Offset.zero & size),
        );
    } else if (id == 'dots') {
        for (double x = 12; x < size.width; x += 17) {
          for (double y = 9; y < size.height; y += 17) {
            canvas.drawCircle(Offset(x, y), 1.3, paint);
          }
        }
    } else if (id == 'sky') {
        canvas.drawRect(
          Offset.zero & size,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x5538BDF8), Color(0x3360A5FA), Color(0x222DD4BF)],
            ).createShader(Offset.zero & size),
        );
    } else if (id == 'meadow') {
        canvas.drawRect(
          Offset.zero & size,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x5534D399), Color(0x3310B981), Color(0x226EE7B7)],
            ).createShader(Offset.zero & size),
        );
    } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(12, 12, size.width * .52, 35), const Radius.circular(10)),
          Paint()..color = color.withValues(alpha: 0.10),
        );
    }
  }

  @override
  bool shouldRepaint(covariant _PreviewPainter oldDelegate) =>
      oldDelegate.id != id || oldDelegate.color != color;
}

Widget _surfaceStyleOptions(BuildContext context, String title, String selected,
    Map<String, String> options, ValueChanged<String> onChanged) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final entry in options.entries)
              ChoiceChip(
                key: ValueKey('surface-style-$title-${entry.key}'),
                label: Text(entry.value),
                selected: selected == entry.key,
                onSelected: (_) => onChanged(entry.key),
              ),
          ],
        ),
      ],
    ),
  );
}
