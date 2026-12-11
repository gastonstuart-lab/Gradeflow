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
import 'package:gradeflow/components/home/teacher_home_presentation.dart';

/// Unified Settings > Appearance, Custom Backgrounds & Screensaver entry point.
Future<void> showTeacherAppearanceStudio(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 1240),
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
  final _messageCtrl = TextEditingController();
  TeacherAppearanceController? _source;
  TeacherAppearanceController? _draft;
  late Map<String, dynamic> _baseline;
  String? _owner;
  late ThemeMode _mode;
  late ThemeMode _initialMode;
  String _section = 'Styles';
  String _component = 'cards';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_source == null) {
      _source = context.read<TeacherAppearanceController>();
      _startDraft();
    }
  }

  void _startDraft() {
    final source = _source!;
    _owner = source.currentUserId;
    _baseline = source.toJson();
    final previous = _draft;
    _draft = source.createDraft();
    _mode = _initialMode = context.read<ThemeModeNotifier>().themeMode;
    _messageCtrl.text = _draft!.screensaverMessage;
    _uploadError = null;
    previous?.dispose();
  }

  @override
  void dispose() {
    _messageCtrl.dispose();
    _draft?.dispose();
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
      if (!mounted || !identical(appearance, _draft)) return;
      final bytes = result?.files.single.bytes;
      if (bytes == null) return;
      appearance.setCustomBackgroundBytes(bytes);
    } on FormatException catch (e) {
      if (mounted) setState(() => _uploadError = e.message);
    } catch (_) {
      if (mounted) setState(() => _uploadError = 'Could not load the wallpaper photo.');
    }
  }

  void _apply() {
    final source = _source!;
    final before = source.effectiveScreensaverDelayMinutes;
    if (!source.applyDraft(_draft!, _baseline, _owner)) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Account changed. Reopen personalisation.')));
      return;
    }
    if (_mode != _initialMode) {
      context.read<ThemeModeNotifier>().setThemeMode(_mode);
    }
    if (before != source.effectiveScreensaverDelayMinutes) {
      context.read<GradeFlowOSController?>()
          ?.setIdleTimeout(source.effectiveScreensaverDelayMinutes);
    }
    if (widget.embedded) {
      setState(_startDraft);
    } else {
      Navigator.of(context).pop();
    }
  }

  void _cancel() {
    if (widget.embedded) {
      setState(_startDraft);
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft!;
    return ChangeNotifierProvider<TeacherAppearanceController>.value(
      value: draft,
      child: Builder(builder: (context) {
        final choices = context.watch<TeacherAppearanceController>();
        return _buildEditor(context, choices);
      }),
    );
  }

  Widget _buildEditor(BuildContext context, TeacherAppearanceController choices) {
    final colors = Theme.of(context).colorScheme;
    final delayValue = choices.screensaverEnabled
        ? ([1, 3, 5, 10, 15, 30].contains(choices.screensaverDelayMinutes)
            ? choices.screensaverDelayMinutes : 3)
        : 0;
    final controls = ListView(
      key: ValueKey('appearance-section-$_section-${_section == 'Customise' ? _component : ''}'),
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 20),
      children: [
        if (_section == 'Styles') ...[
          Text('Choose your look', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          const Text('A coordinated look for Home, the toolbar, navigator and dock. Your photos stay yours.'),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 560 ? 3 : 2;
            final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
            return Wrap(spacing: 10, runSpacing: 10, children: [
              for (final entry in TeacherAppearanceController.workspacePresets.entries)
                SizedBox(
                  width: width,
                  child: _PresetTile(
                    choices: choices,
                    preset: entry.key,
                    label: entry.value,
                    selected: choices.selectedWorkspacePreset == entry.key,
                    onTap: () {
                      choices.applyWorkspacePreset(entry.key);
                      setState(() => _mode = entry.key == 'midnight'
                          ? ThemeMode.dark : ThemeMode.light);
                    },
                  ),
                ),
            ]);
          }),
          const SizedBox(height: 12),
          const Text('Presets also select a matching light or dark display mode. You can change it in Display.'),
        ],
        if (_section == 'Wallpaper') ...[
          const Text('Wallpaper is the background behind your workspace. It is separate from your Teacher Home card photo.'),
          const SizedBox(height: 12),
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
        Text('Custom wallpaper image',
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
                choices.hasCustomImage ? 'Replace wallpaper photo' : 'Upload wallpaper photo',
              ),
            ),
            if (choices.hasCustomImage)
              OutlinedButton.icon(
                key: const ValueKey('settings-clear-background-btn'),
                onPressed: choices.clearCustomBackground,
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Remove wallpaper photo'),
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
        ],
        if (_section == 'Customise') ...[
          Text('Choose a component', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          const Text('Select a part of your Home preview, or use the list below.'),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('appearance-component-$_component'),
            initialValue: _component,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Personalise', border: OutlineInputBorder()),
            items: TeacherAppearanceController.surfaceParts.entries.map((entry) =>
                DropdownMenuItem(value: entry.key, child: Text(entry.value))).toList(),
            onChanged: (part) {
              if (part != null) setState(() => _component = part);
            },
          ),
          const SizedBox(height: 16),
          _SurfaceInspector(
            key: ValueKey('inspector-$_component'),
            choices: choices, part: _component,
            dark: _mode == ThemeMode.dark ||
                (_mode == ThemeMode.system &&
                    MediaQuery.platformBrightnessOf(context) == Brightness.dark),
          ),
          if (_component == 'hero') _HomeCardControls(choices: choices),
        ],
        if (_section == 'Display') ...[
          Text('Display mode', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final mode in ThemeMode.values)
              Semantics(
                button: true,
                label: mode == ThemeMode.system ? 'System' :
                    mode == ThemeMode.dark ? 'Dark' : 'Light',
                selected: _mode == mode,
                excludeSemantics: true,
                onTap: () => setState(() => _mode = mode),
                child: ChoiceChip(
                  label: Text(mode == ThemeMode.system ? 'System' :
                      mode == ThemeMode.dark ? 'Dark' : 'Light'),
                  selected: _mode == mode,
                  onSelected: (_) => setState(() => _mode = mode),
                ),
              ),
          ]),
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
                if (!mounted || !identical(choices, _draft) || bytes == null) return;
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
              },
              icon: const Icon(Icons.restart_alt),
              label: const Text('Restore defaults'),
            ),
          ],
        ),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 2, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Personalise your workspace',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text('Preview changes before applying them.',
              style: TextStyle(color: colors.onSurfaceVariant)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final section in const ['Styles', 'Wallpaper', 'Customise', 'Display'])
              Semantics(
                button: true,
                label: section,
                selected: _section == section,
                excludeSemantics: true,
                onTap: () => setState(() {
                  _section = section;
                  _uploadError = null;
                }),
                child: ChoiceChip(
                  key: ValueKey('appearance-tab-$section'),
                  label: Text(section),
                  selected: _section == section,
                  onSelected: (_) => setState(() {
                    _section = section;
                    _uploadError = null;
                  }),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          Expanded(child: LayoutBuilder(builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final preview = _HomeWorkspacePreview(choices: choices,
                selectedPart: _section == 'Customise' ? _component : null,
                onSelectPart: _section == 'Customise' ? (part) =>
                    setState(() => _component = part) : null,
                dark: _mode == ThemeMode.dark ||
                    (_mode == ThemeMode.system &&
                        MediaQuery.platformBrightnessOf(context) == Brightness.dark));
            if (wide) {
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 5, child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Live Home preview', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Flexible(child: preview),
                    const SizedBox(height: 8),
                    Text(_section == 'Customise'
                        ? 'Click a panel to edit it · sample class information'
                        : 'Sample class and calendar information · your selected colours and photos'),
                  ],
                )),
                const SizedBox(width: 22),
                Expanded(flex: 5, child: controls),
              ]);
            }
            final previewHeight = (constraints.maxHeight * .38).clamp(64.0, 172.0).toDouble();
            return Column(children: [
              SizedBox(height: previewHeight, child: preview),
              const SizedBox(height: 8),
              Expanded(child: controls),
            ]);
          })),
          const Divider(height: 12),
          Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 4, children: [
            TextButton(
              key: const ValueKey('appearance-reset-style'),
              onPressed: choices.resetWorkspaceStyles,
              child: const Text('Reset style'),
            ),
            OutlinedButton(
              key: const ValueKey('appearance-cancel'),
              onPressed: _cancel,
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('teacher-appearance-done'),
              onPressed: _apply,
              style: FilledButton.styleFrom(
                foregroundColor: colors.onPrimary, backgroundColor: colors.primary),
              child: Text('Apply', style: TextStyle(color: colors.onPrimary)),
            ),
          ]),
        ],
      ),
    );
  }
}

