import 'package:gradeflow/components/academic_calendar_dialog.dart';
import 'package:gradeflow/components/classroom/classroom_seat_panel.dart';
import 'package:gradeflow/components/communication/lesson_attendance_sheet.dart';
import 'dart:async';
import 'dart:math';
import 'package:gradeflow/components/cover_handover_dialog.dart';
import 'package:gradeflow/components/planner/planner_teaching_workspace.dart';
import 'package:gradeflow/components/seating/classroom_picker_animator.dart';
import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/models/academic_calendar.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/cover_handover.dart';
import 'package:gradeflow/models/grade_item.dart';
import 'package:gradeflow/models/student_score.dart';
import 'package:gradeflow/os/surfaces/classroom_presentation_view.dart';
import 'package:gradeflow/services/academic_calendar_service.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/classroom_lesson_context.dart';
import 'package:gradeflow/services/cover_handover_service.dart';
import 'package:gradeflow/services/gradebook_workspace.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:gradeflow/repositories/repository_factory.dart';
import 'package:gradeflow/widgets/teacher_appearance_overlay.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/models/seating_layout.dart';
import 'package:gradeflow/components/seating/seating_designer_view.dart';
import 'package:gradeflow/components/seating/planner_v2_dimensions_editor.dart';

import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/seating_service.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/components/participation_teacher_panel.dart';
import 'package:gradeflow/services/lesson_participation_ledger.dart';
import 'package:uuid/uuid.dart';
import 'package:gradeflow/components/period_participation_dialog.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/services/emulator_classroom_participation.dart';
import 'package:gradeflow/services/grading_period_participation_store.dart';
import 'package:gradeflow/services/grading_period_service.dart';

class ClassroomSurface extends StatefulWidget {
  const ClassroomSurface({
    super.key,
    required this.classId,
    this.startInSetup = false,
    this.forcePresenterMode = false,
    this.cleanCanvas = false,
    this.plannerV2 = false,
  });

  final String classId;
  final bool startInSetup;
  final bool forcePresenterMode;
  final bool cleanCanvas;
  final bool plannerV2;

  @override
  State<ClassroomSurface> createState() => _ClassroomSurfaceState();
}

class _ClassroomSurfaceState extends State<ClassroomSurface> {
  String? _selectedSeat;
  String? _selectedTableId;
  bool _loading = true;
  bool _toolsOpen = false;
  String? _pickedStudent;
  String? _pickedTable;
  String? _pickLabel;
  final _picker = ClassroomPickerAnimator();
  String? _scoreCategory;
  bool _setupMode = false;
  // New classes show the unseated roster automatically for drag placement.
  bool _showUnseatedRoster = true;
  int _fitRevision = 0;
  double _zoomFactor = 1;
  // Only the compile-time fictional review mode can open this demo.
  ValueNotifier<LessonParticipationLedger>? _demoParticipation;
  bool get _participationDemoEnabled =>
      GradeFlowExistingProjectPreview.enabled &&
      GradeFlowExistingProjectPreview.syntheticOnly;

  bool _openingParticipation = false;
  final CoverHandoverService _coverService = const CoverHandoverService();
  final AcademicCalendarService _calendarService =
      const AcademicCalendarService();
  CoverHandover? _todayCover;
  AcademicCalendarConfig? _academicCalendar;
  ClassroomLessonContext? _lessonContext;

