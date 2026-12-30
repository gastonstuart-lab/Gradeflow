/// GradeFlow OS — Teach Surface
///
/// Classroom-safe teaching mode.  Designed for front-of-class projection
/// on Surface Pro, iPad, or any large screen.
///
/// STRICT privacy rules enforced here:
///   - No personal messages shown
///   - No admin alerts shown
///   - No private student data exposed
///   - No staff-only surfaces visible
///
/// What IS available:
///   - Full-screen Whiteboard (primary surface)
///   - Countdown Timer
///   - Name/Group picker
///   - Quick file access (display-only)
///   - Quick poll
///   - Teaching mode toolbar

import 'dart:async';
import 'dart:ui' as ui;
import 'package:gradeflow/os/activities/activity_session.dart';
import 'package:gradeflow/os/activities/activity_library.dart';
import 'package:gradeflow/services/local_activity_library_store.dart';
import 'package:gradeflow/os/activities/activities_centre.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/surfaces/classroom_presentation_view.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/screens/teacher_whiteboard_screen.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
import 'package:gradeflow/widgets/teacher_appearance_overlay.dart';

class TeachSurface extends StatefulWidget {
  const TeachSurface({super.key, this.openActivities = false});
  final bool openActivities;

  @override
  State<TeachSurface> createState() => _TeachSurfaceState();
}

class _TeachSurfaceState extends State<TeachSurface> {
  late _TeachTool _activeTool = widget.openActivities ? _TeachTool.groups : _TeachTool.timer;
  final _workspacePointer = ValueNotifier<Offset?>(null);

