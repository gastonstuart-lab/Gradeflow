/// GradeFlow OS - Class Surface
///
/// The focused single-class workspace. When a teacher opens a class from
/// the OS, this surface becomes the active context with the class pinned at
/// the top and an overview optimized for rapid teaching workflows.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/components/communication/lesson_attendance_sheet.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/config/instructos_design.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/emulator_classroom_participation.dart';
import 'package:gradeflow/services/staff_space_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/widgets/teacher_appearance_overlay.dart';

class ClassSurface extends StatefulWidget {
  const ClassSurface({super.key, required this.classId});

  final String classId;

  @override
  State<ClassSurface> createState() => _ClassSurfaceState();
}

class _ClassSurfaceState extends State<ClassSurface> {
  bool _hydrating = false;
  String? _lastHydrationUserId;
  GradingPeriodBook? _periodBook;

  @override
  void initState() {
    super.initState();
    _hydrating =
        context.read<ClassService>().getClassById(widget.classId) == null;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<GradeFlowOSController>().setSurface(
            OSSurface.classWorkspace,
            classId: widget.classId,
          );
    });
    _scheduleHydration();
  }

  @override
  void didUpdateWidget(covariant ClassSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.classId != widget.classId) {
      _lastHydrationUserId = null;
      setState(() {
        _periodBook = null;
        _hydrating =
            context.read<ClassService>().getClassById(widget.classId) == null;
      });
      _scheduleHydration();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = Provider.of<AuthService>(context);
    if (!auth.isInitialized || auth.isLoading) {
      if (!_hydrating &&
          context.read<ClassService>().getClassById(widget.classId) == null) {
        _hydrating = true;
      }
      return;
    }

    final userId = auth.currentUser?.userId ?? 'local';
    if (_lastHydrationUserId == userId) return;
    _lastHydrationUserId = userId;
    _scheduleHydration();
  }

  void _scheduleHydration() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_hydrateClassContext());
    });
  }

  Future<void> _hydrateClassContext() async {
    final requestedClassId = widget.classId;
    final auth = context.read<AuthService>();
    final classService = context.read<ClassService>();
    final studentService = context.read<StudentService>();

    if (!auth.isInitialized || auth.isLoading) {
      if (mounted && !_hydrating) {
        setState(() => _hydrating = true);
      }
      return;
    }

    try {
      _lastHydrationUserId = auth.currentUser?.userId ?? 'local';
      final user = auth.currentUser;
      if (user != null && classService.getClassById(requestedClassId) == null) {
        await classService.loadClasses(user.userId);
      }
      await studentService.loadStudents(requestedClassId);
      GradingPeriodBook? loadedBook;
      final cls = classService.getClassById(requestedClassId);
      if (user != null &&
          cls != null &&
          cls.teacherId == user.userId &&
          !cls.isArchived &&
          EmulatorClassroomParticipation.periodsAvailable &&
          !GradeFlowExistingProjectPreview.syntheticOnly) {
        try {
          loadedBook = await EmulatorClassroomParticipation
              .periodRepositoryFor(user.userId)
              .load(requestedClassId);
        } catch (_) {}
      }
      if (mounted && widget.classId == requestedClassId) {
        setState(() => _periodBook = loadedBook);
      }
    } catch (e) {
      debugPrint('Failed to hydrate OS class surface: $e');
    } finally {
      final sameClass = widget.classId == requestedClassId;
      if (mounted && sameClass && _hydrating) {
        setState(() => _hydrating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<ClassService>();
    final item = service.getClassById(widget.classId);
    if (item == null)
      return Scaffold(
          body: SafeArea(
              child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_hydrating) const CircularProgressIndicator(),
        const SizedBox(height: 16),
        Text(_hydrating ? 'Loading class workspace' : 'Class not found'),
        const SizedBox(height: 16),
        TextButton(
            onPressed: () => context.go(AppRoutes.osClasses),
            child: const Text('Back to classes'))
      ]))));
    final count = context
        .watch<StudentService>()
        .students
        .where((s) => s.classId == widget.classId)
        .length;
    final hasNativePeriod = _periodBook != null &&
        _periodBook!.active.policyVersion ==
            GradingPeriod.nativeCalculationVersion;
    final activePeriodLabel = _periodBook?.active.label;
    final tools =
        <({IconData icon, String label, String detail, String route})>[
      (
        icon: Icons.meeting_room_outlined,
        label: 'Classroom',
        detail: 'Room map, student picking and quick scores',
        route: AppRoutes.osClassroom(widget.classId)
      ),
      (
        icon: Icons.menu_book_outlined,
        label: 'Gradebook',
        detail: activePeriodLabel == null
            ? 'Assessments, scores and Excel export'
            : 'Active period: $activePeriodLabel · scores, rollover & Excel',
        route: AppRoutes.osClassGradebook(widget.classId)
      ),
      (
        icon: Icons.people_outline,
        label: 'Students',
        detail: 'Roster and student records',
        route: AppRoutes.osClassStudents(widget.classId)
      ),
      (
        icon: Icons.event_note_outlined,
        label: 'Class plan',
        detail: 'Schedule and syllabus',
        route: AppRoutes.osClassSchedule(widget.classId)
      ),
      (
        icon: Icons.description_outlined,
        label: 'Exams',
        detail: hasNativePeriod
            ? 'Open in $activePeriodLabel Gradebook'
            : 'Review and enter exam scores',
        route: hasNativePeriod
            ? AppRoutes.osClassGradebook(widget.classId)
            : AppRoutes.osClassExams(widget.classId)
      ),
      (
        icon: Icons.assessment_outlined,
        label: 'Results',
        detail: hasNativePeriod
            ? 'Review $activePeriodLabel & archived period results'
            : 'Review calculated class outcomes',
        route: hasNativePeriod
            ? AppRoutes.osClassGradebook(widget.classId)
            : AppRoutes.osClassResults(widget.classId)
      ),
      (
        icon: Icons.download_outlined,
        label: 'Reports & export',
        detail: hasNativePeriod
            ? 'Export active & archived grading period Excel'
            : 'Prepare files and printable reports',
        route: hasNativePeriod
            ? AppRoutes.osClassGradebook(widget.classId)
            : AppRoutes.osClassExport(widget.classId)
      ),
      (
        icon: Icons.tune_outlined,
        label: 'Grading settings',
        detail: hasNativePeriod
            ? 'Edit categories & splits in $activePeriodLabel'
            : 'Review categories and weights',
        route: hasNativePeriod
            ? AppRoutes.osClassGradebook(widget.classId)
            : AppRoutes.osClassCategories(widget.classId)
      ),
    ];
    final inTeachMode =
        Provider.of<GradeFlowOSController?>(context)?.activeSurface ==
            OSSurface.teach;
    final ambient = TeacherAppearanceOverlay.showsWorkspaceWallpaper(
      context,
      protectedSurface: inTeachMode,
    );
    final attSvc = Provider.of<AttendanceFollowUpService?>(context);
    final showHeaderAttendance = !inTeachMode && attSvc?.hasAccess == true;
    return Scaffold(
        backgroundColor: ambient ? Colors.transparent : InstructOSDesign.background(context),
        body: SafeArea(
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Center(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1200),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                      gradient: InstructOSDesign.header,
                                      borderRadius: BorderRadius.circular(24)),
                                  child: Row(children: [
                                    IconButton(
                                        tooltip: 'Back to classes',
                                        onPressed: () =>
                                            context.go(AppRoutes.osClasses),
                                        icon: const Icon(Icons.arrow_back,
                                            color: Colors.white)),
                                    const SizedBox(width: 12),
                                    Expanded(
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                          Text(item.className,
                                              style: const TextStyle(
                                                  fontSize: 28,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white)),
                                          const SizedBox(height: 4),
                                          Text(
                                              '${item.subject} · ${item.schoolYear} ${item.term} · $count students',
                                              style: const TextStyle(
                                                  color: Colors.white70))
                                        ])),
                                    if (!inTeachMode) ...[
                                      const SizedBox(width: 8),
                                      if (MediaQuery.sizeOf(context).width >= 720)
                                        OutlinedButton.icon(
                                          key: ValueKey(
                                              'class-header-presenter:${widget.classId}'),
                                          onPressed: () {
                                            final os = Provider.of<
                                                GradeFlowOSController?>(
                                              context,
                                              listen: false,
                                            );
                                            os?.enterPresenterMode(
                                              returnRoute:
                                                  AppRoutes.osClassWorkspace(
                                                widget.classId,
                                              ),
                                              classId: widget.classId,
                                            );
                                            context.go(
                                              '${AppRoutes.osClassroom(widget.classId)}?presenter=1',
                                            );
                                          },
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: Colors.white,
                                            side: const BorderSide(
                                                color: Colors.white54),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 14, vertical: 10),
                                          ),
                                          icon: const Icon(
                                              Icons.co_present_rounded,
                                              size: 18),
                                          label: const Text('Presenter mode'),
                                        )
                                      else
                                        IconButton(
                                          key: ValueKey(
                                              'class-header-presenter:${widget.classId}'),
                                          tooltip: 'Presenter mode',
                                          onPressed: () {
                                            final os = Provider.of<
                                                GradeFlowOSController?>(
                                              context,
                                              listen: false,
                                            );
                                            os?.enterPresenterMode(
                                              returnRoute:
                                                  AppRoutes.osClassWorkspace(
                                                widget.classId,
                                              ),
                                              classId: widget.classId,
                                            );
                                            context.go(
                                              '${AppRoutes.osClassroom(widget.classId)}?presenter=1',
                                            );
                                          },
                                          icon: const Icon(
                                              Icons.co_present_rounded,
                                              color: Colors.white),
                                        ),
                                    ],
                                    if (showHeaderAttendance) ...[
                                      const SizedBox(width: 12),
                                      OutlinedButton.icon(
                                        key: ValueKey(
                                            'class-header-attendance:${widget.classId}'),
                                        onPressed: () {
                                          final students = context
                                              .read<StudentService>()
                                              .students;
                                          showLessonAttendanceSheet(
                                            context,
                                            classId: widget.classId,
                                            className: item.className,
                                            students: students,
                                          );
                                        },
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(
                                              color: Colors.white54),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 10),
                                        ),
                                        icon: const Icon(
                                            Icons.fact_check_outlined,
                                            size: 18),
                                        label: const Text('Attendance'),
                                      ),
                                    ],
                                  ])),
                              const SizedBox(height: 24),
                              Text('What do you need for this class?',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 16),
                              LayoutBuilder(builder: (context, size) {
                                final columns = size.maxWidth < 650
                                    ? 1
                                    : size.maxWidth < 1000
                                        ? 2
                                        : 3;
                                return Wrap(
                                    spacing: 16,
                                    runSpacing: 16,
                                    children: [
                                      for (final tool in tools)
                                        SizedBox(
                                            width: (size.maxWidth -
                                                    16 * (columns - 1)) /
                                                columns,
                                            child: Card(
                                                child: InkWell(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            20),
                                                    onTap: () =>
                                                        context.go(tool.route),
                                                    child: Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .all(22),
                                                        child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                              Icon(tool.icon,
                                                                  color: Theme.of(
                                                                          context)
                                                                      .colorScheme
                                                                      .primary,
                                                                  size: 27),
                                                              const SizedBox(
                                                                  height: 18),
                                                              Text(tool.label,
                                                                  style: Theme.of(
                                                                          context)
                                                                      .textTheme
                                                                      .titleMedium
                                                                      ?.copyWith(
                                                                          fontWeight:
                                                                              FontWeight.w700)),
                                                              const SizedBox(
                                                                  height: 6),
                                                              Text(tool.detail,
                                                                  style: TextStyle(
                                                                      color: Theme.of(
                                                                              context)
                                                                          .colorScheme
                                                                          .onSurfaceVariant,
                                                                      height:
                                                                          1.4)),
                                                              const SizedBox(
                                                                  height: 8)
                                                            ])))))
                                    ]);
                              }),
                              _ClassCommunicationShortcutBar(
                                classId: widget.classId,
                                className: item.className,
                              ),
                            ]))))));
  }
}

