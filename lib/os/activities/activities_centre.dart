import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:gradeflow/theme.dart' show appFontFamily;
import 'package:gradeflow/os/activities/activity_session.dart';
import 'package:gradeflow/os/activities/race_motion.dart';
import 'package:gradeflow/os/activities/activity_audio_stub.dart'
    if (dart.library.js_interop) 'package:gradeflow/os/activities/activity_audio_web.dart';
import 'package:gradeflow/services/browser_fullscreen_stub.dart'
    if (dart.library.js_interop) 'package:gradeflow/services/browser_fullscreen_web.dart' as browser;

const _darkAccent = Color(0xff56d9e9);
const _darkBg = Color(0xff0a1422);
const _palette = [
  Color(0xff147ca0), Color(0xff7655bd), Color(0xff188267),
  Color(0xffb47721), Color(0xffb04d79), Color(0xff3e66bc),
];

enum _Activity { hub, teams, pairs, wheel, race, draw, order, scores, mystery, chance }
enum _RaceTheme { ducks, cars, space }

const _tools = <(_Activity, IconData, String, String, String)>[
  (_Activity.wheel, Icons.donut_large_rounded, 'Name wheel', 'Students or your own entries', 'SELECT'),
  (_Activity.race, Icons.water_rounded, 'Race arena', 'Ducks, cars and space racers', 'SELECT'),
  (_Activity.draw, Icons.casino_outlined, 'Lucky draw', 'Instant, fair selection', 'SELECT'),
  (_Activity.teams, Icons.groups_rounded, 'Team builder', 'Balanced random teams', 'ORGANISE'),
  (_Activity.pairs, Icons.handshake_outlined, 'Partner match', 'Create pairs for discussion', 'ORGANISE'),
  (_Activity.order, Icons.record_voice_over_outlined, 'Speaking order', 'Generate a presentation queue', 'ORGANISE'),
  (_Activity.scores, Icons.emoji_events_outlined, 'Scoreboard', 'Track your teams’ points', 'PLAY'),
  (_Activity.mystery, Icons.card_giftcard_rounded, 'Mystery challenge', 'Reveal a hidden classroom task', 'PLAY'),
  (_Activity.chance, Icons.casino_rounded, 'Chance tools', 'Dice and coin flip', 'PLAY'),
];

/// Projector-safe activities. Only names or seat numbers are shown.
class ActivitiesCentre extends StatefulWidget {
  const ActivitiesCentre({super.key, required this.session, this.workspaceWallpaper = false});
  final ActivitySession session;
  final bool workspaceWallpaper;
  @override
  State<ActivitiesCentre> createState() => _ActivitiesCentreState();
}