/// A separate, draft-only card editor used by Theme on Teacher Home.
Future<void> showTeacherHomeCardAppearance(BuildContext context) async {
  final source = context.read<TeacherAppearanceController?>();
  if (source == null) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 620),
    useSafeArea: true,
    builder: (context) => FractionallySizedBox(
      heightFactor: .78,
      child: _HomeCardEditor(source: source),
    ),
  );
}

class _HomeCardEditor extends StatefulWidget {
  const _HomeCardEditor({required this.source});
  final TeacherAppearanceController source;
  @override
  State<_HomeCardEditor> createState() => _HomeCardEditorState();
}

class _HomeCardEditorState extends State<_HomeCardEditor> {
  late final String? _owner;
  late final Map<String, dynamic> _baseline;
  late final TeacherAppearanceController _draft;

  @override
  void initState() {
    super.initState();
    _owner = widget.source.currentUserId;
    _baseline = widget.source.toJson();
    _draft = widget.source.createDraft();
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _draft,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Teacher Home card', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          const Text('Only this class information card will change.'),
          const SizedBox(height: 12),
          SizedBox(height: 122, child: _HeroPreview(choices: _draft)),
          const SizedBox(height: 12),
          Expanded(child: SingleChildScrollView(child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _SurfaceInspector(choices: _draft, part: 'hero',
                  dark: Theme.of(context).brightness == Brightness.dark),
              _HomeCardControls(choices: _draft),
            ],
          ))),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            const SizedBox(width: 8),
            FilledButton(onPressed: () {
              if (widget.source.applyDraft(_draft, _baseline, _owner)) {
                Navigator.pop(context);
              }
            }, child: const Text('Apply')),
          ]),
        ]),
      ),
    );
  }
}

