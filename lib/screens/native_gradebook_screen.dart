import 'dart:async';
import 'dart:convert';
import 'package:excel/excel.dart' hide Border;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:gradeflow/components/classroom/classroom_seat_panel.dart'
    show ClassroomPeriodEntry, loadClassroomPeriodEntry;
import 'package:gradeflow/components/gradebook_participation_dialog.dart';
import 'package:gradeflow/components/native_period_review_dialog.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/models/academic_calendar.dart';
import 'package:gradeflow/models/grade_item.dart';
import 'package:gradeflow/models/grading_category.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_quick_navigator.dart'
    show kQuickNavigatorPinBreakpoint;
import 'package:gradeflow/platform/browser_file_actions.dart';
import 'package:gradeflow/repositories/period_gradebook_adapter.dart';
import 'package:gradeflow/repositories/repository_factory.dart';
import 'package:gradeflow/screens/period_gradebook_workspace.dart';
import 'package:gradeflow/services/academic_calendar_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/emulator_classroom_participation.dart';
import 'package:gradeflow/services/firebase_service.dart';
import 'package:gradeflow/services/gradebook_export_projection.dart';
import 'package:gradeflow/services/gradebook_import_plan.dart';
import 'package:gradeflow/services/gradebook_workspace.dart';
import 'package:gradeflow/services/grading_period_ui_controller.dart';
import 'package:gradeflow/services/historical_grade_export_adapter.dart';
import 'package:gradeflow/services/native_period_snapshot.dart';
import 'package:gradeflow/widgets/teacher_appearance_overlay.dart';
import 'package:provider/provider.dart';

class NativeGradebookScreen extends StatefulWidget {
  static final Map<String, Future<bool> Function()> _leaveGuards = {};
  static Future<bool> canLeave(String classId) async =>
      await _leaveGuards[classId]?.call() ?? true;

  static void registerLeaveGuard(
    String classId,
    Future<bool> Function() guard,
  ) {
    _leaveGuards[classId] = guard;
  }

  static void unregisterLeaveGuard(
    String classId,
    Future<bool> Function() guard,
  ) {
    if (_leaveGuards[classId] == guard) {
      _leaveGuards.remove(classId);
    }
  }

  const NativeGradebookScreen({
    super.key,
    required this.classId,
    this.studentId,
    this.initialCategory,
    this.loadPeriod,
  });

  final String classId;
  final String? studentId;
  final String? initialCategory;
  final Future<ClassroomPeriodEntry?> Function()? loadPeriod;

  @override
  State<NativeGradebookScreen> createState() => _NativeGradebookScreenState();
}

class _NativeGradebookScreenState extends State<NativeGradebookScreen> {
  ClassroomPeriodEntry? _periodEntry;
  AcademicCalendarConfig? _calendar;
  bool _checkingPeriod = false;
  bool _useLegacy = false;
  String? _periodError;
  int _resolveGeneration = 0;

  @override
  void initState() {
    super.initState();
    _startLoad();
  }

  bool get _shouldResolveNativePeriod =>
      widget.loadPeriod != null ||
      (EmulatorClassroomParticipation.periodsAvailable &&
          !GradeFlowExistingProjectPreview.syntheticOnly);

