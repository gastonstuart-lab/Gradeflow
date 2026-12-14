import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:gradeflow/theme.dart' show appFontFamily;
import 'package:gradeflow/os/activities/activity_session.dart';
import 'package:gradeflow/os/activities/race_motion.dart';
import 'package:gradeflow/os/activities/activity_catalog.dart';
import 'package:gradeflow/os/activities/activity_artwork.dart';
import 'package:gradeflow/os/activities/activity_view_state.dart';
import 'package:gradeflow/os/activities/presentation_audio.dart';
import 'package:gradeflow/os/activities/presentation_result.dart';
import 'package:gradeflow/os/activities/activity_library_dialog.dart';
import 'package:gradeflow/os/activities/quiz_arena.dart';
import 'package:gradeflow/os/activities/team_identity.dart';
import 'package:gradeflow/os/activities/team_identity_dialog.dart';
import 'package:gradeflow/os/activities/team_badge.dart';
import 'package:gradeflow/os/activities/competition_leaderboard.dart';
import 'package:gradeflow/os/activities/presentation_stage.dart';

const _darkAccent = Color(0xff56d9e9);
const _darkBg = Color(0xff0a1422);

/// Projector-safe activities. Only names or seat numbers are shown.
class ActivitiesCentre extends StatefulWidget {
  const ActivitiesCentre({
    super.key,
    required this.session,
    this.workspaceWallpaper = false,
  });

  final ActivitySession session;
  final bool workspaceWallpaper;

  @override
  State<ActivitiesCentre> createState() => _ActivitiesCentreState();
}