  @override
  void didUpdateWidget(covariant TeachSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.openActivities != widget.openActivities) {
      _activeTool = widget.openActivities ? _TeachTool.groups : _TeachTool.timer;
    }
  }
  String? _observedClassId;
  String? _observedOwner;
  ActivitySession? _activities;
  bool _loadingContext = false;
  String? _contextError;
  Class? _activeClass;
  List<Student> _roster = const <Student>[];
  final TextEditingController _pollQuestionCtrl =
      TextEditingController(text: 'Quick check-in');
  _PollMode _pollMode = _PollMode.abcd;
  Map<String, int> _pollCounts = _initialPollCounts(_PollMode.abcd);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<GradeFlowOSController>().setSurface(OSSurface.teach);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final osActiveClassId =
        Provider.of<GradeFlowOSController>(context).activeClassId;
    final classService = Provider.of<ClassService?>(context);
    final fallbackClassId =
        classService != null && classService.activeClasses.isNotEmpty
            ? classService.activeClasses.first.classId
            : null;
    final activeClassId =
        (osActiveClassId != null && osActiveClassId.trim().isNotEmpty)
            ? osActiveClassId
            : fallbackClassId;
    final owner = context.watch<AuthService?>()?.currentUser?.userId;
    if (_observedClassId == activeClassId && _observedOwner == owner) {
      if (activeClassId == null) {
        _loadingContext = classService?.isLoading == true;
      }
      return;
    }
    _observedClassId = activeClassId;
    _observedOwner = owner;
    _activities?.dispose();
    _activities = null;
    if (activeClassId == null || activeClassId.trim().isEmpty) {
      _loadingContext = classService?.isLoading == true;
      _contextError = null;
      _activeClass = null;
      _roster = const <Student>[];
    } else {
      _loadingContext = true;
      _contextError = null;
      _activeClass = null;
      _roster = const <Student>[];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_loadTeachContext(activeClassId, owner));
      }
    });
  }

  @override
  void dispose() {
    _activities?.dispose();
    _pollQuestionCtrl.dispose();
    _workspacePointer.dispose();
    super.dispose();
  }

  void _exitTeachMode() {
    final os = context.read<GradeFlowOSController>();
    if (os.presenterMode) {
      final restoreRoute = os.exitPresenterMode();
      context.go(restoreRoute);
      return;
    }
    final classId = _observedClassId;
    if (classId != null && classId.trim().isNotEmpty) {
      os.setSurface(
            OSSurface.classWorkspace,
            classId: classId,
          );
      context.go('${AppRoutes.osClass}/$classId');
      return;
    }

    os.setSurface(OSSurface.home);
    context.go(AppRoutes.osHome);
  }

  @override
  Widget build(BuildContext context) {
    const teachBg = OSColors.teachBg;
    final presenterMode =
        Provider.of<GradeFlowOSController?>(context)?.presenterMode ?? false;

    final appearance = context.watch<TeacherAppearanceController?>();
    final isCustomPhoto =
        appearance?.background == 'custom' && appearance?.customImageBytes != null;
    // Keep personal custom photos suppressed during Presenter Mode, while
    // preserving saved abstract workspace presets in the Activities hub
    // per the existing Teach Mode contract.
    final wallpaper = TeacherAppearanceController.hasVisibleAmbient(
      appearance,
      presenterMode: presenterMode && isCustomPhoto,
    );
    return Scaffold(
      backgroundColor: wallpaper ? Theme.of(context).scaffoldBackgroundColor : teachBg,
      body: Stack(fit: StackFit.expand, children: [
        if (wallpaper) TeacherAppearanceOverlay(
          key: const ValueKey('teach-workspace-wallpaper'),
          pointer: _workspacePointer,
          presenterMode: presenterMode && isCustomPhoto,
        ),
        SafeArea(
          child: Column(children: [
            _TeachToolbar(
              activeTool: _activeTool, presenterMode: presenterMode,
              wallpaper: wallpaper,
              className: _activeClass?.className, studentCount: _roster.length,
              onToolSelected: (t) => setState(() => _activeTool = t),
              onHome: presenterMode ? () => context.go(AppRoutes.osHome) : _exitTeachMode,
              onExit: _exitTeachMode,
            ),
            Expanded(child: ColoredBox(
              color: wallpaper && _activeTool != _TeachTool.groups
                ? teachBg.withValues(alpha: .60) : Colors.transparent,
              child: _buildSurfaceBody(context, wallpaper),
            )),
          ]),
        ),
      ]),
    );
  }

  Future<void> _loadTeachContext(String? classId, String? owner) async {
    if (!mounted || _observedClassId != classId || _observedOwner != owner) return;
    if (classId == null || classId.trim().isEmpty) {
      if (!mounted) return;
      setState(() {
        _loadingContext = false;
        _contextError = null;
        _activeClass = null;
        _roster = const <Student>[];
        _resetPollState();
      });
      return;
    }

    setState(() {
      _loadingContext = true;
      _contextError = null;
      _activeClass = null;
      _roster = const <Student>[];
      _resetPollState();
    });

    final auth = context.read<AuthService>();
    final classService = context.read<ClassService>();
    final studentService = context.read<StudentService>();

    try {
      var classItem = classService.getClassById(classId);
      final user = auth.currentUser;
      if (classItem == null && user != null) {
        await classService.loadClasses(user.userId);
        classItem = classService.getClassById(classId);
      }

      await studentService.loadStudents(classId);

      if (!mounted || _observedClassId != classId || _observedOwner != owner) return;
      setState(() {
        _loadingContext = false;
        _activeClass = classItem;
        _roster = studentService.students.where((student) => student.classId == classId).toList();
        _activities?.dispose();
        _activities = ActivitySession(_roster, library: ActivityLibrary(
          store: owner == null ? null : LocalActivityLibraryStore(owner)));
        _contextError = classItem == null
            ? 'We could not restore the selected class for Teach Mode.'
            : null;
      });
    } catch (e) {
      debugPrint('Teach Mode failed to load class context: $e');
      if (!mounted || _observedClassId != classId || _observedOwner != owner) return;
      setState(() {
        _loadingContext = false;
        _activeClass = null;
        _roster = const <Student>[];
        _contextError = 'Teach Mode could not load the current class.';
      });
    }
  }

  bool get _requiresClassContext => switch (_activeTool) {
        _TeachTool.whiteboard || _TeachTool.timer || _TeachTool.poll => false,
        _TeachTool.groups || _TeachTool.seating => true,
      };

  Widget _buildSurfaceBody(BuildContext context, bool wallpaper) {
    if (!_requiresClassContext) {
      return _buildToolArea(context, wallpaper);
    }

    if (_loadingContext) {
      return const _TeachLoadingState();
    }

    final activeClassId = _observedClassId;
    if (activeClassId == null || activeClassId.trim().isEmpty) {
      return _TeachEmptyState(
        icon: Icons.class_outlined,
        title: 'No class selected',
        subtitle:
            'Open a class workspace first, then enter Teach Mode to use the live roster and Activities Centre.',
        primaryLabel: 'Open classes',
        onPrimary: () => context.go(AppRoutes.osClasses),
        secondaryLabel: 'Back home',
        onSecondary: () => context.go(AppRoutes.osHome),
      );
    }

    if (_activeClass == null) {
      return _TeachEmptyState(
        icon: Icons.cast_for_education_outlined,
        title: 'Class unavailable',
        subtitle: _contextError ??
            'We could not restore this class for Teach Mode right now.',
        primaryLabel: 'Open classes',
        onPrimary: () => context.go(AppRoutes.osClasses),
        secondaryLabel: 'Back home',
        onSecondary: () => context.go(AppRoutes.osHome),
      );
    }

    return _buildToolArea(context, wallpaper);
  }

  Widget _buildToolArea(BuildContext context, bool wallpaper) {
    switch (_activeTool) {
      case _TeachTool.whiteboard:
        return const _WhiteboardContainer();
      case _TeachTool.timer:
        return ClassroomTimer(fullPage: true, embedded: true, workspaceWallpaper: wallpaper);
      case _TeachTool.groups:
        return ActivitiesCentre(
          key: ValueKey('teach-activities-${_activeClass!.classId}'),
          session: _activities!,
          workspaceWallpaper: wallpaper,
        );
      case _TeachTool.seating:
        return _TeachSeatingTool(
          classItem: _activeClass!,
          studentCount: _roster.length,
          onOpenSeating: () {
            final os = context.read<GradeFlowOSController>();
            if (os.presenterMode) {
              context.go(
                Uri(
                  path: AppRoutes.osClassroom(_activeClass!.classId),
                  queryParameters: const {'presenter': '1'},
                ).toString(),
              );
              return;
            }
            context.go(
              AppRoutes.osClassSeating(_activeClass!.classId),
            );
          },
        );
      case _TeachTool.poll:
        return _PollTool(
          questionController: _pollQuestionCtrl,
          mode: _pollMode,
          counts: _pollCounts,
          onModeChanged: _setPollMode,
          onVote: _vote,
          onReset: _resetPoll,
        );
    }
  }

  void _setPollMode(_PollMode mode) {
    if (_pollMode == mode) return;
    setState(() {
      _pollMode = mode;
      _pollCounts = _initialPollCounts(mode);
    });
  }

  void _vote(String option) {
    setState(() {
      _pollCounts = {
        for (final entry in _pollCounts.entries) entry.key: entry.value,
      };
      _pollCounts[option] = (_pollCounts[option] ?? 0) + 1;
    });
  }

  void _resetPoll() {
    setState(_resetPollState);
  }

  void _resetPollState() {
    _pollMode = _PollMode.abcd;
    _pollCounts = _initialPollCounts(_PollMode.abcd);
    _pollQuestionCtrl.text = 'Quick check-in';
  }

  static Map<String, int> _initialPollCounts(_PollMode mode) => {
        for (final option in _pollOptionsFor(mode)) option: 0,
      };

  static List<String> _pollOptionsFor(_PollMode mode) => mode == _PollMode.yesNo
      ? const ['Yes', 'No']
      : const ['A', 'B', 'C', 'D'];


}