class _ActivitiesCentreState extends State<ActivitiesCentre>
    with SingleTickerProviderStateMixin {
  _Activity _activity = _Activity.hub;
  bool _project = false;
  final _stage = OverlayPortalController();
  final _audio = ActivityAudio();
  int _lastCountdown = -1;
  int _lastWheelTick = -1;
  double _lastTickTime = -1;
  bool _ownsFullscreen = false;
  _RaceTheme _raceTheme = _RaceTheme.ducks;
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
  String? _coin;
  bool _teamRace = false;
  List<double> _raceOffsets = [];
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
    ActivityAppearance.followApp => Theme.of(context).brightness == Brightness.dark,
    ActivityAppearance.light => false,
    ActivityAppearance.dark => true,
  };
  Color get _ink => _dark ? const Color(0xffeef6ff) : const Color(0xff19334d);
  Color get _muted => _dark ? const Color(0xffa9bed1) : const Color(0xff4c637a);
  Color get _accent => _dark ? _darkAccent : const Color(0xff086e85);
  Color get _panel => _dark ? const Color(0xff152638) : Colors.white;
  Color get _bg => _dark ? _darkBg : const Color(0xffedf3f8);
  Color get _outline => _dark ? const Color(0xff476279) : const Color(0xff8ea5b8);
  Color get _border => _dark ? const Color(0xff294156) : const Color(0xffcbd9e5);
  ThemeData get _theme => ThemeData(
    brightness: _dark ? Brightness.dark : Brightness.light,
    useMaterial3: true, fontFamily: appFontFamily,
    colorScheme: ColorScheme.fromSeed(
      seedColor: _accent, brightness: _dark ? Brightness.dark : Brightness.light,
    ).copyWith(primary: _accent, onPrimary: _dark ? _darkBg : Colors.white,
      surface: _panel, onSurface: _ink, outline: _outline),
  );
  String get _appearanceLabel => switch (s.appearance) {
    ActivityAppearance.followApp => 'Follow app',
    ActivityAppearance.light => 'Light',
    ActivityAppearance.dark => 'Dark',
  };

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(vsync: this);
    _animation.addListener(() {
      if (!mounted) return;
      setState(() {
        _rotation = _fromAngle + (_toAngle - _fromAngle) *
            Curves.easeOutCubic.transform(_animation.value);
      });
      _playFrameCue();
    });
    _animation.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        if (_winner != null) {
          if (_customWheel) {
            s.recordCustomPick(_winner!);
          } else if (!(_activity == _Activity.race && _teamRace)) {
            s.recordPick(_winner!);
          }
        }
        setState(() => _busy = false);
        if (s.soundEnabled) _audio.finish();
      }
    });
  }
  @override
  void dispose() {
    if (_ownsFullscreen) unawaited(browser.setBrowserFullscreen(false));
    _animation.dispose();
    _audio.dispose();
    super.dispose();
  }

  void _toggleSound() {
    final enabled = !s.soundEnabled;
    _audio.setVolume(s.soundVolume);
    _audio.setEnabled(enabled);
    s.setSoundEnabled(enabled);
  }

  Future<void> _volumeDialog() async {
    await showDialog<void>(context: context, builder: (context) =>
      Theme(data: _theme, child: AlertDialog(
        title: const Text('Classroom sound'),
        content: ListenableBuilder(listenable: s, builder: (_, __) => Column(
          mainAxisSize: MainAxisSize.min, children: [
            Text('Volume: ${(s.soundVolume * 100).round()}%'),
            Slider(value: s.soundVolume, divisions: 10,
              label: '${(s.soundVolume * 100).round()}%',
              onChanged: (v) { s.setSoundVolume(v); _audio.setVolume(v); }),
            TextButton.icon(onPressed: _audio.go, icon: const Icon(Icons.play_arrow),
              label: const Text('Test sound')),
          ])),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
      )));
  }

  void _playFrameCue() {
    if (!_busy || !s.soundEnabled) return;
    if (_activity == _Activity.race) {
      final count = _raceCountdown;
      if (count != _lastCountdown) {
        _lastCountdown = count;
        if (count > 0) { _audio.countdown(); } else { _audio.go(); }
      }
    } else if (_activity == _Activity.wheel && _entrants.isNotEmpty) {
      final tick = (_rotation / (2 * math.pi / _entrants.length)).floor();
      final elapsed = _animation.value * 4;
      if (tick != _lastWheelTick && elapsed - _lastTickTime > .075) {
        _lastWheelTick = tick; _lastTickTime = elapsed; _audio.tick();
      }
    }
  }

  void _enterStage() {
    if (_project) return;
    setState(() => _project = true);
    _stage.show();
    // Must start in the user gesture; app-wide stage works even if the browser
    // refuses fullscreen (e.g. an embedded window or native app).
    if (browser.browserFullscreenAvailable && !browser.browserFullscreenActive) {
      _ownsFullscreen = true;
      unawaited(browser.setBrowserFullscreen(true).then((ok) {
        if (mounted && _project) {
          setState(() => _ownsFullscreen = ok);
        } else if (ok) {
          unawaited(browser.setBrowserFullscreen(false));
        }
      }));
    }
  }

  void _leaveStage() {
    if (!_project) return;
    _stage.hide();
    setState(() => _project = false);
    if (_ownsFullscreen) {
      _ownsFullscreen = false;
      unawaited(browser.setBrowserFullscreen(false));
    }
  }

  void _cancelSelection() {
    if (!_busy) return;
    _animation.stop();
    setState(() {
      _busy = false; _winner = null; _entrants = []; _rotation = 0;
    });
  }

  double get _raceProgress => _winner == null ? 0 :
    ((_animation.value * (_seconds + _countdownSeconds) - _countdownSeconds) / _seconds)
      .clamp(0.0, 1.0).toDouble();
  int get _raceCountdown => math.max(0,
    (_countdownSeconds - _animation.value * (_seconds + _countdownSeconds)).ceil());
  String get _raceTitle => switch (_raceTheme) {
    _RaceTheme.ducks => 'Duck derby',
    _RaceTheme.cars => 'Grand prix',
    _RaceTheme.space => 'Space sprint',
  };

  void _open(_Activity activity) {
    if (_busy) return;
    if (_project) _leaveStage();
    setState(() {
      _activity = activity; _winner = null;
      _entrants = []; _rotation = 0; _fromAngle = 0; _toAngle = 0;
    });
  }

  bool get _customWheel => _activity == _Activity.wheel && s.customWheel;
  bool get _teamSelection => _activity == _Activity.race && _teamRace;
  List<String> get _selectionCandidates => _customWheel ? s.customCandidates :
    _teamSelection ? List.generate(s.teams.length, (i) => 'Team ${i + 1}') : s.candidates;
  String _entryLabel(String id) => _customWheel || _teamSelection ? id : s.label(id);
  int get _selectionCount => _customWheel ? s.customPicked.length : s.picked.length;
  String get _selectionSummary =>
    '${_selectionCandidates.length} remaining · $_selectionCount selected${_customWheel ? '' : ' this lesson'}';

  void _clearSelectionVisual() {
    setState(() { _winner = null; _entrants = []; _rotation = 0; });
  }

  Future<void> _editWheelEntries() async {
    var draft = s.customEntries.join('\n');
    var revision = 0;
    String? error;
    final accepted = await showDialog<String>(context: context, builder: (context) =>
      StatefulBuilder(builder: (context, update) => Theme(data: _theme, child: AlertDialog(
        title: const Text('Custom wheel entries'),
        content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Text('Enter 2–24 distinct items, one per line (80 characters per item). Blank lines and exact duplicates are ignored.'),
            const SizedBox(height: 12),
            const Text('Quick-start examples'),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final preset in const [
                ('Speaking prompts', 'Describe a picture\nTell a short story\nAsk a question\nGive an opinion\nExplain a word\nMake a sentence'),
                ('Lesson topics', 'People\nPlaces\nAnimals\nFood\nScience\nSports'),
                ('Classroom rewards', 'Choose the next game\nPick a team name\nChoose a song title\nChoose a speaking topic'),
              ]) ActionChip(label: Text(preset.$1), onPressed: () => update(() {
                draft = preset.$2; revision++; error = null;
              })),
            ]),
            const SizedBox(height: 12),
            TextFormField(key: ValueKey('custom-entry-input-$revision'), initialValue: draft,
              minLines: 5, maxLines: 8, onChanged: (value) { draft = value; },
              decoration: InputDecoration(labelText: 'Wheel entries', alignLabelWithHint: true,
                hintText: 'One item per line', border: const OutlineInputBorder(), errorText: error)),
          ],
        ))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            final items = ActivitySession.parseWheelEntries(draft);
            if (items.length < 2 || items.length > ActivitySession.maxCustomEntries ||
                items.any((item) => item.length > ActivitySession.maxCustomEntryLength)) {
              update(() => error = 'Use 2–24 distinct entries, at most 80 characters each.');
              return;
            }
            Navigator.pop(context, draft);
          }, child: const Text('Save entries')),
        ],
      ))));
    if (!mounted || accepted == null) return;
    if (s.setCustomEntries(accepted)) _clearSelectionVisual();
  }

  void _start() {
    if (_busy) return;
    final teamMode = _teamSelection;
    final pool = _selectionCandidates;
    if (pool.isEmpty) return;
    // Team races draw from the teams; student draws share the no-repeat pool.
    final winner = _customWheel ? s.chooseCustomEntry() :
      teamMode ? pool[_random.nextInt(pool.length)] : s.chooseCandidate();
    if (winner == null) return;
    final index = pool.indexOf(winner);
    final slice = 2 * math.pi / pool.length;
    // Pointer at -pi/2; segment midpoint lands exactly under it.
    final target = -math.pi / 2 - (index + .5) * slice;
    final positive = (target - _rotation) % (2 * math.pi);
    setState(() {
      _entrants = List.of(pool);
      _raceOffsets = List.generate(pool.length, (_) => _random.nextDouble());
      _winner = winner;
      _fromAngle = _rotation;
      _toAngle = _rotation + 6 * math.pi + positive;
      _busy = _activity != _Activity.draw;
    });
    _lastCountdown = -1;
    _lastWheelTick = -1;
    _lastTickTime = -1;
    if (s.soundEnabled) {
      _audio.setVolume(s.soundVolume);
      _audio.setEnabled(true);
    }
    if (_busy) {
      _animation.duration = Duration(seconds: _activity == _Activity.race ? _seconds + _countdownSeconds : 4);
      _animation.forward(from: 0);
    } else if (!teamMode) {
      s.recordPick(winner);
      if (s.soundEnabled) _audio.finish();
    }
  }

  Widget _button(String label, VoidCallback? action, {IconData? icon, bool primary = false, Key? key,
      String? semanticLabel}) {
    final child = Row(mainAxisSize: MainAxisSize.min, children: [
      if (icon != null) ...[Icon(icon, size: 19), const SizedBox(width: 8)],
      Flexible(child: Text(label, textAlign: TextAlign.center)),
    ]);
    return Semantics(button: true, label: semanticLabel ?? label,
      enabled: action != null, excludeSemantics: true, onTap: action,
      child: primary ? FilledButton(key: key, onPressed: action, child: child)
        : OutlinedButton(key: key, onPressed: action, child: child));
  }
  Widget _card(Widget child, {Color? border, Color? color}) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(color: color ?? _panel, borderRadius: BorderRadius.circular(20),
      border: Border.all(color: border ?? _border)),
    child: child,
  );
  Widget _heading(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: TextStyle(color: _ink, fontSize: 27, fontWeight: FontWeight.w800)),
      const SizedBox(height: 5),
      Text(subtitle, style: TextStyle(color: _muted, fontSize: 14)),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s,
    builder: (context, _) => OverlayPortal(
      overlayLocation: OverlayChildLocation.rootOverlay,
      controller: _stage,
      overlayChildBuilder: (context) => BlockSemantics(
        child: Material(color: _bg, child: SafeArea(
          child: CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.escape): _leaveStage},
            child: Focus(autofocus: true, child: _workspace(stage: true)),
          ),
        )),
      ),
      child: _project ? ColoredBox(color: _bg, child: Center(
        child: _button('Return to teacher controls', _leaveStage, icon: Icons.fullscreen_exit),
      )) : _workspace(stage: false),
    ),
  );

  Widget _workspace({required bool stage}) => Theme(
    data: _theme,
    child: ColoredBox(key: const ValueKey('activities-background'),
      color: !stage && widget.workspaceWallpaper ? _bg.withValues(alpha: .76) : _bg,
      child: LayoutBuilder(builder: (context, constraints) {
        final narrow = constraints.maxWidth < 700;
        return Column(children: [
          Padding(padding: EdgeInsets.fromLTRB(stage ? 20 : 14, 8, stage ? 20 : 14, 8),
            child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (stage)
                _button('Exit stage', _leaveStage, icon: Icons.fullscreen_exit)
              else if (_activity != _Activity.hub) ...[
                _button('Activities', _busy ? null : () => _open(_Activity.hub), icon: Icons.arrow_back),
                _button('Projector view', _enterStage, icon: Icons.fullscreen),
              ],
              if (stage && !narrow && _activity == _Activity.race)
                _button(_arenaView ? 'Lane view' : 'Arena view',
                  () => setState(() => _arenaView = !_arenaView),
                  icon: _arenaView ? Icons.view_list_rounded : Icons.landscape_outlined),
              if (stage && browser.browserFullscreenAvailable)
                _button('Browser fullscreen', () => unawaited(browser.toggleBrowserFullscreen()),
                  icon: Icons.open_in_full),
              _button('Appearance: $_appearanceLabel',
                () => s.setAppearance(ActivityAppearance.values[
                  (s.appearance.index + 1) % ActivityAppearance.values.length]),
                icon: _dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
                key: const ValueKey('activity-appearance-toggle')),
              if (_audio.available) _button(s.soundEnabled ? 'Sound on' : 'Sound off',
                _toggleSound, icon: s.soundEnabled ? Icons.volume_up_outlined : Icons.volume_off_outlined),
              if (_audio.available && !stage && s.soundEnabled)
                _button('Volume: ${(s.soundVolume * 100).round()}%', _volumeDialog,
                  icon: Icons.tune),
              if (!stage) ...[
                DropdownButton<ActivityNames>(
                  key: const ValueKey('activity-name-format'),
                  value: s.names, onChanged: _busy ? null : (v) { if (v != null) s.setNames(v); },
                  items: const [
                    DropdownMenuItem(value: ActivityNames.english, child: Text('English names')),
                    DropdownMenuItem(value: ActivityNames.chinese, child: Text('繁體中文')),
                    DropdownMenuItem(value: ActivityNames.both, child: Text('Both names')),
                    DropdownMenuItem(value: ActivityNames.numbers, child: Text('Student numbers')),
                  ]),
                _button('${s.eligible.length}/${s.students.length} participants',
                    _busy ? null : _participants, icon: Icons.people_outline),
              ],
            ],
          )),
          if (stage && !narrow && (_activity == _Activity.race || _activity == _Activity.wheel))
            Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: _stageGame()))
          else Expanded(child: SingleChildScrollView(
            key: ValueKey('activity-scroll-${_activity.name}'),
            padding: EdgeInsets.fromLTRB(narrow ? 14 : stage ? 16 : 28, 8,
              narrow ? 14 : stage ? 16 : 28, 24),
            child: Center(child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: stage ? double.infinity : 1320),
              child: _body(narrow),
            )),
          )),
        ]);
      }),
    ),
  );

  Future<void> _participants() async {
    await showDialog<void>(context: context, builder: (context) => Theme(data: _theme, child: AlertDialog(
      title: const Text('Participants for this lesson'),
      content: SizedBox(width: 440, child: ListenableBuilder(listenable: s,
        builder: (context, _) => ListView(shrinkWrap: true, children: [
          const Text('Uncheck absent students. Changing participants resets teams and scores. No attendance records are changed.'),
          for (final student in s.students)
            CheckboxListTile(value: !s.excluded.contains(student.studentId),
              title: Text(s.label(student.studentId)),
              onChanged: (_) {
                s.toggleIncluded(student.studentId);
                if (mounted) setState(() { _winner = null; _entrants = []; _rotation = 0; });
              }),
        ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    )));
  }

  Widget _body(bool narrow) => switch (_activity) {
    _Activity.hub => _hub(narrow),
    _Activity.teams || _Activity.pairs => _teams(narrow),
    _Activity.wheel || _Activity.race || _Activity.draw => _selection(narrow),
    _Activity.order => _order(),
    _Activity.scores => _scores(narrow),
    _Activity.mystery => _mystery(narrow),
    _Activity.chance => _chance(),
  };

  Widget _hub(bool narrow) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Container(
      padding: EdgeInsets.all(narrow ? 16 : 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xff163654), Color(0xff195866), Color(0xff173b63)],
          begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('INSTRUCTOS  /  CLASSROOM LIVE', style: TextStyle(
            color: Color(0xff9bdfe9), fontWeight: FontWeight.w800, letterSpacing: 1.4, fontSize: 11)),
          const SizedBox(height: 8),
          Text('Activities Centre', style: TextStyle(color: Colors.white,
            fontSize: narrow ? 25 : 29, fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          const Text('Choose a game, organise your class or start a friendly competition.',
            style: TextStyle(color: Color(0xffd8edf7), fontSize: 14)),
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 6, children: [
            Text('${s.eligible.length} ready to play', style: const TextStyle(
              color: Color(0xffffe291), fontWeight: FontWeight.bold)),
            Text('${s.teams.length} teams · ${s.picked.length} selected', style: const TextStyle(color: Colors.white)),
          ]),
        ])),
        if (!narrow) const SizedBox(width: 180, height: 86,
          child: ClipRRect(borderRadius: BorderRadius.all(Radius.circular(14)),
            child: CustomPaint(painter: _ActivityArtwork(_Activity.race)))),
      ]),
    ),
    const SizedBox(height: 12),
    for (final category in const ['SELECT', 'ORGANISE', 'PLAY']) ...[
      Text(category, style: TextStyle(color: _muted, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
      const SizedBox(height: 7),
      LayoutBuilder(builder: (context, box) {
        final columns = narrow ? (box.maxWidth < 380 ? 1 : 2) : 3;
        final width = (box.maxWidth - (columns - 1) * 12) / columns;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final tool in _tools.where((t) => t.$5 == category))
            SizedBox(width: width, child: Semantics(button: true, label: tool.$3,
              excludeSemantics: true, onTap: () => _open(tool.$1),
              child: Material(color: _panel, borderRadius: BorderRadius.circular(18),
                child: InkWell(key: ValueKey('activity-${tool.$1.name}'),
                  borderRadius: BorderRadius.circular(18), onTap: () => _open(tool.$1),
                  child: Container(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: _border)),
                    padding: const EdgeInsets.all(10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      ClipRRect(borderRadius: BorderRadius.circular(12),
                        child: SizedBox(height: narrow ? 70 : 62, width: double.infinity,
                          child: CustomPaint(painter: _ActivityArtwork(tool.$1)))),
                      const SizedBox(height: 7),
                      Row(children: [
                        Expanded(child: Text(tool.$3, style: TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 18))),
                        Icon(Icons.arrow_forward_rounded, size: 18, color: _accent),
                      ]),
                      const SizedBox(height: 4),
                      Text(tool.$4, style: TextStyle(color: _muted, fontSize: 13)),
                    ]),
                  ),
                ),
              ),
            )),
        ]);
      }),
      const SizedBox(height: 12),
    ],
  ]);

  Widget _teams(bool narrow) {
    final pairs = _activity == _Activity.pairs;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading(pairs ? 'Partner match' : 'Team builder', 'Every included student appears exactly once.'),
      if (!_project) ...[
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (!pairs) ...[
            ChoiceChip(label: const Text('Group size'), selected: !_byCount,
              onSelected: (_) => setState(() => _byCount = false)),
            ChoiceChip(label: const Text('Number of groups'), selected: _byCount,
              onSelected: (_) => setState(() => _byCount = true)),
            for (final n in [2,3,4,5,6,8]) ChoiceChip(label: Text('$n'), selected: _size == n,
              onSelected: (_) => setState(() => _size = n)),
          ],
          _button(pairs ? 'Create pairs' : 'Randomise', s.eligible.isEmpty ? null :
            () => pairs ? s.makePairs() : s.makeTeams(_size, byCount: _byCount),
            key: const ValueKey('activity-generate-teams'), primary: true, icon: Icons.shuffle),
          if (s.teams.isNotEmpty)
            _button('Scoreboard', () => _open(_Activity.scores), icon: Icons.emoji_events_outlined),
        ]),
      ],
      const SizedBox(height: 20),
      if (s.teams.isEmpty) _card(Text('Generate teams to begin.', style: TextStyle(color: _muted, fontSize: 22))),
      LayoutBuilder(builder: (context, box) {
        final cols = narrow ? 1 : s.teams.length <= 2 ? 2 : s.teams.length <= 4 ? 2 : 3;
        final width = (box.maxWidth - (cols - 1) * 14) / cols;
        return Wrap(spacing: 14, runSpacing: 14, children: [
          for (var i = 0; i < s.teams.length; i++) SizedBox(width: width,
            child: _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 42, height: 42, decoration: BoxDecoration(
                  color: _palette[i % _palette.length], borderRadius: BorderRadius.circular(13)),
                  child: Icon(pairs ? Icons.handshake_outlined : Icons.groups_rounded, color: Colors.white)),
                const SizedBox(width: 12),
                Expanded(child: Text('${pairs ? 'Pair' : 'Team'} ${i + 1} · ${s.teams[i].length}',
                  style: TextStyle(color: _ink, fontSize: _project ? 28 : 22, fontWeight: FontWeight.bold))),
              ]),
              const SizedBox(height: 10),
              for (final id in s.teams[i]) Padding(padding: const EdgeInsets.symmetric(vertical: 5),
                child: Text(s.label(id), style: TextStyle(color: _ink, fontSize: _project ? 27 : 22))),
            ]), border: _palette[i % _palette.length])),
        ]);
      }),
    ]);
  }

  Widget _selection(bool narrow) {
    final race = _activity == _Activity.race;
    final wheel = _activity == _Activity.wheel;
    final title = race ? _raceTitle : wheel ? (_customWheel ? 'Custom wheel' : 'Name wheel') : 'Lucky draw';
    final pool = _entrants.isNotEmpty ? _entrants : _selectionCandidates;
    String label(String id) => _entryLabel(id);
    final canStart = !_busy && _selectionCandidates.isNotEmpty;
    final compactRace = pool.length > 10;
    final laneHeight = compactRace ? (_project ? 34.0 : 32.0) : (_project ? 62.0 : 48.0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading(title, race && _teamRace ? 'Race between your existing teams' : _selectionSummary),
      if (!_project) ...[
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (wheel) ...[
            ChoiceChip(label: const Text('Student names'), selected: !_customWheel,
              onSelected: _busy ? null : (_) { s.setCustomWheel(false); _clearSelectionVisual(); }),
            ChoiceChip(label: const Text('Custom entries'), selected: _customWheel,
              onSelected: _busy ? null : (_) { s.setCustomWheel(true); _clearSelectionVisual(); }),
            if (_customWheel) _button('Edit entries', _busy ? null : _editWheelEntries, icon: Icons.edit_outlined),
          ],
          if (race) ...[
            DropdownButton<_RaceTheme>(value: _raceTheme,
              onChanged: _busy ? null : (v) { if (v != null) setState(() => _raceTheme = v); },
              items: const [DropdownMenuItem(value: _RaceTheme.ducks, child: Text('Duck derby')),
                DropdownMenuItem(value: _RaceTheme.cars, child: Text('Grand prix')),
                DropdownMenuItem(value: _RaceTheme.space, child: Text('Space sprint'))]),
            ChoiceChip(label: const Text('Students'), selected: !_teamRace,
              onSelected: _busy ? null : (_) => setState(() { _teamRace = false; _entrants = []; _winner = null; })),
            ChoiceChip(label: const Text('Teams'), selected: _teamRace,
              onSelected: _busy ? null : (_) => setState(() { _teamRace = true; _entrants = []; _winner = null; })),
            DropdownButton<int>(value: _seconds, onChanged: _busy ? null : (v) => setState(() => _seconds = v ?? 5),
              items: [5,10,15,20,30].map((n) => DropdownMenuItem(value: n, child: Text('${n}s'))).toList()),
          ],
          FilterChip(label: const Text('No repeats'), selected: _customWheel ? s.customAvoidRepeats : s.avoidRepeats,
            onSelected: _busy ? null : (_customWheel ? s.setCustomAvoidRepeats : s.setAvoidRepeats)),
          _button(narrow ? 'Reset picks' : 'Reset selection history', _busy ? null : () {
            if (_customWheel) { s.resetCustomPicks(); } else { s.resetPicks(); }
            _clearSelectionVisual();
          }, icon: Icons.refresh, semanticLabel: 'Reset selection history'),
        ]),
      ],
      const SizedBox(height: 16),
      Center(child: _button(_busy ? 'In progress…' : race ? 'Start race' : wheel ? 'Spin' : 'Draw a name',
        canStart ? _start : null, primary: true, icon: Icons.play_arrow_rounded,
        key: const ValueKey('activity-start-selection'))),
      if (_busy) Center(child: _button('Cancel', _cancelSelection, icon: Icons.stop_circle_outlined)),
      if (!canStart && !_busy) Center(child: Text(_customWheel ?
        'Add entries or reset the custom selection history.' : 'No eligible entrants. Reset selections or change participants.')),
      const SizedBox(height: 14),
      if (_winner != null && !_busy) ...[
        _winnerBanner(label(_winner!), narrow: narrow),
        const SizedBox(height: 12),
      ],
      if (wheel && pool.isNotEmpty)
        Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: narrow ? 340 : _project ? 680 : 520),
          child: AspectRatio(aspectRatio: 1, child: CustomPaint(
            painter: _WheelPainter(pool.map(label).toList(), _rotation, _accent, _bg, _ink),
          )))),
      if (race) _raceTrack(pool, label, narrow, laneHeight),
      if (_activity == _Activity.draw && (_winner == null || _busy))
        _card(Center(child: ClipRRect(borderRadius: BorderRadius.circular(20),
          child: const SizedBox(width: 380, height: 180,
            child: CustomPaint(painter: _ActivityArtwork(_Activity.draw)))))),

    ]);
  }

  Widget _winnerBanner(String name, {required bool narrow, bool compact = false}) {
    return Semantics(container: true, label: 'Selected: $name', liveRegion: true,
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xff184963), Color(0xff174b56), Color(0xff173450)]),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xffffd86b), width: 1.5),
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(21),
          child: Stack(children: [
            Positioned.fill(child: IgnorePointer(child: TweenAnimationBuilder<double>(
              key: ValueKey('celebrate-$name'),
              tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 850),
              builder: (_, value, __) => CustomPaint(painter: _CelebrationPainter(value)),
            ))),
            Padding(padding: EdgeInsets.all(compact ? 10 : 22), child: Center(child:
              Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.emoji_events_rounded, color: Color(0xffffd86b), size: 30),
                const Text('SELECTED', style: TextStyle(color: Color(0xffffe291),
                  fontWeight: FontWeight.w800, letterSpacing: 2)),
                Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: compact ? 30 : narrow ? 34 : 52,
                    fontWeight: FontWeight.w900)),
              ]))),
          ]),
        ),
      ),
    );
  }

  Widget _stageGame() {
    final race = _activity == _Activity.race;
    final pool = _entrants.isNotEmpty ? _entrants : _selectionCandidates;
    String label(String id) => _entryLabel(id);
    final canStart = !_busy && _selectionCandidates.isNotEmpty;
    final finished = _winner != null && !_busy;
    final standings = [...pool];
    if (race && finished) standings.sort((a,b) {
      double position(String id) {
        final i = pool.indexOf(id);
        return racePosition(1, i < _raceOffsets.length ? _raceOffsets[i] : .5, id == _winner);
      }
      return position(b).compareTo(position(a));
    });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: _heading(race ? _raceTitle : _customWheel ? 'Custom wheel' : 'Name wheel',
          '${pool.length} entrants · ${race ? '$_seconds second race' : 'Fair random selection'}')),
        if (_busy && race && _raceCountdown > 0) Text('$_raceCountdown',
          style: TextStyle(color: _accent, fontSize: 46, fontWeight: FontWeight.w900)),
      ]),
      const SizedBox(height: 10),
      Expanded(child: race
        ? Column(children: [
            if (finished) ...[
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(flex: 2, child: _winnerBanner(label(_winner!), narrow: false, compact: true)),
                if (standings.length > 1) ...[
                  const SizedBox(width: 12),
                  Expanded(child: _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('RACE STANDINGS', style: TextStyle(color: _muted, fontWeight: FontWeight.bold)),
                    for (var i = 1; i < math.min(standings.length, 3); i++)
                      Text('${i + 1}. ${label(standings[i])}', maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: _ink, fontSize: 22, fontWeight: FontWeight.w700)),
                  ]))),
                ],
              ]),
              const SizedBox(height: 10),
            ],
            Expanded(child: LayoutBuilder(builder: (context, box) {
              final gap = pool.length > 10 ? 3.0 : 6.0;
              final lane = ((box.maxHeight - 105) / math.max(1, pool.length) - gap)
                .clamp(22.0, 68.0).toDouble();
              if (_arenaView && pool.isNotEmpty && box.maxHeight >= 180 && pool.length <= 24) {
                return _sharedCourse(pool, label);
              }
              return SingleChildScrollView(child: _raceTrack(pool, label, false, lane));
            })),
          ])
        : LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth > 850;
            final wheel = Center(child: AspectRatio(aspectRatio: 1, child: CustomPaint(
              painter: _WheelPainter(pool.map(label).toList(), _rotation, _accent, _bg, _ink))));
            final result = finished ? _winnerBanner(label(_winner!), narrow: false)
              : _card(Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.donut_large_rounded, size: 66, color: _accent),
                  const SizedBox(height: 14),
                  Text(_busy ? 'WHO WILL IT BE?' : 'READY TO SPIN',
                    textAlign: TextAlign.center, style: TextStyle(color: _ink, fontSize: 25,
                      fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  Text(_selectionSummary,
                    textAlign: TextAlign.center, style: TextStyle(color: _muted, fontSize: 17)),
                ]));
            return wide ? Row(children: [
              Expanded(flex: 3, child: wheel),
              const SizedBox(width: 18),
              Expanded(flex: 2, child: Center(child: result)),
            ]) : Column(children: [
              Expanded(child: wheel), const SizedBox(height: 8), result,
            ]);
          })),
      const SizedBox(height: 10),
      Center(child: Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _button(_busy ? 'In progress…' : race ? 'Start race' : 'Spin', canStart ? _start : null,
          primary: true, icon: Icons.play_arrow_rounded, key: const ValueKey('activity-start-selection')),
        if (_busy) _button('Cancel', _cancelSelection, icon: Icons.stop_circle_outlined),
        if (!canStart && !_busy) Text('No eligible entrants. Exit stage to reset picks.',
          style: TextStyle(color: _muted)),
      ])),
    ]);
  }

  Widget _sharedCourse(List<String> pool, String Function(String) label) {
    final progress = _raceProgress;
    final positions = List.generate(pool.length, (i) => racePosition(progress,
      i < _raceOffsets.length ? _raceOffsets[i] : .5, pool[i] == _winner));
    var leader = 0;
    for (var i = 1; i < positions.length; i++) {
      if (positions[i] > positions[leader]) leader = i;
    }
    final inRace = _busy && progress > 0;
    final finished = _winner != null && !_busy;
    final status = finished ? 'FINISH' : !_busy ? 'READY' :
      _raceCountdown > 0 ? 'GET SET · $_raceCountdown' : 'LIVE RACE';
    return Container(
      key: const ValueKey('race-track'),
      decoration: BoxDecoration(
        color: const Color(0xff10253b),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xff6289a6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9), child: Row(children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(color: inRace ? const Color(0xffc43f57) : const Color(0xff28465b),
              borderRadius: BorderRadius.circular(8)),
            child: Text(status, style: const TextStyle(color: Colors.white, fontSize: 15,
              fontWeight: FontWeight.w900, letterSpacing: 1.2))),
          const SizedBox(width: 12),
          if (inRace || finished) ...[
            SizedBox(width: 52, height: 35, child: CustomPaint(
              painter: _RacerPainter(_raceTheme, _palette[leader % _palette.length]))),
            const SizedBox(width: 8),
          ],
          Expanded(child: Text(inRace || finished ? 'LEADER · ${label(pool[leader])}' : '${pool.length} racers at the starting line',
            overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white,
              fontSize: 20, fontWeight: FontWeight.w800))),
          Text('${(progress*100).round()}%', style: const TextStyle(color: Color(0xffffe291),
            fontWeight: FontWeight.w900, fontSize: 22)),
        ])),
        LinearProgressIndicator(value: progress, color: const Color(0xffffd86b),
          backgroundColor: const Color(0xff29435d), minHeight: 4),
        Expanded(child: Semantics(image: true,
          label: 'Shared racecourse. ${pool.length} racers. $status.',
          child: SizedBox.expand(child: CustomPaint(
            painter: _CoursePainter(_raceTheme, pool.map(label).toList(), positions,
              progress, inRace || finished ? leader : -1, _busy),
          )))),
      ]),
    );
  }

  Widget _raceTrack(List<String> pool, String Function(String) label, bool narrow, double laneHeight) {
    final progress = _raceProgress;
    final positions = List.generate(pool.length, (i) => racePosition(progress,
      i < _raceOffsets.length ? _raceOffsets[i] : .5, pool[i] == _winner));
    int leader = 0;
    for (var i = 1; i < positions.length; i++) {
      if (positions[i] > positions[leader]) leader = i;
    }
    final colors = switch (_raceTheme) {
      _RaceTheme.ducks => const [Color(0xff17486a), Color(0xff126985), Color(0xff154e74)],
      _RaceTheme.cars => const [Color(0xff28323e), Color(0xff455260), Color(0xff28323e)],
      _RaceTheme.space => const [Color(0xff181b40), Color(0xff343366), Color(0xff171b3b)],
    };
    final status = !_busy ? (_winner == null ? 'READY TO RACE' : 'RACE COMPLETE')
      : _raceCountdown > 0 ? 'STARTING IN $_raceCountdown'
      : progress < .08 ? 'GO!' : 'LEADER · ${label(pool[leader])}';
    final compact = pool.length > 10;
    return Container(
      key: const ValueKey('race-track'),
      padding: EdgeInsets.all(narrow ? 10 : 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [colors.first, const Color(0xff101e32)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xff6b9aba).withValues(alpha: .65)),
      ),
      child: Column(children: [
        Row(children: [
          Icon(_raceTheme == _RaceTheme.space ? Icons.rocket_launch : _raceTheme == _RaceTheme.cars ?
            Icons.sports_motorsports : Icons.water_rounded, color: const Color(0xffffd86b), size: 28),
          const SizedBox(width: 10),
          Expanded(child: Text(status, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.white, fontSize: narrow ? 17 : 24, fontWeight: FontWeight.w900,
              letterSpacing: .8))),
          Text('${(progress * 100).round()}%', style: const TextStyle(color: Color(0xffb6e9f9), fontSize: 20, fontWeight: FontWeight.bold)),
        ]),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: progress, color: const Color(0xffffd86b), backgroundColor: const Color(0xff324760), minHeight: 5),
        const SizedBox(height: 12),
        if (pool.isEmpty) const Text('No eligible entrants. Reset picks or generate teams first.',
          style: TextStyle(color: Colors.white)),
        for (var i = 0; i < pool.length; i++) ...[
          Row(children: [
            SizedBox(width: narrow ? 94 : 180, child: Row(children: [
              Container(width: narrow ? 16 : 24, alignment: Alignment.center,
                child: Text('${i + 1}', style: const TextStyle(color: Color(0xffb6e9f9), fontWeight: FontWeight.bold))),
              const SizedBox(width: 5),
              Expanded(child: Text(label(pool[i]), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700,
                  fontSize: narrow ? 13 : _project ? math.min(20.0, laneHeight * .56) : 16))),
            ])),
            Expanded(child: LayoutBuilder(builder: (context, box) {
              final racerWidth = math.min(box.maxWidth * .24, laneHeight * 1.48);
              final travel = math.max(0.0, box.maxWidth - racerWidth - 16);
              final bob = _busy && progress > 0 ? math.sin(progress * 70 + i * .8) * 1.4 : 0.0;
              return Container(height: laneHeight, decoration: BoxDecoration(
                gradient: LinearGradient(colors: colors), borderRadius: BorderRadius.circular(8),
                border: Border.all(color: progress > 0 && i == leader ?
                  const Color(0xffffd86b) : Colors.white.withValues(alpha: .12))),
                child: ClipRRect(borderRadius: BorderRadius.circular(7), child: Stack(children: [
                  Positioned.fill(child: CustomPaint(painter: _TrackPainter(_raceTheme, progress, i))),
                  Positioned(right: 0, top: 0, bottom: 0, width: 16, child: CustomPaint(painter: _FinishPainter())),
                  Positioned(left: travel * positions[i], top: 1 + bob, bottom: 1 - bob, width: racerWidth,
                    child: CustomPaint(painter: _RacerPainter(_raceTheme, _palette[i % _palette.length]))),
                ])),
              );
            })),
          ]),
          SizedBox(height: compact ? 3 : 6),
        ],
      ]),
    );
  }

  Widget _order() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _heading('Speaking order', 'Randomise a queue for presentations and classroom discussion.'),
    const SizedBox(height: 16),
    if (!_project) Wrap(spacing: 8, runSpacing: 8, children: [
      _button('Generate order', s.eligible.isEmpty ? null : s.makeOrder, primary: true, icon: Icons.shuffle),
      _button('Next speaker', s.order.isEmpty ? null : s.nextSpeaker, icon: Icons.skip_next),
    ]),
    const SizedBox(height: 16),
    for (var i = 0; i < s.order.length; i++) Padding(padding: const EdgeInsets.only(bottom: 8),
      child: _card(Row(children: [
        Text('${i + 1}'.padLeft(2, '0'), style: TextStyle(color: _accent, fontSize: 27, fontWeight: FontWeight.bold)),
        const SizedBox(width: 12), Icon(Icons.record_voice_over_rounded, color: _palette[i % _palette.length], size: 24),
        const SizedBox(width: 12), Expanded(child: Text(s.label(s.order[i]), style: TextStyle(color: _ink, fontSize: 26))),
        if (i == 0) Text('NOW', style: TextStyle(color: _accent, fontWeight: FontWeight.bold)),
      ]))),
  ]);

  Widget _scores(bool narrow) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _heading('Team scoreboard', 'Lesson-local points, separate from grades and participation.'),
    const SizedBox(height: 16),
    if (s.teams.isEmpty) _button('Create teams first', () => _open(_Activity.teams), primary: true),
    if (!_project && s.teams.isNotEmpty) _button('Reset scores', s.resetScores, icon: Icons.refresh),
    const SizedBox(height: 16),
    for (var i = 0; i < s.teams.length; i++) Padding(padding: const EdgeInsets.only(bottom: 12),
      child: _card(Wrap(spacing: 20, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(width: narrow ? 125 : 240, child: Row(children: [
          Icon(s.scores[i] > 0 && s.scores[i] == s.scores.reduce(math.max) ? Icons.emoji_events_rounded : Icons.shield_rounded,
            color: _palette[i % _palette.length], size: 30),
          const SizedBox(width: 9), Expanded(child: Text('Team ${i + 1}', style: TextStyle(color: _ink,
            fontSize: narrow ? 19 : 28, fontWeight: FontWeight.bold))),
        ])),
        Semantics(container: true, label: 'Team ${i + 1} score: ${s.scores[i]}', excludeSemantics: true,
          child: Container(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 4),
            decoration: BoxDecoration(color: _palette[i % _palette.length].withValues(alpha: .13),
              borderRadius: BorderRadius.circular(13)),
            child: Text('${s.scores[i]}', style: TextStyle(color: _ink, fontSize: 46, fontWeight: FontWeight.w900)))),
        if (!_project) ...[
          _button('−1', () => s.score(i, -1)),
          _button('+1', () => s.score(i, 1), primary: true, semanticLabel: 'Add one point to team ${i + 1}'),
          _button('+5', () => s.score(i, 5)),
        ],
      ]), border: _palette[i % _palette.length])),
  ]);

  Widget _mystery(bool narrow) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _heading('Mystery challenges', 'Choose a number to reveal a speaking task.'),
    const SizedBox(height: 14),
    if (!_project) _button('Reset boxes', () => setState(_revealed.clear), icon: Icons.refresh),
    const SizedBox(height: 14),
    LayoutBuilder(builder: (context, box) {
      final cols = narrow ? 2 : 3;
      final width = (box.maxWidth - (cols - 1) * 12) / cols;
      return Wrap(spacing: 12, runSpacing: 12, children: [
        for (var i = 0; i < _challenges.length; i++) SizedBox(width: width, child: InkWell(
          onTap: () => setState(() => _revealed.add(i)),
          child: _card(SizedBox(height: narrow ? 150 : 180, child: Center(child:
            _revealed.contains(i) ? Text(_challenges[i], textAlign: TextAlign.center,
              style: TextStyle(color: _ink, fontSize: narrow ? 18 : 24, fontWeight: FontWeight.bold))
              : Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 110, height: 72, child: ClipRRect(borderRadius: BorderRadius.circular(14),
                  child: CustomPaint(painter: _ActivityArtwork(_Activity.mystery)))),
                const SizedBox(height: 8),
                Text('Box ${i + 1}', style: TextStyle(color: _ink, fontSize: 24, fontWeight: FontWeight.w800)),
              ]))), border: _palette[i]),
        )),
      ]);
    }),
  ]);

  Widget _chance() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    _heading('Chance tools', 'Roll a die or flip a coin to make a quick decision.'),
    const SizedBox(height: 24),
    _card(Center(child: Column(children: [
      SizedBox(width: 124, height: 124, child: CustomPaint(painter: _DiceFacePainter(_die ?? 6))),
      const SizedBox(height: 8),
      Text(_die == null ? 'Ready to roll' : '$_die', style: TextStyle(color: _ink, fontSize: 28, fontWeight: FontWeight.bold)),
      _button('Roll dice', () => setState(() => _die = _random.nextInt(6) + 1), primary: true),
      const SizedBox(height: 28),
      Container(width: 100, height: 100, decoration: BoxDecoration(shape: BoxShape.circle,
        gradient: const RadialGradient(colors: [Color(0xffffefab), Color(0xffd7a238)]),
        border: Border.all(color: const Color(0xffa97022), width: 4)),
        child: Icon(_coin == 'Tails' ? Icons.star_rounded : Icons.account_balance_rounded,
          size: 48, color: const Color(0xff845c23))),
      const SizedBox(height: 8),
      Text(_coin ?? 'Ready to flip', style: TextStyle(color: _accent, fontSize: 30, fontWeight: FontWeight.bold)),
      _button('Flip coin', () => setState(() => _coin = _random.nextBool() ? 'Heads' : 'Tails'), primary: true),
    ]))),
  ]);
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter(this.labels, this.angle, this.rim, this.hub, this.pointerColor);
  final List<String> labels;
  final double angle;
  final Color rim, hub, pointerColor;
  @override
  void paint(Canvas canvas, Size size) {
    if (labels.isEmpty) return;
    final c = size.center(Offset.zero);
    final r = size.shortestSide * .46;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c.translate(0, 5), r + 8, Paint()..color = const Color(0x33000000));
    canvas.drawCircle(c, r + 5, Paint()..color = const Color(0xff203852));
    final sweep = math.pi * 2 / labels.length;
    for (var i = 0; i < labels.length; i++) {
      final start = angle + i * sweep;
      final color = _palette[i % _palette.length];
      canvas.drawArc(rect, start, sweep, true, Paint()..shader = RadialGradient(
        colors: [Color.lerp(color, Colors.white, .15)!, color, Color.lerp(color, Colors.black, .22)!],
        stops: const [0, .65, 1]).createShader(rect));
      canvas.drawLine(c, c + Offset(math.cos(start)*r, math.sin(start)*r),
        Paint()..color = const Color(0x66ffffff)..strokeWidth = 1.5);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(start + sweep / 2);
      final text = TextPainter(text: TextSpan(text: labels[i], style: TextStyle(
        color: Colors.white, fontFamily: appFontFamily,
        fontWeight: FontWeight.bold, fontSize: labels.length > 18 ? 10 : 15)),
        maxLines: 1, ellipsis: '…', textDirection: TextDirection.ltr)..layout(maxWidth: r * .68);
      text.paint(canvas, Offset(r * .24, -text.height / 2));
      canvas.restore();
    }
    canvas.drawCircle(c, r, Paint()..color = rim..style = PaintingStyle.stroke..strokeWidth = 3);
    for (var i = 0; i < 40; i++) {
      final a = i * math.pi / 20;
      final point = c + Offset(math.cos(a)*(r+3), math.sin(a)*(r+3));
      canvas.drawCircle(point, 2.5, Paint()..color = i.isEven ? const Color(0xffffe291) : rim);
    }
    canvas.drawCircle(c, r * .19, Paint()..color = const Color(0xffd9b95c));
    canvas.drawCircle(c, r * .15, Paint()..color = hub);
    final pointer = Path()..moveTo(c.dx - 15, c.dy - r - 8)..lineTo(c.dx + 15, c.dy - r - 8)
      ..lineTo(c.dx, c.dy - r + 19)..close();
    canvas.drawPath(pointer, Paint()..color = pointerColor);
  }
  @override
  bool shouldRepaint(covariant _WheelPainter oldDelegate) => true;
}