class _ActivitiesCentreState extends State<ActivitiesCentre>
    with SingleTickerProviderStateMixin {
  ActivityKind _activity = ActivityKind.hub;
  final _stage = PresentationStageController();
  bool get _project => _stage.visible;
  final _audio = PresentationAudio();
  final _workspaceScroll = ScrollController();
  final _stageScroll = ScrollController();
  ActivityRaceTheme _raceTheme = ActivityRaceTheme.ducks;
  bool _arenaView = true;
  bool _busy = false;
  bool _byCount = false;
  int _size = 4;
  int _seconds = 10;
  static const _countdownSeconds = 3;
  String? _winner;
  List<String> _entrants = [];
  double _rotation = 0;
  double _fromAngle = 0;
  double _toAngle = 0;
  late final AnimationController _animation;
  final _random = math.Random();
  final _revealed = <int>{};
  int? _die;
  int _dieRollCount = 0;
  String? _coin;
  int _coinFlipCount = 0;
  bool _teamRace = false;
  List<double> _raceOffsets = [];
  final Map<ActivityRaceTheme, ui.Image> _raceBackdrops = {};

  static const _challenges = [
    'Describe something in three sentences.',
    'Ask your partner an interesting question.',
    'Explain one thing you learned today.',
    'Name five words connected to the lesson.',
    'Act out a word without speaking.',
    'Make a sentence using a new word.',
  ];

  ActivitySession get s => widget.session;

  bool get _dark => switch (s.appearance) {
        ActivityAppearance.followApp =>
          Theme.of(context).brightness == Brightness.dark,
        ActivityAppearance.light => false,
        ActivityAppearance.dark => true,
      };

  Color get _ink => _dark ? const Color(0xfff4f7fc) : const Color(0xff142b44);
  Color get _muted => _dark ? const Color(0xffa9bed1) : const Color(0xff465e75);
  Color get _accent => _dark ? _darkAccent : const Color(0xff086e85);
  Color get _panel => _dark ? const Color(0xff132438) : Colors.white;
  Color get _bg => _dark ? _darkBg : const Color(0xffedf3f8);
  Color get _outline =>
      _dark ? const Color(0xff476279) : const Color(0xff8ea5b8);
  Color get _border =>
      _dark ? const Color(0x387aa3c7) : const Color(0xffcbd9e5);

  ThemeData get _theme => ThemeData(
        brightness: _dark ? Brightness.dark : Brightness.light,
        useMaterial3: true,
        fontFamily: appFontFamily,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _accent,
          brightness: _dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: _accent,
          onPrimary: _dark ? _darkBg : Colors.white,
          surface: _panel,
          onSurface: _ink,
          outline: _outline,
        ),
      );

  String get _appearanceLabel => switch (s.appearance) {
        ActivityAppearance.followApp => 'Follow app',
        ActivityAppearance.light => 'Light',
        ActivityAppearance.dark => 'Dark',
      };

  String get _appearanceShortLabel => switch (s.appearance) {
        ActivityAppearance.followApp => 'Auto',
        ActivityAppearance.light => 'Light',
        ActivityAppearance.dark => 'Dark',
      };

  @override
  void initState() {
    super.initState();
    final saved = s.viewState;
    _activity = saved.activity;
    _raceTheme = saved.raceTheme;
    _arenaView = saved.arenaView;
    _byCount = saved.byCount;
    _size = saved.size;
    _seconds = saved.seconds;
    _teamRace = saved.teamRace;
    _revealed.addAll(saved.revealed);
    _die = saved.die;
    _coin = saved.coin;
    _winner = saved.winner;
    _entrants = List.of(saved.entrants);
    _raceOffsets = List.of(saved.raceOffsets);
    _rotation = _fromAngle = _toAngle = saved.rotation;
    _animation = AnimationController(vsync: this, value: _winner == null ? 0 : 1);
    _animation.addListener(() {
      if (!mounted) return;
      setState(() {
        _rotation = _fromAngle +
            (_toAngle - _fromAngle) *
                Curves.easeOutCubic.transform(_animation.value);
      });
      _playFrameCue();
    });
    _animation.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        if (_winner != null) {
          if (_customWheel) {
            s.recordCustomPick(_winner!);
          } else if (!(_activity == ActivityKind.race && _teamRace)) {
            s.recordPick(_winner!);
          }
        }
        setState(() => _busy = false);
        if (s.soundEnabled) _audio.finish();
      }
    });
    unawaited(_loadRaceBackdrops());
  }

  Future<void> _loadRaceBackdrops() async {
    for (final theme in ActivityRaceTheme.values) {
      try {
        final data = await rootBundle.load(activityRaceBackdropAsset(theme));
        final codec =
            await ui.instantiateImageCodec(data.buffer.asUint8List());
        final frame = await codec.getNextFrame();
        codec.dispose();
        if (!mounted) {
          frame.image.dispose();
          return;
        }
        setState(() => _raceBackdrops[theme] = frame.image);
      } catch (_) {
        // Headless widget tests without asset bundle fall back to CustomPainter.
      }
    }
  }

  @override
  void dispose() {
    // Leaving a tool cancels any unfinished selection; a random result is
    // committed only by the existing completion callback. Completed results,
    // settings and revealed challenges survive a round trip to another tool.
    s.viewState = ActivityViewState(
      activity: _activity,
      raceTheme: _raceTheme,
      arenaView: _arenaView,
      byCount: _byCount,
      size: _size,
      seconds: _seconds,
      teamRace: _teamRace,
      revealed: Set.unmodifiable(_revealed),
      die: _die,
      coin: _coin,
      winner: _busy ? null : _winner,
      entrants: _busy ? const [] : List.unmodifiable(_entrants),
      raceOffsets: _busy ? const [] : List.unmodifiable(_raceOffsets),
      rotation: _busy ? 0 : _rotation,
    );
    for (final img in _raceBackdrops.values) {
      img.dispose();
    }
    _raceBackdrops.clear();
    _stage.dispose();
    _animation.dispose();
    _audio.dispose();
    _workspaceScroll.dispose();
    _stageScroll.dispose();
    super.dispose();
  }

  void _toggleSound() {
    final enabled = !s.soundEnabled;
    _audio.setVolume(s.soundVolume);
    _audio.setEnabled(enabled);
    s.setSoundEnabled(enabled);
  }

  Future<void> _volumeDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => Theme(
        data: _theme,
        child: AlertDialog(
          title: const Text('Classroom sound'),
          content: ListenableBuilder(
            listenable: s,
            builder: (_, __) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Volume: ${(s.soundVolume * 100).round()}%'),
                Slider(
                  value: s.soundVolume,
                  divisions: 10,
                  label: '${(s.soundVolume * 100).round()}%',
                  onChanged: (v) {
                    s.setSoundVolume(v);
                    _audio.setVolume(v);
                  },
                ),
                TextButton.icon(
                  onPressed: () => _audio.previewFromGesture(
                    enabled: s.soundEnabled,
                    volume: s.soundVolume,
                  ),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Test sound'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  void _playFrameCue() {
    if (!_busy || !s.soundEnabled) return;
    if (_activity == ActivityKind.race) {
      _audio.countdownFrame(_raceCountdown);
    } else if (_activity == ActivityKind.wheel) {
      _audio.wheelFrame(
        angle: _rotation,
        entrants: _entrants.length,
        elapsed: _animation.value * 4,
      );
    }
  }

  void _enterStage() => setState(_stage.enter);

  void _leaveStage() => setState(_stage.leave);

  void _cancelSelection() {
    if (!_busy) return;
    _animation.stop();
    setState(() {
      _busy = false;
      _winner = null;
      _entrants = [];
      _rotation = 0;
    });
  }

  double get _raceProgress => _winner == null
      ? 0
      : ((_animation.value * (_seconds + _countdownSeconds) -
                  _countdownSeconds) /
              _seconds)
          .clamp(0.0, 1.0)
          .toDouble();

  int get _raceCountdown => math.max(
        0,
        (_countdownSeconds - _animation.value * (_seconds + _countdownSeconds))
            .ceil(),
      );

  String get _raceTitle => switch (_raceTheme) {
        ActivityRaceTheme.ducks => 'Duck derby',
        ActivityRaceTheme.cars => 'Grand prix',
        ActivityRaceTheme.space => 'Space sprint',
      };

  void _open(ActivityKind activity) {
    if (_busy) return;
    if (_project) _leaveStage();
    setState(() {
      _activity = activity;
      _winner = null;
      _entrants = [];
      _rotation = 0;
      _fromAngle = 0;
      _toAngle = 0;
    });
  }

  bool get _customWheel => _activity == ActivityKind.wheel && s.customWheel;
  bool get _teamSelection => _activity == ActivityKind.race && _teamRace;

  List<String> get _selectionCandidates => _customWheel
      ? s.customCandidates
      : _teamSelection
          ? List.generate(s.teams.length, (i) => 'Team ${i + 1}')
          : s.candidates;

  String _entryLabel(String id) {
    if (_customWheel) return id;
    if (_teamSelection) {
      final index = int.tryParse(id.substring(5));
      if (index != null && index > 0 && index <= s.teams.length) {
        return s.teamName(index - 1);
      }
      return id;
    }
    return s.label(id);
  }

  int get _selectionCount =>
      _customWheel ? s.customPicked.length : s.picked.length;

  String get _selectionSummary =>
      '${_selectionCandidates.length} remaining · $_selectionCount selected${_customWheel ? '' : ' this lesson'}';

  void _clearSelectionVisual() {
    setState(() {
      _winner = null;
      _entrants = [];
      _rotation = 0;
    });
  }

  Future<void> _openLibrary({List<String> initialEntries = const []}) async {
    if (_busy || _project) return;
    final selected = await showDialog<ActivityLibrarySelection>(
      context: context,
      builder: (_) => Theme(
        data: _theme,
        child: ActivityLibraryDialog(
          library: s.library,
          initialEntries: initialEntries,
        ),
      ),
    );
    if (!mounted || selected == null) return;
    final entries = selected.content.entries;
    if (selected.target == ActivityLibraryTarget.wheel) {
      if (!s.setCustomEntries(entries.join('\n'))) return;
      s.setCustomWheel(true);
      _open(ActivityKind.wheel);
    } else {
      s.mysteryEntries = List.unmodifiable(entries);
      setState(_revealed.clear);
      _open(ActivityKind.mystery);
    }
  }

  Future<void> _editWheelEntries() async {
    var draft = s.customEntries.join('\n');
    var revision = 0;
    String? error;
    final accepted = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => Theme(
          data: _theme,
          child: AlertDialog(
            title: const Text('Custom wheel entries'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Enter 2–24 distinct items, one per line (80 characters per item). Blank lines and exact duplicates are ignored.',
                    ),
                    const SizedBox(height: 12),
                    const Text('Quick-start examples'),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final preset in const [
                          (
                            'Speaking prompts',
                            'Describe a picture\nTell a short story\nAsk a question\nGive an opinion\nExplain a word\nMake a sentence',
                          ),
                          (
                            'Lesson topics',
                            'People\nPlaces\nAnimals\nFood\nScience\nSports',
                          ),
                          (
                            'Classroom rewards',
                            'Choose the next game\nPick a team name\nChoose a song title\nChoose a speaking topic',
                          ),
                        ])
                          ActionChip(
                            label: Text(preset.$1),
                            onPressed: () => update(() {
                              draft = preset.$2;
                              revision++;
                              error = null;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: ValueKey('custom-entry-input-$revision'),
                      initialValue: draft,
                      minLines: 5,
                      maxLines: 8,
                      onChanged: (value) {
                        draft = value;
                      },
                      decoration: InputDecoration(
                        labelText: 'Wheel entries',
                        alignLabelWithHint: true,
                        hintText: 'One item per line',
                        border: const OutlineInputBorder(),
                        errorText: error,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final items = ActivitySession.parseWheelEntries(draft);
                  if (items.length < 2 ||
                      items.length > ActivitySession.maxCustomEntries ||
                      items.any(
                        (item) =>
                            item.length > ActivitySession.maxCustomEntryLength,
                      )) {
                    update(
                      () => error =
                          'Use 2–24 distinct entries, at most 80 characters each.',
                    );
                    return;
                  }
                  Navigator.pop(context, draft);
                },
                child: const Text('Save entries'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || accepted == null) return;
    if (s.setCustomEntries(accepted)) _clearSelectionVisual();
  }

  void _start() {
    if (_busy) return;
    final teamMode = _teamSelection;
    final pool = _selectionCandidates;
    if (pool.isEmpty) return;
    // Team races draw from the teams; student draws share the no-repeat pool.
    final winner = _customWheel
        ? s.chooseCustomEntry()
        : teamMode
            ? pool[_random.nextInt(pool.length)]
            : s.chooseCandidate();
    if (winner == null) return;
    final index = pool.indexOf(winner);
    final slice = 2 * math.pi / pool.length;
    // Pointer at -pi/2; segment midpoint lands exactly under it.
    final target = -math.pi / 2 - (index + 0.5) * slice;
    final positive = (target - _rotation) % (2 * math.pi);
    setState(() {
      _entrants = List.of(pool);
      _raceOffsets = List.generate(pool.length, (_) => _random.nextDouble());
      _winner = winner;
      _fromAngle = _rotation;
      _toAngle = _rotation + 6 * math.pi + positive;
      _busy = _activity != ActivityKind.draw;
    });
    _audio.begin(enabled: s.soundEnabled, volume: s.soundVolume);
    if (_busy) {
      _animation.duration = Duration(
        seconds:
            _activity == ActivityKind.race ? _seconds + _countdownSeconds : 4,
      );
      _animation.forward(from: 0);
    } else if (!teamMode) {
      s.recordPick(winner);
      if (s.soundEnabled) _audio.finish();
    }
  }

  Widget _button(
    String label,
    VoidCallback? action, {
    IconData? icon,
    bool primary = false,
    Key? key,
    String? semanticLabel,
    bool compact = false,
  }) {
    final style = compact
        ? const ButtonStyle(
            padding: WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            ),
            minimumSize: WidgetStatePropertyAll(Size(0, 30)),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          )
        : null;
    final hasLabel = label.isNotEmpty;
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: compact ? 15 : 19),
          if (hasLabel) const SizedBox(width: 5),
        ],
        if (hasLabel)
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: compact ? const TextStyle(fontSize: 12.5) : null,
            ),
          ),
      ],
    );
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      enabled: action != null,
      excludeSemantics: true,
      onTap: action,
      child: primary
          ? FilledButton(
              key: key,
              style: style,
              onPressed: action,
              child: child,
            )
          : OutlinedButton(
              key: key,
              style: style,
              onPressed: action,
              child: child,
            ),
    );
  }

  Widget _glassSurface({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(18),
    double radius = 20,
    Color? border,
    Color? color,
    Gradient? gradient,
    bool frosted = true,
  }) {
    final useBlur = frosted && widget.workspaceWallpaper && !_project;
    final fill = gradient != null
        ? null
        : color ??
            (useBlur
                ? (_dark
                    ? const Color(0xb8132438)
                    : Colors.white.withValues(alpha: 0.80))
                : _panel);
    final stroke = border ??
        (useBlur
            ? (_dark ? const Color(0x38ffffff) : const Color(0xaaffffff))
            : _border);
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: stroke),
        boxShadow: useBlur
            ? const [
                BoxShadow(
                  color: Color(0x1f050d18),
                  blurRadius: 16,
                  offset: Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: child,
    );
    if (!useBlur) return box;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: box,
      ),
    );
  }

  Widget _card(Widget child, {Color? border, Color? color, Gradient? gradient}) =>
      _glassSurface(
        child: child,
        border: border,
        color: color,
        gradient: gradient,
      );

  Widget _compactChipTheme(Widget child) => Theme(
        data: _theme.copyWith(
          visualDensity: const VisualDensity(horizontal: -2, vertical: -3),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          chipTheme: _theme.chipTheme.copyWith(
            labelPadding: const EdgeInsets.symmetric(horizontal: 6),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 0),
            labelStyle: TextStyle(
              fontFamily: appFontFamily,
              fontSize: 12.5,
              color: _ink,
            ),
          ),
        ),
        child: child,
      );

  Widget _compactDropdownPill<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?>? onChanged,
    Key? key,
    List<Widget> Function(BuildContext)? selectedItemBuilder,
  }) {
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: _dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _outline.withValues(alpha: 0.55)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          key: key,
          isDense: true,
          value: value,
          style: TextStyle(
            color: _ink,
            fontFamily: appFontFamily,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
          iconSize: 16,
          onChanged: onChanged,
          selectedItemBuilder: selectedItemBuilder,
          items: items,
        ),
      ),
    );
  }

  Widget _activityHeader({
    required String title,
    required String subtitle,
    Widget? trailing,
    List<Widget> options = const [],
  }) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 6,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 2,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: _ink,
                        fontSize: _project ? 26 : 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: _muted,
                        fontSize: _project ? 15 : 12.5,
                      ),
                    ),
                  ],
                ),
                if (trailing != null) trailing,
              ],
            ),
          ),
          if (!_project && options.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _dark
                    ? const Color(0x88132438)
                    : Colors.white.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: _compactChipTheme(
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: options,
                ),
              ),
            ),
          ],
        ],
      );

  Widget _heading(String title, String subtitle) => _activityHeader(
        title: title,
        subtitle: subtitle,
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => PresentationStage(
        controller: _stage,
        background: _bg,
        onExit: _leaveStage,
        stageBuilder: (_) => _workspace(stage: true),
        child: _project
            ? ColoredBox(
                color: _bg,
                child: Center(
                  child: _button(
                    'Return to teacher controls',
                    _leaveStage,
                    icon: Icons.fullscreen_exit,
                  ),
                ),
              )
            : _workspace(stage: false),
      ),
    );
  }

  Widget _workspace({required bool stage}) {
    final useWallpaper = !stage && widget.workspaceWallpaper;
    final bgColor = useWallpaper
        ? _bg.withValues(alpha: _dark ? 0.38 : 0.46)
        : _bg;

    return Theme(
      data: _theme,
      child: ColoredBox(
        key: const ValueKey('activities-background'),
        color: bgColor,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 700;
            final compactBar = !narrow && constraints.maxHeight < 700;
            final toolbar = Padding(
              padding: EdgeInsets.fromLTRB(
                stage ? 20 : (narrow ? 12 : 24),
                compactBar ? 3 : 4,
                stage ? 20 : (narrow ? 12 : 24),
                compactBar ? 3 : 4,
              ),
              child: _controlBar(stage: stage, narrow: narrow),
            );

            return Column(
              children: [
                toolbar,
                if (stage &&
                    !narrow &&
                    (_activity == ActivityKind.race ||
                        _activity == ActivityKind.wheel))
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: _stageGame(),
                    ),
                  )
                else
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, viewport) {
                        final controller =
                            stage ? _stageScroll : _workspaceScroll;
                        final inset = narrow ? 14.0 : stage ? 16.0 : 28.0;
                        final bottomPad = (narrow ? 28.0 : 20.0) +
                            MediaQuery.paddingOf(context).bottom;
                        return Scrollbar(
                          controller: controller,
                          thumbVisibility: !narrow,
                          child: SingleChildScrollView(
                            key: ValueKey('activity-scroll-${_activity.name}'),
                            controller: controller,
                            primary: false,
                            padding: EdgeInsets.fromLTRB(
                              inset,
                              4,
                              inset,
                              bottomPad,
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: stage ? double.infinity : 1320,
                                ),
                                child: _body(narrow, viewport.maxHeight),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _controlBar({required bool stage, required bool narrow}) {
    final leftControls = <Widget>[
      if (stage)
        _button(
          'Exit stage',
          _leaveStage,
          icon: Icons.fullscreen_exit,
          compact: true,
        )
      else if (_activity != ActivityKind.hub) ...[
        _button(
          'Activities',
          _busy ? null : () => _open(ActivityKind.hub),
          icon: Icons.arrow_back,
          compact: true,
        ),
        _button(
          'Projector view',
          _enterStage,
          icon: Icons.fullscreen,
          primary: true,
          compact: true,
        ),
      ],
      if (stage && !narrow && _activity == ActivityKind.race)
        _button(
          _arenaView ? 'Lane view' : 'Arena view',
          () => setState(() => _arenaView = !_arenaView),
          icon: _arenaView
              ? Icons.view_list_rounded
              : Icons.landscape_outlined,
          compact: true,
        ),
      if (stage && _stage.fullscreenAvailable)
        _button(
          'Browser fullscreen',
          _stage.toggleFullscreen,
          icon: Icons.open_in_full,
          compact: true,
        ),
    ];

    final rightControls = <Widget>[
      _button(
        _appearanceShortLabel,
        () => s.setAppearance(
          ActivityAppearance.values[
              (s.appearance.index + 1) % ActivityAppearance.values.length],
        ),
        icon: _dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
        key: const ValueKey('activity-appearance-toggle'),
        semanticLabel: 'Appearance: $_appearanceLabel',
        compact: true,
      ),
      if (_audio.available)
        _button(
          '',
          _toggleSound,
          icon: s.soundEnabled
              ? Icons.volume_up_outlined
              : Icons.volume_off_outlined,
          semanticLabel: s.soundEnabled ? 'Sound on' : 'Sound off',
          compact: true,
        ),
      if (_audio.available && !stage && s.soundEnabled)
        _button(
          '${(s.soundVolume * 100).round()}%',
          _volumeDialog,
          icon: Icons.tune,
          semanticLabel: 'Volume: ${(s.soundVolume * 100).round()}%',
          compact: true,
        ),
      if (!stage) ...[
        _compactDropdownPill<ActivityNames>(
          key: const ValueKey('activity-name-format'),
          value: s.names,
          onChanged: _busy
              ? null
              : (v) {
                  if (v != null) s.setNames(v);
                },
          selectedItemBuilder: (_) => const [
            Text('EN'),
            Text('中文'),
            Text('EN+中'),
            Text('#'),
          ],
          items: const [
            DropdownMenuItem(
              value: ActivityNames.english,
              child: Text('English names'),
            ),
            DropdownMenuItem(
              value: ActivityNames.chinese,
              child: Text('繁體中文'),
            ),
            DropdownMenuItem(
              value: ActivityNames.both,
              child: Text('Both names'),
            ),
            DropdownMenuItem(
              value: ActivityNames.numbers,
              child: Text('Student numbers'),
            ),
          ],
        ),
        _button(
          '${s.eligible.length}/${s.students.length}',
          _busy ? null : _participants,
          icon: Icons.people_outline,
          semanticLabel: '${s.eligible.length}/${s.students.length} participants',
          compact: true,
        ),
      ],
    ];

    final pillContent = SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        runSpacing: 5,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (leftControls.isNotEmpty)
            Wrap(
              spacing: 5,
              runSpacing: 5,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: leftControls,
            ),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: rightControls,
          ),
        ],
      ),
    );

    if (stage) return pillContent;
    return _glassSurface(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      radius: 12,
      child: pillContent,
    );
  }

  Future<void> _participants() async {
    await showDialog<void>(
      context: context,
      builder: (context) => Theme(
        data: _theme,
        child: AlertDialog(
          title: const Text('Participants for this lesson'),
          content: SizedBox(
            width: 440,
            child: ListenableBuilder(
              listenable: s,
              builder: (context, _) => ListView(
                shrinkWrap: true,
                children: [
                  const Text(
                    'Uncheck absent students. Changing participants resets teams and scores. No attendance records are changed.',
                  ),
                  for (final student in s.students)
                    CheckboxListTile(
                      value: !s.excluded.contains(student.studentId),
                      title: Text(s.label(student.studentId)),
                      onChanged: (_) {
                        s.toggleIncluded(student.studentId);
                        if (mounted) {
                          setState(() {
                            _winner = null;
                            _entrants = [];
                            _rotation = 0;
                          });
                        }
                      },
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(bool narrow, double viewportHeight) => switch (_activity) {
        ActivityKind.hub => _hub(narrow, viewportHeight),
        ActivityKind.teams || ActivityKind.pairs => _teams(narrow),
        ActivityKind.wheel ||
        ActivityKind.race ||
        ActivityKind.draw =>
          _selection(narrow, viewportHeight),
        ActivityKind.order => _order(),
        ActivityKind.scores => _scores(narrow),
        ActivityKind.mystery => _mystery(narrow),
        ActivityKind.chance => _chance(),
        ActivityKind.quiz => QuizArena(
            session: s,
            audio: _audio,
            stage: _project,
          ),
      };

  Widget _hub(bool narrow, double viewportHeight) {
    final short = !narrow && viewportHeight < 700;
    final veryShort = !narrow && viewportHeight < 610;
    final artHeight = narrow
        ? 100.0
        : veryShort
            ? 56.0
            : short
                ? 68.0
                : 88.0;
    final sectionGap = veryShort ? 7.0 : short ? 9.0 : 12.0;

    final heroBody = Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: short ? 16 : 20,
        vertical: veryShort ? 9 : short ? 11 : 15,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: widget.workspaceWallpaper
              ? const [
                  Color(0xd9122e4a),
                  Color(0xd9174d5c),
                  Color(0xd9133356),
                ]
              : const [
                  Color(0xff143350),
                  Color(0xff175361),
                  Color(0xff153960),
                ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x4d5ec7e6)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x24050e1c),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!veryShort)
                const Text(
                  'INSTRUCTOS  /  CLASSROOM LIVE',
                  style: TextStyle(
                    color: Color(0xff9bdfe9),
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                    fontSize: 10,
                  ),
                ),
              Text(
                'Activities Centre',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: narrow ? 23 : (veryShort ? 21 : 25),
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 2),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  Text(
                    '${s.eligible.length} ready to play',
                    style: const TextStyle(
                      color: Color(0xffffe291),
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    '${s.teams.length} teams · ${s.picked.length} selected',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ],
          ),
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0x335ec7e6),
              foregroundColor: Colors.white,
              side: const BorderSide(color: Color(0x555ec7e6)),
            ),
            onPressed: () => _openLibrary(),
            icon: const Icon(Icons.library_books_outlined, size: 18),
            label: const Text('Activity library'),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.workspaceWallpaper)
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: heroBody,
            ),
          )
        else
          heroBody,
        SizedBox(height: sectionGap),
        for (final category in const ['SELECT', 'ORGANISE', 'PLAY']) ...[
          Text(
            category,
            style: TextStyle(
              color: _muted,
              fontWeight: FontWeight.w800,
              fontSize: veryShort ? 11 : 12,
              letterSpacing: 1.5,
            ),
          ),
          SizedBox(height: veryShort ? 4 : 6),
          LayoutBuilder(
            builder: (context, box) {
              final tools =
                  activityCatalog.where((t) => t.$5 == category).toList();
              final columns = narrow
                  ? (box.maxWidth < 380 ? 1 : 2)
                  : (box.maxWidth >= 930 ? tools.length : 2);
              final width = (box.maxWidth - (columns - 1) * 12) / columns;
              return Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  for (final tool in tools)
                    SizedBox(
                      width: width,
                      child: _hubTile(
                        tool: tool,
                        artHeight: artHeight,
                        compact: veryShort,
                      ),
                    ),
                ],
              );
            },
          ),
          SizedBox(height: sectionGap),
        ],
      ],
    );
  }

  Widget _hubTile({
    required (ActivityKind, IconData, String, String, String) tool,
    required double artHeight,
    required bool compact,
  }) {
    final useBlur = widget.workspaceWallpaper && !_project;
    final tileFill = useBlur
        ? (_dark ? const Color(0xc4132438) : Colors.white.withValues(alpha: 0.84))
        : _panel;
    final tileBorder = useBlur
        ? (_dark ? const Color(0x38ffffff) : const Color(0xb8ffffff))
        : _border;

    final cardContent = Material(
      color: tileFill,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: ValueKey('activity-${tool.$1.name}'),
        borderRadius: BorderRadius.circular(18),
        onTap: () => _open(tool.$1),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tileBorder),
          ),
          padding: EdgeInsets.all(compact ? 7 : 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: SizedBox(
                  height: artHeight,
                  width: double.infinity,
                  child: ActivityCoverArt(activity: tool.$1),
                ),
              ),
              SizedBox(height: compact ? 5 : 7),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tool.$3,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w800,
                        fontSize: compact ? 15 : 17,
                      ),
                    ),
                  ),
                  Icon(Icons.arrow_forward_rounded, size: 17, color: _accent),
                ],
              ),
              if (!compact) ...[
                const SizedBox(height: 2),
                Text(
                  tool.$4,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _muted, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return Semantics(
      button: true,
      label: tool.$3,
      excludeSemantics: true,
      onTap: () => _open(tool.$1),
      child: useBlur
          ? ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: cardContent,
              ),
            )
          : cardContent,
    );
  }

  Future<void> _editTeam(int index) async {
    final generation = s.teamGeneration;
    final value = await showDialog<TeamIdentity>(
      context: context,
      builder: (_) => Theme(
        data: _theme,
        child: TeamIdentityDialog(
          identity: s.teamIdentity(index),
          otherNames: [
            for (var i = 0; i < s.teams.length; i++)
              if (i != index) s.teamName(i),
          ],
        ),
      ),
    );
    if (mounted && value != null && generation == s.teamGeneration) {
      s.updateTeamIdentity(index, value);
    }
  }

  Future<void> _regenerateTeams(bool pairs) async {
    if (s.scores.any((points) => points > 0)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace current teams?'),
          content: const Text(
            'Creating new teams or pairs will reset the current team identities and competition scores.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Replace teams'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    if (pairs) {
      s.makePairs();
    } else {
      s.makeTeams(_size, byCount: _byCount);
    }
  }

  Future<void> _resetCompetitionScores() async {
    if (!s.scores.any((points) => points > 0)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset competition scores?'),
        content: const Text(
          'All current team points will be reset to zero. Teams and names will remain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset points'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) s.resetScores();
  }

  Widget _studentChip(String studentId, Color accent, {bool large = false}) {
    final name = s.label(studentId);
    final initial = name.trim().isEmpty ? '?' : name.trim().substring(0, 1).toUpperCase();
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: large ? 12 : 10,
        vertical: large ? 7 : 5,
      ),
      decoration: BoxDecoration(
        color: _dark
            ? Color.lerp(const Color(0xff182b42), accent, 0.14)
            : Color.lerp(Colors.white, accent, 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.42)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: large ? 28 : 24,
            height: large ? 28 : 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(accent, Colors.white, 0.22)!,
                  Color.lerp(accent, Colors.black, 0.25)!,
                ],
              ),
            ),
            child: Text(
              initial,
              style: TextStyle(
                color: Colors.white,
                fontSize: large ? 13 : 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _ink,
                fontSize: large ? 19 : 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _teams(bool narrow) {
    final pairs = _activity == ActivityKind.pairs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _activityHeader(
          title: pairs ? 'Partner match' : 'Team builder',
          subtitle: 'Every included student appears exactly once.',
          trailing: _project
              ? null
              : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _button(
                      pairs ? 'Create pairs' : 'Randomise',
                      s.eligible.isEmpty ? null : () => _regenerateTeams(pairs),
                      key: const ValueKey('activity-generate-teams'),
                      primary: true,
                      icon: Icons.shuffle,
                      compact: true,
                    ),
                    if (s.teams.isNotEmpty)
                      _button(
                        'Scoreboard',
                        () => _open(ActivityKind.scores),
                        icon: Icons.emoji_events_outlined,
                        compact: true,
                      ),
                  ],
                ),
          options: pairs
              ? const []
              : [
                  ChoiceChip(
                    label: const Text('Group size'),
                    selected: !_byCount,
                    onSelected: (_) => setState(() => _byCount = false),
                  ),
                  ChoiceChip(
                    label: const Text('Number of groups'),
                    selected: _byCount,
                    onSelected: (_) => setState(() => _byCount = true),
                  ),
                  for (final n in [2, 3, 4, 5, 6, 8])
                    ChoiceChip(
                      label: Text('$n'),
                      selected: _size == n,
                      onSelected: (_) => setState(() => _size = n),
                    ),
                ],
        ),
        const SizedBox(height: 12),
        if (s.teams.isEmpty)
          _card(
            Row(
              children: [
                SizedBox(
                  width: 96,
                  height: 56,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ActivityCoverArt(
                      activity: pairs ? ActivityKind.pairs : ActivityKind.teams,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    pairs
                        ? 'Create discussion pairs to begin.'
                        : 'Generate balanced teams to begin.',
                    style: TextStyle(color: _muted, fontSize: 20),
                  ),
                ),
              ],
            ),
          ),
        LayoutBuilder(
          builder: (context, box) {
            final cols = narrow
                ? 1
                : s.teams.length <= 2
                    ? 2
                    : s.teams.length <= 4
                        ? 2
                        : 3;
            final width = (box.maxWidth - (cols - 1) * 14) / cols;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                for (var i = 0; i < s.teams.length; i++)
                  SizedBox(
                    width: width,
                    child: _buildGroupCard(i, pairs),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildGroupCard(int i, bool pairs) {
    final identity = s.teamIdentity(i);
    final accent = pairs ? activityPalette[i % activityPalette.length] : identity.color;
    final members = s.teams[i];
    final gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: _dark
          ? [
              Color.lerp(const Color(0xff132438), accent, 0.22)!,
              const Color(0xff0f1d30),
            ]
          : [
              Color.lerp(Colors.white, accent, 0.08)!,
              Colors.white,
            ],
    );

    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  accent.withValues(alpha: _dark ? 0.28 : 0.16),
                  accent.withValues(alpha: _dark ? 0.06 : 0.03),
                ],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                if (pairs)
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.handshake_outlined,
                      color: Colors.white,
                    ),
                  )
                else
                  TeamBadge(identity: identity, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${pairs ? 'Pair ${i + 1}' : s.teamName(i)} · ${members.length}',
                    style: TextStyle(
                      color: _ink,
                      fontSize: _project ? 26 : 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (!_project && !pairs)
                  IconButton(
                    tooltip: 'Edit team ${i + 1}',
                    onPressed: () => _editTeam(i),
                    icon: Icon(Icons.edit_outlined, color: _muted),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (pairs && members.length == 2)
            Row(
              children: [
                Expanded(
                  child: _studentChip(members[0], accent, large: _project),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent.withValues(alpha: 0.22),
                      border: Border.all(color: accent.withValues(alpha: 0.65)),
                    ),
                    child: Icon(
                      Icons.sync_alt_rounded,
                      size: 16,
                      color: _dark ? Colors.white : accent,
                    ),
                  ),
                ),
                Expanded(
                  child: _studentChip(members[1], accent, large: _project),
                ),
              ],
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in members)
                  _studentChip(id, accent, large: _project),
              ],
            ),
        ],
      ),
      border: accent.withValues(alpha: 0.65),
      gradient: gradient,
    );
  }

  Widget _selection(bool narrow, double viewportHeight) {
    final race = _activity == ActivityKind.race;
    final wheel = _activity == ActivityKind.wheel;
    final title = race
        ? _raceTitle
        : wheel
            ? (_customWheel ? 'Custom wheel' : 'Name wheel')
            : 'Lucky draw';
    final pool = _entrants.isNotEmpty ? _entrants : _selectionCandidates;
    String label(String id) => _entryLabel(id);
    final canStart = !_busy && _selectionCandidates.isNotEmpty;
    final compactRace = pool.length > 10;
    final laneHeight =
        compactRace ? (_project ? 34.0 : 32.0) : (_project ? 62.0 : 48.0);
    final spinning = _busy && wheel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _activityHeader(
          title: title,
          subtitle: race && _teamRace
              ? 'Race between your existing teams'
              : _selectionSummary,
          trailing: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _button(
                _busy
                    ? 'In progress…'
                    : race
                        ? 'Start race'
                        : wheel
                            ? 'Spin'
                            : 'Draw a name',
                canStart ? _start : null,
                primary: true,
                icon: Icons.play_arrow_rounded,
                key: const ValueKey('activity-start-selection'),
                compact: true,
              ),
              if (_busy)
                _button(
                  'Cancel',
                  _cancelSelection,
                  icon: Icons.stop_circle_outlined,
                  compact: true,
                ),
            ],
          ),
          options: [
            if (wheel) ...[
              ChoiceChip(
                label: const Text('Student names'),
                selected: !_customWheel,
                onSelected: _busy
                    ? null
                    : (_) {
                        s.setCustomWheel(false);
                        _clearSelectionVisual();
                      },
              ),
              ChoiceChip(
                label: const Text('Custom entries'),
                selected: _customWheel,
                onSelected: _busy
                    ? null
                    : (_) {
                        s.setCustomWheel(true);
                        _clearSelectionVisual();
                      },
              ),
              if (_customWheel) ...[
                _button(
                  'Edit entries',
                  _busy ? null : _editWheelEntries,
                  icon: Icons.edit_outlined,
                  compact: true,
                ),
                _button(
                  'Saved activities',
                  _busy
                      ? null
                      : () => _openLibrary(initialEntries: s.customEntries),
                  icon: Icons.library_books_outlined,
                  compact: true,
                ),
              ],
            ],
            if (race) ...[
              _compactDropdownPill<ActivityRaceTheme>(
                value: _raceTheme,
                onChanged: _busy
                    ? null
                    : (v) {
                        if (v != null) setState(() => _raceTheme = v);
                      },
                items: const [
                  DropdownMenuItem(
                    value: ActivityRaceTheme.ducks,
                    child: Text('Duck derby'),
                  ),
                  DropdownMenuItem(
                    value: ActivityRaceTheme.cars,
                    child: Text('Grand prix'),
                  ),
                  DropdownMenuItem(
                    value: ActivityRaceTheme.space,
                    child: Text('Space sprint'),
                  ),
                ],
              ),
              ChoiceChip(
                label: const Text('Students'),
                selected: !_teamRace,
                onSelected: _busy
                    ? null
                    : (_) => setState(() {
                          _teamRace = false;
                          _entrants = [];
                          _winner = null;
                        }),
              ),
              ChoiceChip(
                label: const Text('Teams'),
                selected: _teamRace,
                onSelected: _busy
                    ? null
                    : (_) => setState(() {
                          _teamRace = true;
                          _entrants = [];
                          _winner = null;
                        }),
              ),
              _compactDropdownPill<int>(
                value: _seconds,
                onChanged: _busy
                    ? null
                    : (v) => setState(() => _seconds = v ?? 5),
                items: [5, 10, 15, 20, 30]
                    .map((n) => DropdownMenuItem(value: n, child: Text('${n}s')))
                    .toList(),
              ),
              if (!narrow)
                ChoiceChip(
                  label: Text(_arenaView ? 'Arena view' : 'Lane view'),
                  selected: _arenaView,
                  onSelected: (_) => setState(() => _arenaView = !_arenaView),
                ),
            ],
            FilterChip(
              label: const Text('No repeats'),
              selected: _customWheel ? s.customAvoidRepeats : s.avoidRepeats,
              onSelected: _busy
                  ? null
                  : (_customWheel
                      ? s.setCustomAvoidRepeats
                      : s.setAvoidRepeats),
            ),
            _button(
              'Reset',
              _busy
                  ? null
                  : () {
                      if (_customWheel) {
                        s.resetCustomPicks();
                      } else {
                        s.resetPicks();
                      }
                      _clearSelectionVisual();
                    },
              icon: Icons.refresh,
              semanticLabel: 'Reset selection history',
              compact: true,
            ),
          ],
        ),
        if (!canStart && !_busy) ...[
          const SizedBox(height: 8),
          Center(
            child: Text(
              _customWheel
                  ? 'Add entries or reset the custom selection history.'
                  : 'No eligible entrants. Reset selections or change participants.',
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (wheel && pool.isNotEmpty && !narrow)
          _card(
            LayoutBuilder(
              builder: (context, box) {
                final hasResult = _winner != null && !_busy;
                final diameter =
                    math.min(540.0, math.max(240.0, viewportHeight - 175));
                final wheelView = Center(
                  child: MouseRegion(
                    cursor: canStart
                        ? SystemMouseCursors.click
                        : SystemMouseCursors.basic,
                    child: GestureDetector(
                      onTap: canStart ? _start : null,
                      child: SizedBox.square(
                        key: const ValueKey('activity-wheel-canvas'),
                        dimension: math.min(
                          diameter,
                          hasResult
                              ? (box.maxWidth - 20) * 0.54
                              : box.maxWidth,
                        ),
                        child: CustomPaint(
                          painter: ActivityWheelPainter(
                            pool.map(label).toList(),
                            _rotation,
                            _accent,
                            _bg,
                            _ink,
                            spinning: spinning,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                return hasResult
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(flex: 11, child: wheelView),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 9,
                            child: _winnerBanner(label(_winner!), narrow: false),
                          ),
                        ],
                      )
                    : wheelView;
              },
            ),
            gradient: _dark
                ? const RadialGradient(
                    center: Alignment(0, -0.15),
                    radius: 0.95,
                    colors: [Color(0xff193352), Color(0xff0f1c30)],
                  )
                : null,
          )
        else ...[
          if (_winner != null && !_busy) ...[
            _winnerBanner(label(_winner!), narrow: narrow),
            const SizedBox(height: 12),
          ],
          if (wheel && pool.isNotEmpty)
            _card(
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: GestureDetector(
                      onTap: canStart ? _start : null,
                      child: CustomPaint(
                        key: const ValueKey('activity-wheel-canvas'),
                        painter: ActivityWheelPainter(
                          pool.map(label).toList(),
                          _rotation,
                          _accent,
                          _bg,
                          _ink,
                          spinning: spinning,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
        if (race)
          !narrow && _arenaView && pool.isNotEmpty && pool.length <= 24
              ? SizedBox(
                  height: math.max(
                    400.0,
                    math.min(580.0, viewportHeight - 165),
                  ),
                  child: _sharedCourse(pool, label),
                )
              : _raceTrack(pool, label, narrow, laneHeight),
        if (_activity == ActivityKind.draw && (_winner == null || _busy))
          _card(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: const SizedBox(
                      width: 400,
                      height: 220,
                      child: ActivityCoverArt(activity: ActivityKind.draw),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Fair, no-repeat classroom raffle',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Tap "Draw a name" above to pick the next student.',
                  style: TextStyle(color: _muted, fontSize: 13.5),
                ),
              ],
            ),
            gradient: _dark
                ? const RadialGradient(
                    center: Alignment(0, -0.3),
                    radius: 0.9,
                    colors: [Color(0xff1e334d), Color(0xff101c2f)],
                  )
                : null,
          ),
      ],
    );
  }

  Widget _winnerBanner(
    String name, {
    required bool narrow,
    bool compact = false,
  }) =>
      PresentationResult(name: name, narrow: narrow, compact: compact);

  Widget _stageGame() {
    final race = _activity == ActivityKind.race;
    final pool = _entrants.isNotEmpty ? _entrants : _selectionCandidates;
    String label(String id) => _entryLabel(id);
    final canStart = !_busy && _selectionCandidates.isNotEmpty;
    final finished = _winner != null && !_busy;
    final standings = [...pool];
    if (race && finished) {
      standings.sort((a, b) {
        double position(String id) {
          final i = pool.indexOf(id);
          return racePosition(
            1,
            i < _raceOffsets.length ? _raceOffsets[i] : 0.5,
            id == _winner,
          );
        }

        return position(b).compareTo(position(a));
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _heading(
                race
                    ? _raceTitle
                    : _customWheel
                        ? 'Custom wheel'
                        : 'Name wheel',
                '${pool.length} entrants · ${race ? '$_seconds second race' : 'Fair random selection'}',
              ),
            ),
            if (_busy && race && _raceCountdown > 0)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xcc12263f),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _accent, width: 1.5),
                ),
                child: Text(
                  '$_raceCountdown',
                  style: TextStyle(
                    color: _accent,
                    fontSize: 42,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: race
              ? Column(
                  children: [
                    if (finished) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            flex: 2,
                            child: _winnerBanner(
                              label(_winner!),
                              narrow: false,
                              compact: true,
                            ),
                          ),
                          if (standings.length > 1) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              child: _card(
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'RACE STANDINGS',
                                      style: TextStyle(
                                        color: _muted,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    for (var i = 1;
                                        i < math.min(standings.length, 3);
                                        i++)
                                      Text(
                                        '${i + 1}. ${label(standings[i])}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: _ink,
                                          fontSize: 22,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final gap = pool.length > 10 ? 3.0 : 6.0;
                          final lane = ((box.maxHeight - 105) /
                                      math.max(1, pool.length) -
                                  gap)
                              .clamp(22.0, 68.0)
                              .toDouble();
                          if (_arenaView &&
                              pool.isNotEmpty &&
                              box.maxHeight >= 180 &&
                              pool.length <= 24) {
                            return _sharedCourse(pool, label);
                          }
                          return SingleChildScrollView(
                            child: _raceTrack(pool, label, false, lane),
                          );
                        },
                      ),
                    ),
                  ],
                )
              : LayoutBuilder(
                  builder: (context, box) {
                    final wide = box.maxWidth > 850;
                    final wheel = Center(
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: GestureDetector(
                          onTap: canStart ? _start : null,
                          child: CustomPaint(
                            painter: ActivityWheelPainter(
                              pool.map(label).toList(),
                              _rotation,
                              _accent,
                              _bg,
                              _ink,
                              spinning: _busy,
                            ),
                          ),
                        ),
                      ),
                    );
                    final result = finished
                        ? _winnerBanner(label(_winner!), narrow: false)
                        : _card(
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.donut_large_rounded,
                                  size: 66,
                                  color: _accent,
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  _busy ? 'WHO WILL IT BE?' : 'READY TO SPIN',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: _ink,
                                    fontSize: 25,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _selectionSummary,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: _muted, fontSize: 17),
                                ),
                              ],
                            ),
                          );
                    return wide
                        ? Row(
                            children: [
                              Expanded(flex: 3, child: wheel),
                              const SizedBox(width: 18),
                              Expanded(flex: 2, child: Center(child: result)),
                            ],
                          )
                        : Column(
                            children: [
                              Expanded(child: wheel),
                              const SizedBox(height: 8),
                              result,
                            ],
                          );
                  },
                ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _button(
                _busy
                    ? 'In progress…'
                    : race
                        ? 'Start race'
                        : 'Spin',
                canStart ? _start : null,
                primary: true,
                icon: Icons.play_arrow_rounded,
                key: const ValueKey('activity-start-selection'),
              ),
              if (_busy)
                _button(
                  'Cancel',
                  _cancelSelection,
                  icon: Icons.stop_circle_outlined,
                ),
              if (!canStart && !_busy)
                Text(
                  'No eligible entrants. Exit stage to reset picks.',
                  style: TextStyle(color: _muted),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sharedCourse(List<String> pool, String Function(String) label) {
    final progress = _raceProgress;
    final positions = List.generate(
      pool.length,
      (i) => racePosition(
        progress,
        i < _raceOffsets.length ? _raceOffsets[i] : 0.5,
        pool[i] == _winner,
      ),
    );
    var leader = 0;
    for (var i = 1; i < positions.length; i++) {
      if (positions[i] > positions[leader]) leader = i;
    }
    final inRace = _busy && progress > 0;
    final finished = _winner != null && !_busy;
    final status = finished
        ? 'FINISH'
        : !_busy
            ? 'READY'
            : _raceCountdown > 0
                ? 'GET SET · $_raceCountdown'
                : 'LIVE RACE';

    return Container(
      key: const ValueKey('race-track'),
      decoration: BoxDecoration(
        color: const Color(0xff10253b),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xff6289a6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: inRace
                        ? const Color(0xffc43f57)
                        : const Color(0xff28465b),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    status,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                if (inRace || finished) ...[
                  SizedBox(
                    width: 52,
                    height: 35,
                    child: CustomPaint(
                      painter: ActivityRacerPainter(
                        _raceTheme,
                        activityPalette[leader % activityPalette.length],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    inRace || finished
                        ? 'LEADER · ${label(pool[leader])}'
                        : '${pool.length} racers at the starting line',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '${(progress * 100).round()}%',
                  style: const TextStyle(
                    color: Color(0xffffe291),
                    fontWeight: FontWeight.w900,
                    fontSize: 22,
                  ),
                ),
              ],
            ),
          ),
          LinearProgressIndicator(
            value: progress,
            color: const Color(0xffffd86b),
            backgroundColor: const Color(0xff29435d),
            minHeight: 4,
          ),
          Expanded(
            child: Semantics(
              image: true,
              label: 'Shared racecourse. ${pool.length} racers. $status.',
              child: SizedBox.expand(
                child: CustomPaint(
                  painter: ActivityCoursePainter(
                    _raceTheme,
                    pool.map(label).toList(),
                    positions,
                    progress,
                    inRace || finished ? leader : -1,
                    _busy,
                    backdrop: _raceBackdrops[_raceTheme],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _raceTrack(
    List<String> pool,
    String Function(String) label,
    bool narrow,
    double laneHeight,
  ) {
    final progress = _raceProgress;
    final positions = List.generate(
      pool.length,
      (i) => racePosition(
        progress,
        i < _raceOffsets.length ? _raceOffsets[i] : 0.5,
        pool[i] == _winner,
      ),
    );
    var leader = 0;
    for (var i = 1; i < positions.length; i++) {
      if (positions[i] > positions[leader]) leader = i;
    }
    final colors = switch (_raceTheme) {
      ActivityRaceTheme.ducks => const [
          Color(0xff17486a),
          Color(0xff126985),
          Color(0xff154e74),
        ],
      ActivityRaceTheme.cars => const [
          Color(0xff28323e),
          Color(0xff455260),
          Color(0xff28323e),
        ],
      ActivityRaceTheme.space => const [
          Color(0xff181b40),
          Color(0xff343366),
          Color(0xff171b3b),
        ],
    };
    final status = !_busy
        ? (_winner == null ? 'READY TO RACE' : 'RACE COMPLETE')
        : _raceCountdown > 0
            ? 'STARTING IN $_raceCountdown'
            : progress < 0.08
                ? 'GO!'
                : 'LEADER · ${label(pool[leader])}';
    final compact = pool.length > 10;

    return Container(
      key: const ValueKey('race-track'),
      padding: EdgeInsets.all(narrow ? 10 : 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [colors.first, const Color(0xff101e32)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xff6b9aba).withValues(alpha: 0.65),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                _raceTheme == ActivityRaceTheme.space
                    ? Icons.rocket_launch
                    : _raceTheme == ActivityRaceTheme.cars
                        ? Icons.sports_motorsports
                        : Icons.water_rounded,
                color: const Color(0xffffd86b),
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: narrow ? 17 : 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              Text(
                '${(progress * 100).round()}%',
                style: const TextStyle(
                  color: Color(0xffb6e9f9),
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: progress,
            color: const Color(0xffffd86b),
            backgroundColor: const Color(0xff324760),
            minHeight: 5,
          ),
          const SizedBox(height: 12),
          if (pool.isEmpty)
            const Text(
              'No eligible entrants. Reset picks or generate teams first.',
              style: TextStyle(color: Colors.white),
            ),
          for (var i = 0; i < pool.length; i++) ...[
            Row(
              children: [
                SizedBox(
                  width: narrow ? 94 : 180,
                  child: Row(
                    children: [
                      Container(
                        width: narrow ? 16 : 24,
                        alignment: Alignment.center,
                        child: Text(
                          '${i + 1}',
                          style: const TextStyle(
                            color: Color(0xffb6e9f9),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          label(pool[i]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: narrow
                                ? 13
                                : _project
                                    ? math.min(20.0, laneHeight * 0.56)
                                    : 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final racerWidth =
                          math.min(box.maxWidth * 0.24, laneHeight * 1.48);
                      final travel =
                          math.max(0.0, box.maxWidth - racerWidth - 16);
                      final bob = _busy && progress > 0
                          ? math.sin(progress * 70 + i * 0.8) * 1.4
                          : 0.0;
                      return Container(
                        height: laneHeight,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: colors),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: progress > 0 && i == leader
                                ? const Color(0xffffd86b)
                                : Colors.white.withValues(alpha: 0.12),
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: ActivityTrackPainter(
                                    _raceTheme,
                                    progress,
                                    i,
                                  ),
                                ),
                              ),
                              Positioned(
                                right: 0,
                                top: 0,
                                bottom: 0,
                                width: 16,
                                child: CustomPaint(
                                  painter: ActivityFinishPainter(),
                                ),
                              ),
                              Positioned(
                                left: travel * positions[i],
                                top: 1 + bob,
                                bottom: 1 - bob,
                                width: racerWidth,
                                child: CustomPaint(
                                  painter: ActivityRacerPainter(
                                    _raceTheme,
                                    activityPalette[i % activityPalette.length],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            SizedBox(height: compact ? 3 : 6),
          ],
        ],
      ),
    );
  }

  Widget _order() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _activityHeader(
            title: 'Speaking order',
            subtitle: 'Randomise a queue for presentations and classroom discussion.',
            trailing: _project
                ? null
                : Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _button(
                        'Generate order',
                        s.eligible.isEmpty ? null : s.makeOrder,
                        primary: true,
                        icon: Icons.shuffle,
                        compact: true,
                      ),
                      _button(
                        'Next speaker',
                        s.order.isEmpty ? null : s.nextSpeaker,
                        icon: Icons.skip_next,
                        compact: true,
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          if (s.order.isEmpty)
            _card(
              Row(
                children: [
                  SizedBox(
                    width: 96,
                    height: 56,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: const ActivityCoverArt(
                        activity: ActivityKind.order,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      'Generate a presentation queue to begin.',
                      style: TextStyle(color: _muted, fontSize: 19),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            // Speaker #1 spotlight stage card
            _card(
              Row(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          _accent.withValues(alpha: 0.35),
                          _accent.withValues(alpha: 0.12),
                        ],
                      ),
                      border: Border.all(color: _accent, width: 1.6),
                    ),
                    child: Icon(
                      Icons.record_voice_over_rounded,
                      color: _accent,
                      size: 30,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: _accent.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: _accent),
                              ),
                              child: Text(
                                'ON STAGE NOW',
                                style: TextStyle(
                                  color: _accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.2,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '#01',
                              style: TextStyle(
                                color: _muted,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.label(s.order.first),
                          style: TextStyle(
                            color: _ink,
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              border: _accent,
              gradient: _dark
                  ? const LinearGradient(
                      colors: [Color(0xff173452), Color(0xff102036)],
                    )
                  : null,
            ),
            if (s.order.length > 1) ...[
              const SizedBox(height: 14),
              Text(
                'UP NEXT',
                style: TextStyle(
                  color: _muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, box) {
                  final cols = box.maxWidth >= 680 ? 2 : 1;
                  final width = (box.maxWidth - (cols - 1) * 12) / cols;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      for (var i = 1; i < s.order.length; i++)
                        SizedBox(
                          width: width,
                          child: _card(
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor:
                                      activityPalette[i % activityPalette.length]
                                          .withValues(alpha: 0.22),
                                  foregroundColor:
                                      activityPalette[i % activityPalette.length],
                                  child: Text(
                                    '${i + 1}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    s.label(s.order[i]),
                                    style: TextStyle(
                                      color: _ink,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ],
        ],
      );

  Widget _scores(bool narrow) {
    if (_project && s.teams.isNotEmpty) {
      return CompetitionLeaderboard(session: s);
    }
    final maxScore = s.scores.isEmpty
        ? 0
        : s.scores.reduce((a, b) => a > b ? a : b);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _activityHeader(
          title: 'Team scoreboard',
          subtitle: 'Lesson-local points, separate from grades and participation.',
          trailing: _project
              ? null
              : (s.teams.isEmpty
                  ? _button(
                      'Create teams first',
                      () => _open(ActivityKind.teams),
                      primary: true,
                      compact: true,
                    )
                  : _button(
                      'Reset scores',
                      _resetCompetitionScores,
                      icon: Icons.refresh,
                      compact: true,
                    )),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            final cols = box.maxWidth >= 820 ? 2 : 1;
            final width = (box.maxWidth - (cols - 1) * 14) / cols;
            final indices = _project
                ? s.rankedTeams
                : List.generate(s.teams.length, (i) => i);
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                for (final i in indices)
                  SizedBox(
                    width: width,
                    child: _scoreCard(i, maxScore, narrow),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _scoreCard(int i, int maxScore, bool narrow) {
    final identity = s.teamIdentity(i);
    final score = s.scores[i];
    final rank = s.teamRank(i);
    final leading = rank == 1 && score > 0;
    final edge = leading ? const Color(0xffffd77c) : identity.color;
    final fraction = maxScore <= 0 ? 0.0 : (score / maxScore).clamp(0.0, 1.0);

    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TeamBadge(
                identity: identity,
                size: _project ? 58 : 48,
                leading: leading,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _project ? '#$rank · ${s.teamName(i)}' : s.teamName(i),
                      style: TextStyle(
                        color: _ink,
                        fontSize: narrow ? 19 : 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (leading)
                      const Text(
                        'LEADING',
                        style: TextStyle(
                          color: Color(0xffffd77c),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                        ),
                      ),
                  ],
                ),
              ),
              Semantics(
                container: true,
                label: '${s.teamName(i)} score: $score',
                excludeSemantics: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: identity.color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: identity.color.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '$score',
                        style: TextStyle(
                          color: _ink,
                          fontSize: 36,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'PTS',
                        style: TextStyle(
                          color: _muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 6,
              backgroundColor: _border,
              color: edge,
            ),
          ),
          if (!_project) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _button(
                  'Edit team',
                  () => _editTeam(i),
                  icon: Icons.edit_outlined,
                  compact: true,
                ),
                _button('−1', () => s.score(i, -1), compact: true),
                _button(
                  '+1',
                  () => s.score(i, 1),
                  primary: true,
                  semanticLabel: 'Add one point to team ${i + 1}',
                  compact: true,
                ),
                _button('+5', () => s.score(i, 5), compact: true),
              ],
            ),
          ],
        ],
      ),
      border: edge,
      gradient: _dark
          ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(const Color(0xff14253b), identity.color, 0.24)!,
                const Color(0xff0f1c30),
              ],
            )
          : null,
    );
  }

  Widget _mystery(bool narrow) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final entries = s.mysteryEntries ?? _challenges;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _activityHeader(
          title: 'Mystery challenges',
          subtitle: 'Choose a number to reveal a speaking task.',
          trailing: _project
              ? null
              : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _button(
                      'Reset boxes',
                      () => setState(_revealed.clear),
                      icon: Icons.refresh,
                      compact: true,
                    ),
                    _button(
                      'Saved activities',
                      () => _openLibrary(initialEntries: entries),
                      icon: Icons.library_books_outlined,
                      compact: true,
                    ),
                    if (s.mysteryEntries != null)
                      _button(
                        'Default challenges',
                        () => setState(() {
                          s.mysteryEntries = null;
                          _revealed.clear();
                        }),
                        compact: true,
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            final cols = narrow ? 2 : 3;
            final width = (box.maxWidth - (cols - 1) * 12) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (var i = 0; i < entries.length; i++)
                  SizedBox(
                    width: width,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setState(() => _revealed.add(i)),
                      child: _card(
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: narrow ? 156 : 190,
                          ),
                          child: AnimatedSwitcher(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 280),
                            transitionBuilder: (child, anim) => FadeTransition(
                              opacity: anim,
                              child: ScaleTransition(
                                scale: Tween<double>(begin: 0.92, end: 1.0)
                                    .animate(anim),
                                child: child,
                              ),
                            ),
                            child: _revealed.contains(i)
                                ? Column(
                                    key: ValueKey('mystery-open-$i'),
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (!narrow) ...[
                                        const Icon(
                                          Icons.auto_awesome_rounded,
                                          color: Color(0xffffdc72),
                                          size: 26,
                                        ),
                                        const SizedBox(height: 8),
                                      ],
                                      Text(
                                        entries[i],
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: _ink,
                                          fontSize: narrow ? 16 : 22,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  )
                                : SizedBox(
                                    key: ValueKey('mystery-closed-$i'),
                                    height: narrow ? 156 : 190,
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Expanded(
                                          child: ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            child: const SizedBox(
                                              width: double.infinity,
                                              child: ActivityCoverArt(
                                                activity: ActivityKind.mystery,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                'Box ${i + 1}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: _ink,
                                                  fontSize: narrow ? 17 : 20,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                            if (!narrow)
                                              Text(
                                                'Tap to open',
                                                style: TextStyle(
                                                  color: _muted,
                                                  fontSize: 12,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                          ),
                        ),
                        border: activityPalette[i % activityPalette.length],
                        gradient: _dark
                            ? LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color.lerp(
                                    const Color(0xff162740),
                                    activityPalette[i % activityPalette.length],
                                    _revealed.contains(i) ? 0.30 : 0.14,
                                  )!,
                                  const Color(0xff0f1c2e),
                                ],
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _chance() {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _activityHeader(
          title: 'Chance tools',
          subtitle: 'Roll a die or flip a coin to make a quick decision.',
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            final cols = box.maxWidth >= 660 ? 2 : 1;
            final width = (box.maxWidth - (cols - 1) * 16) / cols;
            return Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                SizedBox(
                  width: width,
                  child: _card(
                    Column(
                      children: [
                        Text(
                          'DICE ROLLER',
                          style: TextStyle(
                            color: _muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          width: 176,
                          height: 176,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: _dark
                                  ? const [
                                      Color(0xff1e3554),
                                      Color(0xff0e1a2c),
                                    ]
                                  : [
                                      _accent.withValues(alpha: 0.14),
                                      _accent.withValues(alpha: 0.03),
                                    ],
                            ),
                          ),
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey('die-anim-$_dieRollCount'),
                            tween: Tween(begin: 0, end: 1),
                            duration: reduceMotion || _dieRollCount == 0
                                ? Duration.zero
                                : const Duration(milliseconds: 380),
                            curve: Curves.easeOutBack,
                            builder: (_, t, child) {
                              final angle = (1 - t) * 0.45;
                              final scale = 0.88 + 0.12 * t;
                              return Transform.rotate(
                                angle: angle,
                                child: Transform.scale(scale: scale, child: child),
                              );
                            },
                            child: SizedBox(
                              width: 136,
                              height: 136,
                              child: CustomPaint(
                                painter: ActivityDiceFacePainter(_die ?? 6),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _die == null ? 'Ready to roll' : '$_die',
                          style: TextStyle(
                            color: _ink,
                            fontSize: 32,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _button(
                          'Roll dice',
                          () => setState(() {
                            _die = _random.nextInt(6) + 1;
                            _dieRollCount++;
                          }),
                          primary: true,
                          icon: Icons.casino_outlined,
                        ),
                      ],
                    ),
                    gradient: _dark
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xff162942), Color(0xff0f1c2e)],
                          )
                        : null,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _card(
                    Column(
                      children: [
                        Text(
                          'COIN FLIP',
                          style: TextStyle(
                            color: _muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          width: 176,
                          height: 176,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: _dark
                                  ? const [
                                      Color(0xff2d271c),
                                      Color(0xff0e1a2c),
                                    ]
                                  : [
                                      const Color(0x28d7a238),
                                      const Color(0x08d7a238),
                                    ],
                            ),
                          ),
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey('coin-anim-$_coinFlipCount'),
                            tween: Tween(begin: 0, end: 1),
                            duration: reduceMotion || _coinFlipCount == 0
                                ? Duration.zero
                                : const Duration(milliseconds: 420),
                            curve: Curves.easeOutCubic,
                            builder: (_, t, child) {
                              final flip = (1 - t) * math.pi * 2;
                              return Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.identity()
                                  ..setEntry(3, 2, 0.002)
                                  ..rotateY(flip),
                                child: child,
                              );
                            },
                            child: Container(
                              width: 128,
                              height: 128,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: const RadialGradient(
                                  center: Alignment(-0.25, -0.3),
                                  colors: [
                                    Color(0xfffff5be),
                                    Color(0xffe6b647),
                                    Color(0xffa97022),
                                  ],
                                ),
                                border: Border.all(
                                  color: const Color(0xffffe599),
                                  width: 4,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x44040a14),
                                    blurRadius: 14,
                                    offset: Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: Center(
                                child: Container(
                                  width: 96,
                                  height: 96,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: const Color(0x66845c23),
                                      width: 2,
                                    ),
                                  ),
                                  child: Icon(
                                    _coin == 'Tails'
                                        ? Icons.star_rounded
                                        : Icons.account_balance_rounded,
                                    size: 52,
                                    color: const Color(0xff784f18),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _coin ?? 'Ready to flip',
                          style: TextStyle(
                            color: _accent,
                            fontSize: 32,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _button(
                          'Flip coin',
                          () => setState(() {
                            _coin = _random.nextBool() ? 'Heads' : 'Tails';
                            _coinFlipCount++;
                          }),
                          primary: true,
                          icon: Icons.monetization_on_outlined,
                        ),
                      ],
                    ),
                    gradient: _dark
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xff162942), Color(0xff0f1c2e)],
                          )
                        : null,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}