class _HomeCardControls extends StatefulWidget {
  const _HomeCardControls({required this.choices});
  final TeacherAppearanceController choices;
  @override
  State<_HomeCardControls> createState() => _HomeCardControlsState();
}

class _HomeCardControlsState extends State<_HomeCardControls> {
  String? _error;
  Future<void> _upload() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif'],
        withData: true,
      );
      if (!mounted) return;
      final bytes = result?.files.single.bytes;
      if (bytes == null) return;
      widget.choices.setHomeHeroImageBytes(bytes);
      setState(() => _error = null);
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not read the card photo.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices = widget.choices;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 10),
      const Divider(height: 24),
      Text('Card background image', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          key: const ValueKey('settings-upload-home-card-btn'),
          onPressed: _upload,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(choices.hasHomeHeroImage ? 'Replace card photo' : 'Upload card photo'),
        ),
        if (choices.hasHomeHeroImage && choices.homeHeroStyle != 'custom')
          TextButton(onPressed: () => choices.setHomeHeroStyle('custom'),
              child: const Text('Use saved card photo')),
        TextButton(onPressed: () => choices.resetSurface('hero'),
            child: const Text('Match workspace wallpaper')),
        if (choices.hasHomeHeroImage)
          TextButton.icon(onPressed: choices.clearHomeHeroImage,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Remove card photo')),
      ]),
      const Text('Card photos are independent of wallpaper. PNG, JPEG, GIF or WebP · up to 600 KB.'),
      if (_error != null)
        Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ]);
  }
}