/// Local vector racers: consistent graphics without network assets.
class _RacerPainter extends CustomPainter {
  const _RacerPainter(this.theme, this.team);
  final _RaceTheme theme;
  final Color team;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 44);
    final p = Paint()..isAntiAlias = true;
    canvas.drawOval(const Rect.fromLTWH(6,36,53,6), p..color = const Color(0x6607192c));
    switch (theme) {
      case _RaceTheme.ducks:
        canvas.drawOval(const Rect.fromLTWH(4,18,42,20), p..shader =
          const LinearGradient(colors: [Color(0xffffef80), Color(0xffffae16)],
            begin: Alignment.topCenter, end: Alignment.bottomCenter).createShader(const Rect.fromLTWH(4,18,42,20)));
        p.shader = null;
        canvas.drawCircle(const Offset(40,14), 12, p..color = const Color(0xffffdf59));
        canvas.drawOval(const Rect.fromLTWH(46,13,15,7), p..color = const Color(0xfff48b26));
        canvas.drawCircle(const Offset(44,11), 2.6, p..color = const Color(0xff172335));
        canvas.drawCircle(const Offset(45,10), .9, p..color = Colors.white);
        canvas.drawOval(const Rect.fromLTWH(14,23,21,11), p..color = const Color(0xffeda415));
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(29,3,22,7), const Radius.circular(4)), p..color = team);
        canvas.drawOval(const Rect.fromLTWH(25,8,30,3), p..color = team);
        break;
      case _RaceTheme.cars:
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(4,18,55,16), const Radius.circular(6)), p..color = team);
        final roof = Path()..moveTo(17,18)..lineTo(25,8)..lineTo(42,8)..lineTo(51,18)..close();
        canvas.drawPath(roof,p..color=const Color(0xffb9eaff));
        canvas.drawRect(const Rect.fromLTWH(6,24,49,3),p..color=Colors.white.withValues(alpha:.65));
        for (final x in [17.0,47.0]) {
          canvas.drawCircle(Offset(x,34),7,p..color=const Color(0xff111827));
          canvas.drawCircle(Offset(x,34),3,p..color=const Color(0xff9aafc1));
        }
        canvas.drawOval(const Rect.fromLTWH(53,19,7,5),p..color=const Color(0xffffee8a));
        break;
      case _RaceTheme.space:
        final rocket = Path()..moveTo(12,12)..quadraticBezierTo(39,4,61,22)
          ..quadraticBezierTo(39,40,12,32)..close();
        canvas.drawPath(rocket,p..color=const Color(0xffdceeff));
        canvas.drawPath(Path()..moveTo(12,12)..lineTo(5,3)..lineTo(28,9)..close(),p..color=team);
        canvas.drawPath(Path()..moveTo(12,32)..lineTo(5,41)..lineTo(28,35)..close(),p..color=team);
        canvas.drawCircle(const Offset(38,22),7,p..color=team);
        canvas.drawCircle(const Offset(38,22),4,p..color=const Color(0xff92e9ff));
        canvas.drawPath(Path()..moveTo(12,17)..lineTo(0,22)..lineTo(12,27)..close(),p..color=const Color(0xffffb23d));
        break;
    }
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant _RacerPainter oldDelegate) => oldDelegate.theme != theme || oldDelegate.team != team;
}
class _TrackPainter extends CustomPainter {
  const _TrackPainter(this.theme,this.progress,this.lane);
  final _RaceTheme theme;
  final double progress;
  final int lane;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0x55c2ecff)..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;
    final shift = (progress * 180 + lane * 13) % 45;
    for (double x = -45 - shift; x < size.width; x += 45) {
      if (theme == _RaceTheme.ducks) {
        final y = size.height * .68;
        canvas.drawPath(Path()..moveTo(x,y)..quadraticBezierTo(x+10,y-5,x+20,y)
          ..quadraticBezierTo(x+30,y+5,x+40,y),p);
      } else if (theme == _RaceTheme.cars) {
        canvas.drawLine(Offset(x,size.height*.5),Offset(x+18,size.height*.5),p);
      } else {
        canvas.drawCircle(Offset(x+12,size.height*(.2+(lane%3)*.24)),1.5,p);
      }
    }
  }
  @override
  bool shouldRepaint(covariant _TrackPainter oldDelegate) =>
    oldDelegate.theme != theme || oldDelegate.progress != progress || oldDelegate.lane != lane;
}
class _FinishPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const unit = 10.0;
    final p = Paint();
    for (var y = 0; y * unit < size.height; y++) {
      for (var x = 0; x < 2; x++) {
        canvas.drawRect(Rect.fromLTWH(x*unit,y*unit,unit,unit),
          p..color = (x+y).isEven ? Colors.white : const Color(0xff172335));
      }
    }
  }
  @override
  bool shouldRepaint(covariant _FinishPainter oldDelegate) => false;
}

