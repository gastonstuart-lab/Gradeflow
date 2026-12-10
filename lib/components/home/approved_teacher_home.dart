import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/config/instructos_design.dart';
import 'package:gradeflow/theme.dart' show appFontFamily;
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/services/teacher_workspace_snapshot_service.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:gradeflow/components/home/teacher_home_clock.dart';
import 'package:gradeflow/components/home/teacher_home_presentation.dart';
import 'package:gradeflow/components/home/teacher_home_class_rail.dart';
import 'package:gradeflow/components/home/home_planning_summary.dart';
import 'package:gradeflow/components/home/gradeflow_weather_chip.dart';
import 'package:gradeflow/widgets/teacher_account_menu.dart';
import 'package:gradeflow/components/home/personal_link_shelf.dart';

/// Approved desktop presentation, supplied only with existing Home data/actions.
class ApprovedTeacherHome extends StatelessWidget {
  const ApprovedTeacherHome({
    super.key,
    required this.teacherName,
    required this.schoolName,
    required this.primaryClass,
    required this.classes,
    required this.studentCounts,
    required this.reminders,
    required this.loading,
    required this.remindersAvailable,
    required this.onSelectClass,
    required this.onOpenClassroom,
    required this.onOpenPlanner,
    required this.onOpenGrades,
    required this.onOpenStudents,
    required this.onOpenIedStudio,
    required this.onOpenScience,
    required this.onMoreHomeTools,
    required this.onToggleTheme,
    required this.onAttention,
    required this.onAssistant,
    this.heroGradientColors = const [Color(0xff103553), Color(0xff1a5875), Color(0xff148b88)],
    this.heroBackgroundImage,
    this.onCustomiseHome,
    this.timetable,
    this.scheduledClassId,
    this.onFollowTimetable,
    this.onUploadTimetable,
    this.combineConsecutivePeriods = true,
    this.onCombineConsecutivePeriodsChanged,
  });

  final String teacherName;
  final String schoolName;
  final Class? primaryClass;
  final List<Class> classes;
  final Map<String, int> studentCounts;
  final List<TeacherWorkspaceReminderSnapshot> reminders;
  final bool loading;
  final bool remindersAvailable;
  final ValueChanged<String> onSelectClass;
  final VoidCallback onOpenClassroom;
  final VoidCallback onOpenPlanner;
  final VoidCallback onOpenGrades;
  final VoidCallback onOpenStudents;
  final VoidCallback onOpenIedStudio;
  final VoidCallback onOpenScience;
  final VoidCallback onMoreHomeTools;
  final VoidCallback onToggleTheme;
  final VoidCallback onAttention;
  final VoidCallback onAssistant;
  final List<Color> heroGradientColors;
  final ImageProvider<Object>? heroBackgroundImage;
  final VoidCallback? onCustomiseHome;
  final HomeWeeklyTimetable? timetable;
  final String? scheduledClassId;
  final VoidCallback? onFollowTimetable;
  final VoidCallback? onUploadTimetable;
  final bool combineConsecutivePeriods;
  final ValueChanged<bool>? onCombineConsecutivePeriodsChanged;