class _SurfaceInspector extends StatelessWidget {
  const _SurfaceInspector({super.key, required this.choices, required this.part, required this.dark});
  final TeacherAppearanceController choices;
  final String part;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final style = choices.styleFor(part);
    final finish = choices.surfaceFinish(part);
    final tint = choices.surfaceTint(part);
    final isHero = part == 'hero';
    final base = dark ? const Color(0xff0d1d2c) : const Color(0xffeef4f8);
    final selectedColor = tint ?? (isHero
        ? TeacherAppearanceController.heroGradient(style).first.withValues(alpha: 1)
        : TeacherAppearanceController.styledSurface(base, style, dark: dark).withValues(alpha: 1));
    final colors = Theme.of(context).colorScheme;
    final shown = isHero ? choices.renderedHeroGradient(style).first :
        TeacherAppearanceController.surfaceFill(choices, part, base, style, dark: dark);
    final palette = <Color>[
      const Color(0xffffffff), const Color(0xffdceef8),
      const Color(0xffffe3bc), const Color(0xffc5e1cc),
      const Color(0xff98aec4), const Color(0xff275c84),
      const Color(0xff152b41), const Color(0xff5c3c73),
      const Color(0xff086567), const Color(0xffc95d69),
    ];
    final currentOpacity = choices.surfaceOpacity(part, dark: dark);
    final currentBlur = choices.surfaceBlur(part);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(TeacherAppearanceController.surfaceParts[part]!,
          style: Theme.of(context).textTheme.titleMedium)),
        TextButton(onPressed: () => choices.resetSurface(part),
            child: const Text('Reset component')),
      ]),
      Text('Finish', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final item in const [('solid','Solid'), ('glass','Frosted'), ('clear','Clear')])
          ChoiceChip(
            key: ValueKey('inspector-finish-$part-${item.$1}'),
            label: Text(item.$2),
            selected: finish == item.$1,
            onSelected: (_) => choices.setSurfaceFinish(part, item.$1),
          ),
      ]),
      const SizedBox(height: 18),
      Text('Colour', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 8),
      Wrap(spacing: 9, runSpacing: 9, children: [
        for (final color in palette)
          Semantics(button: true, selected: tint == color,
            label: '${TeacherAppearanceController.surfaceParts[part]} colour ${TeacherAppearanceController.toHex(color)}${tint == color ? ' selected' : ''}',
            excludeSemantics: true, onTap: () => choices.setSurfaceTint(part, color),
            child: Material(
              color: color,
              shape: CircleBorder(side: BorderSide(
                  color: tint == color ? colors.primary : colors.outlineVariant,
                  width: tint == color ? 3 : 1)),
              child: InkWell(
                key: ValueKey('inspector-colour-$part-${TeacherAppearanceController.toHex(color)}'),
                customBorder: const CircleBorder(),
                onTap: () => choices.setSurfaceTint(part, color),
                child: SizedBox(width: 42, height: 42,
                  child: tint == color ? Icon(Icons.check,
                    color: color.computeLuminance() > .45 ? Colors.black : Colors.white) : null),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        Container(width: 40, height: 40, decoration: BoxDecoration(
            color: shown, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.outlineVariant))),
        const SizedBox(width: 10),
        Expanded(child: Text(TeacherAppearanceController.toHex(selectedColor))),
        OutlinedButton.icon(
          key: ValueKey('inspector-custom-colour-$part'),
          onPressed: () => showTeacherCustomColourPicker(context,
              initialColour: selectedColor,
              onPicked: (color) => choices.setSurfaceTint(part, color)),
          icon: const Icon(Icons.colorize_outlined, size: 18),
          label: const Text('Custom colour'),
        ),
      ]),
      const SizedBox(height: 4),
      const Text('Readability protection may adjust the tint. Teaching controls and grading colours stay unchanged.'),
      if (finish != 'solid' && finish != 'photo') ...[
        const SizedBox(height: 16),
        Text('Opacity · ${(currentOpacity * 100).round()}%', style: Theme.of(context).textTheme.titleSmall),
        Slider(key: ValueKey('inspector-opacity-$part'),
            value: currentOpacity, min: .75, max: 1, divisions: 25,
            onChanged: (v) => choices.setSurfaceOpacity(part, v)),
      ],
      if (finish == 'glass') ...[
        Text('Glass blur · ${currentBlur.round()}', style: Theme.of(context).textTheme.titleSmall),
        Slider(key: ValueKey('inspector-blur-$part'),
            value: currentBlur.clamp(0, 24), min: 0, max: 24, divisions: 24,
            onChanged: (v) => choices.setSurfaceBlur(part, v)),
      ],
    ]);
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({required this.choices, required this.preset,
    required this.label, required this.selected, required this.onTap});
  final TeacherAppearanceController choices;
  final String preset;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    return Semantics(button: true, selected: selected, label: label,
      excludeSemantics: true, onTap: onTap,
      child: Material(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? color.primary : color.outlineVariant,
              width: selected ? 2 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('appearance-preset-$preset'),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(7),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(height: 84, child: _HomeWorkspacePreview(
                choices: choices, dark: preset == 'midnight', preset: preset)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
                if (selected) Icon(Icons.check_circle, size: 17, color: color.primary),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Fictional data in the actual Home arrangement. Uses the same colour and
/// finish functions as the production Home surfaces, not a saved screenshot.
class _HomeWorkspacePreview extends StatelessWidget {
  const _HomeWorkspacePreview({required this.choices, required this.dark, this.preset,
    this.selectedPart, this.onSelectPart});
  final TeacherAppearanceController choices;
  final bool dark;
  final String? preset;
  final String? selectedPart;
  final ValueChanged<String>? onSelectPart;

  @override
  Widget build(BuildContext context) {
    final selected = preset;
    final hero = selected == null ? choices.homeHeroStyle :
        TeacherAppearanceController.presetHero(selected);
    String finish(String saved) => selected == null ? saved :
        TeacherAppearanceController.presetSurface(selected);
    final ink = dark ? const Color(0xffeef6ff) : const Color(0xff133c67);
    final base = dark ? const Color(0xff0d1d2c) : Colors.white.withValues(alpha: .9);
    Color fill(String part, String style) => TeacherAppearanceController.surfaceFill(
        selected == null ? choices : null, part, base, style, dark: dark);
    Widget hit(String part, Widget child, {double radius = 10}) {
      if (onSelectPart == null) return child;
      return Semantics(
        key: ValueKey('appearance-preview-$part'),
        button: true,
        label: 'Edit ${TeacherAppearanceController.surfaceParts[part]}',
        selected: selectedPart == part,
        excludeSemantics: true,
        onTap: () => onSelectPart!(part),
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelectPart!(part),
        child: Stack(fit: StackFit.expand, children: [
          child,
          if (selectedPart == part)
            IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: const Color(0xff20b9af), width: 3)))),
        ]),
      ));
    }
    Widget panel(String style, String label, String details, {double radius = 14}) {
      final child = Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: fill('cards', style),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white.withValues(alpha: .26)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: ink, fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          Expanded(child: Text(details, style: TextStyle(color: ink, height: 1.45, fontSize: 12),
            overflow: TextOverflow.fade)),
        ]),
      );
      return hit('cards', selected == null
          ? homeGlassSurface(style, BorderRadius.circular(radius), child,
              blur: choices.surfaceBlur('cards')) : child, radius: radius);
    }
    final card = finish(choices.homeCardsStyle);
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(width: 640, height: 400,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(children: [
            Positioned.fill(child: ColoredBox(
              color: dark ? const Color(0xff152a42) : const Color(0xffb4d3e7),
              child: choices.enabled && choices.background == 'custom' && choices.customImageBytes != null
                ? ImageFiltered(
                    enabled: choices.imageBlur > .25,
                    imageFilter: ui.ImageFilter.blur(sigmaX: choices.imageBlur, sigmaY: choices.imageBlur),
                    child: Transform.scale(scale: choices.imageZoom,
                      child: Image.memory(choices.customImageBytes!, fit: BoxFit.cover,
                        alignment: Alignment(choices.imageAlignmentX, choices.imageAlignmentY))),
                  )
                : choices.enabled && choices.background != 'minimal'
                    ? Opacity(opacity: choices.intensity,
                        child: CustomPaint(painter: _PreviewPainter(choices.background, choices.backgroundGlowColor)))
                    : const SizedBox.expand(),
            )),
            if (choices.enabled && choices.background == 'custom')
              Positioned.fill(child: ColoredBox(color: (dark ? Colors.black : Colors.white)
                .withValues(alpha: choices.contrastProtection
                  ? choices.overlayOpacity.clamp(.18, .85) : choices.overlayOpacity))),
            Positioned(left: 0, right: 0, top: 0, height: 38,
              child: hit('toolbar', Container(
                color: fill('toolbar', finish(choices.homeToolbarStyle)),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  Icon(Icons.layers, color: ink, size: 20),
                  const SizedBox(width: 6),
                  Text('InstructOS', style: TextStyle(color: ink, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  Icon(Icons.notifications_none, color: ink, size: 17),
                  const SizedBox(width: 10),
                  Text('All Apps    Teacher', style: TextStyle(color: ink, fontSize: 12)),
                ]),
              ))),
            Positioned(left: 7, top: 52, bottom: 40, width: 34,
              child: hit('navigator', DecoratedBox(
                decoration: BoxDecoration(color: fill('navigator', finish(choices.navigatorStyle)),
                  borderRadius: BorderRadius.circular(8)),
                child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  for (final icon in const [Icons.home_outlined, Icons.calendar_today_outlined,
                    Icons.grid_view_rounded, Icons.people_outline, Icons.settings_outlined])
                    Icon(icon, color: ink, size: 18),
                ]),
              ), radius: 8)),
            Positioned(left: 50, top: 48, child: Text('Welcome, Teacher.',
              style: TextStyle(color: ink, fontSize: 18, fontWeight: FontWeight.bold))),
            Positioned(left: 50, top: 76, width: 338, height: 118,
              child: hit('hero', _HeroPreview(choices: choices, style: hero,
                  thumbnail: selected != null), radius: 14)),
            Positioned(left: 396, top: 76, right: 10, height: 156,
              child: panel(card, 'School calendar', 'December\nM    T    W    T    F    S    S\n 1    2     3    4    5    6    7\n 8    9   10  11  12  13  14\n15  16  17  18  19  20  21')),
            Positioned(left: 50, top: 202, width: 338, height: 76,
              child: panel(card, 'Your classes', 'Science      English      PA     ›')),
            Positioned(left: 50, top: 286, width: 338, height: 72,
              child: panel(card, 'Within reach', 'Grades       Google       Students       News')),
            Positioned(left: 396, top: 240, right: 10, height: 118,
              child: panel(card, 'Your week', '11  Club time\n12  School event\n18  Club time')),
            Positioned(left: 242, right: 242, bottom: 8, height: 30,
              child: hit('dock', DecoratedBox(
                decoration: BoxDecoration(
                  color: fill('dock', finish(choices.dockStyle)),
                  borderRadius: BorderRadius.circular(16)),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  for (final icon in const [Icons.home_outlined, Icons.calendar_today_outlined,
                    Icons.grid_view_rounded, Icons.settings_outlined])
                    Icon(icon, color: ink, size: 17),
                ]),
              ), radius: 16)),
          ]),
        ),
      ),
    );
  }
}