class _CelebrationPainter extends CustomPainter {
  const _CelebrationPainter(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(17);
    final p = Paint();
    for (var i = 0; i < 72; i++) {
      final x = random.nextDouble() * size.width;
      final y = (random.nextDouble() * size.height * .7 + progress * size.height * .5) % size.height;
      if (x > size.width * .30 && x < size.width * .70) continue;
      p.color = _palette[i % _palette.length].withValues(alpha: .7);
      canvas.save();
      canvas.translate(x,y);
      canvas.rotate(random.nextDouble() * 6 + progress * 2);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-3,-2,7,4), const Radius.circular(1)),p);
      canvas.restore();
    }
  }
  @override
  bool shouldRepaint(covariant _CelebrationPainter oldDelegate) => oldDelegate.progress != progress;
}

/// Compact illustrated game covers, drawn locally to preserve offline previews.
class _DiceFacePainter extends CustomPainter {
  const _DiceFacePainter(this.value);
  final int value;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    final face = Rect.fromLTWH(size.width*.12,size.height*.08,size.width*.76,size.height*.76);
    final shadow = RRect.fromRectAndRadius(face.shift(Offset(0,size.height*.08)),const Radius.circular(18));
    canvas.drawRRect(shadow,p..color=const Color(0xffa6b9c8));
    canvas.drawRRect(RRect.fromRectAndRadius(face,const Radius.circular(18)),
      p..shader=const LinearGradient(colors:[Colors.white,Color(0xffd9e8f4)],
        begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(face));
    p.shader=null;
    final c=face.center; final dx=face.width*.26; final dy=face.height*.26;
    final points=<Offset>[
      if(value.isOdd)c,
      if(value>=2)...[c+Offset(-dx,-dy),c+Offset(dx,dy)],
      if(value>=4)...[c+Offset(dx,-dy),c+Offset(-dx,dy)],
      if(value==6)...[c+Offset(-dx,0),c+Offset(dx,0)],
    ];
    for(final dot in points) {
      canvas.drawCircle(dot,face.width*.075,p..color=const Color(0xff23446b));
    }
  }
  @override
  bool shouldRepaint(covariant _DiceFacePainter oldDelegate)=>oldDelegate.value!=value;
}