  bool _dark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;
  Color _text(BuildContext context) =>
      _dark(context) ? const Color(0xffeef6ff) : const Color(0xff133c67);
  Color _subtle(BuildContext context) =>
      _dark(context) ? const Color(0xff9fb4c7) : const Color(0xff60758c);

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return TeacherHomePresentation(
      teacherName: teacherName,
      now: now,
      header: _header(context),
      classCard: _classCard(context),
      teachingDay: _teachingDay(context),
      shortcuts: _destinations(context),
      headerBuilder: (ctx, compact, tight) =>
          _header(ctx, compact: compact, tight: tight),
      classCardBuilder: (ctx, compact, tight) =>
          _classCard(ctx, compact: compact, tight: tight),
      teachingDayBuilder: (ctx, compact, tight) =>
          _teachingDay(ctx, compact: compact, tight: tight),
      shortcutsBuilder: (ctx, compact, tight) =>
          _destinations(ctx, compact: compact, tight: tight),
      calendar: (compact) => _calendar(context, now, compact: compact),
      reminders: (bounded) => _reminders(context, now, bounded: bounded),
      footer: Text(
        timetable == null ? 'Your selected class stays in focus as you move between teaching tools.' : 'Home follows your timetable. Select a different class to override the current lesson.',
        style: TextStyle(fontSize: 12, color: _subtle(context)),
      ),
    );
  }

  Widget _header(BuildContext context, {bool? compact, bool tight = false}) {
    final width = MediaQuery.sizeOf(context).width;
    final phone = width < 600;
    final isCompact = compact ??
        TeacherHomePresentation.compactDesktop(MediaQuery.sizeOf(context));
    final isTight = tight || (compact == null && isCompact);
    final iconConstraints = phone
        ? const BoxConstraints.tightFor(width: 36, height: 36)
        : null;
    final iconPadding = phone ? EdgeInsets.zero : null;
    return Container(
        padding: EdgeInsets.symmetric(
            horizontal: phone ? 14 : 26,
            vertical: isTight ? 6 : (isCompact ? 10 : 12)),
        color: _dark(context)
            ? const Color(0xff0d1d2c)
            : Colors.white.withValues(alpha: .9),
        child: Row(children: [
          InstructOSBrandMark(size: phone ? 32 : (isTight ? 34 : (isCompact ? 38 : 40))),
          SizedBox(width: phone ? 8 : 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('InstructOS',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: _text(context),
                        fontSize: phone ? 16.5 : 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.5)),
                Text(schoolName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: _subtle(context), fontSize: 11)),
              ])),
          IconButton(
              tooltip: 'Attention center',
              constraints: iconConstraints,
              padding: iconPadding,
              visualDensity: phone ? VisualDensity.compact : null,
              onPressed: onAttention,
              icon: const Icon(Icons.notifications_none_rounded)),
          IconButton(
              tooltip: 'Assistant',
              constraints: iconConstraints,
              padding: iconPadding,
              visualDensity: phone ? VisualDensity.compact : null,
              onPressed: onAssistant,
              icon: const Icon(Icons.auto_awesome_outlined)),
          if (width >= 900)
            TextButton.icon(
                onPressed: onMoreHomeTools,
                icon: const Icon(Icons.apps_rounded),
                label: const Text('All Apps'))
          else
            IconButton(
                tooltip: 'All Apps',
                constraints: iconConstraints,
                padding: iconPadding,
                visualDensity: phone ? VisualDensity.compact : null,
                onPressed: onMoreHomeTools,
                icon: const Icon(Icons.apps_rounded)),
          if (phone) const SizedBox(width: 4),
          // A small live weather control occupies only the roomy desktop
          // header. Compact layouts keep the approved existing controls.
          if (MediaQuery.sizeOf(context).width >= 1024) ...[
            const GradeFlowWeatherChip(),
            const SizedBox(width: 8),
          ],
          // The small account menu owns appearance, display and sign out.
          // Keep it in the approved header, alongside Weather and Clock.
          const TeacherAccountMenu(),
          if (MediaQuery.sizeOf(context).width >= 600) ...[
            const SizedBox(width: 12),
            TeacherHomeClock(color: _text(context)),
          ],
        ]),
      );
  }

  void _moveClass(int direction) {
    if (loading || classes.length < 2) return;
    final currentIndex = classes.indexWhere(
      (c) => c.classId == primaryClass?.classId,
    );
    if (currentIndex < 0) return;
    final nextIndex = (currentIndex + direction + classes.length) % classes.length;
    onSelectClass(classes[nextIndex].classId);
  }

  Widget _classCard(BuildContext context, {bool? compact, bool tight = false}) {
    final phone = MediaQuery.sizeOf(context).width < 600;
    final isCompact = compact ??
        TeacherHomePresentation.compactDesktop(MediaQuery.sizeOf(context));
    final isTight = tight || (compact == null && isCompact);
    final item = primaryClass;
    final count = item == null ? null : studentCounts[item.classId];
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
            item == null
                ? 'Choose a class to open the existing classroom.'
                : '${item.subject} · ${count == null ? 'Student count unavailable' : '$count students'}',
            maxLines: isCompact ? 1 : null,
            overflow: isCompact ? TextOverflow.ellipsis : null,
            style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: Color(0xffd6e6ef))),
        if (!phone && (!isCompact || classes.isEmpty)) ...[
          const SizedBox(height: 10),
          Text(
              '${classes.length} active class${classes.length == 1 ? '' : 'es'}',
              style: const TextStyle(color: Color(0xffd6e6ef))),
        ],
      ],
    );
    final actions = Wrap(spacing: 10, runSpacing: 10, children: [
      FilledButton.icon(
        style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: const Color(0xff164f72),
            padding: EdgeInsets.symmetric(
                horizontal: phone || isCompact ? (isTight ? 12 : 16) : 20,
                vertical: phone || isCompact ? (isTight ? 8 : 12) : 16)),
        onPressed: loading ? null : onOpenClassroom,
        icon: const Icon(Icons.arrow_forward_rounded),
        label: Text(item == null ? 'Choose class' : 'Open Classroom'),
      ),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: BorderSide(color: Colors.white.withValues(alpha: .42)),
            padding: EdgeInsets.symmetric(
                horizontal: phone || isCompact ? (isTight ? 12 : 16) : 18,
                vertical: phone || isCompact ? (isTight ? 8 : 12) : 16)),
        onPressed: onOpenPlanner,
        icon: const Icon(Icons.schedule_rounded),
        label: Text(phone ? 'Planner' : 'Check Planner'),
      ),
    ]);
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
            colors: heroGradientColors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
              color: Color(0x35234b74), blurRadius: 34, offset: Offset(0, 14))
        ],
        border: Border.all(color: Colors.white.withValues(alpha: .22)),
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: classes.length < 2 || loading
            ? null
            : (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity < -150) _moveClass(1);
                if (velocity > 150) _moveClass(-1);
              },
        child: Stack(children: [
          if (heroBackgroundImage != null) ...[
            Positioned.fill(
              child: Image(image: heroBackgroundImage!, fit: BoxFit.cover),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Color(0xb80b2438),
                      Color(0x7a0b2438),
                      Color(0x420b2438),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (heroBackgroundImage == null && !phone)
            const Positioned(
                right: -18,
                top: -22,
                child: IgnorePointer(
                    child: Opacity(
                        opacity: .15,
                        child: SizedBox(
                            width: 330,
                            height: 250,
                            child: Stack(children: [
                              Positioned(
                                  right: 18,
                                  top: 16,
                                  child: Icon(Icons.eco_rounded,
                                      size: 150, color: Colors.white)),
                              Positioned(
                                  right: 130,
                                  top: 78,
                                  child: Icon(Icons.water_drop_rounded,
                                      size: 88, color: Colors.white)),
                              Positioned(
                                  right: 72,
                                  top: 138,
                                  child: Icon(Icons.hub_rounded,
                                      size: 112, color: Colors.white)),
                            ]))))),
          Padding(
              padding: EdgeInsets.all(
                  phone ? 14 : (isTight ? 12 : (isCompact ? 16 : 20))),
              child: phone
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          if (classes.isNotEmpty && !loading)
                            Expanded(child: _classSelector(context, item))
                          else
                            const Spacer(),
                          if (onCustomiseHome != null)
                            IconButton(
                              tooltip: 'Personalise',
                              onPressed: onCustomiseHome,
                              icon: const Icon(Icons.palette_outlined,
                                  color: Colors.white),
                            ),
                        ]),
                        if (timetable != null) _scheduleStatus(compact: true),
                        const SizedBox(height: 6),
                        _classTitleRow(item, loading, phone, isCompact),
                        const SizedBox(height: 2),
                        details,
                        const SizedBox(height: 10),
                        actions,
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 7,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('TEACHER HOME',
                                      style: TextStyle(
                                          color: Color(0xffaee3e1),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 1.8)),
                                  if (timetable != null)
                                    _scheduleStatus(
                                      compact: isCompact || isTight,
                                      showProgressBar: true,
                                    ),
                                ],
                              ),
                              SizedBox(height: isTight ? 8 : 12),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _classTitleRow(
                                      item, loading, phone, isCompact),
                                  SizedBox(height: isCompact ? 4 : 6),
                                  details,
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.end,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (classes.isNotEmpty && !loading)
                                    SizedBox(
                                        width: isCompact ? 190 : 220,
                                        child: _classSelector(context, item,
                                            compact: isCompact)),
                                  if (onCustomiseHome != null)
                                    TextButton.icon(
                                      onPressed: onCustomiseHome,
                                      icon: const Icon(Icons.palette_outlined,
                                          size: 18),
                                      label: Text(
                                          isCompact ? 'Theme' : 'Personalise'),
                                      style: TextButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          minimumSize: isCompact
                                              ? const Size(0, 34)
                                              : null,
                                          tapTargetSize: isCompact
                                              ? MaterialTapTargetSize.shrinkWrap
                                              : null),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Align(
                                alignment: Alignment.bottomRight,
                                child: actions,
                              ),
                            ],
                          ),
                        ),
                      ],
                    )),
        ]),
      ),
    );
  }

  Widget _classTitleRow(
      Class? item, bool loading, bool phone, bool isCompact) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: Text(
              loading
                  ? 'Loading your classes…'
                  : item?.className ?? 'No class selected',
              key: ValueKey('home-class-title-${item?.classId}'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: phone ? 24 : (isCompact ? 30 : 35),
                height: 1.04,
                color: Colors.white,
                fontWeight: FontWeight.w900,
                letterSpacing: -1.3,
              ),
            ),
          ),
        ),
        if (classes.length > 1 && !loading) ...[
          SizedBox(width: phone ? 4 : 8),
          IconButton(
            tooltip: 'Previous class',
            constraints: phone
                ? const BoxConstraints.tightFor(width: 32, height: 32)
                : null,
            padding: phone ? EdgeInsets.zero : null,
            visualDensity: VisualDensity.compact,
            onPressed: () => _moveClass(-1),
            icon: const Icon(Icons.chevron_left_rounded, color: Colors.white),
          ),
          Text(
            '${classes.indexWhere((c) => c.classId == item?.classId) + 1} / ${classes.length}',
            style: const TextStyle(
              color: Color(0xffd6e6ef),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          IconButton(
            tooltip: 'Next class',
            constraints: phone
                ? const BoxConstraints.tightFor(width: 32, height: 32)
                : null,
            padding: phone ? EdgeInsets.zero : null,
            visualDensity: VisualDensity.compact,
            onPressed: () => _moveClass(1),
            icon: const Icon(Icons.chevron_right_rounded, color: Colors.white),
          ),
        ],
      ],
    );
  }

  Widget _scheduleStatus({bool compact = false, bool showProgressBar = false}) {
    final now = DateTime.now();
    final sequence = HomeTeachingSequence.fromSchedule(timetable!.classes, now,
        combineConsecutivePeriods: combineConsecutivePeriods);
    final current = sequence.current;
    final moment = current ?? sequence.next;
    if (moment == null) return const Text('No upcoming lessons',
        style: TextStyle(color: Colors.white70));
    final duration = (current != null ? moment.endAt : moment.startAt).difference(now);
    final minutes = (duration.inSeconds / 60).ceil().clamp(0, 10080).toInt();
    final until = minutes >= 1440 ? '${minutes ~/ 1440}d ${(minutes % 1440) ~/ 60}h'
        : minutes >= 60 ? '${minutes ~/ 60}h ${minutes % 60}m' : '${minutes}m';
    final following = current != null ? sequence.next : sequence.following;
    String clock(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    final followingLabel = following == null ? null :
        'Next: ${following.title} · ${clock(following.startAt)}';
    final isFollowing = scheduledClassId != null && primaryClass?.classId == scheduledClassId;
    final totalSecs = moment.endAt.difference(moment.startAt).inSeconds;
    final elapsedSecs = now.difference(moment.startAt).inSeconds;
    final progress = (current != null && totalSecs > 0)
        ? (elapsedSecs / totalSecs).clamp(0.0, 1.0)
        : null;
    return Padding(
      padding: EdgeInsets.only(top: compact ? 6 : 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Container(
            padding: EdgeInsets.symmetric(
                horizontal: 9, vertical: compact ? 3 : 5),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .17),
              borderRadius: BorderRadius.circular(8)),
            child: Text(current != null ? 'TEACHING NOW' : 'UP NEXT',
              style: const TextStyle(color: Color(0xffb6fff0), fontSize: 11, fontWeight: FontWeight.w800)),
          ),
          Text(current != null ? '$until remaining' : 'Starts in $until',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          if (compact && scheduledClassId != null && !isFollowing)
            TextButton(onPressed: onFollowTimetable,
              style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 22),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              child: const Text('Return to scheduled class')),
        ]),
        SizedBox(height: compact ? 3 : 5),
        Text('${moment.title} · ${clock(moment.startAt)}–${clock(moment.endAt)}',
          maxLines: 2, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white70, fontSize: 13)),
        if (showProgressBar && progress != null) ...[
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                backgroundColor: Colors.white.withValues(alpha: 0.16),
                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xff5eead4)),
              ),
            ),
          ),
        ],
        if (followingLabel != null) ...[
          const SizedBox(height: 3),
          Text(followingLabel, maxLines: 1,
            overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ],
        if (scheduledClassId == null)
          const Text('Schedule entry not linked to a unique saved class.',
            style: TextStyle(color: Colors.white70, fontSize: 12))
        else if (!compact && !isFollowing)
          TextButton(onPressed: onFollowTimetable,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Return to scheduled class')),
      ]),
    );
  }

  Widget _classSelector(BuildContext context, Class? item,
          {bool compact = false}) =>
      DropdownButtonFormField<String>(
        key: ValueKey('home-class-selector-${item?.classId}'),
        initialValue: classes.any((c) => c.classId == item?.classId)
            ? item?.classId
            : null,
        isExpanded: true,
        dropdownColor: const Color(0xff103553),
        iconEnabledColor: const Color(0xffd6e6ef),
        style: const TextStyle(
          fontFamily: appFontFamily,
          color: Colors.white,
          fontSize: 13,
        ),
        decoration: InputDecoration(
          labelText: 'Selected class',
          filled: true,
          fillColor: const Color(0xff123f57),
          labelStyle: const TextStyle(
              fontFamily: appFontFamily, color: Color(0xffd6e6ef)),
          floatingLabelStyle: const TextStyle(
              fontFamily: appFontFamily, color: Color(0xffd6e6ef)),
          contentPadding: EdgeInsets.symmetric(
              horizontal: 12, vertical: compact ? 6 : 8),
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final c in classes)
            DropdownMenuItem(
                value: c.classId,
                child: Text(c.className,
                    style: const TextStyle(
                        fontFamily: appFontFamily, color: Colors.white),
                    overflow: TextOverflow.ellipsis))
        ],
        onChanged: (value) {
          if (value != null) onSelectClass(value);
        },
      );


  // Keep the existing teacher Home and real class selection, but present
  // timetable context in a compact rail instead of three large panels.
  Widget _teachingDay(BuildContext context, {bool? compact, bool tight = false}) =>
      TeacherHomeClassRail(
        classes: classes,
        selectedClassId: primaryClass?.classId,
        studentCounts: studentCounts,
        onSelectClass: loading ? null : onSelectClass,
        timetable: timetable,
        onUploadTimetable: onUploadTimetable,
        combineConsecutivePeriods: combineConsecutivePeriods,
        onCombineConsecutivePeriodsChanged: onCombineConsecutivePeriodsChanged,
        compact: compact == null
            ? TeacherHomePresentation.compactDesktop(MediaQuery.sizeOf(context))
            : tight,
      );

  Widget _destinations(BuildContext context, {bool? compact, bool tight = false}) =>
      PersonalLinkShelf(
        compact: compact == null
            ? TeacherHomePresentation.compactDesktop(MediaQuery.sizeOf(context))
            : tight,
        actions: {
          'grades': loading ? null : onOpenGrades,
          'students': loading ? null : onOpenStudents,
          'studio': () => context.push(AppRoutes.whiteboard),
          'classroom': loading ? null : onOpenClassroom,
          'ied': onOpenIedStudio,
          'science': onOpenScience,
        },
      );

  Widget _calendar(BuildContext context, DateTime now,
      {required bool compact}) {
    final start = DateTime(now.year, now.month);
    final count = DateTime(now.year, now.month + 1, 0).day;
    final offset = start.weekday - 1;
    final total = ((offset + count) / 7).ceil() * 7;
    final month = Column(children: [
      Row(children: [
        SizedBox(width: compact ? 36 : 44),
        Expanded(
          child: Text(
            '${_months[now.month - 1]} ${now.year}',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _text(context),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Open full Planner',
          constraints: compact
              ? const BoxConstraints.tightFor(width: 36, height: 36)
              : null,
          onPressed: onOpenPlanner,
          icon: const Icon(Icons.open_in_new, size: 18),
        ),
      ]),
      Row(children: [
        for (final day in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
          Expanded(
            child: Text(
              day,
              textAlign: TextAlign.center,
              style: TextStyle(color: _subtle(context), fontSize: 12),
            ),
          ),
      ]),
      SizedBox(height: compact ? 4 : 8),
      for (var row = 0; row < total ~/ 7; row++)
        Row(children: [
          for (var col = 0; col < 7; col++)
            Expanded(
              child: _day(
                context,
                DateTime(now.year, now.month, row * 7 + col - offset + 1),
                count,
                now,
                compact ? 30 : 44,
              ),
            ),
        ]),
      SizedBox(height: compact ? 6 : 10),
      Row(children: [
        Container(
          height: 6,
          width: 6,
          decoration: BoxDecoration(
            color: _dark(context)
                ? const Color(0xff5eead4)
                : const Color(0xff127c8c),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Dates with imported events or planned tasks',
            style: TextStyle(color: _subtle(context), fontSize: 11.5),
          ),
        ),
      ]),
    ]);
    return TeacherHomeCard(
      title: 'School calendar',
      key: const ValueKey('home-school-calendar'),
      compact: compact,
      fill: compact,
      child: compact
          ? LayoutBuilder(
              builder: (_, constraints) => FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(width: constraints.maxWidth, child: month),
              ),
            )
          : month,
    );
  }

  Widget _day(
    BuildContext context,
    DateTime date,
    int count,
    DateTime now,
    double height,
  ) {
    if (date.month != now.month || date.day > count) {
      return SizedBox(height: height);
    }
    final dateString = date.toIso8601String().split('T').first;
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    final entryCount = HomePlanningSummary.entriesOnDay(reminders, date);
    final marker =
        _dark(context) ? const Color(0xff5eead4) : const Color(0xff127c8c);
    return Semantics(
      key: ValueKey('home-planner-date-$dateString'),
      label:
          '${entryCount == 0 ? "No events" : "$entryCount planned"} on $dateString. Open Planner.',
      button: true,
      child: Material(
        color: isToday
            ? Theme.of(context).colorScheme.primary
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => context.go('${AppRoutes.osPlanner}?date=$dateString'),
          child: SizedBox(
            height: height,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '${date.day}',
                    style: TextStyle(
                      color: isToday
                          ? Theme.of(context).colorScheme.onPrimary
                          : _text(context),
                    ),
                  ),
                  const SizedBox(height: 3),
                  if (entryCount > 0)
                    Container(
                      key: ValueKey('home-calendar-marker-$dateString'),
                      width: entryCount == 1 ? 5 : 13,
                      height: 5,
                      decoration: BoxDecoration(
                        color: isToday
                            ? Theme.of(context).colorScheme.onPrimary
                            : marker,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    )
                  else
                    const SizedBox(height: 5),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _shortPlanningDate(DateTime date) =>
      '${date.day} ${_months[date.month - 1].substring(0, 3)}';

  String _monthAbbr(DateTime date) =>
      _months[date.month - 1].substring(0, 3).toUpperCase();

  Widget _planningBadge(
    BuildContext context, {
    required String label,
    required Color accent,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: _dark(context) ? 0.20 : 0.11),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: accent.withValues(alpha: _dark(context) ? 0.34 : 0.22),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: accent,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  Widget _triageTaskRow(
    BuildContext context, {
    required String title,
    required String dateLabel,
    required bool overdue,
  }) {
    final accent = overdue
        ? (_dark(context) ? const Color(0xfff5a65b) : const Color(0xffc05b1c))
        : (_dark(context) ? const Color(0xff5eead4) : const Color(0xff0f766e));
    final surface = _dark(context)
        ? Colors.white.withValues(alpha: overdue ? 0.05 : 0.03)
        : (overdue ? const Color(0xfffff7ed) : const Color(0xfff4f8fb));
    final border = overdue
        ? accent.withValues(alpha: _dark(context) ? 0.28 : 0.22)
        : (_dark(context)
            ? Colors.white.withValues(alpha: 0.08)
            : const Color(0xffe1ebf3));

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 3,
              height: 28,
              margin: const EdgeInsets.only(top: 2, right: 8),
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _text(context),
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(
                        overdue
                            ? Icons.schedule_rounded
                            : Icons.check_circle_outline_rounded,
                        size: 12,
                        color: accent,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          dateLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: overdue ? accent : _subtle(context),
                            fontSize: 11,
                            fontWeight:
                                overdue ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timelineEventRow(
    BuildContext context, {
    required DateTime start,
    DateTime? end,
    required bool isSchoolEvent,
    required String title,
    required String subtitle,
    required bool isLast,
  }) {
    final accent = isSchoolEvent
        ? (_dark(context) ? const Color(0xff38bdf8) : const Color(0xff0e7490))
        : (_dark(context) ? const Color(0xff818cf8) : const Color(0xff4f46e5));
    final chipBg = _dark(context)
        ? accent.withValues(alpha: 0.16)
        : accent.withValues(alpha: 0.09);

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 2 : 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: chipBg,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: accent.withValues(alpha: _dark(context) ? 0.30 : 0.18),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${start.day}',
                  style: TextStyle(
                    color: _text(context),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                  ),
                ),
                Text(
                  _monthAbbr(start),
                  style: TextStyle(
                    color: accent,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _text(context),
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(
                      isSchoolEvent
                          ? Icons.school_outlined
                          : Icons.event_note_outlined,
                      size: 12,
                      color: accent,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        end == null
                            ? subtitle
                            : '${_shortPlanningDate(start)} – ${_shortPlanningDate(end)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _subtle(context),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _reminders(BuildContext context, DateTime now,
      {required bool bounded}) {
    final tasks = HomePlanningSummary.needsAttention(reminders, now,
        limit: bounded ? null : 3);
    final upcoming =
        HomePlanningSummary.comingUp(reminders, now, limit: bounded ? null : 4);
    final today = DateTime(now.year, now.month, now.day);
    final overdueCount =
        tasks.where((task) => task.timestamp.isBefore(today)).length;
    final attention = _planningSection(
      context,
      bounded: bounded,
      listKey: const ValueKey('home-needs-attention-list'),
      icon: Icons.task_alt_outlined,
      title: 'Needs attention',
      emptyMessage: 'No urgent tasks. Add to-dos in Planner.',
      count: tasks.length,
      badgeAccent: overdueCount > 0
          ? (_dark(context) ? const Color(0xfff5a65b) : const Color(0xffc05b1c))
          : (_dark(context)
              ? const Color(0xff5eead4)
              : const Color(0xff0f766e)),
      itemAt: (index) {
        final task = tasks[index];
        final overdue = task.timestamp.isBefore(today);
        return _triageTaskRow(
          context,
          title: task.text,
          dateLabel: overdue
              ? 'Overdue · ${_shortPlanningDate(task.timestamp)}'
              : 'Due ${_shortPlanningDate(task.timestamp)}',
          overdue: overdue,
        );
      },
    );
    final comingUp = _planningSection(
      context,
      bounded: bounded,
      listKey: const ValueKey('home-coming-up-list'),
      icon: Icons.event_outlined,
      title: 'Coming up · next 14 days',
      emptyMessage: 'No upcoming school events or other dated reminders.',
      count: upcoming.length,
      badgeAccent:
          _dark(context) ? const Color(0xff38bdf8) : const Color(0xff0e7490),
      itemAt: (index) {
        final event = upcoming[index];
        return _timelineEventRow(
          context,
          start: event.timestamp,
          end: event.endDate,
          isSchoolEvent: event.isSchoolEvent,
          title: event.text,
          subtitle: event.isSchoolEvent ? 'School event' : 'Planned reminder',
          isLast: index == upcoming.length - 1,
        );
      },
    );
    return TeacherHomeCard(
      key: const ValueKey('home-your-week'),
      title: 'Your week',
      compact: bounded,
      fill: bounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (loading || !remindersAvailable)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(loading
                  ? 'Loading your plan…'
                  : 'Planner information unavailable'),
            )
          else ...[
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (overdueCount > 0)
                  _planningBadge(
                    context,
                    label: '$overdueCount overdue',
                    accent: _dark(context)
                        ? const Color(0xfff5a65b)
                        : const Color(0xffc05b1c),
                  )
                else if (tasks.isNotEmpty)
                  _planningBadge(
                    context,
                    label: '${tasks.length} to-do',
                    accent: _dark(context)
                        ? const Color(0xff5eead4)
                        : const Color(0xff0f766e),
                  ),
                _planningBadge(
                  context,
                  label:
                      '${upcoming.length} upcoming',
                  accent: _dark(context)
                      ? const Color(0xff38bdf8)
                      : const Color(0xff0e7490),
                ),
              ],
            ),
            SizedBox(height: bounded ? 6 : 10),
            if (bounded)
              Expanded(
                child: LayoutBuilder(builder: (context, constraints) {
                  if (constraints.maxWidth < 340) {
                    return Column(
                      children: [
                        Expanded(child: attention),
                        const Divider(height: 10),
                        Expanded(child: comingUp),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: attention),
                      VerticalDivider(
                        width: 18,
                        thickness: 1,
                        color: _dark(context)
                            ? Colors.white.withValues(alpha: 0.08)
                            : const Color(0xffdce8f3),
                      ),
                      Expanded(child: comingUp),
                    ],
                  );
                }),
              )
            else ...[
              attention,
              const Divider(height: 22),
              comingUp,
            ],
          ],
          if (bounded && (loading || !remindersAvailable)) const Spacer(),
          if (!bounded) const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: bounded
                  ? TextButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    )
                  : null,
              onPressed: onOpenPlanner,
              icon: const Icon(Icons.arrow_forward_rounded, size: 17),
              label: const Text('See full Planner'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _planningSection(
    BuildContext context, {
    required bool bounded,
    required Key listKey,
    required IconData icon,
    required String title,
    required String emptyMessage,
    required int count,
    required Color badgeAccent,
    required Widget Function(int) itemAt,
  }) {
    final empty = Padding(
      padding: EdgeInsets.symmetric(vertical: bounded ? 3 : 10),
      child: Text(
        emptyMessage,
        style: TextStyle(color: _subtle(context), fontSize: 12),
      ),
    );
    Widget rowAt(int index) => count == 0 ? empty : itemAt(index);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Icon(icon, size: 16, color: badgeAccent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _text(context),
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
          if (count > 0) ...[
            const SizedBox(width: 6),
            Text(
              '$count',
              style: TextStyle(
                color: _subtle(context),
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ]),
        SizedBox(height: bounded ? 6 : 8),
        if (bounded)
          Expanded(
            child: _PlanningList(
              listKey: listKey,
              itemCount: count == 0 ? 1 : count,
              itemAt: rowAt,
            ),
          )
        else if (count == 0)
          empty
        else
          for (var index = 0; index < count; index++) itemAt(index),
      ],
    );
  }
}

class _PlanningList extends StatefulWidget {
  const _PlanningList({
    required this.listKey,
    required this.itemCount,
    required this.itemAt,
  });

  final Key listKey;
  final int itemCount;
  final Widget Function(int) itemAt;

  @override
  State<_PlanningList> createState() => _PlanningListState();
}

class _PlanningListState extends State<_PlanningList> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
        controller: _controller,
        thickness: 4,
        radius: const Radius.circular(4),
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: ListView.builder(
            key: widget.listKey,
            controller: _controller,
            padding: const EdgeInsets.only(right: 10),
            itemCount: widget.itemCount,
            itemBuilder: (_, index) => widget.itemAt(index),
          ),
        ),
      );
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December'
];