  Future<void> _openSavedParticipation(
      Student student, List<Student> students) async {
    if (!EmulatorClassroomParticipation.enabled || _openingParticipation || _setupMode) {
      return;
    }
    final auth = context.read<AuthService>();
    final owner = auth.currentUser?.userId;
    final classId = widget.classId;
    final classroom = context.read<ClassService>().getClassById(classId);
    final roster = students.where((row) => row.classId == classId).toList();
    if (owner == null ||
        classroom == null ||
        classroom.teacherId != owner ||
        !roster.any((row) => row.studentId == student.studentId)) return;
    bool stillCurrent() =>
        mounted && widget.classId == classId && auth.currentUser?.userId == owner;
    setState(() => _openingParticipation = true);
    try {
      final repository = EmulatorClassroomParticipation.repositoryFor(owner);
      var book = await repository.load(classId);
      if (!stillCurrent()) return;
      if (book == null) {
        if (repository.isCloud) {
          final calendar = _academicCalendar ??
              await _calendarService.loadForUser(owner);
          if (!stillCurrent()) return;
          final currentCycle = calendar.resolveForDate(DateTime.now());
          book = await repository.ensurePeriod(
            classId,
            label: currentCycle.label,
          );
          if (!stillCurrent()) return;
        } else {
          final create = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Set up participation'),
              content: const Text(
                'Create a grading period for this fictional classroom to save lesson participation.',
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Create grading period')),
              ],
            ),
          );
          if (!stillCurrent() || create != true) return;
          final creationCalendar = _academicCalendar ??
              await _calendarService.loadForUser(owner);
          if (!stillCurrent()) return;
          book = await GradingPeriodService(repository).create(
            context: GradebookDataset.fromLegacy(
              classRecord: classroom,
              courseworkWeightPercent: classroom.courseworkWeightPercent,
              students: roster,
              categories: const [],
              assessments: const [],
              scores: const [],
              exams: const [],
            ),
            periodId: const Uuid().v4(),
            label: creationCalendar.resolveForDate(DateTime.now()).label,
            at: DateTime.now().toUtc(),
          );
          if (!stillCurrent()) return;
        }
      }
      final calendar = _academicCalendar ??
          await _calendarService.loadForUser(owner);
      if (!stillCurrent()) return;
      final pendingRollover = ClassroomLessonContextResolver.pendingCycleRollover(
        calendar: calendar,
        book: book,
        now: DateTime.now(),
      );
      if (pendingRollover != null) {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(
              pendingRollover.isAmbiguous
                  ? 'Review grading period before recording'
                  : 'Confirm grading period rollover',
            ),
            content: Text(
              pendingRollover.isAmbiguous
                  ? '${pendingRollover.currentPeriodLabel} cannot be safely matched to ${pendingRollover.nextCycle.label}. Review or archive ${pendingRollover.currentPeriodLabel} in Gradebook before recording new participation so previous marks stay separate.'
                  : '${pendingRollover.currentPeriodLabel} ended before today\'s lesson. Archive ${pendingRollover.currentPeriodLabel} and start ${pendingRollover.nextCycle.label} in Gradebook before recording new participation so previous marks stay separate.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  context.go(AppRoutes.osClassGradebook(classId));
                },
                child: const Text('Open Gradebook'),
              ),
            ],
          ),
        );
        return;
      }
      final periodId = book.activePeriodId;
      final activePeriod = book.active;
      final hasNativeParticipation =
          activePeriod.policyVersion == GradingPeriod.nativeCalculationVersion &&
              activePeriod.dataset.categories.any(
                (c) => c.categoryId == '$periodId:participation' && c.isActive,
              );
      if (!hasNativeParticipation) {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Start a new grading period first'),
            content: const Text(
              'Your existing scores were adopted into Current period. Start a new grading period in Gradebook → Grading periods to vault previous marks read-only before recording saved lesson participation.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  context.go(AppRoutes.osClassGradebook(classId));
                },
                child: const Text('Open Gradebook'),
              ),
            ],
          ),
        );
        return;
      }
      final store = GradingPeriodParticipationStore(
        repository,
        classId: classId,
        periodId: periodId,
        categoryId: '$periodId:participation',
        reservedDefaultIds: [
          for (var n = 1; n <= 6; n++) '$periodId:participation:$n',
        ],
      );
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => ListenableBuilder(
          listenable: auth,
          builder: (context, _) => stillCurrent()
              ? PeriodParticipationDialog(
                  transaction: EmulatorClassroomParticipation.recorderFor(owner, store),
                  students: roster,
                  initialStudentId: student.studentId,
                  scheduledLesson: _lessonContext?.activeScheduledLesson,
                  periodLabel: _lessonContext?.activePeriodLabel ??
                      activePeriod.label,
                  pendingRolloverCycleLabel:
                      _lessonContext?.pendingRollover?.nextCycle.label,
                  pendingRolloverIsAmbiguous:
                      _lessonContext?.pendingRollover?.isAmbiguous ?? false,
                  onOpenGradebook: () =>
                      context.go(AppRoutes.osClassGradebook(classId)),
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
      if (stillCurrent()) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not open saved participation. Reopen the classroom and try again.'),
        ));
      }
    } finally {
      if (mounted) {
        setState(() => _openingParticipation = false);
        unawaited(_refreshLessonContext());
      }
    }
  }

  void _openDemoParticipation(Student student, List<Student> students) {
    if (!_participationDemoEnabled || _setupMode) return;
    final roster = students.where((s) => s.classId == widget.classId)
        .map((s) => s.studentId).toSet();
    if (!roster.contains(student.studentId)) return;
    final ledger = _demoParticipation ??= ValueNotifier(
      LessonParticipationLedger(scope: (
        ownerId: 'synthetic-review', classId: widget.classId,
        periodId: 'demo-period', occurrenceId: const Uuid().v4(),
        startsAt: DateTime.now().toUtc(),
      ), studentIds: roster),
    );
    if (!ledger.value.studentIds.contains(student.studentId)) return;
    showDialog<void>(context: context, builder: (context) => Dialog(
      child: SizedBox(width: 560, height: MediaQuery.sizeOf(context).height * .8,
        child: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 8, 8, 0), child: Row(children: [
            const Expanded(child: Text('Participation demo · Session only')),
            IconButton(tooltip: 'Close participation demo', icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context)),
          ])),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Text(
            'Fictional scores only. No gradebook updates; resets when this classroom is reopened.')),
          Expanded(child: ParticipationTeacherPanel(
            key: ValueKey(student.studentId), teacherPrivate: true,
            ledger: ledger, studentId: student.studentId,
            studentLabel: student.englishFullName, policy: BehaviourPolicy(),
            newOperationId: () => const Uuid().v4(), clock: () => DateTime.now().toUtc(),
            onSubmit: (event) async { ledger.value = ledger.value.append(event); },
          )),
        ]),
      ),
    ));
  }

  @override
  void initState() {
    super.initState();
    _setupMode = widget.startInSetup;
    _toolsOpen = widget.startInSetup;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_loadClassroom());
    });
  }

  @override
  void didUpdateWidget(covariant ClassroomSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.classId != widget.classId) {
      _demoParticipation?.dispose();
      _demoParticipation = null;
      setState(() {
        _selectedSeat = null;
        _selectedTableId = null;
        _loading = true;
        _setupMode = false;
        _showUnseatedRoster = true;
        _picker.cancel(clearStudentHistory: true);
        _pickedStudent = null;
        _pickedTable = null;
        _pickLabel = null;
        _scoreCategory = null;
        _toolsOpen = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_loadClassroom());
      });
    }
  }

  @override
  void dispose() {
    _demoParticipation?.dispose();
    _picker.cancel();
    super.dispose();
  }

  Future<void> _loadClassroom() async {
    final auth = context.read<AuthService>();
    final classService = context.read<ClassService>();
    final studentService = context.read<StudentService>();
    final seatingService = context.read<SeatingService>();

    try {
      final user = auth.currentUser;
      if (user != null && classService.getClassById(widget.classId) == null) {
        await classService.loadClasses(user.userId);
      }

      await studentService.loadStudents(widget.classId);
      await seatingService.loadRoomSetups();
      await seatingService.loadLayouts(
        widget.classId,
        studentCount: studentService.students.length,
      );
      if (user != null) {
        try {
          _todayCover = await _coverService.loadForClassDate(
            userId: user.userId,
            classId: widget.classId,
            date: DateTime.now(),
          );
        } catch (_) {
          _todayCover = null;
        }
        await _refreshLessonContext();
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _refreshLessonContext() async {
    final auth = context.read<AuthService>();
    final classService = context.read<ClassService>();
    final studentService = context.read<StudentService>();
    final owner = auth.currentUser?.userId;
    final classItem = classService.getClassById(widget.classId);
    if (owner == null || classItem == null) return;

    final now = DateTime.now();
    try {
      final calendar = await _calendarService.loadForUser(owner, now: now);
      HomeWeeklyTimetable? timetable;
      try {
        timetable = await const HomeWeeklyTimetableService().loadSelected(owner);
      } catch (_) {}

      GradingPeriodBook? book;
      if (EmulatorClassroomParticipation.periodsAvailable &&
          !GradeFlowExistingProjectPreview.syntheticOnly &&
          classItem.teacherId == owner &&
          !classItem.isArchived) {
        try {
          final repo =
              EmulatorClassroomParticipation.periodRepositoryFor(owner);
          book = await repo.load(widget.classId);
          if (book == null && repo.isCloud) {
            final currentCycle = calendar.resolveForDate(now);
            book = await repo.ensurePeriod(
              widget.classId,
              label: currentCycle.label,
            );
          }
        } catch (_) {}
      }

      List<GradeItem> legacyAssessments = const [];
      List<StudentScore> legacyScores = const [];
      if (book == null) {
        try {
          final workspace =
              GradebookWorkspace(RepositoryFactory.instance, widget.classId);
          await workspace.load();
          legacyAssessments = workspace.items;
          for (final item in legacyAssessments) {
            for (final s in studentService.students) {
              final score = workspace.score(s.studentId, item.gradeItemId);
              if (score != null) {
                legacyScores.add(StudentScore(
                  studentId: s.studentId,
                  gradeItemId: item.gradeItemId,
                  score: score,
                  createdAt: now,
                  updatedAt: now,
                ));
              }
            }
          }
          workspace.dispose();
        } catch (_) {}
      }

      if (!mounted) return;
      AttendanceFollowUpService? att;
      try {
        att = Provider.of<AttendanceFollowUpService?>(context, listen: false);
      } catch (_) {}

      final resolved = ClassroomLessonContextResolver.resolve(
        classItem: classItem,
        ownedClasses: classService.activeClasses
            .where((c) => c.teacherId == owner)
            .toList(),
        teacherId: owner,
        now: now,
        calendar: calendar,
        timetable: timetable,
        book: book,
        rosterCount: studentService.students
            .where((s) => s.classId == widget.classId)
            .length,
        todayCover: _todayCover,
        attendanceService: att,
        legacyAssessments: legacyAssessments,
        legacyScores: legacyScores,
      );
      setState(() {
        _academicCalendar = calendar;
        _lessonContext = resolved;
      });
    } catch (_) {}
  }

  Future<void> _openAcademicCalendar() async {
    final owner = context.read<AuthService>().currentUser?.userId;
    if (owner == null) return;
    final updated = await showAcademicCalendarDialog(
      context,
      userId: owner,
      initial: _academicCalendar,
    );
    if (updated != null && mounted) {
      await _refreshLessonContext();
    }
  }

  Future<void> _switchClassDialog() async {
    final owner = context.read<AuthService>().currentUser?.userId;
    final classService = context.read<ClassService>();
    final classes = classService.activeClasses
        .where((c) => owner == null || c.teacherId == owner)
        .toList();
    if (classes.isEmpty) return;
    final scheduledId = _lessonContext?.currentTimetableClass?.classId;
    final chosen = await showDialog<Class>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Switch Classroom class'),
        children: [
          for (final item in classes)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, item),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${item.className} · ${item.subject}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (item.classId == scheduledId) ...[
                    const SizedBox(width: 8),
                    const Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('Teaching now'),
                    ),
                  ] else if (item.classId == widget.classId) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.check, size: 16),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
    if (chosen != null && mounted && chosen.classId != widget.classId) {
      context.go(AppRoutes.osClassroom(chosen.classId));
    }
  }

  Future<void> _openAttentionSheet() async {
    final ctx = _lessonContext;
    if (ctx == null || ctx.attentionItems.isEmpty) return;
    final classItem = context.read<ClassService>().getClassById(widget.classId);
    final students = context.read<StudentService>().students;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Needs review · ${classItem?.className ?? ''}'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in ctx.attentionItems)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(switch (item.kind) {
                    ClassroomAttentionKind.rolloverReady ||
                    ClassroomAttentionKind.cycleClosingSoon =>
                      Icons.date_range_outlined,
                    ClassroomAttentionKind.missingScores ||
                    ClassroomAttentionKind.missingExam =>
                      Icons.edit_note,
                    ClassroomAttentionKind.coverPending =>
                      Icons.assignment_ind_outlined,
                    ClassroomAttentionKind.unmarkedAttendance =>
                      Icons.fact_check_outlined,
                    ClassroomAttentionKind.participationReady =>
                      Icons.check_circle_outline,
                  }),
                  title: Text(item.title),
                  subtitle: Text(item.detail),
                  trailing: TextButton(
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      switch (item.kind) {
                        case ClassroomAttentionKind.rolloverReady:
                        case ClassroomAttentionKind.cycleClosingSoon:
                        case ClassroomAttentionKind.missingScores:
                        case ClassroomAttentionKind.missingExam:
                          context.go(AppRoutes.osClassGradebook(widget.classId));
                          break;
                        case ClassroomAttentionKind.coverPending:
                          unawaited(_openCoverDialog());
                          break;
                        case ClassroomAttentionKind.unmarkedAttendance:
                          if (classItem != null) {
                            showLessonAttendanceSheet(
                              context,
                              classId: widget.classId,
                              className: classItem.className,
                              students: students,
                            );
                          }
                          break;
                        case ClassroomAttentionKind.participationReady:
                          break;
                      }
                    },
                    child: Text(item.actionLabel),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _openCoverDialog() async {
    final classItem = context.read<ClassService>().getClassById(widget.classId);
    if (classItem == null) {
      _roomMessage('Class details are still loading.');
      return;
    }
    final userId = context.read<AuthService>().currentUser?.userId;
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    var block = const <TimeSlotClass>[];
    var allCover = const <String, CoverHandover>{};
    if (userId != null) {
      try {
        allCover = await _coverService.loadForUser(userId);
      } catch (_) {}
      try {
        final selected = await const HomeWeeklyTimetableService()
            .loadSelected(userId);
        if (selected != null) {
          final todayLessons = selected.classes
              .where((l) =>
                  l.classId == widget.classId &&
                  l.dayOfWeek == today.weekday - 1)
              .toList();
          final blocks = plannerLessonBlocks(todayLessons, true);
          if (blocks.length == 1) {
            block = blocks.first;
          } else if (blocks.length > 1) {
            if (!mounted) return;
            final chosen = await showDialog<List<TimeSlotClass>>(
              context: context,
              builder: (dialogContext) => SimpleDialog(
                title: Text('Choose lesson · ${classItem.className}'),
                children: [
                  for (final candidate in blocks)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(dialogContext, candidate),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${plannerClock(candidate.first.startMinutes)}–${plannerClock(candidate.last.endMinutes)}'
                              '${candidate.length > 1 ? ' (${candidate.length} periods)' : ''}',
                            ),
                          ),
                          if (CoverHandoverService.findForBlock(
                                allCover,
                                classId: widget.classId,
                                date: today,
                                block: candidate,
                              ) !=
                              null)
                            const Text('Cover saved'),
                        ],
                      ),
                    ),
                ],
              ),
            );
            if (!mounted || chosen == null) return;
            block = chosen;
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    final students = context.read<StudentService>().students;
    final layout = context.read<SeatingService>().activeLayout(widget.classId);
    final existingCover = CoverHandoverService.findForBlock(
      allCover,
      classId: widget.classId,
      date: today,
      block: block,
    );
    final slotKey = existingCover?.lessonSlotKey.trim().isNotEmpty == true
        ? existingCover!.lessonSlotKey
        : CoverHandoverService.lessonSlotKeyForBlock(block);
    final result = await showCoverHandoverDialog(
      context,
      classItem: classItem,
      lessonDate: today,
      lessonBlock: block,
      students: students,
      layout: layout,
      existing: existingCover,
    );
    if (!mounted || result == null) return;
    if (result.removed) {
      if (userId != null) {
        await _coverService.deleteHandover(
          userId: userId,
          classId: widget.classId,
          dateIso: coverDateIso(today),
          lessonSlotKey: slotKey,
        );
      }
      if (!mounted) return;
      setState(() => _todayCover = null);
      _roomMessage('Removed cover for ${classItem.className}.');
      return;
    }
    final saved = result.handover;
    if (saved == null) return;
    if (userId != null) {
      await _coverService.saveHandover(userId: userId, handover: saved);
    }
    if (!mounted) return;
    setState(() {
      _todayCover = saved;
      _toolsOpen = false;
    });
    _roomMessage(
      'Saved ${saved.status.label.toLowerCase()} cover for ${classItem.className}.',
    );
  }

  void _backToHome() {
    context.go(AppRoutes.osHome);
  }

  void _pick({bool table = false}) {
    unawaited(_runPick(table: table));
  }

  Future<void> _runPick({bool table = false}) async {
    final layout = context.read<SeatingService>().activeLayout(widget.classId);
    if (layout == null) return;
    final students = context.read<StudentService>().students;
    final tables = layout.tables
        .where((t) => layout.seats.any((s) =>
            s.tableId == t.tableId &&
            students.any((student) => student.studentId == s.studentId)))
        .toList();
    final seated = students
        .where((s) => layout.seats.any((seat) => seat.studentId == s.studentId))
        .toList();
    final candidateIds = table
        ? tables.map((t) => t.tableId).toList()
        : seated.map((s) => s.studentId).toList();

    if (candidateIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(table
            ? 'No occupied tables to pick.'
            : 'Seat students on the map before picking.'),
      ));
      return;
    }

    final selected = await _picker.animate(
      candidateIds: candidateIds,
      nonRepeatingStudents: !table,
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      onHighlight: (id) {
        if (!mounted) return;
        setState(() {
          _pickedStudent = table ? null : id;
          _pickedTable = table ? id : null;
          _pickLabel = 'Choosing…';
          _toolsOpen = false;
        });
      },
    );
    if (!mounted || selected == null) return;
    setState(() {
      if (table) {
        final chosen = tables.firstWhere((t) => t.tableId == selected);
        _pickLabel = chosen.label.isEmpty ? 'Selected table' : chosen.label;
      } else {
        final chosen = seated.firstWhere((s) => s.studentId == selected);
        _pickLabel =
            '${chosen.englishFirstName} ${chosen.englishLastName}'.trim();
      }
    });
  }

  Future<void> _randomSeating() async {
    final proceed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Random seating'),
      content: const Text('Shuffle student assignments across the existing seats? Locked seats stay unchanged. Tables and chairs will keep their positions.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Shuffle'))]));
    if (proceed != true || !mounted) return;
    try {
      await context.read<SeatingService>().shuffleStudentPlacements(
        widget.classId, context.read<StudentService>().students);
      if (!mounted) return;
      setState(() { _pickedStudent = null; _pickedTable = null; _pickLabel = null; });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Random seating saved.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Could not save random seating. Previous assignments restored.')));
    }
  }

  void _openTimer() => Navigator.of(context).push(MaterialPageRoute<void>(
    fullscreenDialog: true, builder: (_) => const ClassroomTimer(fullPage: true)));

  Widget _toolsPanel(List<Student> students, SeatingService service) {
    final layout = service.activeLayout(widget.classId);
    final seat =
        layout?.seats.where((s) => s.seatId == _selectedSeat).firstOrNull;
    final table =
        layout?.tables.where((t) => t.tableId == seat?.tableId).firstOrNull;
    final seatedStudent = students.where((s) => s.studentId == seat?.studentId).firstOrNull;
    final selectedTable = layout?.tables
        .where((t) => t.tableId == _selectedTableId).firstOrNull;
    final seatSelected = seat != null && table != null;
    final tableSelected = !seatSelected && _setupMode && selectedTable != null;
    final panelTitle = seatSelected
        ? (_setupMode ? 'Seat placement' : 'Student tools')
        : tableSelected
            ? 'Table tools'
            : 'Classroom tools';
    final panelSubtitle = seatSelected
        ? (seatedStudent != null
            ? '${seatedStudent.chineseName.isNotEmpty ? seatedStudent.chineseName : seatedStudent.englishFullName} · ${table.label}'
            : '${table.label} · Unassigned seat')
        : tableSelected
            ? (selectedTable.label.isEmpty
                ? 'Selected table'
                : selectedTable.label)
            : null;
    Widget action(IconData icon, String title, VoidCallback onTap) => ListTile(
        leading: Icon(icon),
        title: Text(title),
        onTap: onTap,
        trailing: const Icon(Icons.chevron_right, size: 18));
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 12,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
            child: Row(children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                    Text(panelTitle,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800)),
                    if (panelSubtitle != null)
                      Text(
                        panelSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ])),
              IconButton(
                  tooltip: 'Close tools',
                  onPressed: () => setState(() {
                        _toolsOpen = false;
                        _selectedSeat = null;
                        _selectedTableId = null;
                      }),
                  icon: const Icon(Icons.close))
            ])),
        Expanded(
            child:
                ListView(padding: const EdgeInsets.only(bottom: 16), children: [
          if (seat != null && table != null) ...[
            TextButton.icon(
                onPressed: () => setState(() => _selectedSeat = null),
                icon: const Icon(Icons.arrow_back),
                label: const Text('All classroom tools')),
            if (EmulatorClassroomParticipation.enabled && !_setupMode && seatedStudent != null)
              Semantics(
                container: true,
                identifier: 'private-seat-participation',
                child: ListTile(
                  leading: const Icon(Icons.fact_check_outlined),
                  title: const Text('Private participation'),
                  subtitle: const Text('Start or reopen a saved lesson'),
                  enabled: !_openingParticipation,
                  onTap: () => _openSavedParticipation(seatedStudent, students),
                  trailing: const Icon(Icons.chevron_right, size: 18),
                ),
              ),
            if (_participationDemoEnabled && !_setupMode && seatedStudent != null)
              action(Icons.fact_check_outlined, 'Participation demo',
                  () => _openDemoParticipation(seatedStudent, students)),
            ClassroomSeatPanel(
                key: ValueKey('${layout!.layoutId}:${seat.seatId}'),
                classId: widget.classId,
                seat: seat,
                table: table,
                students: students,
                service: service,
                arranging: _setupMode,
                scoreCategory: _scoreCategory,
                periodLabel: _lessonContext?.activePeriodLabel,
                scheduledTimeLabel:
                    _lessonContext?.activeScheduledLesson?.timeLabel,
                pendingRolloverCycleLabel:
                    _lessonContext?.pendingRollover?.nextCycle.label,
                pendingRolloverIsAmbiguous:
                    _lessonContext?.pendingRollover?.isAmbiguous ?? false,
                onPeriodUpdated: () => unawaited(_refreshLessonContext())),
          ] else if (_setupMode && selectedTable != null) ...[
            TextButton.icon(
                onPressed: () => setState(() => _selectedTableId = null),
                icon: const Icon(Icons.arrow_back),
                label: const Text('All room tools')),
            Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(selectedTable.label.isEmpty ? 'Selected table' : selectedTable.label,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19)),
                    const SizedBox(height: 8),
                    const Text('Drag this table directly to move it. Tap any seat to change its assignment.'),
                  ],
                )),
            if (widget.plannerV2 && layout != null)
              PlannerV2DimensionsEditor(
                key: ValueKey('planner-dimensions:${layout.layoutId}:${selectedTable.tableId}'),
                table: selectedTable,
                room: Size(layout.canvasWidth, layout.canvasHeight),
                onSave: (proposal) => service.commitPlannerV2TableGeometry(
                  widget.classId,
                  proposal,
                ),
              )
            else ...[
              action(Icons.add, 'Increase table size',
                  () => service.resizeTable(widget.classId, selectedTable.tableId, 24, 16)),
              action(Icons.remove, 'Decrease table size',
                  () => service.resizeTable(widget.classId, selectedTable.tableId, -24, -16)),
            ],
            action(Icons.rotate_right, 'Rotate table',
                () => service.rotateTable(widget.classId, selectedTable.tableId)),
            action(Icons.copy_all_outlined, 'Duplicate table',
                () => service.duplicateTable(widget.classId, selectedTable.tableId)),
            action(Icons.delete_outline, 'Remove table', () async {
              final remove = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Remove this table?'),
                  content: const Text('This also removes its seats and their assignments from the current room map.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Remove')),
                  ],
                ),
              );
              if (remove != true || !mounted) return;
              await service.removeTable(widget.classId, selectedTable.tableId);
              if (mounted) setState(() => _selectedTableId = null);
            }),
          ] else ...[
            Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text(_setupMode ? 'ROOM SETUP' : 'TEACHING',
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5))),
            if (!_setupMode) ...[
              action(
                  Icons.person_search_outlined, 'Pick student', () => _pick()),
              action(Icons.table_restaurant_outlined, 'Pick table',
                  () => _pick(table: true)),
              action(Icons.groups_2_outlined, 'Random groups',
                  () => _openClassroomGroupsDialog(students)),
              action(Icons.poll_outlined, 'Quick poll',
                  _openClassroomPollDialog),
              action(
                Icons.celebration_rounded,
                'Activities Centre',
                () {
                  setState(() => _toolsOpen = false);
                  context
                      .read<GradeFlowOSController>()
                      .setSurface(OSSurface.teach, classId: widget.classId);
                  context.go('${AppRoutes.osTeach}?tool=activities');
                },
              ),
              action(Icons.grid_on_outlined, 'Full gradebook',
                  () => context.go(AppRoutes.osClassGradebook(widget.classId))),
              action(Icons.date_range_outlined, 'Academic calendar & cycle',
                  _openAcademicCalendar),
              action(Icons.swap_horiz_outlined, 'Switch class / substitute view',
                  _switchClassDialog),
              action(
                  Icons.assignment_ind_outlined,
                  _todayCover == null
                      ? 'Cover & substitute handover'
                      : 'Manage cover (${_todayCover!.status.label})',
                  _openCoverDialog),
              action(
                  Icons.task_alt,
                  'Homework check',
                  () => setState(() {
                        _scoreCategory = 'Homework';
                        _toolsOpen = false;
                      })),
              action(
                  Icons.quiz_outlined,
                  'Quiz scores',
                  () => setState(() {
                        _scoreCategory = 'Quizzes';
                        _toolsOpen = false;
                      })),
              const Divider(indent: 20, endIndent: 20),
            ],
            SwitchListTile(
                title: const Text('Furniture editing'),
                subtitle: const Text('Move furniture and arrange seats'),
                value: _setupMode,
                onChanged: (v) => setState(() => _setupMode = v)),
            if (_setupMode) ...[
              Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(layout?.layoutId),
                    initialValue: layout?.layoutId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Room map', border: OutlineInputBorder()),
                    items: service
                        .layoutsForClass(widget.classId)
                        .map((room) => DropdownMenuItem(
                            value: room.layoutId,
                            child: Text(room.name,
                                overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (value) {
                      if (value != null)
                        service.selectLayout(widget.classId, value);
                    },
                  )),
              action(Icons.meeting_room_outlined,
                  'Use existing shared room', _chooseSharedRoom),
              action(Icons.copy_all_outlined,
                  'Use this room for other classes', _shareRoom),
              const Divider(indent: 20, endIndent: 20),
              action(
                  Icons.table_restaurant_outlined,
                  'Add table',
                  () => service.addTable(
                      widget.classId, SeatingTableType.rectangular,
                      seatCount: 4)),
              action(
                  Icons.circle_outlined,
                  'Add round table',
                  () => service.addTable(widget.classId, SeatingTableType.round,
                      seatCount: 4)),
              action(
                  Icons.desk_outlined,
                  'Add single desk',
                  () => service.addTable(
                      widget.classId, SeatingTableType.singleDesk,
                      seatCount: 1)),
              action(
                  Icons.person_outline,
                  'Add teacher desk',
                  () => service.addTable(
                      widget.classId, SeatingTableType.teacherDesk,
                      seatCount: 0)),
              const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                      'Drag a table or chair directly to move it. Tap a table to edit its shape or size in this panel. Tap an empty seat to assign a student.')),
            ],
            Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                    '${students.length} students · ${layout?.tables.length ?? 0} tables · ${layout?.seats.length ?? 0} seats')),
          ],
        ])),
      ]),
    );
  }

  void _openClassroomGroupsDialog(List<Student> students) {
    if (students.isEmpty) {
      _roomMessage('Add students to this class before forming groups.');
      return;
    }
    var groupCount = students.length >= 4 ? 2 : 1;
    var seed = DateTime.now().microsecondsSinceEpoch;
    List<List<Student>> buildGroups() {
      final pool = List<Student>.from(students)..shuffle(Random(seed));
      final count = groupCount.clamp(1, pool.length);
      final groups = List.generate(count, (_) => <Student>[]);
      for (int i = 0; i < pool.length; i++) {
        groups[i % count].add(pool[i]);
      }
      return groups;
    }

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final groups = buildGroups();
          return AlertDialog(
            title: const Text('Random groups'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Groups:'),
                        for (final n in [2, 3, 4, 5, 6])
                          ChoiceChip(
                            label: Text('$n'),
                            selected: groupCount == n,
                            onSelected: (_) =>
                                setDialogState(() => groupCount = n),
                          ),
                        TextButton.icon(
                          onPressed: () => setDialogState(() => seed++),
                          icon: const Icon(Icons.shuffle_rounded, size: 17),
                          label: const Text('Shuffle'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    for (int g = 0; g < groups.length; g++)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Group ${g + 1}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                groups[g]
                                    .map((s) => s.englishFullName)
                                    .join(' · '),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openClassroomPollDialog() {
    var question = 'Quick check-in';
    var yesNo = false;
    final counts = <String, int>{'A': 0, 'B': 0, 'C': 0, 'D': 0};
    List<String> keys() =>
        yesNo ? const ['Yes', 'No'] : const ['A', 'B', 'C', 'D'];

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final currentKeys = keys();
          final totalVotes = currentKeys.fold<int>(
              0, (sum, k) => sum + (counts[k] ?? 0));
          return AlertDialog(
            title: const Text('Quick poll'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    initialValue: question,
                    decoration: const InputDecoration(
                      labelText: 'Prompt',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (v) => setDialogState(() => question = v),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('A / B / C / D'),
                        selected: !yesNo,
                        onSelected: (_) => setDialogState(() => yesNo = false),
                      ),
                      ChoiceChip(
                        label: const Text('Yes / No'),
                        selected: yesNo,
                        onSelected: (_) => setDialogState(() => yesNo = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final opt in currentKeys)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 68,
                            child: FilledButton.tonal(
                              onPressed: () => setDialogState(
                                () => counts[opt] = (counts[opt] ?? 0) + 1,
                              ),
                              child: Text(opt),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: LinearProgressIndicator(
                              value: totalVotes == 0
                                  ? 0
                                  : (counts[opt] ?? 0) / totalVotes,
                              minHeight: 10,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text('${counts[opt] ?? 0}'),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => setDialogState(() {
                  for (final k in counts.keys) {
                    counts[k] = 0;
                  }
                }),
                child: const Text('Reset'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _roomMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  /// The room template contains furniture, NOT the originating class's pupils.
  bool _roomSaveInProgress = false;

  Future<void> _shareRoom() async {
    if (_roomSaveInProgress) return;
    _roomSaveInProgress = true;
    try { await _runShareRoom(); } finally { _roomSaveInProgress = false; }
  }

  Future<void> _runShareRoom() async {
    if (GradeFlowExistingProjectPreview.enabled) {
      _roomMessage('This preview is read-only. Room changes are disabled.');
      return;
    }
    final seats = context.read<SeatingService>();
    final otherClasses = context.read<ClassService>().classes
        .where((item) => item.classId != widget.classId)
        .toList();
    if (seats.activeLayout(widget.classId)?.tables.isEmpty ?? true) {
      _roomMessage('Arrange the physical classroom before sharing it.');
      return;
    }
    if (otherClasses.isEmpty) {
      _roomMessage('There are no other classes to share this room with.');
      return;
    }
    final selectedIds = otherClasses.map((c) => c.classId).toSet();
    final chosen = await showDialog<Set<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, update) => AlertDialog(
          title: const Text('Use this room for other classes'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Copy the physical room only. Students and grades '
                    'remain separate for each class. Existing assigned '
                    'seating maps are kept as alternatives.'),
                CheckboxListTile(
                  title: const Text('All other classes'),
                  dense: true,
                  value: selectedIds.length == otherClasses.length,
                  onChanged: (value) => update(() {
                    if (value == true) {
                      selectedIds.addAll(otherClasses.map((c) => c.classId));
                    } else {
                      selectedIds.clear();
                    }
                  }),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final other in otherClasses)
                        CheckboxListTile(
                          title: Text(other.className),
                          dense: true,
                          value: selectedIds.contains(other.classId),
                          onChanged: (value) => update(() {
                            if (value == true) {
                              selectedIds.add(other.classId);
                            } else {
                              selectedIds.remove(other.classId);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: selectedIds.isEmpty ? null
                  : () => Navigator.pop(dialogContext, Set.of(selectedIds)),
              child: const Text('Reuse room'),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    var completed = 0;
    try {
      final saved = await seats.saveRoomSetupFromLayout(
        classId: widget.classId,
        name: seats.assignedRoomSetup(widget.classId)?.name ?? 'Shared classroom',
        roomSetupId: seats.assignedRoomSetupId(widget.classId),
      );
      if (saved == null) throw StateError('Could not save source room.');
      for (final targetClassId in chosen) {
        if (await seats.applyRoomSetupToClass(
          classId: targetClassId,
          roomSetupId: saved.roomSetupId,
        ) != null) completed++;
      }
      _roomMessage('Room shared with $completed of ${chosen.length} classes. '
          'Student assignments remain independent.');
    } catch (error) {
      _roomMessage('Room shared with $completed of ${chosen.length} classes. Sharing stopped: $error');
    }
  }

  Future<void> _chooseSharedRoom() async {
    if (_roomSaveInProgress) return;
    _roomSaveInProgress = true;
    try { await _runChooseSharedRoom(); } finally { _roomSaveInProgress = false; }
  }

  Future<void> _runChooseSharedRoom() async {
    if (GradeFlowExistingProjectPreview.enabled) {
      _roomMessage('This preview is read-only. Room changes are disabled.');
      return;
    }
    final seats = context.read<SeatingService>();
    if (seats.roomSetups.isEmpty) {
      _roomMessage('No shared rooms yet. In your arranged J1 classroom, '
          'choose "Use this room for other classes".');
      return;
    }
    final id = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Use an existing classroom'),
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Text('Copies furniture and positions, not students. '
                'Existing class seating maps remain available.'),
          ),
          for (final setup in seats.roomSetups)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, setup.roomSetupId),
              child: Text(setup.name),
            ),
        ],
      ),
    );
    if (id == null || !mounted) return;
    try {
      final result = await seats.applyRoomSetupToClass(
          classId: widget.classId, roomSetupId: id);
      if (result == null) throw StateError('Selected room was not available.');
      if (!mounted) return;
      setState(() {
        _selectedSeat = null;
        _selectedTableId = null;
        _fitRevision++;
      });
      _roomMessage('Shared room applied; now arrange this class\'s students.');
    } catch (error) {
      _roomMessage('Could not apply room: $error');
    }
  }

  void _openPresentation({
    required String className,
    required String subject,
  }) {
    _picker.cancel();
    final os = Provider.of<GradeFlowOSController?>(context, listen: false);
    final router = GoRouter.maybeOf(context);
    if (os != null && router != null) {
      final current = router.routeInformationProvider.value.uri.toString();
      os.enterPresenterMode(returnRoute: current, classId: widget.classId);
      final target = Uri(
        path: AppRoutes.osClassroom(widget.classId),
        queryParameters: const {'presenter': '1'},
      ).toString();
      if (current != target) {
        router.go(target);
      }
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => ClassroomPresentationView(
          picker: _picker,
          classId: widget.classId,
          className: className,
          subject: subject,
          cleanCanvas: widget.cleanCanvas,
          plannerV2: widget.plannerV2,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final os = Provider.of<GradeFlowOSController?>(context);
    final inPresenterView = widget.forcePresenterMode || (os?.presenterMode ?? false);
    final classItem =
        context.watch<ClassService>().getClassById(widget.classId);
    final students = context.watch<StudentService>().students;
    final seatingService = context.watch<SeatingService>();
    final activeSeats = seatingService.activeLayout(widget.classId)?.seats;
    final assigned = activeSeats == null
        ? <String>{}
        : activeSeats
            .where((seat) => seat.studentId != null &&
                seat.studentId!.isNotEmpty)
            .map((seat) => seat.studentId!)
            .toSet();
    final unseatedCount =
        students.where((student) => !assigned.contains(student.studentId)).length;

    if (_loading) {
      return _ClassroomState(
        title: 'Loading classroom',
        subtitle: 'Restoring the class roster and room map.',
        loading: true,
        presenterSafe: inPresenterView,
        onBack: _backToHome,
      );
    }

    if (classItem == null) {
      return _ClassroomState(
        title: 'Class not found',
        subtitle: 'Return to the class workspace and choose another class.',
        presenterSafe: inPresenterView,
        onBack: _backToHome,
      );
    }

    if (inPresenterView) {
      return ClassroomPresentationView(
        picker: _picker,
        classId: widget.classId,
        className: classItem.className,
        subject: classItem.subject,
        cleanCanvas: widget.cleanCanvas,
        plannerV2: widget.plannerV2,
        onExitPresenter: () {
          final router = GoRouter.maybeOf(context);
          if (os != null && os.presenterMode) {
            final restore = os.exitPresenterMode();
            if (router != null) {
              router.go(restore);
              return;
            }
          }
          if (router != null) {
            router.go(AppRoutes.osClassroom(widget.classId));
          }
        },
      );
    }

    final roomName = seatingService.assignedRoomSetup(widget.classId)?.name;
    final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xff187f79),
        brightness: Theme.of(context).brightness);
    final showWallpaper =
        TeacherAppearanceOverlay.showsWorkspaceWallpaper(context);
    return Theme(
        data: Theme.of(context).copyWith(colorScheme: scheme),
        child: Scaffold(
          backgroundColor: showWallpaper
              ? Colors.transparent
              : OSColors.appBackground(dark),
          body: SafeArea(
              bottom: true,
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  child: Column(children: [
                    _ClassroomHeader(
                        className: classItem.className,
                        subject: classItem.subject,
                        studentCount: students.length,
                        roomName: roomName,
                        setupMode: _setupMode,
                        toolsOpen: _toolsOpen,
                        selectedToolOpen: _toolsOpen &&
                            (_selectedSeat != null ||
                                (_setupMode && _selectedTableId != null)),
                        onBack: _backToHome,
                        onToggleTools: () => setState(() {
                              final hasToolSelection = _selectedSeat != null ||
                                  (_setupMode && _selectedTableId != null);
                              if (!_toolsOpen || hasToolSelection) {
                                _selectedSeat = null;
                                _selectedTableId = null;
                                _toolsOpen = true;
                              } else {
                                _toolsOpen = false;
                              }
                            }),
                        onPresent: () => _openPresentation(
                            className: classItem.className,
                            subject: classItem.subject)),
                    const SizedBox(height: 8),
                    // Always-visible roster controls are separate from the
                    // established furniture/tool actions, so Arrange room
                    // never moves offscreen when new students are unseated.
                    SizedBox(
                      height: 38,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth >= 700;
                          final items = <Widget>[
                            TextButton.icon(
                              onPressed: () => context.go(
                                  AppRoutes.osClassStudents(widget.classId)),
                              icon: const Icon(Icons.groups_outlined, size: 17),
                              label: const Text('Class roster'),
                            ),
                            if (unseatedCount > 0) ...[
                              const SizedBox(width: 6),
                              TextButton.icon(
                                onPressed: () => setState(() =>
                                    _showUnseatedRoster = !_showUnseatedRoster),
                                icon: Icon(
                                    _showUnseatedRoster
                                        ? Icons.visibility_off_outlined
                                        : Icons.person_add_alt_1_outlined,
                                    size: 17),
                                label: Text('Unseated ($unseatedCount)'),
                              ),
                            ],
                            if (wide) const Spacer() else const SizedBox(width: 6),
                            TextButton.icon(
                              key: const ValueKey('classroom-arrange-mode'),
                              onPressed: () => setState(() {
                                _selectedSeat = null;
                                _selectedTableId = null;
                                _setupMode = !_setupMode;
                                _toolsOpen = _setupMode;
                              }),
                              icon: Icon(
                                _setupMode
                                    ? Icons.check_circle_outline
                                    : Icons.dashboard_customize_outlined,
                                size: 17,
                              ),
                              label: Text(
                                _setupMode ? 'Finish arranging' : 'Arrange room',
                              ),
                            ),
                            if (MediaQuery.sizeOf(context).width >= 1000) ...[
                              const SizedBox(width: 10),
                              const Spacer(),
                              Text(
                                _setupMode
                                    ? 'Arrange: drag chairs and tables'
                                    : 'Teach: drag students to swap seats',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(width: 6),
                            ],
                          ];
                          if (wide) {
                            return Row(children: items);
                          }
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(children: items),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (_lessonContext != null && !_setupMode)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              ActionChip(
                                key: const ValueKey(
                                    'classroom-timetable-context-chip'),
                                visualDensity: VisualDensity.compact,
                                avatar: Icon(
                                  _lessonContext!.isScheduledNow
                                      ? Icons.schedule_rounded
                                      : Icons.swap_horiz_rounded,
                                  size: 16,
                                ),
                                label: Text(_lessonContext!.isScheduledNow
                                    ? 'Teaching now · ${_lessonContext!.activeScheduledLesson!.timeLabel}'
                                    : _lessonContext!
                                            .isManualOverrideForAnotherLesson
                                        ? 'Manual · Scheduled now: ${_lessonContext!.currentTimetableClass!.className}'
                                        : 'Manual / unscheduled lesson'),
                                onPressed: _lessonContext!
                                        .isManualOverrideForAnotherLesson
                                    ? () => context.go(AppRoutes.osClassroom(
                                        _lessonContext!
                                            .currentTimetableClass!.classId))
                                    : _switchClassDialog,
                              ),
                              const SizedBox(width: 6),
                              ActionChip(
                                key: const ValueKey(
                                    'classroom-period-context-chip'),
                                visualDensity: VisualDensity.compact,
                                avatar: const Icon(Icons.layers_outlined,
                                    size: 16),
                                label: Text(
                                    '${_lessonContext!.activePeriodLabel} · ${_lessonContext!.calendar.yearLabel}'),
                                onPressed: _openAcademicCalendar,
                              ),
                              const SizedBox(width: 6),
                              ActionChip(
                                key: const ValueKey(
                                    'classroom-switch-class-btn'),
                                visualDensity: VisualDensity.compact,
                                avatar: const Icon(Icons.class_outlined,
                                    size: 16),
                                label: const Text('Switch class'),
                                onPressed: _switchClassDialog,
                              ),
                              if (_lessonContext!.attentionItems.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                ActionChip(
                                  key: const ValueKey(
                                      'classroom-attention-btn'),
                                  visualDensity: VisualDensity.compact,
                                  avatar: Icon(
                                    Icons.notifications_active_outlined,
                                    size: 16,
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                  ),
                                  label: Text(
                                      '${_lessonContext!.attentionItems.length} to review'),
                                  onPressed: _openAttentionSheet,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    if (widget.plannerV2 && _setupMode)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: seatingService.canUndoPlannerV2(widget.classId)
                                  ? () async {
                                      try {
                                        await seatingService.undoPlannerV2(widget.classId);
                                      } catch (_) {
                                        if (mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(content: Text(
                                              'Could not save Undo. Previous layout restored.',
                                            )),
                                          );
                                        }
                                      }
                                    }
                                  : null,
                              icon: const Icon(Icons.undo, size: 18),
                              label: const Text('Undo'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: seatingService.canRedoPlannerV2(widget.classId)
                                  ? () async {
                                      try {
                                        await seatingService.redoPlannerV2(widget.classId);
                                      } catch (_) {
                                        if (mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(content: Text(
                                              'Could not save Redo. Previous layout restored.',
                                            )),
                                          );
                                        }
                                      }
                                    }
                                  : null,
                              icon: const Icon(Icons.redo, size: 18),
                              label: const Text('Redo'),
                            ),
                            const Spacer(),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  seatingService.plannerV2SaveState(widget.classId) ==
                                      PlannerV2SaveState.failed
                                      ? Icons.error_outline
                                      : seatingService.plannerV2SaveState(widget.classId) ==
                                              PlannerV2SaveState.saved
                                          ? Icons.cloud_done_outlined
                                          : Icons.cloud_upload_outlined,
                                  size: 16,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  switch (seatingService.plannerV2SaveState(widget.classId)) {
                                    PlannerV2SaveState.idle => 'No changes',
                                    PlannerV2SaveState.saving => 'Saving…',
                                    PlannerV2SaveState.saved => 'Saved',
                                    PlannerV2SaveState.failed => 'Save failed',
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    Container(
                        height: 44,
                        decoration: showWallpaper
                            ? BoxDecoration(
                                color: OSColors.panelSurface(dark)
                                    .withValues(alpha: 0.90),
                                borderRadius: OSRadius.mdBr,
                                border: Border.all(
                                  color: OSColors.panelBorder(dark)
                                      .withValues(alpha: 0.86),
                                ),
                              )
                            : null,
                        padding: showWallpaper
                            ? const EdgeInsets.symmetric(horizontal: 6)
                            : null,
                        child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(children: [
                              TextButton.icon(
                                  key: const ValueKey(
                                      'classroom-cover-handover-btn'),
                                  onPressed: _openCoverDialog,
                                  icon: const Icon(
                                      Icons.assignment_ind_outlined),
                                  label: Text(_todayCover == null
                                      ? 'Get cover'
                                      : _todayCover!.badgeLabel)),
                              TextButton.icon(onPressed: _randomSeating,
                                  icon: const Icon(Icons.shuffle), label: const Text('Random seating')),
                              TextButton.icon(onPressed: () => setState(() { _fitRevision++; _zoomFactor = 1; }),
                                  icon: const Icon(Icons.fit_screen), label: const Text('Fit to screen')),
                              if (widget.plannerV2) TextButton.icon(onPressed: _zoomFactor >= 3 ? null : () => setState(() => _zoomFactor = (_zoomFactor * 1.2).clamp(.25, 3)),
                                  icon: const Icon(Icons.zoom_in), label: const Text('Zoom in')),
                              if (widget.plannerV2) TextButton.icon(onPressed: _zoomFactor <= .25 ? null : () => setState(() => _zoomFactor = (_zoomFactor / 1.2).clamp(.25, 3)),
                                  icon: const Icon(Icons.zoom_out), label: const Text('Zoom out')),
                              TextButton.icon(onPressed: _openTimer,
                                  icon: const Icon(Icons.timer_outlined), label: const Text('Full-page timer')),
                              TextButton.icon(
                                  onPressed: () => _pick(),
                                  icon:
                                      const Icon(Icons.person_search_outlined),
                                  label: const Text('Pick student')),
                              TextButton.icon(
                                  onPressed: () => _pick(table: true),
                                  icon: const Icon(
                                      Icons.table_restaurant_outlined),
                                  label: const Text('Pick table')),
                              if (_pickLabel != null) ...[
                                const SizedBox(width: 12),
                                InputChip(
                                    label: Text(_pickLabel!),
                                    avatar: const Icon(Icons.auto_awesome,
                                        size: 16),
                                    onDeleted: () => setState(() {
                                          _picker.cancel();
                                          _pickedStudent = null;
                                          _pickedTable = null;
                                          _pickLabel = null;
                                        }))
                              ],
                              if (_scoreCategory != null) ...[
                                const SizedBox(width: 12),
                                InputChip(
                                    label: Text(
                                        '$_scoreCategory · select a student'),
                                    onDeleted: () =>
                                        setState(() => _scoreCategory = null))
                              ],
                            ]))),
                    const SizedBox(height: 8),
                    Expanded(
                        child: LayoutBuilder(
                            builder: (context, size) => ClipRect(
                                    child: Stack(children: [
                                  Positioned.fill(
                                      child: _ClassroomMapPanel(
                                          classId: widget.classId,
                                          students: students,
                                          setupMode: _setupMode,
                                          showUnseatedRoster:
                                              _showUnseatedRoster && unseatedCount > 0,
                                          fitRevision: _fitRevision,
                                          zoomFactor: _zoomFactor,
                                          cleanCanvas: widget.cleanCanvas,
                                          plannerV2: widget.plannerV2,
                                          selectedTableId: _selectedTableId,
                                          onSeatSelected: (id) => setState(() {
                                                _selectedSeat = id;
                                                _selectedTableId = null;
                                                _toolsOpen = true;
                                              }),
                                          onTableSelected: (id) => setState(() {
                                                _selectedSeat = null;
                                                _selectedTableId = id;
                                                _toolsOpen = true;
                                              }),
                                          scoreCategory: _scoreCategory,
                                          highlightedStudentId: _pickedStudent,
                                          highlightedTableId: _pickedTable)),
                                  Positioned(
                                      top: 0,
                                      bottom: 0,
                                      right: 0,
                                      width: min(340.0, size.maxWidth * .92),
                                      child: IgnorePointer(
                                          ignoring: !_toolsOpen,
                                          child: ExcludeSemantics(
                                              excluding: !_toolsOpen,
                                              child: AnimatedSlide(
                                                  duration: MediaQuery
                                                          .disableAnimationsOf(
                                                              context)
                                                      ? Duration.zero
                                                      : const Duration(
                                                          milliseconds: 240),
                                                  curve: Curves.easeOutCubic,
                                                  offset: _toolsOpen
                                                      ? Offset.zero
                                                      : const Offset(1.1, 0),
                                                  child: _toolsPanel(students,
                                                      seatingService))))),
                                ])))),
                  ]))),
        ));
  }
}

class _ClassroomHeader extends StatelessWidget {
  const _ClassroomHeader({
    required this.className,
    required this.subject,
    required this.studentCount,
    required this.roomName,
    required this.setupMode,
    required this.toolsOpen,
    this.selectedToolOpen = false,
    required this.onBack,
    required this.onToggleTools,
    required this.onPresent,
  });

  final String className;
  final String subject;
  final int studentCount;
  final String? roomName;
  final bool setupMode;
  final bool toolsOpen;
  final bool selectedToolOpen;
  final VoidCallback onBack;
  final VoidCallback onToggleTools;
  final VoidCallback onPresent;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [Color(0xff133c67), Color(0xff14817b)]),
        borderRadius: OSRadius.lgBr,
        border: Border.all(
          color: OSColors.panelBorder(dark).withValues(alpha: 0.86),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back to Home',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        className,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        subject,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    '$studentCount students',
                    if ((roomName ?? '').trim().isNotEmpty) roomName!.trim(),
                    setupMode ? 'Arrange Mode' : 'Teach Mode',
                  ].join('  •  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (MediaQuery.sizeOf(context).width < 600) ...[
            IconButton(
              tooltip: !toolsOpen
                  ? 'Show tools'
                  : selectedToolOpen
                      ? 'Class tools'
                      : 'Hide tools',
              onPressed: onToggleTools,
              style: IconButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white54),
              ),
              icon: Icon(
                toolsOpen && !selectedToolOpen
                    ? Icons.chevron_right_rounded
                    : Icons.tune_rounded,
                size: 19,
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              tooltip: 'Present',
              onPressed: onPresent,
              icon: const Icon(Icons.present_to_all_rounded, size: 19),
            ),
          ] else ...[
            OutlinedButton.icon(
              onPressed: onToggleTools,
              style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54)),
              icon: Icon(
                toolsOpen && !selectedToolOpen
                    ? Icons.chevron_right_rounded
                    : Icons.tune_rounded,
                size: 18,
              ),
              label: Text(!toolsOpen
                  ? 'Show tools'
                  : selectedToolOpen
                      ? 'Class tools'
                      : 'Hide tools'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: onPresent,
              icon: const Icon(Icons.present_to_all_rounded, size: 18),
              label: const Text('Present'),
            ),
          ],
        ],
      ),
    );
  }
}

class _ClassroomMapPanel extends StatelessWidget {
  const _ClassroomMapPanel({
    this.fitRevision = 0,
    this.zoomFactor = 1,
    required this.classId,
    required this.students,
    required this.setupMode,
    required this.showUnseatedRoster,
    required this.cleanCanvas,
    required this.plannerV2,
    required this.selectedTableId,
    required this.onSeatSelected,
    required this.onTableSelected,
    this.scoreCategory,
    this.highlightedStudentId,
    this.highlightedTableId,
  });

  final int fitRevision;
  final double zoomFactor;
  final String classId;
  final List<Student> students;
  final bool setupMode;
  final bool showUnseatedRoster;
  final bool cleanCanvas;
  final bool plannerV2;
  final String? selectedTableId;
  final ValueChanged<String> onSeatSelected;
  final ValueChanged<String> onTableSelected;
  final String? scoreCategory;
  final String? highlightedStudentId;
  final String? highlightedTableId;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: cleanCanvas || plannerV2
          ? EdgeInsets.zero
          : const EdgeInsets.all(4),
      child: SeatingDesignerView(
        classId: classId,
        fitRevision: fitRevision,
        zoomFactor: zoomFactor,
        students: students,
        autoLoad: false,
        onSeatSelected: onSeatSelected,
        onTableSelected: onTableSelected,
        premiumAppearance: true,
        simplifiedArrange: cleanCanvas,
        plannerV2: plannerV2,
        selectedTableId: selectedTableId,
        scoreCategory: scoreCategory,
        highlightedStudentId: highlightedStudentId,
        highlightedTableId: highlightedTableId,
        editRoomMode: setupMode,
        // Students may be dragged between seats in Teach mode. Arrange mode
        // separately controls the physical table/chair geometry.
        allowSeatReassignment: true,
        showToolbar: false,
        showStudentPanel: showUnseatedRoster,
        showFullScreenButton: false,
        showUseHint: false,
        webMode: kIsWeb,
      ),
    );
  }
}

class _ClassroomState extends StatelessWidget {
  const _ClassroomState({
    required this.title,
    required this.subtitle,
    required this.onBack,
    this.loading = false,
    this.presenterSafe = false,
  });

  final String title;
  final String subtitle;
  final VoidCallback onBack;
  final bool loading;
  final bool presenterSafe;

  @override
  Widget build(BuildContext context) {
    final dark = presenterSafe || context.isDark;
    return Scaffold(
      backgroundColor:
          presenterSafe ? OSColors.teachBg : OSColors.appBackground(dark),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: OSColors.panelSurface(dark),
                borderRadius: OSRadius.lgBr,
                border: Border.all(color: OSColors.panelBorder(dark)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (loading)
                    const CircularProgressIndicator()
                  else
                    Icon(
                      Icons.meeting_room_outlined,
                      size: 40,
                      color: OSColors.textSubtle(dark),
                    ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: OSColors.textPrimary(dark),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      height: 1.35,
                      color: OSColors.textSubtle(dark),
                    ),
                  ),
                  if (!loading) ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: onBack,
                      icon: const Icon(Icons.arrow_back_rounded,
                          color: Colors.white),
                      label: const Text('Back to class'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