class _ActivityArtwork extends CustomPainter {
  const _ActivityArtwork(this.activity);
  final _Activity activity;
  @override
  void paint(Canvas canvas, Size size) {
    final p=Paint();
    final colors=switch(activity){
      _Activity.wheel=>const [Color(0xff28365f),Color(0xff704ab1)],
      _Activity.race=>const [Color(0xff16466b),Color(0xff1496ac)],
      _Activity.draw=>const [Color(0xff59336f),Color(0xffae5288)],
      _Activity.teams=>const [Color(0xff125c62),Color(0xff249b80)],
      _Activity.pairs=>const [Color(0xff205b67),Color(0xff2c8d9a)],
      _Activity.order=>const [Color(0xff34477f),Color(0xff5c85bb)],
      _Activity.scores=>const [Color(0xff674522),Color(0xffa87837)],
      _Activity.mystery=>const [Color(0xff44337b),Color(0xff8a54af)],
      _=>const [Color(0xff2e4c73),Color(0xff5089a6)],
    };
    final rect=Offset.zero&size;
    canvas.drawRect(rect,p..shader=LinearGradient(colors:colors,
      begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(rect));p.shader=null;
    final c=size.center(Offset.zero);
    final r=math.min(size.height*.41,size.width*.23);
    // Atmospheric spotlights and floor shadow provide depth, without external art.
    for(final x in [.16,.84]){
      canvas.drawPath(Path()..moveTo(size.width*x,0)..lineTo(c.dx-r*.8,size.height)
        ..lineTo(c.dx+r*.8,size.height)..close(),p..color=const Color(0x10ffffff));
    }
    canvas.drawOval(Rect.fromCenter(center:Offset(c.dx,c.dy+r*.88),width:r*3.8,height:r*.28),
      p..color=const Color(0x33091422));
    for(var i=0;i<12;i++){
      final x=size.width*(i+.5)/12;
      canvas.drawCircle(Offset(x,size.height*(.15+.65*((i*7)%12)/12)),i%3==0?2.2:1.2,
        p..color=const Color(0x44ffffff));
    }
    if(activity==_Activity.wheel){
      canvas.drawCircle(c.translate(0,2),r+3,p..color=const Color(0xff16263f));
      for(var i=0;i<8;i++){
        final color=_palette[i%_palette.length];
        final circle=Rect.fromCircle(center:c,radius:r);
        canvas.drawArc(circle,i*math.pi/4,math.pi/4,true,p..shader=RadialGradient(
          colors:[Color.lerp(color,Colors.white,.3)!,color,Color.lerp(color,Colors.black,.22)!]).createShader(circle));
        p.shader=null;
      }
      canvas.drawCircle(c,r,p..color=const Color(0xffffe291)..style=PaintingStyle.stroke..strokeWidth=2.5);
      p.style=PaintingStyle.fill;
      for(var i=0;i<16;i++){
        final a=i*math.pi/8;
        canvas.drawCircle(c+Offset(math.cos(a)*r,math.sin(a)*r),1.5,p..color=Colors.white);
      }
      canvas.drawCircle(c,r*.22,p..color=const Color(0xffffe291));
      canvas.drawPath(Path()..moveTo(c.dx-5,c.dy-r-3)..lineTo(c.dx+5,c.dy-r-3)
        ..lineTo(c.dx,c.dy-r+8)..close(),p..color=Colors.white);
    }else if(activity==_Activity.race){
      for(var i=0;i<5;i++){
        final y=size.height*(i+.5)/5;
        for(double x=0;x<size.width;x+=36){
          canvas.drawPath(Path()..moveTo(x,y)..quadraticBezierTo(x+9,y-3,x+18,y)
            ..quadraticBezierTo(x+27,y+3,x+36,y),p..color=const Color(0x55c4f7ff)
            ..style=PaintingStyle.stroke..strokeWidth=1.2);
        }
      }
      p.style=PaintingStyle.fill;
      for(var i=0;i<3;i++){
        canvas.save();
        final w=r*1.95; final h=r*1.35;
        canvas.translate(size.width*(.18+i*.24)-w*.5,size.height*(.18+i*.19));
        _RacerPainter(_RaceTheme.ducks,_palette[i]).paint(canvas,Size(w,h));canvas.restore();
      }
    }else if(activity==_Activity.teams||activity==_Activity.pairs){
      final count=activity==_Activity.pairs?2:3;
      for(var i=0;i<count;i++){
        final x=c.dx+(i-(count-1)/2)*r*1.08;
        final color=[const Color(0xff9de7d5),const Color(0xffffe291),const Color(0xffa4c7ff)][i];
        final body=Rect.fromCenter(center:Offset(x,c.dy+r*.32),width:r*.91,height:r*.93);
        canvas.drawRRect(RRect.fromRectAndRadius(body,Radius.circular(r*.34)),p..shader=
          LinearGradient(colors:[color,Color.lerp(color,Colors.black,.28)!],
            begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(body));p.shader=null;
        canvas.drawCircle(Offset(x,c.dy-r*.48),r*.37,p..color=color);
        canvas.drawCircle(Offset(x-r*.10,c.dy-r*.56),r*.11,p..color=const Color(0x66ffffff));
      }
      if(activity==_Activity.pairs){
        canvas.drawLine(Offset(c.dx-r*.22,c.dy+r*.25),Offset(c.dx+r*.22,c.dy+r*.25),
          p..color=const Color(0xffffe291)..strokeWidth=3);
      }
    }else if(activity==_Activity.scores){
      final cup=Rect.fromCenter(center:c.translate(0,-r*.19),width:r*1.05,height:r*.95);
      for(final sign in [-1,1]){
        canvas.drawOval(Rect.fromCenter(center:Offset(c.dx+sign*r*.6,c.dy-r*.3),
          width:r*.57,height:r*.72),p..color=const Color(0xffffdc72)..style=PaintingStyle.stroke..strokeWidth=3);
      }
      p.style=PaintingStyle.fill;
      canvas.drawRRect(RRect.fromRectAndRadius(cup,Radius.circular(r*.28)),p..shader=
        const LinearGradient(colors:[Color(0xfffff0a9),Color(0xffc88b29)]).createShader(cup));p.shader=null;
      canvas.drawRect(Rect.fromCenter(center:c.translate(0,r*.42),width:r*.25,height:r*.45),p..color=const Color(0xffdba646));
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center:c.translate(0,r*.72),width:r*.95,height:r*.28),
        const Radius.circular(4)),p..color=const Color(0xffffdc72));
    }else if(activity==_Activity.order){
      for(var i=0;i<3;i++){
        final y=c.dy+(i-1)*r*.52;
        canvas.drawCircle(Offset(c.dx-r*.8,y),r*.17,p..color=const Color(0xffffdf84));
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(c.dx-r*.47,y-r*.12,r*(1.5-i*.22),r*.24),
          const Radius.circular(4)),p..color=const Color(0xffd9e7fb));
      }
    }else if(activity==_Activity.mystery){
      final box=Rect.fromCenter(center:c.translate(0,r*.12),width:r*1.6,height:r*1.26);
      canvas.drawRRect(RRect.fromRectAndRadius(box,const Radius.circular(6)),p..color=const Color(0xffd996cc));
      final lid=Rect.fromCenter(center:c.translate(0,-r*.52),width:r*1.8,height:r*.35);
      canvas.drawRRect(RRect.fromRectAndRadius(lid,const Radius.circular(4)),p..color=const Color(0xffffdf84));
      canvas.drawRect(Rect.fromCenter(center:box.center,width:r*.29,height:box.height),p);
      for(final sign in [-1,1]){
        canvas.drawOval(Rect.fromCenter(center:Offset(c.dx+sign*r*.25,c.dy-r*.76),width:r*.57,height:r*.38),
          p..color=const Color(0xffffdf84)..style=PaintingStyle.stroke..strokeWidth=2.8);
      }
      p.style=PaintingStyle.fill;
    }else if(activity==_Activity.draw){
      for(var i=0;i<3;i++){
        canvas.save();canvas.translate(c.dx+(i-1)*r*.53,c.dy);canvas.rotate((i-1)*.18);
        final ticket=Rect.fromCenter(center:Offset.zero,width:r*.98,height:r*1.42);
        canvas.drawRRect(RRect.fromRectAndRadius(ticket,const Radius.circular(5)),p..color=const Color(0xff16263f));
        canvas.drawRRect(RRect.fromRectAndRadius(ticket.shift(const Offset(0,-2)),const Radius.circular(5)),
          p..color=[const Color(0xffd5b8ff),const Color(0xffffdf84),const Color(0xff9de7d5)][i]);
        for(var j=0;j<3;j++)canvas.drawLine(Offset(-r*.26,-r*.18+j*r*.22),Offset(r*.26,-r*.18+j*r*.22),
          p..color=const Color(0xff5b487b)..strokeWidth=1.8);
        canvas.restore();
      }
    }else{
      canvas.save();canvas.translate(c.dx-r*1.13,c.dy-r*.8);canvas.rotate(-.13);
      _DiceFacePainter(5).paint(canvas,Size(r*1.62,r*1.62));canvas.restore();
      canvas.drawCircle(c.translate(r*.65,0),r*.69,p..color=const Color(0xffa9762c));
      final coin=Rect.fromCircle(center:c.translate(r*.65,-2),radius:r*.63);
      canvas.drawCircle(coin.center,r*.63,p..shader=const RadialGradient(
        colors:[Color(0xfffff3b2),Color(0xffd6a13a)]).createShader(coin));p.shader=null;
      canvas.drawCircle(coin.center,r*.43,p..color=const Color(0xffab7829)..style=PaintingStyle.stroke..strokeWidth=1.5);
      p.style=PaintingStyle.fill;
    }
  }
  @override
  bool shouldRepaint(covariant _ActivityArtwork oldDelegate)=>oldDelegate.activity!=activity;
}

