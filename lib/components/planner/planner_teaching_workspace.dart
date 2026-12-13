import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/config/equipment_live_safety.dart';
import 'package:gradeflow/config/equipment_staging_safety.dart';
import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/models/class.dart' as school;
import 'package:gradeflow/models/cover_handover.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/services/cover_handover_service.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:intl/intl.dart';

String plannerClock(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

class PlannerLunch {
  const PlannerLunch(this.start, this.end);
  final int start;
  final int end;
}

/// Visual grouping retains the original immutable period objects.
List<List<TimeSlotClass>> plannerLessonBlocks(
    List<TimeSlotClass> lessons, bool combine) {
  final sorted = [...lessons]..sort((a, b) => a.dayOfWeek != b.dayOfWeek
      ? a.dayOfWeek.compareTo(b.dayOfWeek)
      : a.startMinutes.compareTo(b.startMinutes));
  final blocks = <List<TimeSlotClass>>[];
  for (final lesson in sorted) {
    final previous = blocks.isEmpty ? null : blocks.last.last;
    if (combine &&
        previous != null &&
        previous.dayOfWeek == lesson.dayOfWeek &&
        previous.classId != null &&
        previous.classId == lesson.classId &&
        previous.title == lesson.title &&
        previous.room == lesson.room &&
        lesson.startMinutes >= previous.endMinutes &&
        lesson.startMinutes - previous.endMinutes <= 15) {
      blocks.last.add(lesson);
    } else {
      blocks.add([lesson]);
    }
  }
  return blocks;
}

class PlannerTeachingWorkspace extends StatefulWidget {
  const PlannerTeachingWorkspace(
      {super.key,
      required this.lessons,
      required this.classes,
      required this.date,
      required this.todayView,
      this.phone = false,
      required this.onSelectDate,
      this.lunch,
      this.periods = const [],
      this.now,
      this.coverHandovers = const {},
      this.onOpenCover,
      required this.onUpload,
      required this.onManage});
  final List<TimeSlotClass> lessons;
  final List<school.Class> classes;
  final DateTime date;
  final bool todayView;
  final bool phone;
  final ValueChanged<DateTime> onSelectDate;
  final PlannerLunch? lunch;
  final List<({int start, int end})> periods;
  final DateTime? now;
  final Map<String, CoverHandover> coverHandovers;
  final void Function(DateTime lessonDate, List<TimeSlotClass> block)?
      onOpenCover;
  final VoidCallback onUpload;
  final VoidCallback onManage;
  @override
  State<PlannerTeachingWorkspace> createState() =>
      _PlannerTeachingWorkspaceState();
}

class _PlannerTeachingWorkspaceState extends State<PlannerTeachingWorkspace> {
  bool compact = true;
  bool combine = true;
  List<TimeSlotClass>? selected;

  @override
  void didUpdateWidget(covariant PlannerTeachingWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lessons != widget.lessons ||
        oldWidget.date != widget.date ||
        oldWidget.todayView != widget.todayView) selected = null;
  }

  Color _color(TimeSlotClass lesson) {
    final subject = widget.classes
            .where((c) => c.classId == lesson.classId)
            .firstOrNull
            ?.subject ??
        lesson.title;
    final value = subject.toLowerCase();
    if (value.contains('science') || value.startsWith('sci'))
      return const Color(0xff23815a);
    if (value.contains('performance') ||
        value.startsWith('pa ') ||
        value == 'pa') return const Color(0xffb9652c);
    if (value.contains('eep')) return const Color(0xff306dc5);
    return Theme.of(context).colorScheme.primary;
  }

  CoverHandover? _coverFor(DateTime lessonDate, List<TimeSlotClass> block) {
    final classId = block.first.classId;
    if (classId == null || classId.isEmpty) return null;
    return CoverHandoverService.findForBlock(
      widget.coverHandovers,
      classId: classId,
      date: lessonDate,
      block: block,
    );
  }

  Widget _lesson(
    List<TimeSlotClass> block, {
    required DateTime lessonDate,
    bool next = false,
    bool current = false,
  }) {
    final lesson = block.first;
    final color = _color(lesson);
    final active = selected?.first == lesson;
    final cover = _coverFor(lessonDate, block);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final blockBase = dark ? const Color(0xFF151E2E) : Colors.white;
    final blockColor = Color.alphaBlend(
      color.withValues(alpha: dark ? 0.28 : 0.14),
      blockBase,
    );
    final tight = compact ||
        (!widget.todayView &&
            MediaQuery.sizeOf(context).height <= 1000 &&
            block.length == 1);
    final coverTone = cover?.status == CoverStatus.agreed
        ? const Color(0xff1e7a52)
        : const Color(0xffb45309);
    return Semantics(
        button: true,
        label:
            '${lesson.title}, ${plannerClock(lesson.startMinutes)} to ${plannerClock(block.last.endMinutes)}',
        child: Padding(
            padding: EdgeInsets.all(tight ? 2 : 3),
            child: Material(
                key: ValueKey(
                    'planner-lesson-${lesson.dayOfWeek}-${lesson.startMinutes}'),
                color: blockColor,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                        color: active ? color : color.withValues(alpha: .42),
                        width: active ? 2 : 1)),
                child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _openLessonDetails(lessonDate, block),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final singleLineCompact =
                            constraints.maxHeight.isFinite &&
                                constraints.maxHeight < 42;
                        return Padding(
                          padding: tight
                              ? const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 3)
                              : const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!singleLineCompact && current)
                                Text('In class now',
                                    style: TextStyle(
                                        color: color,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        height: 1.15))
                              else if (!singleLineCompact && next)
                                Text('Next lesson',
                                    style: TextStyle(
                                        color: color,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        height: 1.15)),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Text(
                                      singleLineCompact
                                          ? '${lesson.title} · ${plannerClock(lesson.startMinutes)}–${plannerClock(block.last.endMinutes)}'
                                          : lesson.title,
                                      maxLines: tight ? 1 : 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: tight ? 11.5 : 13,
                                          height: 1.15),
                                    ),
                                  ),
                                  if (cover != null) ...[
                                    const SizedBox(width: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: coverTone.withValues(alpha: .16),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color:
                                              coverTone.withValues(alpha: .45),
                                        ),
                                      ),
                                      child: Text(
                                        cover.badgeLabel,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: coverTone,
                                          height: 1.1,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              if (!singleLineCompact) ...[
                                Text(
                                    '${plannerClock(lesson.startMinutes)}–${plannerClock(block.last.endMinutes)}',
                                    style: const TextStyle(
                                        fontSize: 11.5, height: 1.1)),
                                if (block.length > 1)
                                  Text('${block.length} periods',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall),
                              ],
                            ],
                          ),
                        );
                      },
                    )))));
  }

  Future<void> _openLessonDetails(
    DateTime lessonDate,
    List<TimeSlotClass> block,
  ) async {
    if (!mounted) return;
    setState(() => selected = block);
    try {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close lesson details',
        barrierColor: Colors.black.withValues(alpha: .28),
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (sheetContext, animation, secondaryAnimation) {
          final size = MediaQuery.sizeOf(sheetContext);
          // Fixed, touch-friendly details width: preserve the week behind it.
          final panelWidth = size.width < 640
              ? size.width * .94
              : size.width < 1100
                  ? 380.0
                  : 420.0;
          return Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: panelWidth,
              height: size.height,
              child: SafeArea(
                child: Material(
                  elevation: 16,
                  color: Theme.of(sheetContext).colorScheme.surface,
                  borderRadius:
                      const BorderRadius.horizontal(left: Radius.circular(20)),
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: _details(sheetContext, lessonDate, block),
                  ),
                ),
              ),
            ),
          );
        },
        transitionBuilder: (context, animation, secondaryAnimation, child) =>
            SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          )),
          child: child,
        ),
      );
    } finally {
      if (mounted) setState(() => selected = null);
    }
  }

  int? _equipmentPeriod(TimeSlotClass lesson) {
    final slots = widget.periods.toSet().toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final index = slots.indexWhere((slot) =>
        slot.start == lesson.startMinutes && slot.end == lesson.endMinutes);
    return index >= 0 && index < 8 ? index + 1 : null;
  }

  Widget _details(
    BuildContext sheetContext,
    DateTime lessonDate,
    List<TimeSlotClass> block,
  ) {
    final lesson = block.first;
    final linked = widget.classes
        .where((c) => c.classId == lesson.classId && !c.isArchived)
        .firstOrNull;
    final cover = _coverFor(lessonDate, block);
    final formattedDate = DateFormat('EEE, MMM d, y').format(lessonDate);
    return Card(
        margin: const EdgeInsets.only(top: 12),
        child: Padding(
            padding: const EdgeInsets.all(18),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Text(lesson.title,
                        style: Theme.of(context).textTheme.titleMedium)),
                IconButton(
                    tooltip: 'Close lesson details',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    icon: const Icon(Icons.close))
              ]),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  formattedDate,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              for (final period in block)
                Text(
                    '${plannerClock(period.startMinutes)}–${plannerClock(period.endMinutes)}'),
              if (lesson.room != null) Text('Room ${lesson.room}'),
              if (cover != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${cover.badgeLabel}${cover.coverTeacher.isNotEmpty ? ' • ${cover.coverTeacher}' : ''}',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(cover.formattedPeriodSummary,
                          style: Theme.of(context).textTheme.bodySmall),
                      if (cover.topic.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text('Topic: ${cover.topic}',
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                      if (cover.feedback.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text('Feedback: ${cover.feedback}',
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (linked == null)
                const Text(
                    'Confirm this lesson’s class in timetable import to open class tools.')
              else
                Wrap(spacing: 10, runSpacing: 8, children: [
                  FilledButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        context.go(AppRoutes.osClassroom(linked.classId));
                      },
                      icon: const Icon(Icons.chair_outlined),
                      label: const Text('Classroom')),
                  OutlinedButton(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        context.go(AppRoutes.osClassGradebook(linked.classId));
                      },
                      child: const Text('Gradebook')),
                  OutlinedButton(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        context.go(AppRoutes.osClassWorkspace(linked.classId));
                      },
                      child: const Text('Class information')),
                  for (final p in block)
                    if ((GradeFlowExistingProjectPreview.enabled ||
                            EquipmentStagingSafety.routeAvailable ||
                            EquipmentLiveSafety.routeAvailable) &&
                        _equipmentPeriod(p) != null)
                      OutlinedButton.icon(
                        key:
                            ValueKey('planner-get-equipment-${p.startMinutes}'),
                        onPressed: () {
                          final route = Uri(
                            path: AppRoutes.osEquipment,
                            queryParameters: {
                              'date':
                                  DateFormat('yyyy-MM-dd').format(lessonDate),
                              'period': '${_equipmentPeriod(p)}',
                              'classId': linked.classId,
                            },
                          ).toString();
                          Navigator.of(sheetContext).pop();
                          context.go(route);
                        },
                        icon: const Icon(Icons.devices_other_outlined),
                        label: Text(block.length == 1
                            ? 'Get equipment'
                            : 'Get equipment · P${_equipmentPeriod(p)}'),
                      ),
                  if (widget.onOpenCover != null)
                    OutlinedButton.icon(
                      key: const ValueKey('planner-get-cover-btn'),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        widget.onOpenCover!(lessonDate, block);
                      },
                      icon: const Icon(Icons.assignment_ind_outlined),
                      label: Text(cover == null ? 'Get cover' : 'Manage cover'),
                    ),
                ]),
            ])));
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now ?? DateTime.now();
    final blocks = plannerLessonBlocks(widget.lessons, combine);
    final daily = blocks
        .where((b) => b.first.dayOfWeek == widget.date.weekday - 1)
        .toList();
    final sameDay = DateUtils.isSameDay(widget.date, now);
    // A visually grouped double lesson still has separate teaching periods.
    // The interval between periods must not appear as active class time.
    DateTime atMinute(int minute) => DateTime(widget.date.year,
        widget.date.month, widget.date.day, minute ~/ 60, minute % 60);
    final current = sameDay
        ? daily
            .where((b) => b.any((period) =>
                !now.isBefore(atMinute(period.startMinutes)) &&
                now.isBefore(atMinute(period.endMinutes))))
            .firstOrNull
        : null;
    final next = daily
        .where((b) =>
            b.any((period) => !atMinute(period.startMinutes).isBefore(now)))
        .firstOrNull;
    final timeline = [
      ...widget.lessons.map((l) => (start: l.startMinutes, end: l.endMinutes)),
      ...widget.periods
    ];
    final start = timeline.isEmpty
        ? 0
        : timeline.map((l) => l.start).reduce((a, b) => a < b ? a : b);
    final end = timeline.isEmpty
        ? 0
        : timeline.map((l) => l.end).reduce((a, b) => a > b ? a : b);
    final duration = (end - start).clamp(1, 1440).toDouble();
    final availableGridHeight = (MediaQuery.sizeOf(context).height - 230)
        .clamp(500.0, 800.0)
        .toDouble();
    final scale = compact
        ? 1.12
        : (availableGridHeight / duration).clamp(1.12, 1.50).toDouble();
    final monday = DateUtils.dateOnly(widget.date)
        .subtract(Duration(days: widget.date.weekday - 1));
    final content = <Widget>[
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
                widget.phone
                    ? 'Lessons'
                    : (widget.todayView
                        ? 'Teaching today'
                        : 'Weekly timetable'),
                style: Theme.of(context).textTheme.headlineSmall),
            if (widget.phone)
              PopupMenuButton<VoidCallback>(
                tooltip: 'Timetable options',
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  if (widget.lessons.isNotEmpty)
                    CheckedPopupMenuItem(
                      checked: combine,
                      value: () => setState(() {
                        combine = !combine;
                        selected = null;
                      }),
                      child: const Text('Group doubles'),
                    ),
                  PopupMenuItem(
                      value: widget.onUpload,
                      child: const Text('Import timetable')),
                  PopupMenuItem(
                      value: widget.onManage, child: const Text('Versions')),
                ],
              )
            else
              Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                        label: const Text('Compact'),
                        selected: compact,
                        onSelected: (v) => setState(() => compact = v)),
                    FilterChip(
                        label: const Text('Group doubles'),
                        selected: combine,
                        onSelected: (v) => setState(() {
                              combine = v;
                              selected = null;
                            })),
                    OutlinedButton(
                        onPressed: widget.onUpload,
                        child: const Text('Import timetable')),
                    TextButton(
                        onPressed: widget.onManage,
                        child: const Text('Versions')),
                  ]),
          ]),
      const SizedBox(height: 8),
      if (!widget.phone || widget.lessons.isNotEmpty)
        const Wrap(spacing: 18, children: [
          Text('● EEP', style: TextStyle(color: Color(0xff306dc5))),
          Text('● Science', style: TextStyle(color: Color(0xff23815a))),
          Text('● Performance Arts', style: TextStyle(color: Color(0xffb9652c)))
        ]),
      const SizedBox(height: 12),
      if (widget.lessons.isEmpty) ...[
        if (widget.phone)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: widget.onUpload,
              child: const Text('Import timetable'),
            ),
          )
        else
          const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                  'Import and confirm a timetable to see your teaching periods here.'))
      ] else if (widget.todayView) ...[
        if (!widget.phone)
          Text('${widget.date.day}/${widget.date.month}/${widget.date.year}',
              style: Theme.of(context).textTheme.titleMedium),
        if (sameDay && next == null && widget.lessons.isNotEmpty)
          Builder(builder: (context) {
            final upcoming =
                HomeTeachingSequence.fromSchedule(widget.lessons, now).next;
            if (upcoming == null) return const SizedBox.shrink();
            return TextButton(
                onPressed: () => widget.onSelectDate(upcoming.startAt),
                child: Text(
                    'Next scheduled: ${upcoming.title} · ${upcoming.startAt.day}/${upcoming.startAt.month} ${plannerClock(upcoming.startAt.hour * 60 + upcoming.startAt.minute)}'));
          }),
        if (daily.isEmpty)
          const Text('No teaching periods scheduled for this day.'),
        for (final block in daily)
          _lesson(block,
              lessonDate: DateUtils.dateOnly(widget.date),
              next: sameDay && block == next,
              current: sameDay && block == current),
      ] else
        LayoutBuilder(builder: (context, constraints) {
          final width =
              constraints.maxWidth < 800 ? 800.0 : constraints.maxWidth;
          final height = (end - start) * scale + 32;
          final ticks = timeline.map((l) => l.start).toSet().toList()..sort();
          return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                  width: width,
                  child: Column(children: [
                    Container(
                        decoration: BoxDecoration(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF172133)
                              : const Color(0xFFF6F9FC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Theme.of(context)
                                .dividerColor
                                .withValues(alpha: .35),
                          ),
                        ),
                        child: Row(children: [
                          const SizedBox(width: 70),
                          for (var day = 0; day < 5; day++)
                            Expanded(
                                child: TextButton(
                                    onPressed: () => widget.onSelectDate(
                                        monday.add(Duration(days: day))),
                                    child: Text('${const [
                                      'Mon',
                                      'Tue',
                                      'Wed',
                                      'Thu',
                                      'Fri'
                                    ][day]} ${monday.add(Duration(days: day)).day}')))
                        ])),
                    SizedBox(
                        height: height,
                        child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                  width: 70,
                                  child: Stack(children: [
                                    for (final tick in ticks)
                                      Positioned(
                                          top: (tick - start) * scale,
                                          child: Text(plannerClock(tick),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelMedium))
                                  ])),
                              for (var day = 0; day < 5; day++)
                                Expanded(
                                    child: DecoratedBox(
                                        decoration: BoxDecoration(
                                            border: Border(
                                                left: BorderSide(
                                                    color: Theme.of(context)
                                                        .dividerColor
                                                        .withValues(
                                                            alpha: .3)))),
                                        child: SizedBox(
                                            height: height,
                                            child: Stack(children: [
                                              if (widget.lunch != null)
                                                Positioned(
                                                    top: (widget.lunch!.start -
                                                            start) *
                                                        scale,
                                                    left: 4,
                                                    right: 4,
                                                    height: (widget.lunch!.end -
                                                            widget
                                                                .lunch!.start) *
                                                        scale,
                                                    child: Center(
                                                        child: Text(
                                                            'Lunch\n${plannerClock(widget.lunch!.start)}–${plannerClock(widget.lunch!.end)}',
                                                            textAlign: TextAlign
                                                                .center,
                                                            style: Theme.of(
                                                                    context)
                                                                .textTheme
                                                                .labelSmall))),
                                              for (final block in blocks.where(
                                                  (b) =>
                                                      b.first.dayOfWeek == day))
                                                Positioned(
                                                    top: (block.first
                                                                .startMinutes -
                                                            start) *
                                                        scale,
                                                    left: 0,
                                                    right: 0,
                                                    height: (block.last
                                                                .endMinutes -
                                                            block.first
                                                                .startMinutes) *
                                                        scale,
                                                    child: _lesson(
                                                      block,
                                                      lessonDate: monday.add(
                                                          Duration(days: day)),
                                                    )),
                                            ])))),
                            ])),
                  ])));
        }),
    ];
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Details use an overlay sheet so the teaching grid never jumps or shrinks.
    return Container(
        key: const ValueKey('planner-teaching-workspace-surface'),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: dark
              ? const Color(0xFF111827).withValues(alpha: 0.94)
              : Colors.white.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.10)
                : const Color(0xFFDCE6ED),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.20 : 0.06),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: content));
  }
}