class _HeroPreview extends StatelessWidget {
  const _HeroPreview({required this.choices, this.style, this.thumbnail = false});
  final TeacherAppearanceController choices;
  final String? style;
  final bool thumbnail;
  @override
  Widget build(BuildContext context) {
    final selected = style ?? choices.homeHeroStyle;
    final image = selected == 'custom' ? choices.homeHeroImageBytes :
        selected == 'original' && choices.background == 'custom' ? choices.customImageBytes : null;
    final panel = Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: thumbnail
            ? TeacherAppearanceController.heroGradient(selected == 'original' ? choices.background : selected)
            : choices.renderedHeroGradient(selected == 'original' ? choices.background : selected)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: .24))),
      child: Stack(children: [
        if (image != null) ...[
          Positioned.fill(child: Image.memory(image, fit: BoxFit.cover)),
          const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xb80b2438), Color(0x7a0b2438), Color(0x420b2438)])))),
        ],
        Positioned.fill(child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('TEACHER HOME', maxLines: 1,
                    style: TextStyle(color: Colors.white70, fontSize: 11)),
                SizedBox(height: 3),
                Text('Teaching now · 34 min remaining', maxLines: 1,
                    style: TextStyle(color: Colors.white, fontSize: 12)),
                SizedBox(height: 6),
                Text('Science · Sample class', maxLines: 1,
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
                Text('18 students', maxLines: 1,
                    style: TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            ),
          ),
        )),
      ]),
    );
    return thumbnail ? panel : homeGlassSurface(selected, BorderRadius.circular(14), panel,
        blur: choices.surfaceBlur('hero'));
  }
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
      excludeSemantics: true,
      onTap: onTap,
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