/// One continuous scenic course, with the same fair trajectories as lane view.
/// The labels and all entrants are drawn together, without independent bars.
class _CoursePainter extends CustomPainter {
  const _CoursePainter(this.theme,this.labels,this.positions,this.progress,this.leader,this.running);
  final _RaceTheme theme;
  final List<String> labels;
  final List<double> positions;
  final double progress;
  final int leader;
  final bool running;
  @override
  void paint(Canvas canvas, Size size) {
    if (labels.isEmpty || size.width < 100 || size.height < 40) return;
    final p = Paint();
    final palette = switch (theme) {
      _RaceTheme.ducks => const [Color(0xff15627e), Color(0xff0c91a0), Color(0xff125875)],
      _RaceTheme.cars => const [Color(0xff313b49), Color(0xff4b5866), Color(0xff273342)],
      _RaceTheme.space => const [Color(0xff171a3e), Color(0xff443b78), Color(0xff181a3c)],
    };
    final rect = Offset.zero & size;
    canvas.drawRect(rect,p..shader=LinearGradient(colors:palette,
      begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(rect));
    p.shader=null;
    final edge = math.min(22.0, size.height*.06);
    final row = (size.height-edge*2)/labels.length;
    final spriteHeight = math.min(72.0,row*.92);
    final spriteWidth = spriteHeight*64/44;
    final tagWidth = math.min(150.0, math.max(65.0,size.width*.115));
    final start = tagWidth+12;
    final finish = size.width-34;
    final travel = math.max(0.0,finish-start-spriteWidth);
    // Distant scenery and moving surface details, independent of outcome.
    final random = math.Random(28);
    for (var i=0;i<110;i++) {
      final x=(random.nextDouble()*size.width-progress*size.width*.12)%size.width;
      final y=edge+random.nextDouble()*(size.height-2*edge);
      p.color=Colors.white.withValues(alpha: .09+random.nextDouble()*.13);
      if(theme==_RaceTheme.ducks){
        canvas.drawOval(Rect.fromCenter(center:Offset(x,y),width:22+random.nextDouble()*42,height:2.2),p);
      }else if(theme==_RaceTheme.space){
        canvas.drawCircle(Offset(x,y),.7+random.nextDouble()*1.5,p);
      }else{
        canvas.drawLine(Offset(x,y),Offset(x+16,y),p..strokeWidth=1);
      }
    }
    final bank=theme==_RaceTheme.ducks?const Color(0xff2b675e):
      theme==_RaceTheme.cars?const Color(0xff202935):const Color(0xff11172c);
    canvas.drawRect(Rect.fromLTWH(0,0,size.width,edge),p..color=bank);
    canvas.drawRect(Rect.fromLTWH(0,size.height-edge,size.width,edge),p);
    // Course markers, not lane divisions.
    for(final fraction in [.25,.5,.75]){
      final x=start+travel*fraction;
      for(double y=edge;y<size.height-edge;y+=17){
        canvas.drawLine(Offset(x,y),Offset(x,math.min(y+7,size.height-edge)),
          p..color=Colors.white.withValues(alpha:.20)..strokeWidth=1.5);
      }
    }
    canvas.drawLine(Offset(start,edge),Offset(start,size.height-edge),
      p..color=const Color(0x88ffffff)..strokeWidth=2);
    const check=9.0;
    for(var y=0;y*check<size.height;y++){
      for(var x=0;x<2;x++){
        canvas.drawRect(Rect.fromLTWH(finish+x*check,y*check,check,check),
          p..color=(x+y).isEven?Colors.white:const Color(0xff172335));
      }
    }
    for(var i=0;i<labels.length;i++){
      final y=edge+row*(i+.5);
      final x=start+positions[i]*travel;
      final color=_palette[i%_palette.length];
      final isLeader=i==leader;
      // Trailing wakes and coloured identity chips follow the actual racer.
      if(progress>0){
        for(var j=0;j<3;j++){
          final wake=Path()..moveTo(x-4-j*13,y)
            ..quadraticBezierTo(x-14-j*13,y-5-j*2,x-25-j*13,y+1);
          canvas.drawPath(wake,p..color=Colors.white.withValues(alpha:.18-j*.04)
            ..style=PaintingStyle.stroke..strokeWidth=2);
        }
        p.style=PaintingStyle.fill;
      }
      final bob=running&&progress>0?math.sin(progress*60+i)*1.2:0.0;
      canvas.save();
      canvas.translate(x,y-spriteHeight/2+bob);
      if(isLeader){
        canvas.drawOval(Rect.fromCenter(center:Offset(spriteWidth*.5,spriteHeight*.5),
          width:spriteWidth+6,height:spriteHeight+4),p..color=const Color(0x66ffde70));
      }
      _RacerPainter(theme,color).paint(canvas,Size(spriteWidth,spriteHeight));
      canvas.restore();
      final font=math.min(18.0,math.max(9.0,row*.46));
      final text=TextPainter(text:TextSpan(text:labels[i],style:TextStyle(
        color:Colors.white,fontFamily:appFontFamily,fontSize:font,fontWeight:FontWeight.w700)),
        textDirection:TextDirection.ltr,maxLines:1,ellipsis:'…')..layout(maxWidth:tagWidth-15);
      final tag=Rect.fromLTWH(math.max(2.0,x-tagWidth-6),y-text.height/2-3,
        math.min(tagWidth,text.width+15),text.height+6);
      final pill=RRect.fromRectAndRadius(tag,const Radius.circular(7));
      canvas.drawRRect(pill,p..color=const Color(0xee10283e));
      canvas.drawRRect(pill,p..color=isLeader?const Color(0xffffdc72):color
        ..style=PaintingStyle.stroke..strokeWidth=isLeader?2:1);
      p.style=PaintingStyle.fill;
      text.paint(canvas,Offset(tag.left+7,y-text.height/2));
      text.dispose();
    }
  }
  @override
  bool shouldRepaint(covariant _CoursePainter oldDelegate)=>true;
}