// ─────────────────────────────────────────────────────────────────────────────
// TOOL ENUM
// ─────────────────────────────────────────────────────────────────────────────

enum _TeachTool { whiteboard, seating, timer, groups, poll }

enum _PollMode { abcd, yesNo }

// ─────────────────────────────────────────────────────────────────────────────
// TEACH TOOLBAR
// ─────────────────────────────────────────────────────────────────────────────

class _TeachToolbar extends StatelessWidget {
  const _TeachToolbar({
    required this.activeTool, required this.presenterMode,
    required this.wallpaper,
    required this.className, required this.studentCount,
    required this.onToolSelected, required this.onHome, required this.onExit,
  });
  final _TeachTool activeTool;
  final bool presenterMode;
  final bool wallpaper;
  final String? className;
  final int studentCount;
  final ValueChanged<_TeachTool> onToolSelected;
  final VoidCallback onHome;
  final VoidCallback onExit;
  static const tools = [
    (_TeachTool.groups, Icons.games_outlined, 'Activities'),
    (_TeachTool.timer, Icons.timer_outlined, 'Timer'),
    (_TeachTool.poll, Icons.how_to_vote_outlined, 'Poll'),
    (_TeachTool.seating, Icons.event_seat_rounded, 'Seating'),
    (_TeachTool.whiteboard, Icons.draw_rounded, 'Board'),
  ];
  @override
  Widget build(BuildContext context) {
    final selected = tools.firstWhere((tool) => tool.$1 == activeTool);
    final bar = Container(
      decoration: BoxDecoration(
        color: wallpaper ? const Color(0xb8101c2d) : const Color(0xee152235),
        border: const Border(
          bottom: BorderSide(color: Color(0x28ffffff), width: 1),
        ),
      ),
      child: Row(children: [
        IconButton(key: const ValueKey('teach-toolbar-home-btn'),
          tooltip: presenterMode ? 'Presenter Home' : 'Back to workspace',
          onPressed: onHome,
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20)),
        PopupMenuButton<_TeachTool>(
          key: const ValueKey('teach-tool-menu'), tooltip: 'Switch teaching tool',
          initialValue: activeTool, onSelected: onToolSelected,
          itemBuilder: (_) => [
            for (final tool in tools) PopupMenuItem(
              key: ValueKey('teach-menu-${tool.$1.name}'), value: tool.$1,
              child: Row(children: [
                Icon(tool.$2, size: 20), const SizedBox(width: 10),
                Expanded(child: Text(tool.$3)),
                if (activeTool == tool.$1) const Icon(Icons.check_rounded, size: 18),
              ]),
            ),
          ],
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(selected.$2, size: 18, color: OSColors.teachAccent),
              const SizedBox(width: 6),
              Text(selected.$3, style: const TextStyle(color: Colors.white,
                fontWeight: FontWeight.w700, fontSize: 14)),
              const Icon(Icons.expand_more_rounded, color: Colors.white70, size: 18),
            ])),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(className == null ? 'No class selected' : '$className · $studentCount students',
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white70, fontSize: 12))),
        IconButton(key: const ValueKey('teach-toolbar-exit-btn'),
          tooltip: presenterMode ? 'Exit presenter' : 'Exit', onPressed: onExit,
          icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20)),
      ]),
    );
    return SizedBox(
      key: const ValueKey('teach-compact-toolbar'),
      height: 48,
      child: wallpaper
          ? ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: bar,
              ),
            )
          : bar,
    );
  }
}