  void _startLoad() {
    if (_shouldResolveNativePeriod) {
      _checkingPeriod = true;
      _useLegacy = false;
      _periodError = null;
      final gen = ++_resolveGeneration;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && gen == _resolveGeneration) {
          unawaited(_resolvePeriod(gen));
        }
      });
      return;
    }
    _useLegacy = true;
  }

  Future<void> _resolvePeriod(int generation) async {
    if (mounted) {
      setState(() {
        _checkingPeriod = true;
        _periodError = null;
      });
    }
    try {
      ClassroomPeriodEntry? loaded;
      if (widget.loadPeriod != null) {
        loaded = await widget.loadPeriod!();
      } else {
        final auth = Provider.of<AuthService?>(context, listen: false);
        final owner = auth?.currentUser?.userId;
        final classService =
            Provider.of<ClassService?>(context, listen: false);
        if (owner == null || classService == null) {
          throw StateError('Sign in as this class owner to open Gradebook.');
        }
        var record = classService.getClassById(widget.classId);
        if (record == null) {
          await classService.loadClasses(owner);
          if (!mounted || generation != _resolveGeneration) return;
          record = classService.getClassById(widget.classId);
        }
        if (record == null || record.teacherId != owner) {
          throw StateError('Classroom or account changed.');
        }
        final repository =
            EmulatorClassroomParticipation.periodRepositoryFor(owner);
        final calendar =
            await const AcademicCalendarService().loadForUser(owner);
        if (!mounted || generation != _resolveGeneration) return;
        _calendar = calendar;
        loaded = await loadClassroomPeriodEntry(repository, record);
        if (loaded == null && !record.isArchived && repository.isCloud) {
          final existing = await repository.load(widget.classId);
          if (!mounted || generation != _resolveGeneration) return;
          if (existing == null) {
            final currentCycle = calendar.resolveForDate(DateTime.now());
            await repository.ensurePeriod(
              widget.classId,
              label: currentCycle.label,
            );
            if (!mounted || generation != _resolveGeneration) return;
            loaded = await loadClassroomPeriodEntry(repository, record);
          }
        }
      }
      if (!mounted || generation != _resolveGeneration) {
        loaded?.$1.dispose();
        return;
      }
      if (loaded != null) {
        _periodEntry?.$1.dispose();
        setState(() {
          _periodEntry = loaded;
          _checkingPeriod = false;
          _useLegacy = false;
          _periodError = null;
        });
        return;
      }
      setState(() {
        _checkingPeriod = false;
        _useLegacy = true;
        _periodError = null;
      });
    } catch (_) {
      if (!mounted || generation != _resolveGeneration) return;
      _periodEntry?.$1.dispose();
      _periodEntry = null;
      setState(() {
        _checkingPeriod = false;
        _useLegacy = false;
        _periodError =
            'Could not load the active grading period. Retry or reopen this class before entering scores.';
      });
    }
  }

  Future<void> _showSavedParticipation() async {
    final auth = context.read<AuthService>();
    final owner = auth.currentUser?.userId;
    final classId = widget.classId;
    if (owner == null ||
        context.read<ClassService>().getClassById(classId)?.teacherId != owner) {
      return;
    }
    try {
      final repository =
          EmulatorClassroomParticipation.periodRepositoryFor(owner);
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => ListenableBuilder(
          listenable: auth,
          builder: (_, __) => mounted &&
                  widget.classId == classId &&
                  auth.currentUser?.userId == owner
              ? GradebookParticipationDialog(
                  repository: repository,
                  classId: classId,
                )
              : AlertDialog(
                  content: const Text('Classroom or account changed.'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Close'),
                    ),
                  ],
                ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open saved participation marks.'),
          ),
        );
      }
    }
  }

  @override
  void didUpdateWidget(covariant NativeGradebookScreen old) {
    super.didUpdateWidget(old);
    if (old.classId != widget.classId || old.loadPeriod != widget.loadPeriod) {
      _resolveGeneration++;
      _periodEntry?.$1.dispose();
      _periodEntry = null;
      _checkingPeriod = false;
      _useLegacy = false;
      _periodError = null;
      _startLoad();
    }
  }

  @override
  void dispose() {
    _resolveGeneration++;
    _periodEntry?.$1.dispose();
    _periodEntry = null;
    super.dispose();
  }

  void _navigateBack() {
    if (widget.studentId != null) {
      Navigator.pop(context);
    } else {
      context.go(AppRoutes.osClassroom(widget.classId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ambient = TeacherAppearanceOverlay.showsWorkspaceWallpaper(context);
    if (_checkingPeriod) {
      return Scaffold(
        backgroundColor: ambient ? Colors.transparent : null,
        appBar: AppBar(
          leading: IconButton(
            tooltip: widget.studentId == null ? 'Back to Classroom' : 'Close',
            onPressed: _navigateBack,
            icon: const Icon(Icons.arrow_back),
          ),
          title: const Text('Gradebook'),
        ),
        body: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Loading active grading period…'),
            ],
          ),
        ),
      );
    }
    if (_periodError != null) {
      return Scaffold(
        backgroundColor: ambient ? Colors.transparent : null,
        appBar: AppBar(
          leading: IconButton(
            tooltip: widget.studentId == null ? 'Back to Classroom' : 'Close',
            onPressed: _navigateBack,
            icon: const Icon(Icons.arrow_back),
          ),
          title: const Text('Gradebook'),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 42),
                  const SizedBox(height: 12),
                  Text(_periodError!, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    children: [
                      FilledButton(
                        onPressed: () =>
                            unawaited(_resolvePeriod(++_resolveGeneration)),
                        child: const Text('Retry'),
                      ),
                      OutlinedButton(
                        onPressed: _navigateBack,
                        child: Text(widget.studentId != null
                            ? 'Close'
                            : 'Back to Classroom'),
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
    if (_periodEntry != null) {
      final entry = _periodEntry!;
      final auth = Provider.of<AuthService?>(context, listen: false);
      Widget workspace() => PeriodGradebookWorkspace(
            session: entry.$1,
            classRecord: entry.$2,
            authService: auth,
            initialCalendar: _calendar,
            studentId: widget.studentId,
            initialCategory: widget.initialCategory,
            backTooltip: widget.studentId == null ? 'Back to Classroom' : 'Close',
            onRegisterLeaveGuard: widget.studentId == null
                ? (guard) => NativeGradebookScreen.registerLeaveGuard(
                      widget.classId,
                      guard,
                    )
                : null,
            onUnregisterLeaveGuard: widget.studentId == null
                ? (guard) => NativeGradebookScreen.unregisterLeaveGuard(
                      widget.classId,
                      guard,
                    )
                : null,
            onParticipation: EmulatorClassroomParticipation.enabled
                ? _showSavedParticipation
                : null,
            onClose: _navigateBack,
            export: (bytes, name) async {
              if (!await downloadBrowserBytes(
                bytes,
                name,
                'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
              )) {
                throw StateError('Download unavailable');
              }
            },
          );
      return auth == null
          ? workspace()
          : ListenableBuilder(
              listenable: auth,
              builder: (_, __) =>
                  auth.currentUser?.userId == entry.$2.teacherId
                      ? workspace()
                      : const Scaffold(
                          body: Center(
                            child: Text('Classroom or account changed.'),
                          ),
                        ),
            );
    }
    if (!_useLegacy) {
      return Scaffold(
        backgroundColor: ambient ? Colors.transparent : null,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    return NativeGradebookView(
      classId: widget.classId,
      studentId: widget.studentId,
      initialCategory: widget.initialCategory,
      onRegisterLeaveGuard: widget.studentId == null
          ? (guard) => NativeGradebookScreen.registerLeaveGuard(
                widget.classId,
                guard,
              )
          : null,
      onUnregisterLeaveGuard: widget.studentId == null
          ? (guard) => NativeGradebookScreen.unregisterLeaveGuard(
                widget.classId,
                guard,
              )
          : null,
      onRefreshParentPeriod: _shouldResolveNativePeriod
          ? () => unawaited(_resolvePeriod(++_resolveGeneration))
          : null,
    );
  }
}

/// Canonical dense Native Gradebook surface shared by both unadopted classes
/// and active/archived grading periods.
class NativeGradebookView extends StatefulWidget {
  const NativeGradebookView({
    super.key,
    required this.classId,
    this.studentId,
    this.initialCategory,
    this.periodAdapter,
    this.selectedPeriod,
    this.periods,
    this.selectedPeriodId,
    this.periodBusy = false,
    this.periodError,
    this.calendarYearLabel,
    this.periodControls,
    this.periodLabel,
    this.periodLocked = false,
    this.periodSealed = false,
    this.periodNativePolicy = true,
    this.classTitle,
    this.backTooltip,
    this.onSelectPeriod,
    this.onStartNewPeriod,
    this.onEditCalendar,
    this.onRecoverRollover,
    this.onReloadPeriod,
    this.onParticipation,
    this.onExportPeriod,
    this.onLeave,
    this.onRegisterLeaveGuard,
    this.onUnregisterLeaveGuard,
    this.onRefreshParentPeriod,
  });

  final String classId;
  final String? studentId;
  final String? initialCategory;
  final PeriodGradebookAdapter? periodAdapter;
  final GradingPeriod? selectedPeriod;
  final List<GradingPeriod>? periods;
  final String? selectedPeriodId;
  final bool periodBusy;
  final String? periodError;
  final String? calendarYearLabel;
  final Widget? periodControls;
  final String? periodLabel;
  final bool periodLocked;
  final bool periodSealed;
  final bool periodNativePolicy;
  final String? classTitle;
  final String? backTooltip;
  final Future<void> Function(String periodId)? onSelectPeriod;
  final Future<void> Function()? onStartNewPeriod;
  final Future<void> Function()? onEditCalendar;
  final Future<void> Function()? onRecoverRollover;
  final Future<void> Function()? onReloadPeriod;
  final Future<void> Function()? onParticipation;
  final Future<void> Function()? onExportPeriod;
  final VoidCallback? onLeave;
  final void Function(Future<bool> Function() guard)? onRegisterLeaveGuard;
  final void Function(Future<bool> Function() guard)? onUnregisterLeaveGuard;
  final VoidCallback? onRefreshParentPeriod;

  @override
  State<NativeGradebookView> createState() => _NativeGradebookViewState();
}

class _NativeGradebookViewState extends State<NativeGradebookView> {
  GradebookWorkspace? _book;
  GradebookWorkspace get book => _book!;
  AcademicCalendarConfig? _calendar;
  String? category;
  bool summary = true;
  String search = '';
  String? loadError;
  final Map<String, TextEditingController> fields = {};
  final Map<String, FocusNode> _focusNodes = {};
  final Set<String> dirty = {};
  final Set<String> _savingFields = {};
  final Set<String> _autoSaveFields = {};
  final Set<String> _submittedDuringSave = {};
  final Map<String, int> _revisions = {};
  final Map<String, Timer> _stepTimers = {};
  final Map<String, (Student, GradeItem?)> _pendingSteps = {};
  bool working = false;

  bool get _isPeriodMode => widget.periodAdapter != null;
  bool get _isMutatingBlocked =>
      working || widget.periodLocked || widget.periodSealed;
  Set<String> get _boundParticipationIds =>
      widget.periodAdapter?.boundParticipationAssessmentIds ?? const <String>{};

  @override
  void initState() {
    super.initState();
    widget.onRegisterLeaveGuard?.call(leave);
    _openWorkspace();
  }

  void _openWorkspace() {
    _book?.removeListener(_changed);
    _book?.dispose();
    final workspace = GradebookWorkspace(
      widget.periodAdapter ?? RepositoryFactory.instance,
      widget.classId,
      resolveExcludedAverageItemIds: widget.periodAdapter == null
          ? null
          : () => widget.periodAdapter!.unopenedReservedParticipationIds,
    );
    _book = workspace;
    workspace.addListener(_changed);
    if (widget.periodSealed && widget.selectedPeriod != null) {
      // Archived periods are read-only snapshots; load silently without edits.
      workspace.load().then((_) {
        if (mounted && _book == workspace) {
          setState(() {
            summary = true;
          });
        }
      }).catchError((Object e) {
        if (mounted && _book == workspace) {
          setState(() => loadError = e.toString());
        }
      });
      return;
    }
    workspace.load().then((_) {
      if (mounted && _book == workspace) {
        final matchedCategory = widget.initialCategory == null
            ? null
            : workspace.categories
                .where((c) =>
                    GradebookWorkspace.canonical(c.name) ==
                    widget.initialCategory)
                .firstOrNull
                ?.categoryId;
        setState(() {
          summary = widget.studentId == null && matchedCategory == null;
          category = matchedCategory ?? workspace.categories.firstOrNull?.categoryId;
        });
      }
    }).catchError((Object e) {
      if (mounted && _book == workspace) {
        setState(() => loadError = e.toString());
      }
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant NativeGradebookView old) {
    super.didUpdateWidget(old);
    if (old.classId != widget.classId ||
        old.periodAdapter != widget.periodAdapter) {
      old.onUnregisterLeaveGuard?.call(leave);
      widget.onRegisterLeaveGuard?.call(leave);
      _resetFieldState();
      category = null;
      summary = true;
      loadError = null;
      _openWorkspace();
    }
  }

  void _resetFieldState() {
    for (final c in fields.values) {
      c.dispose();
    }
    fields.clear();
    for (final f in _focusNodes.values) {
      f.dispose();
    }
    _focusNodes.clear();
    for (final timer in _stepTimers.values) {
      timer.cancel();
    }
    _stepTimers.clear();
    _pendingSteps.clear();
    dirty.clear();
    _savingFields.clear();
    _autoSaveFields.clear();
    _submittedDuringSave.clear();
    _revisions.clear();
  }

  @override
  void dispose() {
    for (final timer in _stepTimers.values) {
      timer.cancel();
    }
    _stepTimers.clear();
    _pendingSteps.clear();
    _submittedDuringSave.clear();
    widget.onUnregisterLeaveGuard?.call(leave);
    _book?.removeListener(_changed);
    _book?.dispose();
    _book = null;
    for (final c in fields.values) {
      c.dispose();
    }
    for (final f in _focusNodes.values) {
      f.dispose();
    }
    super.dispose();
  }

  String fmt(double? n) =>
      n == null ? '—' : n.toStringAsFixed(2).replaceFirst(RegExp(r'\.00$'), '');

  double get _effectiveCourseworkSplit {
    if (_isPeriodMode && !widget.periodNativePolicy) {
      return 40;
    }
    return book.courseworkWeightPercent;
  }

  String get categoryWeightSummary {
    if (!book.loaded) return 'Loading category weights…';
    if (_isPeriodMode && !widget.periodNativePolicy) {
      if (book.categories.isEmpty) return 'Legacy period policy';
      return book.categories
          .map((c) => '${c.name} ${fmt(c.weightPercent)}%')
          .join(' · ');
    }
    if (!book.policyMatches) return 'Review category weights';
    return GradebookWorkspace.processWeights.keys.map((name) {
      final cat = book.categories.singleWhere(
        (c) => GradebookWorkspace.canonical(c.name) == name,
      );
      return '$name ${fmt(cat.weightPercent)}%';
    }).join(' · ');
  }

  String? _resolvedTeacherId() {
    final auth = Provider.of<AuthService?>(context, listen: false);
    return auth?.currentUser?.userId ?? widget.periodAdapter?.classRecord.teacherId;
  }

  String _resolvedClassName() {
    final classService = Provider.of<ClassService?>(context);
    return classService?.getClassById(widget.classId)?.className ??
        widget.classTitle ??
        widget.periodAdapter?.classRecord.className ??
        'Class';
  }

  void message(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
    }
  }

  Future<bool> leave() async {
    if (_book == null || widget.periodSealed) return true;
    if (_pendingSteps.isNotEmpty && !_isMutatingBlocked) {
      final pending = _pendingSteps.values.toList();
      for (final timer in _stepTimers.values) {
        timer.cancel();
      }
      _stepTimers.clear();
      _pendingSteps.clear();
      for (final (student, item) in pending) {
        await commit(student, item);
      }
    }
    if (working ||
        _savingFields.isNotEmpty ||
        book.saveState == GradebookSaveState.saving ||
        (widget.periodAdapter?.session.busy ?? false)) {
      message('Wait for the current save to finish.');
      return false;
    }
    if (dirty.isEmpty) return true;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Keep your unfinished scores?'),
            content: const Text(
              'Some entries have not been saved. Stay to save or correct them, or discard those unfinished entries.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Stay'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Discard unfinished entries'),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _navigateOut() {
    if (widget.onLeave != null) {
      widget.onLeave!();
    } else if (widget.studentId != null) {
      Navigator.pop(context);
    } else {
      context.go(AppRoutes.osClassroom(widget.classId));
    }
  }

  TextEditingController controller(String key, double? value) =>
      fields.putIfAbsent(
        key,
        () => TextEditingController(text: value == null ? '' : fmt(value)),
      );

  FocusNode _focusNode(String key) =>
      _focusNodes.putIfAbsent(key, FocusNode.new);

  double? parse(String text, double maximum) {
    if (text.trim().isEmpty) return null;
    final n = double.tryParse(text.trim());
    if (n == null || !n.isFinite || n < 0 || n > maximum) {
      throw FormatException(
        'Enter a score from 0 to $maximum, or leave it blank.',
      );
    }
    return n;
  }

  void _markDirty(String key, {bool fromStepper = false}) {
    if (!fromStepper) {
      _autoSaveFields.remove(key);
      _stepTimers.remove(key)?.cancel();
      _pendingSteps.remove(key);
    } else {
      _autoSaveFields.add(key);
    }
    setState(() {
      dirty.add(key);
      _revisions[key] = (_revisions[key] ?? 0) + 1;
    });
  }

  void _scheduleStepSave(Student s, GradeItem? item) {
    final key = book.key(s.studentId, item?.gradeItemId ?? 'exam');
    _stepTimers.remove(key)?.cancel();
    _pendingSteps[key] = (s, item);
    _stepTimers[key] = Timer(const Duration(milliseconds: 500), () {
      _stepTimers.remove(key);
      _pendingSteps.remove(key);
      if (mounted) commit(s, item);
    });
  }

  Future<void> commit(Student s, GradeItem? item) async {
    final key = book.key(s.studentId, item?.gradeItemId ?? 'exam');
    _stepTimers.remove(key)?.cancel();
    _pendingSteps.remove(key);
    if (!dirty.contains(key) || _isMutatingBlocked) return;
    if (_savingFields.contains(key)) {
      if (!_autoSaveFields.contains(key)) _submittedDuringSave.add(key);
      return;
    }
    final revision = _revisions[key] ?? 0;
    try {
      final n = parse(fields[key]!.text, item?.maxScore ?? 100);
      final teacher = _resolvedTeacherId();
      if (teacher == null) throw StateError('Sign in before saving scores.');
      setState(() => _savingFields.add(key));
      try {
        if (item == null) {
          await book.saveExam(s.studentId, n);
        } else {
          await book.saveScore(s.studentId, item, n, teacher);
        }
        if (mounted && (_revisions[key] ?? 0) == revision) {
          dirty.remove(key);
          _autoSaveFields.remove(key);
        }
        if (mounted && book.saveState == GradebookSaveState.historyIncomplete) {
          message(book.error!);
        }
      } finally {
        _savingFields.remove(key);
        if (mounted) {
          setState(() {});
          final explicitlySubmitted = _submittedDuringSave.remove(key);
          if (dirty.contains(key) &&
              (_revisions[key] ?? 0) != revision &&
              !_isMutatingBlocked) {
            if (explicitlySubmitted) {
              unawaited(commit(s, item));
            } else if (_autoSaveFields.contains(key)) {
              _scheduleStepSave(s, item);
            }
          }
        }
      }
    } catch (e) {
      message(
        'Not saved: $e. Your entry is still in the field; submit it again to retry.',
      );
    }
  }

  Widget scoreField(Student s, GradeItem? item) {
    final key = book.key(s.studentId, item?.gradeItemId ?? 'exam');
    final enabled = !_isMutatingBlocked;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _gradeStepButton(s, item, -1),
        const SizedBox(width: 2),
        SizedBox(
          width: 70,
          child: Tooltip(
            message: '${s.englishFullName} — ${item?.name ?? 'Exam'}',
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter): () =>
                    commit(s, item),
                const SingleActivator(LogicalKeyboardKey.numpadEnter): () =>
                    commit(s, item),
              },
              child: TextField(
                key: ValueKey(key),
                focusNode: _focusNode(key),
                controller: controller(
                  key,
                  item == null
                      ? book.exam(s.studentId)
                      : book.score(s.studentId, item.gradeItemId),
                ),
                enabled: enabled,
                textAlign: TextAlign.right,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: '—',
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  filled: true,
                  fillColor: dirty.contains(key)
                      ? const Color(0xfffff1d5)
                      : Theme.of(context).colorScheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onChanged: (_) => _markDirty(key),
                onSubmitted: (_) => commit(s, item),
                onTapOutside: (_) {
                  FocusManager.instance.primaryFocus?.unfocus();
                  commit(s, item);
                },
                onEditingComplete: () {
                  commit(s, item);
                  FocusScope.of(context).nextFocus();
                },
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        _gradeStepButton(s, item, 1),
      ],
    );
  }

  Widget _gradeStepButton(Student student, GradeItem? item, int delta) {
    final key = book.key(student.studentId, item?.gradeItemId ?? 'exam');
    return SizedBox(
      width: 30,
      height: 36,
      child: IconButton(
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 30, minHeight: 36),
        tooltip: delta > 0 ? 'Increase score by 1' : 'Decrease score by 1',
        onPressed: _isMutatingBlocked
            ? null
            : () {
                final field = controller(
                  key,
                  item == null
                      ? book.exam(student.studentId)
                      : book.score(student.studentId, item.gradeItemId),
                );
                final raw = field.text.trim();
                final value = raw.isEmpty ? 0.0 : double.tryParse(raw);
                if (value == null || !value.isFinite) {
                  message('Correct this score before using + or −.');
                  return;
                }
                final next = (value + delta).clamp(0, item?.maxScore ?? 100);
                if (next == value && raw.isNotEmpty) return;
                field.text = fmt(next.toDouble());
                _markDirty(key, fromStepper: true);
                _scheduleStepSave(student, item);
              },
        icon: Icon(delta > 0 ? Icons.add : Icons.remove, size: 16),
      ),
    );
  }

  Widget _readOnlyParticipationCell(Student s, GradeItem item) {
    final val = book.score(s.studentId, item.gradeItemId);
    return Tooltip(
      message:
          'Recorded in Private participation. Use Private participation to change or undo.',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lock_outline,
            size: 14,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          Text(fmt(val)),
        ],
      ),
    );
  }

  Future<void> fillColumn() async {
    if (_isMutatingBlocked ||
        dirty.isNotEmpty ||
        _savingFields.isNotEmpty ||
        _stepTimers.isNotEmpty ||
        book.students.isEmpty) {
      message('Finish saving current scores before filling a column.');
      return;
    }
    final boundIds = _boundParticipationIds;
    final fillableItems = book.items
        .where((i) =>
            i.isActive &&
            i.name.toLowerCase() != 'category total' &&
            !boundIds.contains(i.gradeItemId))
        .toList();
    final first = !summary && category != null
        ? book
            .categoryItems(category!)
            .where((i) => !boundIds.contains(i.gradeItemId))
            .firstOrNull
        : null;
    var selection = first?.gradeItemId ?? 'exam';
    final input = TextEditingController(text: fmt(first?.maxScore ?? 100.0));
    var blanksOnly = false;
    final choice =
        await showDialog<({String column, double score, bool blanksOnly})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, refresh) {
          final item = fillableItems
              .where((i) => i.gradeItemId == selection)
              .firstOrNull;
          final max = item?.maxScore ?? 100;
          final number = double.tryParse(input.text.trim());
          final valid = number != null &&
              number.isFinite &&
              number >= 0 &&
              number <= max;
          final existing = book.students
              .where((s) => item == null
                  ? book.exam(s.studentId) != null
                  : book.score(s.studentId, item.gradeItemId) != null)
              .length;
          return AlertDialog(
            title: const Text('Fill a grade column'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        'This fills all ${book.students.length} students in this class, '
                        'including any hidden by search. Summary averages and Final '
                        'are calculated. Choose an assessment or Exam.'),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      key: ValueKey(selection),
                      initialValue: selection,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Column to fill',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem<String>(
                          value: 'exam',
                          child: Text('Exam'),
                        ),
                        ...fillableItems.map((i) {
                          final categoryName = book.categories
                                  .where((c) => c.categoryId == i.categoryId)
                                  .firstOrNull
                                  ?.name ??
                              'Assessment';
                          return DropdownMenuItem<String>(
                            value: i.gradeItemId,
                            child: Text('$categoryName — ${i.name}',
                                overflow: TextOverflow.ellipsis),
                          );
                        }),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        refresh(() {
                          selection = v;
                          final chosen = fillableItems
                              .where((i) => i.gradeItemId == v)
                              .firstOrNull;
                          input.text = fmt(chosen?.maxScore ?? 100.0);
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: input,
                      autofocus: true,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Score (0 to ${fmt(max.toDouble())})',
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => refresh(() {}),
                    ),
                    CheckboxListTile(
                      value: blanksOnly,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                          'Fill blanks only (preserve existing marks)'),
                      onChanged: (v) =>
                          refresh(() => blanksOnly = v ?? false),
                    ),
                    Text(blanksOnly
                        ? '${book.students.length - existing} empty cells can be filled.'
                        : '$existing existing marks could be replaced, including zeros.'),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel')),
              FilledButton(
                onPressed: valid
                    ? () => Navigator.pop(ctx, (
                          column: selection,
                          score: number,
                          blanksOnly: blanksOnly,
                        ))
                    : null,
                child: const Text('Review fill'),
              ),
            ],
          );
        },
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 350));
    input.dispose();
    if (choice == null || !mounted) return;
    final item = fillableItems
        .where((i) => i.gradeItemId == choice.column)
        .firstOrNull;
    final requested = <String, double?>{};
    var overwrites = 0;
    for (final student in book.students) {
      final previous = item == null
          ? book.exam(student.studentId)
          : book.score(student.studentId, item.gradeItemId);
      if (choice.blanksOnly && previous != null) continue;
      requested[student.studentId] = choice.score;
      if (previous != null && previous != choice.score) overwrites++;
    }
    if (requested.isEmpty) {
      message('There are no empty scores to fill.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm grade changes'),
        content: Text('Set ${requested.length} ${item?.name ?? 'Exam'} scores '
            'to ${fmt(choice.score)}? '
            '${overwrites > 0 ? '$overwrites existing scores will change. ' : ''}'
            'You can undo the entire fill in one action.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply scores')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final teacher = _resolvedTeacherId();
    if (teacher == null) {
      message('Sign in before grading.');
      return;
    }
    setState(() => working = true);
    try {
      final saved = item == null
          ? await book.saveExamScores(requested)
          : await book.saveAssessmentScores(item, requested, teacher);
      if (!mounted) return;
      for (final id in requested.keys) {
        final k = book.key(id, item?.gradeItemId ?? 'exam');
        final field = fields[k];
        if (field != null) field.text = fmt(requested[id]);
      }
      if (book.saveState == GradebookSaveState.historyIncomplete) {
        message('Scores saved; some score-history entries need review.');
      } else {
        message(
            '$saved score${saved == 1 ? '' : 's'} updated. One-step undo is available.');
      }
    } catch (e) {
      message('Column fill not saved: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> editOverallWeights() async {
    if (_isMutatingBlocked || dirty.isNotEmpty) {
      message('Save unfinished scores before changing grading weights.');
      return;
    }
    if (_isPeriodMode && !widget.periodNativePolicy) {
      message(
          'Coursework/exam weighting is fixed at 40/60 for legacy periods.');
      return;
    }
    final chosen = await showDialog<double>(
      context: context,
      builder: (ctx) => _OverallWeightsDialog(
        initialPercent: book.courseworkWeightPercent,
        fmt: fmt,
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => working = true);
    try {
      await book.setCourseworkWeightPercent(chosen);
      if (mounted && !_isPeriodMode) {
        final teacher = _resolvedTeacherId();
        if (teacher != null) {
          await context.read<ClassService>().loadClasses(teacher);
        }
      }
      message('Class weights saved. Student scores were not changed.');
    } catch (e) {
      message('Weights not changed: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> editCategoryWeights() async {
    if (_isMutatingBlocked || dirty.isNotEmpty) {
      message('Save unfinished scores before changing category weights.');
      return;
    }
    if (!_isPeriodMode) {
      await context.push<void>(AppRoutes.osClassCategories(widget.classId));
      if (!mounted) return;
      try {
        await book.load();
        if (mounted) setState(() {});
      } catch (e) {
        message('Could not reload weights: $e');
      }
      return;
    }
    final updated = await showDialog<Map<String, double>>(
      context: context,
      builder: (ctx) => _PeriodCategoryWeightsDialog(
        categories: book.categories,
        fmt: fmt,
      ),
    );
    if (updated == null || !mounted) return;
    setState(() => working = true);
    try {
      await book.saveCategoryWeights(updated);
      message('Category weights saved. Student scores were not changed.');
    } catch (e) {
      message('Category weights not changed: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> addAssessment() async {
    if (category == null || _isMutatingBlocked) return;
    final result = await showDialog<({String name, double max})>(
      context: context,
      builder: (ctx) => _AddAssessmentDialog(),
    );
    if (result == null || !mounted) return;
    setState(() => working = true);
    try {
      await book.addAssessment(category!, result.name, result.max);
    } catch (e) {
      message('Assessment not saved: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  List<Student> get visible => book.students
      .where(
        (s) =>
            (widget.studentId == null || s.studentId == widget.studentId) &&
            ('${s.englishFullName} ${s.chineseName} ${s.studentId} ${s.seatNo}'
                .toLowerCase()
                .contains(search.toLowerCase())),
      )
      .toList();

  Future<void> importBackup() async {
    if (dirty.isNotEmpty) {
      message('Save unfinished entries before importing.');
      return;
    }
    try {
      final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom, allowedExtensions: ['json'], withData: true);
      if (picked == null || !mounted) return;
      final bytes = picked.files.single.bytes;
      if (bytes == null || bytes.length > 5000000) {
        throw const FormatException(
            'Choose a gradebook JSON backup under 5 MB.');
      }
      final data = jsonDecode(utf8.decode(bytes));
      if (data is! Map || data['version'] != 1 || data['classes'] is! List) {
        throw const FormatException(
            'This is not a supported standalone gradebook backup.');
      }
      final sources = (data['classes'] as List)
          .whereType<Map>()
          .where((c) =>
              c['sheet'] is String && c['scores'] is Map && c['columns'] is Map)
          .toList();
      if (sources.isEmpty) {
        throw const FormatException(
            'This file contains no standalone gradebook class records.');
      }
      var selection = 0;
      var replace = false;
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
              builder: (ctx, update) => AlertDialog(
                      title: const Text('Import scores into this class'),
                      content: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: SingleChildScrollView(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('Destination: ${_resolvedClassName()}'),
                                  DropdownButtonFormField<int>(
                                      initialValue: 0,
                                      decoration: const InputDecoration(
                                          labelText: 'Source class in backup'),
                                      items: [
                                        for (var i = 0; i < sources.length; i++)
                                          DropdownMenuItem(
                                              value: i,
                                              child: Text(sources[i]['sheet']
                                                  as String))
                                      ],
                                      onChanged: (v) => selection = v!),
                                  const SizedBox(height: 12),
                                  const Text(
                                      'Every student ID must belong to this class. Missing source scores do not erase existing marks. Assessment names are matched within their category. This applies the confirmed 20/30/30/20 GPA weights.'),
                                  CheckboxListTile(
                                      contentPadding: EdgeInsets.zero,
                                      value: replace,
                                      onChanged: (v) =>
                                          update(() => replace = v!),
                                      title: const Text(
                                          'Replace conflicting existing scores'))
                                ]),
                          )),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel')),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Validate and import'))
                      ])));
      if (confirmed != true || !mounted) return;
      final plan = GradebookImportPlan.parse(
          Map<String, dynamic>.from(sources[selection]),
          book.students.map((s) => s.studentId).toSet());
      if (book.categories.isNotEmpty &&
          (book.categories.length != 4 ||
              !GradebookWorkspace.processWeights.keys.every((k) =>
                  book.categories
                      .where((c) => GradebookWorkspace.canonical(c.name) == k)
                      .length ==
                  1))) {
        throw const FormatException(
            'Existing categories need review before importing.');
      }
      for (final k in plan.columns.keys) {
        final cat = book.categories
            .where((c) => GradebookWorkspace.canonical(c.name) == k)
            .firstOrNull;
        for (var j = 0; j < plan.columns[k]!.length; j++) {
          final matches = cat == null
              ? <GradeItem>[]
              : book
                  .categoryItems(cat.categoryId)
                  .where((i) => i.name == plan.columns[k]![j])
                  .toList();
          if (matches.length > 1 || matches.any((i) => i.maxScore != 100)) {
            throw const FormatException(
                'An assessment name or maximum score conflicts. Nothing imported.');
          }
          if (!replace && matches.isNotEmpty) {
            for (final id in plan.scores.keys) {
              final old = book.score(id, matches.single.gradeItemId),
                  v = plan.scores[id]![k]![j];
              if (old != null && v != null && old != v) {
                throw const FormatException(
                    'Existing scores conflict. Review the source or explicitly choose replacement.');
              }
            }
          }
        }
      }
      if (!replace &&
          plan.exams.entries.any((e) =>
              e.value != null &&
              book.exam(e.key) != null &&
              e.value != book.exam(e.key))) {
        throw const FormatException(
            'Existing exam scores conflict. Nothing imported.');
      }
      final teacher = _resolvedTeacherId();
      if (teacher == null) throw StateError('Sign in before importing.');
      setState(() => working = true);
      await book.setUpCategories();
      var historyFailures = 0;
      for (final k in plan.columns.keys) {
        final cat = book.categories
            .singleWhere((c) => GradebookWorkspace.canonical(c.name) == k);
        for (var j = 0; j < plan.columns[k]!.length; j++) {
          final name = plan.columns[k]![j];
          if (!book.categoryItems(cat.categoryId).any((i) => i.name == name)) {
            await book.addAssessment(cat.categoryId, name, 100);
          }
          final item = book
              .categoryItems(cat.categoryId)
              .singleWhere((i) => i.name == name);
          for (final id in plan.scores.keys) {
            final v = plan.scores[id]![k]![j];
            if (v != null) {
              await book.saveScore(id, item, v, teacher);
              if (book.saveState == GradebookSaveState.historyIncomplete) {
                historyFailures++;
              }
            }
          }
        }
      }
      for (final e in plan.exams.entries) {
        if (e.value != null) await book.saveExam(e.key, e.value);
      }
      for (final f in fields.values) {
        f.dispose();
      }
      fields.clear();
      category = book.categories.first.categoryId;
      message(
          '${plan.entered} supplied scores imported.${historyFailures > 0 ? ' $historyFailures history entries need review.' : ''}');
    } catch (e) {
      message(
          'Import stopped: $e. Keep your source backup; completed records can be matched on retry.');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> paste() async {
    if (category == null || _isMutatingBlocked) return;
    final boundIds = _boundParticipationIds;
    final items = book
        .categoryItems(category!)
        .where((i) => !boundIds.contains(i.gradeItemId))
        .toList();
    if (items.isEmpty || visible.isEmpty) return;
    final input = TextEditingController();
    String startStudent = visible.first.studentId,
        startItem = items.first.gradeItemId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste assessment scores'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Paste numbers only, in the displayed student order. Tabs separate assessment columns. Existing cells in this block will be replaced; blanks clear a score.',
                ),
                DropdownButtonFormField<String>(
                  initialValue: startStudent,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'First student'),
                  items: visible
                      .map(
                        (s) => DropdownMenuItem(
                          value: s.studentId,
                          child: Text(s.englishFullName,
                              overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => startStudent = v!,
                ),
                DropdownButtonFormField<String>(
                  initialValue: startItem,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'First assessment',
                  ),
                  items: items
                      .map(
                        (i) => DropdownMenuItem(
                          value: i.gradeItemId,
                          child:
                              Text(i.name, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => startItem = v!,
                ),
                TextField(
                  controller: input,
                  minLines: 5,
                  maxLines: 10,
                  decoration: const InputDecoration(
                    labelText: 'Scores from Excel',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Validate and enter'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final rawText = input.text;
    input.dispose();
    if (ok != true || !mounted) return;
    try {
      final rows = rawText
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n')
          .replaceFirst(RegExp(r'\n+$'), '')
          .split('\n')
          .map((s) => s.split('\t'))
          .toList();
      final students = visible;
      final r0 = students.indexWhere((s) => s.studentId == startStudent),
          c0 = items.indexWhere((i) => i.gradeItemId == startItem);
      if (r0 + rows.length > students.length ||
          rows.any((r) => c0 + r.length > items.length)) {
        throw const FormatException(
          'The block extends past the displayed students or assessments.',
        );
      }
      final edits = <(Student, GradeItem, double?)>[];
      for (var r = 0; r < rows.length; r++) {
        for (var c = 0; c < rows[r].length; c++) {
          edits.add((
            students[r0 + r],
            items[c0 + c],
            parse(rows[r][c], items[c0 + c].maxScore),
          ));
        }
      }
      final teacher = _resolvedTeacherId();
      if (teacher == null) throw StateError('Sign in before saving.');
      for (final (s, i, v) in edits) {
        final k = book.key(s.studentId, i.gradeItemId);
        controller(k, null).text = v == null ? '' : fmt(v);
        dirty.add(k);
      }
      setState(() => working = true);
      var done = 0;
      var historyFailures = 0;
      for (final (s, i, v) in edits) {
        await book.saveScore(s.studentId, i, v, teacher);
        if (book.saveState == GradebookSaveState.historyIncomplete) {
          historyFailures++;
        }
        dirty.remove(book.key(s.studentId, i.gradeItemId));
        done++;
      }
      message(
        '$done scores saved.${historyFailures > 0 ? ' History is incomplete for $historyFailures scores.' : ''}',
      );
    } catch (e) {
      message('Paste stopped: $e. Unsaved entries remain visible for retry.');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> backup() async {
    if (dirty.isNotEmpty) {
      message('Save or correct unfinished entries before exporting.');
      return;
    }
    try {
      final repo = book.repository,
          classes = await repo.loadClasses(),
          output = <Map<String, dynamic>>[];
      for (final c in classes.where((c) => !c.isArchived)) {
        final w = GradebookWorkspace(repo, c.classId);
        await w.load();
        output.add({
          'class': c.toJson(),
          'students': w.students.map((s) => s.toJson()).toList(),
          'categories': w.categories.map((c) => c.toJson()).toList(),
          'items': w.items.map((i) => i.toJson()).toList(),
          'scores': w.values,
          'exams': w.exams.map((e) => e.toJson()).toList(),
        });
        w.dispose();
      }
      if (!await downloadBrowserText(
        jsonEncode({
          'version': 1,
          'format': 'instructos-gradebook',
          'classes': output,
        }),
        'InstructOS-gradebook-backup.json',
        'application/json',
      )) {
        throw StateError('Download is unavailable on this platform.');
      }
      message('Backup downloaded.');
    } catch (e) {
      message('Backup failed: $e');
    }
  }

  Future<void> _reviewGradingPeriods() async {
    if (!GradeFlowExistingProjectPreview.enabled ||
        !GradeFlowExistingProjectPreview.syntheticOnly ||
        !book.loaded) return;
    if (working ||
        dirty.isNotEmpty ||
        _savingFields.isNotEmpty ||
        _pendingSteps.isNotEmpty ||
        book.saveState == GradebookSaveState.saving) {
      message('Save or correct your unfinished entries first.');
      return;
    }
    final record = context.read<ClassService>().getClassById(widget.classId);
    if (record == null) {
      message('Fictional class not available.');
      return;
    }
    setState(() => working = true);
    try {
      final snapshot = await NativePeriodSnapshot.capture(book.repository,
          ownerId: record.teacherId, classId: widget.classId);
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => NativePeriodReviewDialog(snapshot: snapshot));
    } catch (e) {
      if (mounted) message('Grading periods demo unavailable: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _openGradingPeriods() async {
    if (!book.loaded ||
        !FirebaseService.isAvailable ||
        GradeFlowExistingProjectPreview.syntheticOnly) {
      return;
    }
    if (working ||
        dirty.isNotEmpty ||
        _savingFields.isNotEmpty ||
        _pendingSteps.isNotEmpty ||
        book.saveState == GradebookSaveState.saving) {
      message('Save or correct your unfinished entries first.');
      return;
    }
    final auth = context.read<AuthService>();
    final owner = auth.currentUser?.userId;
    final classId = widget.classId;
    final record = context.read<ClassService>().getClassById(classId);
    if (owner == null || record == null || record.teacherId != owner) {
      message('Sign in as this class owner to manage grading periods.');
      return;
    }

    setState(() => working = true);
    try {
      final calendar =
          await const AcademicCalendarService().loadForUser(owner);
      if (!mounted) return;
      _calendar = calendar;
      final repository =
          EmulatorClassroomParticipation.periodRepositoryFor(owner);
      final session = GradingPeriodUiController(
        repository,
        classId,
        ensureInitial: () => repository.ensurePeriod(
          classId,
          label: calendar.resolveForDate(DateTime.now()).label,
        ),
      );
      await session.initialize();
      if (!mounted) {
        session.dispose();
        return;
      }
      if (session.book == null) {
        final err = session.error ?? 'Could not open grading periods.';
        session.dispose();
        message(err);
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (routeContext) => ListenableBuilder(
            listenable: auth,
            builder: (_, __) => mounted &&
                    widget.classId == classId &&
                    auth.currentUser?.userId == owner
                ? PeriodGradebookWorkspace(
                    session: session,
                    classRecord: record,
                    authService: auth,
                    initialCalendar: _calendar,
                    onParticipation: EmulatorClassroomParticipation.enabled
                        ? () => showDialog<void>(
                              context: routeContext,
                              builder: (dialogContext) =>
                                  GradebookParticipationDialog(
                                repository: repository,
                                classId: classId,
                              ),
                            )
                        : null,
                    onClose: () => Navigator.of(routeContext).pop(),
                    export: (bytes, name) async {
                      if (!await downloadBrowserBytes(
                        bytes,
                        name,
                        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                      )) {
                        throw StateError('Download unavailable');
                      }
                    },
                  )
                : AlertDialog(
                    content: const Text('Classroom or account changed.'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(routeContext).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
          ),
        ),
      );
      session.dispose();
      if (mounted) widget.onRefreshParentPeriod?.call();
    } catch (e) {
      if (mounted) message('Could not open grading periods: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _handlePeriodExport() async {
    if (dirty.isNotEmpty || _savingFields.isNotEmpty || _stepTimers.isNotEmpty) {
      message('Save or correct unfinished entries before exporting.');
      return;
    }
    await widget.onExportPeriod?.call();
  }

  Future<void> export() async {
    if (dirty.isNotEmpty) {
      message('Save or correct unfinished entries before exporting.');
      return;
    }
    try {
      final excel = Excel.createExcel(), sheet = excel['All Classes'];
      excel.delete('Sheet1');
      final headers = [
        'Class',
        'Subject',
        'School Year',
        'Term',
        'Student ID',
        'Chinese Name',
        'English Name',
        ...GradebookExportProjection.summaryHeaders,
      ];
      sheet.appendRow(headers.map(TextCellValue.new).toList());
      final classes = await book.repository.loadClasses();
      for (final c in classes.where((c) => !c.isArchived)) {
        final w = GradebookWorkspace(book.repository, c.classId);
        await w.load();
        for (final s in w.students) {
          CellValue? number(double? v) => v == null ? null : DoubleCellValue(v);
          sheet.appendRow([
            TextCellValue(c.className),
            TextCellValue(c.subject),
            TextCellValue(c.schoolYear),
            TextCellValue(c.term),
            TextCellValue(s.studentId),
            TextCellValue(s.chineseName),
            TextCellValue(s.englishFullName),
            ...GradebookExportProjection.calculatedValues(
              w,
              s.studentId,
            ).map(number),
          ]);
        }
        w.dispose();
      }
      final detail = excel['Assessments'];
      detail.appendRow(
        [
          'Class ID',
          'Student ID',
          'Student',
          'Category',
          'Assessment',
          'Maximum',
          'Score',
        ].map(TextCellValue.new).toList(),
      );
      for (final c in classes.where((c) => !c.isArchived)) {
        final w = GradebookWorkspace(book.repository, c.classId);
        await w.load();
        for (final s in w.students) {
          for (final i in w.items) {
            final v = w.score(s.studentId, i.gradeItemId);
            detail.appendRow([
              TextCellValue(c.classId),
              TextCellValue(s.studentId),
              TextCellValue(s.englishFullName),
              TextCellValue(
                w.categories
                        .where((c) => c.categoryId == i.categoryId)
                        .firstOrNull
                        ?.name ??
                    '',
              ),
              TextCellValue(i.name),
              DoubleCellValue(i.maxScore),
              v == null ? null : DoubleCellValue(v),
            ]);
          }
        }
        w.dispose();
      }
      final bytes = excel.encode();
      if (bytes == null ||
          !await downloadBrowserBytes(
            Uint8List.fromList(bytes),
            'grades_all_classes.xlsx',
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          )) {
        throw StateError('Download unavailable.');
      }
      message('Excel downloaded. Missing scores remain blank.');
    } catch (e) {
      message('Export failed: $e');
    }
  }

  GradeFlowOSController? _maybeOsController(BuildContext context) {
    try {
      return context.watch<GradeFlowOSController>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  String _gradeStatusLabel() {
    return widget.periodSealed
        ? 'Read-only archive'
        : working || _savingFields.isNotEmpty
            ? 'Saving…'
            : book.saveState == GradebookSaveState.failed
                ? 'Save failed — retry your entry'
                : widget.periodLocked
                    ? 'Locked — reload or recover before editing'
                    : _stepTimers.isNotEmpty
                        ? 'Changes pending…'
                        : dirty.isNotEmpty
                            ? 'Unfinished entries'
                            : switch (book.saveState) {
                                GradebookSaveState.ready => 'Ready',
                                GradebookSaveState.saving => 'Saving…',
                                GradebookSaveState.saved => 'Saved',
                                GradebookSaveState.failed =>
                                  'Save failed — retry your entry',
                                GradebookSaveState.historyIncomplete =>
                                  'Score saved — history incomplete',
                              };
  }

  Widget _buildPeriodDropdown({required bool compact}) {
    final periods = widget.periods ?? const <GradingPeriod>[];
    return DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue: widget.selectedPeriodId,
      key: ValueKey('period-${widget.selectedPeriodId}'),
      style: TextStyle(
        fontSize: compact ? 13 : 13.5,
        color: Theme.of(context).colorScheme.onSurface,
      ),
      decoration: InputDecoration(
        labelText: 'Grading period',
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 10,
          vertical: compact ? 7 : 8,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      items: [
        for (final p in periods)
          DropdownMenuItem(
            value: p.periodId,
            child: Text(
              '${p.label} · ${p.isSealed ? "Archived" : "Active"}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: widget.periodBusy || widget.onSelectPeriod == null
          ? null
          : (id) {
              if (id == null) return;
              unawaited(widget.onSelectPeriod!(id));
            },
    );
  }

  Widget _buildCompactStatusBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xff133c67), Color(0xff14817b)],
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '${book.students.length} · GPA ${fmt(_effectiveCourseworkSplit)}% + Exam ${fmt(100 - _effectiveCourseworkSplit)}%',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Future<void> _undoLastEditAction() async {
    setState(() => working = true);
    try {
      await book.undoLastEdit();
      for (final f in fields.values) {
        f.dispose();
      }
      fields.clear();
    } catch (e) {
      message('Undo failed: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _saveDirtyEntries() async {
    for (final s in book.students) {
      for (final i in book.items) {
        await commit(s, i);
      }
      await commit(s, null);
    }
  }

  Widget _buildMoreActionsButton({
    required ThemeData theme,
    required bool compact,
    required bool showNewPeriodInMenu,
    required bool includeToolbarActions,
  }) {
    final assessments =
        category == null ? <GradeItem>[] : book.categoryItems(category!);
    final boundIds = _boundParticipationIds;
    final hasEditableAssessments =
        assessments.any((i) => !boundIds.contains(i.gradeItemId));
    final hasVisibleRows = visible.isNotEmpty;
    final splitEditable = !_isPeriodMode || widget.periodNativePolicy;

    return PopupMenuButton<String>(
      key: const ValueKey('gradebook-header-more-btn'),
      tooltip: 'More actions',
      onSelected: (value) async {
        switch (value) {
          case 'new_period':
            if (widget.onStartNewPeriod != null) {
              await widget.onStartNewPeriod!();
            }
          case 'participation':
            if (widget.onParticipation != null) {
              await widget.onParticipation!();
            }
          case 'calendar':
            if (widget.onEditCalendar != null) {
              await widget.onEditCalendar!();
            }
          case 'reload':
            if (widget.onReloadPeriod != null) {
              await widget.onReloadPeriod!();
            }
          case 'undo':
            await _undoLastEditAction();
          case 'fill':
            await fillColumn();
          case 'split':
            await editOverallWeights();
          case 'weights':
            await editCategoryWeights();
          case 'add_assessment':
            await addAssessment();
          case 'paste':
            await paste();
          case 'save_dirty':
            await _saveDirtyEntries();
        }
      },
      itemBuilder: (ctx) {
        final periodMenuItems = <PopupMenuEntry<String>>[
          if (showNewPeriodInMenu &&
              !widget.periodSealed &&
              widget.onStartNewPeriod != null)
            PopupMenuItem<String>(
              value: 'new_period',
              enabled: !widget.periodLocked && !working,
              child: const KeyedSubtree(
                key: ValueKey('period-new-btn'),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add, size: 18),
                    SizedBox(width: 8),
                    Text('New grading period'),
                  ],
                ),
              ),
            ),
          if (compact &&
              !widget.periodSealed &&
              widget.onParticipation != null)
            PopupMenuItem<String>(
              value: 'participation',
              enabled: !widget.periodLocked && !working,
              child: const KeyedSubtree(
                key: ValueKey('period-participation-btn'),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.fact_check_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('Private participation'),
                  ],
                ),
              ),
            ),
          if (widget.onEditCalendar != null)
            PopupMenuItem<String>(
              value: 'calendar',
              enabled: !widget.periodBusy && !working,
              child: KeyedSubtree(
                key: const ValueKey('period-calendar-btn'),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.date_range_outlined, size: 18),
                    const SizedBox(width: 8),
                    Text('${widget.calendarYearLabel ?? ''} · Calendar'),
                  ],
                ),
              ),
            ),
          if (widget.onReloadPeriod != null)
            PopupMenuItem<String>(
              value: 'reload',
              enabled: !widget.periodBusy && !working,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.refresh, size: 18),
                  SizedBox(width: 8),
                  Text('Reload'),
                ],
              ),
            ),
        ];

        final toolbarMenuItems = <PopupMenuEntry<String>>[
          if (includeToolbarActions && !widget.periodSealed) ...[
            if (periodMenuItems.isNotEmpty) const PopupMenuDivider(),
            PopupMenuItem<String>(
              value: 'undo',
              enabled: !_isMutatingBlocked && dirty.isEmpty && book.canUndo,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.undo, size: 18),
                  SizedBox(width: 8),
                  Text('Undo last edit'),
                ],
              ),
            ),
            if (widget.studentId == null)
              PopupMenuItem<String>(
                value: 'fill',
                enabled: !_isMutatingBlocked &&
                    dirty.isEmpty &&
                    _savingFields.isEmpty,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.view_column_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('Fill column'),
                  ],
                ),
              ),
            if (widget.studentId == null)
              PopupMenuItem<String>(
                value: 'split',
                enabled: !_isMutatingBlocked &&
                    splitEditable &&
                    dirty.isEmpty &&
                    _savingFields.isEmpty,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.pie_chart_outline, size: 18),
                    SizedBox(width: 8),
                    Text('GPA / Exam split'),
                  ],
                ),
              ),
            if (widget.studentId == null)
              PopupMenuItem<String>(
                value: 'weights',
                enabled: !_isMutatingBlocked &&
                    dirty.isEmpty &&
                    _savingFields.isEmpty,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.tune, size: 18),
                    SizedBox(width: 8),
                    Text('Edit category weights'),
                  ],
                ),
              ),
            if (!summary && category != null)
              PopupMenuItem<String>(
                value: 'add_assessment',
                enabled: !_isMutatingBlocked,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add, size: 18),
                    SizedBox(width: 8),
                    Text('Add assessment'),
                  ],
                ),
              ),
            if (!summary && hasEditableAssessments && hasVisibleRows)
              PopupMenuItem<String>(
                value: 'paste',
                enabled: !_isMutatingBlocked && dirty.isEmpty,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.content_paste, size: 18),
                    SizedBox(width: 8),
                    Text('Paste scores'),
                  ],
                ),
              ),
            if (dirty.isNotEmpty)
              PopupMenuItem<String>(
                value: 'save_dirty',
                enabled: !_isMutatingBlocked,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.save_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('Save unfinished entries'),
                  ],
                ),
              ),
          ],
        ];
        return [...periodMenuItems, ...toolbarMenuItems];
      },
      child: Semantics(
        button: true,
        label: 'More actions',
        child: Container(
          width: compact ? 34 : 36,
          height: compact ? 34 : 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.more_vert, size: compact ? 18 : 20),
        ),
      ),
    );
  }

  Widget? _buildPeriodAlertStrip(ThemeData theme) {
    if (widget.periodError == null && widget.onRecoverRollover == null) {
      return null;
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          if (widget.periodError != null)
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  widget.periodError!,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ),
          if (widget.periodError == null && widget.onRecoverRollover != null)
            const Expanded(
              child: Text(
                'Pending period rollover needs recovery before editing.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          if (widget.onRecoverRollover != null)
            FilledButton.tonal(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 32),
              ),
              onPressed: widget.periodBusy
                  ? null
                  : () => unawaited(widget.onRecoverRollover!()),
              child: const Text('Recover rollover'),
            ),
          if (widget.periodError != null && widget.onReloadPeriod != null)
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 32),
              ),
              onPressed: widget.periodBusy
                  ? null
                  : () => unawaited(widget.onReloadPeriod!()),
              child: const Text('Reload'),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader(
    ThemeData theme,
    bool ambient,
    double maxWidth,
    bool compact,
  ) {
    final compactButtonStyle = ButtonStyle(
      visualDensity: VisualDensity.compact,
      minimumSize: WidgetStatePropertyAll(Size(0, compact ? 32 : 36)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: compact ? 10 : 12, vertical: 6),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    final showInlineNewPeriod = !compact &&
        !widget.periodSealed &&
        widget.onStartNewPeriod != null &&
        maxWidth >= 1120;
    final alertStrip = _buildPeriodAlertStrip(theme);
    final hasStructuredPeriods = _isPeriodMode &&
        widget.periods != null &&
        widget.selectedPeriodId != null;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: ambient ? 0.92 : 0.96),
        borderRadius: BorderRadius.circular(compact ? 14 : 16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 12,
        vertical: compact ? 6 : 8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (compact)
            Row(
              children: [
                IconButton(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 34, minHeight: 34),
                  iconSize: 20,
                  tooltip: widget.backTooltip ??
                      (widget.studentId == null
                          ? 'Back to Classroom'
                          : 'Close'),
                  onPressed: () async {
                    if (await leave() && mounted) {
                      _navigateOut();
                    }
                  },
                  icon: const Icon(Icons.arrow_back),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.studentId == null ? 'Gradebook' : 'Quick score',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        _resolvedClassName(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (widget.studentId != null)
                  FilledButton.tonal(
                    style: compactButtonStyle,
                    onPressed: () async {
                      if (await leave() && mounted) {
                        Navigator.pop(context);
                        context.go(AppRoutes.osClassGradebook(widget.classId));
                      }
                    },
                    child: const Text('Full'),
                  ),
                if (widget.studentId == null &&
                    _isPeriodMode &&
                    !widget.periodSealed &&
                    widget.onExportPeriod != null) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: 'Export Excel',
                    child: FilledButton.icon(
                      key: const ValueKey('period-export-active-btn'),
                      style: compactButtonStyle,
                      onPressed: working || widget.periodLocked
                          ? null
                          : _handlePeriodExport,
                      icon: const Icon(Icons.download, size: 16),
                      label: const Text('Export'),
                    ),
                  ),
                ] else if (widget.studentId == null && !_isPeriodMode) ...[
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    style: compactButtonStyle,
                    onPressed: working ? null : export,
                    icon: const Icon(Icons.download, size: 16),
                    label: const Text('Export'),
                  ),
                ],
                if (hasStructuredPeriods || !_isPeriodMode) ...[
                  const SizedBox(width: 6),
                  _buildMoreActionsButton(
                    theme: theme,
                    compact: true,
                    showNewPeriodInMenu: true,
                    includeToolbarActions: _isPeriodMode,
                  ),
                ],
              ],
            )
          else
            Row(
              children: [
                IconButton(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 36, minHeight: 36),
                  iconSize: 20,
                  tooltip: widget.backTooltip ??
                      (widget.studentId == null
                          ? 'Back to Classroom'
                          : 'Close'),
                  onPressed: () async {
                    if (await leave() && mounted) {
                      _navigateOut();
                    }
                  },
                  icon: const Icon(Icons.arrow_back),
                ),
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: maxWidth >= 1120 ? 210 : 165,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.studentId == null ? 'Gradebook' : 'Quick score',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        _resolvedClassName(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (hasStructuredPeriods) ...[
                  const SizedBox(width: 12),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: maxWidth >= 1120 ? 220 : 185,
                      ),
                      child: _buildPeriodDropdown(compact: false),
                    ),
                  ),
                ],
                const Spacer(),
                if (widget.studentId != null)
                  FilledButton.tonal(
                    style: compactButtonStyle,
                    onPressed: () async {
                      if (await leave() && mounted) {
                        Navigator.pop(context);
                        context.go(
                          AppRoutes.osClassGradebook(widget.classId),
                        );
                      }
                    },
                    child: const Text('Open full gradebook'),
                  ),
                if (widget.studentId == null && _isPeriodMode) ...[
                  if (showInlineNewPeriod) ...[
                    OutlinedButton.icon(
                      key: const ValueKey('period-new-btn'),
                      style: compactButtonStyle,
                      onPressed: widget.periodLocked
                          ? null
                          : () => unawaited(widget.onStartNewPeriod!()),
                      icon: const Icon(Icons.add, size: 17),
                      label: const Text('New grading period'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (!widget.periodSealed && widget.onParticipation != null) ...[
                    OutlinedButton.icon(
                      key: const ValueKey('period-participation-btn'),
                      style: compactButtonStyle,
                      onPressed: working || widget.periodLocked
                          ? null
                          : () => unawaited(widget.onParticipation!()),
                      icon: const Icon(Icons.fact_check_outlined, size: 17),
                      label: Text(
                        maxWidth >= 980
                            ? 'Private participation'
                            : 'Participation',
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (!widget.periodSealed && widget.onExportPeriod != null) ...[
                    FilledButton.icon(
                      key: const ValueKey('period-export-active-btn'),
                      style: compactButtonStyle,
                      onPressed: working || widget.periodLocked
                          ? null
                          : _handlePeriodExport,
                      icon: const Icon(Icons.download, size: 17),
                      label: const Text('Export Excel'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (widget.periodSealed && widget.onExportPeriod != null) ...[
                    FilledButton.icon(
                      key: const ValueKey('period-export-historical-btn'),
                      style: compactButtonStyle,
                      onPressed: working || widget.periodLocked
                          ? null
                          : () => unawaited(widget.onExportPeriod!()),
                      icon: const Icon(Icons.download, size: 17),
                      label: const Text('Export historical Excel'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  _buildMoreActionsButton(
                    theme: theme,
                    compact: false,
                    showNewPeriodInMenu: !showInlineNewPeriod,
                    includeToolbarActions: false,
                  ),
                ] else if (widget.studentId == null) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (EmulatorClassroomParticipation.enabled)
                        OutlinedButton.icon(
                          style: compactButtonStyle,
                          onPressed: working || !book.loaded
                              ? null
                              : () async {
                                  final auth = context.read<AuthService>();
                                  final owner = auth.currentUser?.userId;
                                  if (owner == null) return;
                                  final repository =
                                      EmulatorClassroomParticipation
                                          .periodRepositoryFor(owner);
                                  await showDialog<void>(
                                    context: context,
                                    builder: (_) =>
                                        GradebookParticipationDialog(
                                      repository: repository,
                                      classId: widget.classId,
                                    ),
                                  );
                                },
                          icon: const Icon(Icons.fact_check_outlined, size: 17),
                          label: const Text('Saved participation'),
                        ),
                      if (GradeFlowExistingProjectPreview.enabled &&
                          GradeFlowExistingProjectPreview.syntheticOnly)
                        OutlinedButton.icon(
                          style: compactButtonStyle,
                          onPressed: working || !book.loaded
                              ? null
                              : _reviewGradingPeriods,
                          icon: const Icon(Icons.history, size: 17),
                          label: const Text('Grading periods demo'),
                        )
                      else if (EmulatorClassroomParticipation.periodsAvailable)
                        OutlinedButton.icon(
                          key: const ValueKey('gradebook-periods-btn'),
                          style: compactButtonStyle,
                          onPressed: working || !book.loaded
                              ? null
                              : _openGradingPeriods,
                          icon: const Icon(Icons.history, size: 17),
                          label: const Text('Grading periods'),
                        ),
                      OutlinedButton.icon(
                        style: compactButtonStyle,
                        onPressed: working ? null : importBackup,
                        icon: const Icon(Icons.upload_file, size: 17),
                        label: const Text('Import scores'),
                      ),
                      OutlinedButton.icon(
                        style: compactButtonStyle,
                        onPressed: working ? null : backup,
                        icon: const Icon(Icons.backup_outlined, size: 17),
                        label: const Text('Backup'),
                      ),
                      FilledButton.icon(
                        style: compactButtonStyle,
                        onPressed: working ? null : export,
                        icon: const Icon(Icons.download, size: 17),
                        label: const Text('Export Excel'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          if (compact && hasStructuredPeriods) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(child: _buildPeriodDropdown(compact: true)),
                const SizedBox(width: 8),
                if (widget.periodSealed && widget.onExportPeriod != null)
                  FilledButton.icon(
                    key: const ValueKey('period-export-historical-btn'),
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
                      padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: working || widget.periodLocked
                        ? null
                        : () => unawaited(widget.onExportPeriod!()),
                    icon: const Icon(Icons.download, size: 15),
                    label: const Text(
                      'Export historical Excel',
                      style: TextStyle(fontSize: 12),
                    ),
                  )
                else
                  Flexible(child: _buildCompactStatusBadge()),
              ],
            ),
          ],
          if (widget.periodControls != null) widget.periodControls!,
          if (alertStrip != null) alertStrip,
          if (widget.periodBusy)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: LinearProgressIndicator(minHeight: 2),
            ),
        ],
      ),
    );
  }

  Widget _buildStatusBanner(bool compact) {
    final status = _gradeStatusLabel();
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 14,
        vertical: compact ? 6 : 7,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xff133c67), Color(0xff14817b)],
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Text(
              '${book.students.length} students',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
            const SizedBox(width: 14),
            Text(
              status,
              style: const TextStyle(color: Colors.white, fontSize: 12.5),
            ),
            const SizedBox(width: 14),
            Text(
              'GPA ${fmt(_effectiveCourseworkSplit)}% + Exam ${fmt(100 - _effectiveCourseworkSplit)}%',
              style: const TextStyle(color: Colors.white, fontSize: 12.5),
            ),
            const SizedBox(width: 14),
            Text(
              categoryWeightSummary,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.92),
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildArchivedPeriodCardBody(
    ThemeData theme,
    double tableMinWidth, {
    required bool scrollableHeight,
    required bool compact,
  }) {
    final p = widget.selectedPeriod!;
    final data = p.dataset;
    final grades = HistoricalGradeExportAdapter().calculate(p);
    final activeItems = data.assessments
        .where((a) => a.isActive && a.name.toLowerCase() != 'category total')
        .toList();
    final activeCategories = data.categories.where((c) => c.isActive).toList();
    final filteredStudents = data.students
        .where((s) => widget.studentId == null || s.studentId == widget.studentId)
        .toList();
    String val(double? v) => v == null ? '—' : v.toStringAsFixed(2);

    final table = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: tableMinWidth),
        child: DataTable(
          headingRowHeight: 40,
          dataRowMinHeight: 42,
          dataRowMaxHeight: 44,
          horizontalMargin: compact ? 8 : 12,
          columnSpacing: compact ? 12 : 16,
          headingRowColor: WidgetStatePropertyAll(
            theme.colorScheme.primary.withValues(alpha: .07),
          ),
          columns: [
            const DataColumn(label: Text('Student')),
            const DataColumn(label: Text('Class / Seat')),
            for (final c in activeCategories)
              DataColumn(
                numeric: true,
                label: Text('${c.name} (${fmt(c.weightPercent)}%)'),
              ),
            const DataColumn(numeric: true, label: Text('GPA')),
            const DataColumn(numeric: true, label: Text('Exam')),
            const DataColumn(numeric: true, label: Text('Final')),
            for (final a in activeItems)
              DataColumn(
                numeric: true,
                label: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(height: 1.1),
                    ),
                    Text(
                      'out of ${fmt(a.maxScore)}',
                      style: theme.textTheme.bodySmall?.copyWith(height: 1.1),
                    ),
                  ],
                ),
              ),
          ],
          rows: [
            for (final s in filteredStudents)
              DataRow(
                cells: [
                  DataCell(
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.englishFullName,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            height: 1.15,
                          ),
                        ),
                        Text(
                          '${s.chineseName} · ${s.studentId}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                  DataCell(Text('${s.classCode ?? ''} / ${s.seatNo ?? ''}')),
                  for (final c in activeCategories)
                    DataCell(Text(val(grades[s.studentId]?[c.categoryId]))),
                  for (final key in ['processScore', 'examScore', 'finalGrade'])
                    DataCell(Text(val(grades[s.studentId]?[key]))),
                  for (final a in activeItems)
                    DataCell(Text(val(() {
                      final score = data.scores
                          .where((v) =>
                              v.studentId == s.studentId &&
                              v.gradeItemId == a.gradeItemId)
                          .firstOrNull;
                      return score == null &&
                              p.policyVersion ==
                                  GradingPeriod.calculationVersion
                          ? a.maxScore
                          : score?.score;
                    }()))),
                ],
              ),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.lock_outline,
              size: 16,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Archived period · Read only',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          '${filteredStudents.length} students · Immutable snapshot (${p.policyVersion == GradingPeriod.nativeCalculationVersion ? 'Native v2' : 'Legacy v1'} calculation policy).',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (scrollableHeight)
          Expanded(child: SingleChildScrollView(child: table))
        else
          table,
      ],
    );
  }

  Widget _buildEditableCardBody(
    ThemeData theme,
    double tableMinWidth, {
    required bool scrollableHeight,
    required bool compact,
  }) {
    final rows = visible;
    final assessments =
        category == null ? <GradeItem>[] : book.categoryItems(category!);
    final boundIds = _boundParticipationIds;
    final hasEditableAssessments =
        assessments.any((i) => !boundIds.contains(i.gradeItemId));
    final legacyActiveGrades =
        _isPeriodMode && !widget.periodNativePolicy && widget.selectedPeriod != null
            ? HistoricalGradeExportAdapter().calculate(widget.selectedPeriod!)
            : null;
    final splitEditable = !_isPeriodMode || widget.periodNativePolicy;

    final compactToolbarBtnStyle = ButtonStyle(
      visualDensity: VisualDensity.compact,
      minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    final table = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: tableMinWidth),
        child: DataTable(
          headingRowHeight: 40,
          dataRowMinHeight: compact ? 44 : 42,
          dataRowMaxHeight: compact ? 46 : 42,
          horizontalMargin: compact ? 8 : 12,
          columnSpacing: compact ? 12 : 16,
          headingRowColor: WidgetStatePropertyAll(
            theme.colorScheme.primary.withValues(alpha: .07),
          ),
          columns: [
            const DataColumn(label: Text('Student')),
            const DataColumn(label: Text('Class / Seat')),
            if (summary && legacyActiveGrades != null) ...[
              ...book.categories.map(
                (c) => DataColumn(numeric: true, label: Text(c.name)),
              ),
              const DataColumn(numeric: true, label: Text('GPA')),
              const DataColumn(
                label: SizedBox(width: 134, child: Center(child: Text('Exam'))),
              ),
              const DataColumn(numeric: true, label: Text('Final')),
            ] else if (summary) ...[
              ...GradebookWorkspace.processWeights.keys.map(
                (k) => DataColumn(numeric: true, label: Text(k)),
              ),
              const DataColumn(numeric: true, label: Text('GPA')),
              const DataColumn(
                label: SizedBox(width: 134, child: Center(child: Text('Exam'))),
              ),
              const DataColumn(numeric: true, label: Text('Final')),
            ] else ...[
              ...assessments.map(
                (i) => DataColumn(
                  label: SizedBox(
                    width: 134,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          i.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(height: 1.1),
                        ),
                        Text(
                          boundIds.contains(i.gradeItemId)
                              ? 'Private'
                              : 'out of ${fmt(i.maxScore)}',
                          style: theme.textTheme.bodySmall?.copyWith(height: 1.1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const DataColumn(numeric: true, label: Text('Average')),
            ],
          ],
          rows: rows.map((s) {
            return DataRow(
              cells: [
                DataCell(
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.englishFullName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          height: 1.15,
                        ),
                      ),
                      Text(
                        '${s.chineseName} · ${s.studentId}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                ),
                DataCell(Text('${s.classCode ?? ''} / ${s.seatNo ?? ''}')),
                if (summary && legacyActiveGrades != null) ...[
                  ...book.categories.map(
                    (c) => DataCell(
                      Text(fmt(legacyActiveGrades[s.studentId]?[c.categoryId])),
                    ),
                  ),
                  DataCell(
                    Text(fmt(legacyActiveGrades[s.studentId]?['processScore'])),
                  ),
                  DataCell(scoreField(s, null)),
                  DataCell(
                    Text(fmt(legacyActiveGrades[s.studentId]?['finalGrade'])),
                  ),
                ] else if (summary) ...[
                  ...GradebookWorkspace.processWeights.keys.map((k) {
                    final cats = book.categories
                        .where((c) => GradebookWorkspace.canonical(c.name) == k)
                        .toList();
                    return DataCell(
                      Text(
                        fmt(
                          cats.length == 1
                              ? book.average(
                                  s.studentId,
                                  cats.single.categoryId,
                                )
                              : null,
                        ),
                      ),
                    );
                  }),
                  DataCell(Text(fmt(book.process(s.studentId)))),
                  DataCell(scoreField(s, null)),
                  DataCell(Text(fmt(book.finalGrade(s.studentId)))),
                ] else ...[
                  ...assessments.map(
                    (i) => DataCell(
                      boundIds.contains(i.gradeItemId)
                          ? _readOnlyParticipationCell(s, i)
                          : scoreField(s, i),
                    ),
                  ),
                  DataCell(
                    Text(
                      fmt(
                        category == null
                            ? null
                            : legacyActiveGrades == null
                                ? book.average(s.studentId, category!)
                                : legacyActiveGrades[s.studentId]?[category!],
                      ),
                    ),
                  ),
                ],
              ],
            );
          }).toList(),
        ),
      ),
    );

    final categoryChips = <Widget>[
      for (final c in book.categories)
        ChoiceChip(
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          labelPadding: const EdgeInsets.symmetric(horizontal: 6),
          label: Text(c.name),
          selected: !summary && category == c.categoryId,
          onSelected: working
              ? null
              : (_) => setState(() {
                    summary = false;
                    category = c.categoryId;
                  }),
        ),
      ChoiceChip(
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        labelPadding: const EdgeInsets.symmetric(horizontal: 6),
        label: const Text('Summary'),
        selected: summary,
        onSelected: working ? null : (_) => setState(() => summary = true),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact)
          SizedBox(
            height: 36,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < categoryChips.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    categoryChips[i],
                  ],
                ],
              ),
            ),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ...categoryChips,
              TextButton.icon(
                style: compactToolbarBtnStyle,
                onPressed: _isMutatingBlocked ||
                        dirty.isNotEmpty ||
                        !book.canUndo
                    ? null
                    : _undoLastEditAction,
                icon: const Icon(Icons.undo, size: 17),
                label: const Text('Undo last edit'),
              ),
              if (widget.studentId == null) ...[
                OutlinedButton.icon(
                  style: compactToolbarBtnStyle,
                  onPressed: _isMutatingBlocked ||
                          dirty.isNotEmpty ||
                          _savingFields.isNotEmpty
                      ? null
                      : fillColumn,
                  icon: const Icon(Icons.view_column_outlined, size: 17),
                  label: const Text('Fill column'),
                ),
                OutlinedButton.icon(
                  style: compactToolbarBtnStyle,
                  onPressed: _isMutatingBlocked ||
                          !splitEditable ||
                          dirty.isNotEmpty ||
                          _savingFields.isNotEmpty
                      ? null
                      : editOverallWeights,
                  icon: const Icon(Icons.pie_chart_outline, size: 17),
                  label: const Text('GPA / Exam split'),
                ),
                OutlinedButton.icon(
                  style: compactToolbarBtnStyle,
                  onPressed: _isMutatingBlocked ||
                          dirty.isNotEmpty ||
                          _savingFields.isNotEmpty
                      ? null
                      : editCategoryWeights,
                  icon: const Icon(Icons.tune, size: 17),
                  label: const Text('Edit category weights'),
                ),
              ],
              if (!summary && category != null)
                OutlinedButton.icon(
                  style: compactToolbarBtnStyle,
                  onPressed: _isMutatingBlocked ? null : addAssessment,
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('Add assessment'),
                ),
              if (!summary && hasEditableAssessments && rows.isNotEmpty)
                TextButton.icon(
                  style: compactToolbarBtnStyle,
                  onPressed:
                      _isMutatingBlocked || dirty.isNotEmpty ? null : paste,
                  icon: const Icon(Icons.content_paste, size: 17),
                  label: const Text('Paste scores'),
                ),
            ],
          ),
        const SizedBox(height: 6),
        if (compact)
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search, size: 18),
                      hintText: 'Find student',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() => search = v),
                  ),
                ),
              ),
              if (dirty.isNotEmpty) ...[
                const SizedBox(width: 6),
                FilledButton.tonal(
                  style: compactToolbarBtnStyle,
                  onPressed: _isMutatingBlocked ? null : _saveDirtyEntries,
                  child: const Text('Save unfinished entries'),
                ),
              ],
            ],
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 220,
                height: 36,
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: 'Find student',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => search = v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Enter scores, then press Enter or click outside to save. Blank means missing; zero counts as zero.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: 8),
              if (dirty.isNotEmpty)
                FilledButton.tonal(
                  style: compactToolbarBtnStyle,
                  onPressed: _isMutatingBlocked ? null : _saveDirtyEntries,
                  child: const Text('Save unfinished entries'),
                )
              else
                TextButton(
                  style: compactToolbarBtnStyle,
                  onPressed: null,
                  child: const Text('Save unfinished entries'),
                ),
            ],
          ),
        if ((!_isPeriodMode || widget.periodNativePolicy) &&
            !book.policyMatches)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: compactToolbarBtnStyle,
              onPressed: _isMutatingBlocked
                  ? null
                  : () async {
                      final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                                  title: const Text(
                                      'Use the confirmed syllabus weights?'),
                                  content: const Text(
                                      'Apply Participation 20%, Homework 30%, Quizzes 30%, Classwork 20% within GPA. Existing assessment scores remain unchanged.'),
                                  actions: [
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: const Text('Cancel')),
                                    FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: const Text('Apply weights'))
                                  ]));
                      if (ok != true) return;
                      try {
                        await book.setUpCategories();
                        if (mounted) {
                          setState(
                            () => category = book.categories.first.categoryId,
                          );
                        }
                      } catch (e) {
                        message('$e');
                      }
                    },
              child: const Text(
                'Apply confirmed GPA weights: 20% / 30% / 30% / 20%',
              ),
            ),
          ),
        const SizedBox(height: 6),
        if (scrollableHeight)
          Expanded(child: SingleChildScrollView(child: table))
        else
          table,
        const SizedBox(height: 4),
        Text(
          compact
              ? '${rows.length} students shown'
              : '${rows.length} students shown · Category averages require all assessment scores. Final grades require all four categories and an exam.',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_book == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final ambient = TeacherAppearanceOverlay.showsWorkspaceWallpaper(context);
    final os = _maybeOsController(context);
    final mq = MediaQuery.of(context);
    final isPhone = mq.size.shortestSide < 600;
    final canPinNav = os != null &&
        !os.presenterMode &&
        !isPhone &&
        mq.size.width >= kQuickNavigatorPinBreakpoint;
    final effectivePinnedNav = canPinNav && os.navigatorPinned;
    final hasFloatingEdgeHandle =
        os != null && !os.presenterMode && !effectivePinnedNav;

    return Theme(
      data: theme,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (!didPop && await leave() && context.mounted) {
            _navigateOut();
          }
        },
        child: Scaffold(
          backgroundColor: ambient
              ? Colors.transparent
              : (dark ? const Color(0xff07131f) : const Color(0xffe5eff9)),
          body: DecoratedBox(
            decoration: ambient
                ? const BoxDecoration()
                : BoxDecoration(
                    gradient: LinearGradient(
                      colors: dark
                          ? const [Color(0xff07131f), Color(0xff0c1d29)]
                          : const [
                              Color(0xffe5eff9),
                              Color(0xfff6f9fc),
                              Color(0xffeaf5f3),
                            ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, viewport) {
                  final compact = viewport.maxWidth < 700;
                  final outerRightPad = compact ? 8.0 : 12.0;
                  final outerLeftPad =
                      hasFloatingEdgeHandle ? 26.0 : outerRightPad;
                  final outerPadV = compact ? 6.0 : 8.0;
                  final contentMaxWidth = (viewport.maxWidth -
                          outerLeftPad -
                          outerRightPad)
                      .clamp(0.0, 1380.0)
                      .toDouble();
                  final tableMinWidth = (contentMaxWidth - (compact ? 16 : 24))
                      .clamp(0.0, 1320.0)
                      .toDouble();
                  final pinnedCardLayout = viewport.maxHeight >= 460;

                  Widget cardWidget({required bool pinned}) {
                    return Card(
                      // Real student scores must never reveal the ambient effect.
                      color: theme.colorScheme.surface,
                      surfaceTintColor: Colors.transparent,
                      margin: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(compact ? 16 : 20),
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          compact ? 8 : 12,
                          compact ? 8 : 10,
                          compact ? 8 : 12,
                          compact ? 6 : 8,
                        ),
                        child: widget.periodSealed &&
                                widget.selectedPeriod != null
                            ? _buildArchivedPeriodCardBody(
                                theme,
                                tableMinWidth,
                                scrollableHeight: pinned,
                                compact: compact,
                              )
                            : _buildEditableCardBody(
                                theme,
                                tableMinWidth,
                                scrollableHeight: pinned,
                                compact: compact,
                              ),
                      ),
                    );
                  }

                  final bodyChildren = <Widget>[
                    _buildHeader(theme, ambient, contentMaxWidth, compact),
                    SizedBox(height: compact ? 6 : 6),
                    if (!compact || !_isPeriodMode) ...[
                      _buildStatusBanner(compact),
                      const SizedBox(height: 6),
                    ],
                    if (loadError != null)
                      Text('Could not load grades: $loadError'),
                    if (!book.loaded && loadError == null)
                      const LinearProgressIndicator(),
                    if (book.loaded)
                      if (pinnedCardLayout)
                        Expanded(child: cardWidget(pinned: true))
                      else
                        cardWidget(pinned: false),
                  ];

                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1380),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          outerLeftPad,
                          outerPadV,
                          outerRightPad,
                          outerPadV,
                        ),
                        child: pinnedCardLayout
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: bodyChildren,
                              )
                            : SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: bodyChildren,
                                ),
                              ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OverallWeightsDialog extends StatefulWidget {
  const _OverallWeightsDialog({
    required this.initialPercent,
    required this.fmt,
  });

  final double initialPercent;
  final String Function(double?) fmt;

  @override
  State<_OverallWeightsDialog> createState() => _OverallWeightsDialogState();
}