class _ClassCommunicationShortcutBar extends StatelessWidget {
  const _ClassCommunicationShortcutBar({
    required this.classId,
    required this.className,
  });

  final String classId;
  final String className;

  @override
  Widget build(BuildContext context) {
    final inTeachMode =
        Provider.of<GradeFlowOSController?>(context)?.activeSurface ==
            OSSurface.teach;
    final spaceSvc = Provider.of<StaffSpaceService?>(context);
    final attSvc = Provider.of<AttendanceFollowUpService?>(context);
    final hasSpaceAccess = spaceSvc?.hasAccess == true;
    final hasAttAccess = attSvc?.hasAccess == true;

    if (inTeachMode || (!hasSpaceAccess && !hasAttAccess)) {
      return const SizedBox.shrink();
    }

    final classDocs = hasSpaceAccess
        ? spaceSvc!.documentsForClass(classId)
        : const [];
    final hasClassSpace = hasSpaceAccess &&
        (classDocs.isNotEmpty ||
            spaceSvc!.spaces.any(
              (s) => s.classId == classId || s.audienceId == 'class-$classId',
            ));
    final openFollowUps = hasAttAccess ? attSvc!.openFollowUpCount : 0;
    final p = CommPalette.of(context);

    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: CommSurfacePanel(
        key: ValueKey('class-comm-shortcuts:$classId'),
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.forum_outlined, size: 20, color: p.teal),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Class staff coordination',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                      ),
                    ),
                    Text(
                      'Staff-only notes, canonical PDFs, and Office attendance follow-up.',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ],
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (hasClassSpace || hasSpaceAccess)
                  OutlinedButton.icon(
                    key: ValueKey('class-shortcut-staff-docs:$classId'),
                    onPressed: () => context.go(
                      '${AppRoutes.communication}?tab=messages&classId=${Uri.encodeComponent(classId)}',
                    ),
                    icon: const Icon(Icons.menu_book_outlined, size: 17),
                    label: Text(
                      classDocs.isEmpty
                          ? 'Staff notes & spaces'
                          : 'Staff notes & PDFs (${classDocs.length})',
                    ),
                  ),
                if (hasAttAccess)
                  FilledButton.icon(
                    key: ValueKey('class-shortcut-attendance:$classId'),
                    onPressed: () {
                      final students = context.read<StudentService>().students;
                      showLessonAttendanceSheet(
                        context,
                        classId: classId,
                        className: className,
                        students: students,
                      );
                    },
                    icon: const Icon(Icons.fact_check_outlined, size: 17),
                    label: const Text('Record attendance'),
                  ),
                if (hasAttAccess)
                  OutlinedButton.icon(
                    key: ValueKey('class-shortcut-office-view:$classId'),
                    onPressed: () => context.go(
                      '${AppRoutes.communication}?tab=attendance',
                    ),
                    icon: const Icon(Icons.assignment_ind_outlined, size: 17),
                    label: Text(
                      openFollowUps > 0
                          ? 'Office follow-ups ($openFollowUps)'
                          : 'Office View',
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