class _TeachLoadingState extends StatelessWidget {
  const _TeachLoadingState();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(
              color: OSColors.teachAccent,
            ),
            SizedBox(height: 16),
            Text(
              'Loading class context',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
      ),
    );
  }
}

class _TeachEmptyState extends StatelessWidget {
  const _TeachEmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String secondaryLabel;
  final VoidCallback onSecondary;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: OSRadius.xlBr,
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: OSColors.teachAccent.withValues(alpha: 0.12),
                    borderRadius: OSRadius.lgBr,
                  ),
                  child: Icon(
                    icon,
                    color: OSColors.teachAccent,
                    size: 30,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: Colors.white.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: onPrimary,
                      icon: const Icon(Icons.class_rounded),
                      label: Text(primaryLabel),
                      style: FilledButton.styleFrom(
                        backgroundColor: OSColors.teachAccent,
                        foregroundColor: OSColors.teachBg,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: onSecondary,
                      icon: const Icon(Icons.home_rounded),
                      label: Text(secondaryLabel),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.2)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WhiteboardContainer extends StatelessWidget {
  const _WhiteboardContainer();

  @override
  Widget build(BuildContext context) {
    // Embed the existing TeacherWhiteboardScreen inside Teach mode.
    // The whiteboard already handles its own touch drawing.
    return TeacherWhiteboardScreen(
      controller: null,
      showCloseButton: false,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TIMER TOOL
// ─────────────────────────────────────────────────────────────────────────────

class _TeachSeatingTool extends StatelessWidget {
  const _TeachSeatingTool({
    required this.classItem,
    required this.studentCount,
    required this.onOpenSeating,
  });

  final Class classItem;
  final int studentCount;
  final VoidCallback onOpenSeating;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: OSRadius.xlBr,
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: OSColors.teachAccent.withValues(alpha: 0.12),
                        borderRadius: OSRadius.lgBr,
                      ),
                      child: const Icon(
                        Icons.event_seat_rounded,
                        color: OSColors.teachAccent,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            classItem.className,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$studentCount students ready for seating view',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.white.withValues(alpha: 0.72),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onOpenSeating,
                  icon: const Icon(Icons.open_in_full_rounded),
                  label: const Text('Open seating planner'),
                  style: FilledButton.styleFrom(
                    backgroundColor: OSColors.teachAccent,
                    foregroundColor: OSColors.teachBg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// POLL TOOL (placeholder)
// ─────────────────────────────────────────────────────────────────────────────

class _PollTool extends StatelessWidget {
  const _PollTool({
    required this.questionController,
    required this.mode,
    required this.counts,
    required this.onModeChanged,
    required this.onVote,
    required this.onReset,
  });

  final TextEditingController questionController;
  final _PollMode mode;
  final Map<String, int> counts;
  final ValueChanged<_PollMode> onModeChanged;
  final ValueChanged<String> onVote;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final options = mode == _PollMode.yesNo
        ? const ['Yes', 'No']
        : const ['A', 'B', 'C', 'D'];
    final total = counts.values.fold<int>(0, (sum, value) => sum + value);

    double pct(String option) {
      if (total == 0) return 0;
      return (counts[option] ?? 0) / total;
    }

    Widget resultBar(String option) {
      final votes = counts[option] ?? 0;
      return LayoutBuilder(
        builder: (context, constraints) {
          final width = (constraints.maxWidth * pct(option))
              .clamp(0.0, constraints.maxWidth)
              .toDouble();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    option,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$votes',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Stack(
                children: [
                  Container(
                    height: 12,
                    width: constraints.maxWidth,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: OSRadius.pillBr,
                    ),
                  ),
                  AnimatedContainer(
                    duration: OSMotion.fast,
                    height: 12,
                    width: width,
                    decoration: BoxDecoration(
                      color: OSColors.teachAccent,
                      borderRadius: OSRadius.pillBr,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      );
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: OSRadius.xlBr,
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.how_to_vote_outlined,
                      color: OSColors.teachAccent,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Quick Poll',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    Text(
                      '$total votes',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: questionController,
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Prompt',
                    labelStyle:
                        TextStyle(color: Colors.white.withValues(alpha: 0.72)),
                    hintText: 'Type a prompt for the room',
                    hintStyle:
                        TextStyle(color: Colors.white.withValues(alpha: 0.42)),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.04),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                          color: Colors.white.withValues(alpha: 0.12)),
                    ),
                    focusedBorder: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(14)),
                      borderSide: BorderSide(color: OSColors.teachAccent),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    ChoiceChip(
                      label: const Text('A/B/C/D'),
                      selected: mode == _PollMode.abcd,
                      onSelected: (_) => onModeChanged(_PollMode.abcd),
                      selectedColor:
                          OSColors.teachAccent.withValues(alpha: 0.22),
                      labelStyle: TextStyle(
                        color: mode == _PollMode.abcd
                            ? OSColors.teachAccent
                            : Colors.white.withValues(alpha: 0.72),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Yes / No'),
                      selected: mode == _PollMode.yesNo,
                      onSelected: (_) => onModeChanged(_PollMode.yesNo),
                      selectedColor:
                          OSColors.teachAccent.withValues(alpha: 0.22),
                      labelStyle: TextStyle(
                        color: mode == _PollMode.yesNo
                            ? OSColors.teachAccent
                            : Colors.white.withValues(alpha: 0.72),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: options
                      .map(
                        (option) => FilledButton(
                          onPressed: () => onVote(option),
                          style: FilledButton.styleFrom(
                            backgroundColor: OSColors.teachAccent,
                            foregroundColor: OSColors.teachBg,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 14,
                            ),
                          ),
                          child: Text(
                            option,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 16),
                for (final option in options) ...[
                  resultBar(option),
                  if (option != options.last) const SizedBox(height: 10),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: onReset,
                      icon: const Icon(Icons.restart_alt_rounded),
                      label: const Text('Reset poll'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.2)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