class _OverallWeightsDialogState extends State<_OverallWeightsDialog> {
  late final TextEditingController _input =
      TextEditingController(text: widget.fmt(widget.initialPercent));

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final percent = double.tryParse(_input.text.trim());
    final valid =
        percent != null && percent.isFinite && percent >= 0 && percent <= 100;
    final coursework = valid ? percent : 40.0;
    return AlertDialog(
      title: const Text('Overall grade weighting'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Coursework (GPA) and exam must total 100%. '
                  'This changes calculated final grades but does not edit saved student scores.'),
              const SizedBox(height: 14),
              TextField(
                controller: _input,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Coursework / GPA percentage',
                  suffixText: '%',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              Text(
                  'Exam percentage: ${valid ? widget.fmt(100 - coursework) : '—'}%'),
              const SizedBox(height: 10),
              if (valid)
                Text('Example: coursework 90 and exam 70 → final '
                    '${widget.fmt(90 * coursework / 100 + 70 * (100 - coursework) / 100)}'),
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
          onPressed: valid ? () => Navigator.pop(context, percent) : null,
          child: const Text('Apply to this class'),
        ),
      ],
    );
  }
}

class _PeriodCategoryWeightsDialog extends StatefulWidget {
  const _PeriodCategoryWeightsDialog({
    required this.categories,
    required this.fmt,
  });

  final List<GradingCategory> categories;
  final String Function(double?) fmt;

  @override
  State<_PeriodCategoryWeightsDialog> createState() =>
      _PeriodCategoryWeightsDialogState();
}

class _PeriodCategoryWeightsDialogState
    extends State<_PeriodCategoryWeightsDialog> {
  late final Map<String, TextEditingController> _ctrls = {
    for (final cat in widget.categories)
      cat.categoryId: TextEditingController(text: widget.fmt(cat.weightPercent)),
  };

  @override
  void dispose() {
    for (final ctrl in _ctrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Map<String, double>? _parsedWeights() {
    final result = <String, double>{};
    for (final cat in widget.categories) {
      final parsed = double.tryParse(_ctrls[cat.categoryId]!.text.trim());
      if (parsed == null || !parsed.isFinite || parsed <= 0) return null;
      result[cat.categoryId] = parsed;
    }
    return result;
  }

  double? _total() {
    final parsed = _parsedWeights();
    if (parsed == null) return null;
    return parsed.values.fold<double>(0, (sum, v) => sum + v);
  }

  bool get _canResetDefaults =>
      widget.categories.length == GradebookWorkspace.processWeights.length &&
      GradebookWorkspace.processWeights.keys.every(
        (name) =>
            widget.categories
                .where((c) => GradebookWorkspace.canonical(c.name) == name)
                .length ==
            1,
      );

  @override
  Widget build(BuildContext context) {
    final total = _total();
    final valid = total != null && (total - 100).abs() < 0.001;
    return AlertDialog(
      title: const Text('Category weights'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Set how each category contributes to GPA for this grading period. Total must equal 100%.',
              ),
              const SizedBox(height: 12),
              for (final cat in widget.categories) ...[
                TextField(
                  key: ValueKey('cat-weight-${cat.categoryId}'),
                  controller: _ctrls[cat.categoryId],
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: '${cat.name} (%)',
                    suffixText: '%',
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
              ],
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    'Total: ${total == null ? '—' : widget.fmt(total)}% / 100%',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: valid
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.error,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  if (_canResetDefaults)
                    TextButton(
                      onPressed: () {
                        setState(() {
                          for (final cat in widget.categories) {
                            final canonical =
                                GradebookWorkspace.canonical(cat.name);
                            final weight =
                                GradebookWorkspace.processWeights[canonical]! *
                                    100;
                            _ctrls[cat.categoryId]!.text = widget.fmt(weight);
                          }
                        });
                      },
                      child: const Text('Reset 20/30/30/20'),
                    ),
                ],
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
          key: const ValueKey('save-category-weights-btn'),
          onPressed:
              valid ? () => Navigator.pop(context, _parsedWeights()) : null,
          child: const Text('Apply weights'),
        ),
      ],
    );
  }
}

class _AddAssessmentDialog extends StatefulWidget {
  @override
  State<_AddAssessmentDialog> createState() => _AddAssessmentDialogState();
}

class _AddAssessmentDialogState extends State<_AddAssessmentDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _max = TextEditingController(text: '100');

  @override
  void dispose() {
    _name.dispose();
    _max.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxScore = double.tryParse(_max.text.trim());
    final valid = _name.text.trim().isNotEmpty &&
        maxScore != null &&
        maxScore.isFinite &&
        maxScore > 0;
    return AlertDialog(
      title: const Text('Add assessment'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Assessment name'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _max,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Maximum score'),
                onChanged: (_) => setState(() {}),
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
          onPressed: valid
              ? () => Navigator.pop(
                    context,
                    (name: _name.text.trim(), max: maxScore),
                  )
              : null,
          child: const Text('Add'),
        ),
      ],
    );
  }
}
