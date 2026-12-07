import 'package:gradeflow/components/home/home_teaching_class_context.dart';
import 'package:gradeflow/models/academic_calendar.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/cover_handover.dart';
import 'package:gradeflow/models/grade_item.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/models/student_score.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:intl/intl.dart';

enum ClassroomAttentionKind {
  rolloverReady,
  cycleClosingSoon,
  missingScores,
  missingExam,
  coverPending,
  unmarkedAttendance,
  participationReady,
}

class ClassroomAttentionItem {
  final ClassroomAttentionKind kind;
  final String title;
  final String detail;
  final String actionLabel;

  const ClassroomAttentionItem({
    required this.kind,
    required this.title,
    required this.detail,
    required this.actionLabel,
  });
}

class ScheduledLessonBinding {
  final String occurrenceId;
  final DateTime startsAtUtc;
  final DateTime endsAtUtc;
  final String timeLabel;
  final String title;
  final int periodCount;

  const ScheduledLessonBinding({
    required this.occurrenceId,
    required this.startsAtUtc,
    required this.endsAtUtc,
    required this.timeLabel,
    required this.title,
    this.periodCount = 1,
  });
}

class PendingCycleRollover {
  final String currentPeriodId;
  final String currentPeriodLabel;
  final AcademicCycleRange currentCycleRange;
  final AcademicCycleRange nextCycle;

  const PendingCycleRollover({
    required this.currentPeriodId,
    required this.currentPeriodLabel,
    required this.currentCycleRange,
    required this.nextCycle,
  });
}

class ClassroomLessonContext {
  final AcademicCalendarConfig calendar;
  final AcademicCycleRange calendarCycle;
  final GradingPeriod? activePeriod;
  final bool hasNativePeriod;
  final PendingCycleRollover? pendingRollover;
  final ScheduledLessonBinding? activeScheduledLesson;
  final HomeTeachingMoment? currentTimetableMoment;
  final Class? currentTimetableClass;
  final List<ClassroomAttentionItem> attentionItems;

  const ClassroomLessonContext({
    required this.calendar,
    required this.calendarCycle,
    required this.activePeriod,
    required this.hasNativePeriod,
    this.pendingRollover,
    required this.activeScheduledLesson,
    required this.currentTimetableMoment,
    required this.currentTimetableClass,
    required this.attentionItems,
  });

  String get activePeriodLabel =>
      activePeriod?.label ?? calendarCycle.label;

  String get semesterLabel {
    final matched = AcademicCycleId.matchLabel(activePeriodLabel);
    return (matched ?? calendarCycle.id).semesterLabel;
  }

  int get blockIndex =>
      (AcademicCycleId.matchLabel(activePeriodLabel) ?? calendarCycle.id)
          .blockIndex;

  bool get isScheduledNow => activeScheduledLesson != null;

  bool get isManualOverrideForAnotherLesson =>
      activeScheduledLesson == null && currentTimetableClass != null;
}

class ClassroomLessonContextResolver {
  const ClassroomLessonContextResolver._();

  static ScheduledLessonBinding? resolveScheduledLesson({
    required Class classItem,
    required List<Class> ownedClasses,
    required HomeWeeklyTimetable? timetable,
    required String? teacherId,
    required DateTime now,
    bool combineConsecutivePeriods = true,
  }) {
    if (timetable == null || teacherId == null || teacherId.isEmpty) {
      return null;
    }
    final sequence = HomeTeachingSequence.fromSchedule(
      timetable.classes,
      now,
      combineConsecutivePeriods: combineConsecutivePeriods,
    );
    final current = sequence.current;
    if (current == null) return null;
    final matchedClass =
        resolveScheduledTeachingClass(current, ownedClasses, teacherId);
    if (matchedClass == null || matchedClass.classId != classItem.classId) {
      return null;
    }
    final localStart = current.startAt.toLocal();
    final safeStartsAt = current.startAt.toUtc().isAfter(now.toUtc())
        ? now.toUtc()
        : current.startAt.toUtc();
    final hhmm =
        '${localStart.hour.toString().padLeft(2, '0')}${localStart.minute.toString().padLeft(2, '0')}';
    final endLocal = current.endAt.toLocal();
    final df = DateFormat('HH:mm');
    final dateIso =
        '${localStart.year}-${localStart.month.toString().padLeft(2, '0')}-${localStart.day.toString().padLeft(2, '0')}';
    return ScheduledLessonBinding(
      occurrenceId: 'sched-$dateIso-$hhmm',
      startsAtUtc: safeStartsAt,
      endsAtUtc: current.endAt.toUtc(),
      timeLabel: '${df.format(localStart)}–${df.format(endLocal)}',
      title: current.title,
      periodCount: current.periodCount,
    );
  }

  static ClassroomLessonContext resolve({
    required Class classItem,
    required List<Class> ownedClasses,
    required String? teacherId,
    required DateTime now,
    required AcademicCalendarConfig calendar,
    HomeWeeklyTimetable? timetable,
    GradingPeriodBook? book,
    int rosterCount = 0,
    CoverHandover? todayCover,
    AttendanceFollowUpService? attendanceService,
    List<GradeItem> legacyAssessments = const [],
    List<StudentScore> legacyScores = const [],
    bool combineConsecutivePeriods = true,
  }) {
    final cycle = calendar.resolveForDate(now);
    final sequence = timetable == null
        ? const HomeTeachingSequence()
        : HomeTeachingSequence.fromSchedule(
            timetable.classes,
            now,
            combineConsecutivePeriods: combineConsecutivePeriods,
          );
    final moment = sequence.current ?? sequence.next;
    final currentMoment = sequence.current;
    final scheduledClass =
        resolveScheduledTeachingClass(currentMoment, ownedClasses, teacherId);
    final activeLesson = resolveScheduledLesson(
      classItem: classItem,
      ownedClasses: ownedClasses,
      timetable: timetable,
      teacherId: teacherId,
      now: now,
      combineConsecutivePeriods: combineConsecutivePeriods,
    );

    final activePeriod = book?.active;
    final hasNativePeriod = activePeriod != null &&
        activePeriod.policyVersion == GradingPeriod.nativeCalculationVersion;
    final pendingRollover = ClassroomLessonContextResolver.pendingCycleRollover(
      calendar: calendar,
      book: book,
      now: now,
    );

    final attention = buildAttentionItems(
      classItem: classItem,
      now: now,
      calendar: calendar,
      cycle: cycle,
      book: book,
      rosterCount: rosterCount,
      todayCover: todayCover,
      attendanceService: attendanceService,
      activeLesson: activeLesson,
      legacyAssessments: legacyAssessments,
      legacyScores: legacyScores,
    );

    return ClassroomLessonContext(
      calendar: calendar,
      calendarCycle: cycle,
      activePeriod: activePeriod,
      hasNativePeriod: hasNativePeriod,
      pendingRollover: pendingRollover,
      activeScheduledLesson: activeLesson,
      currentTimetableMoment: moment,
      currentTimetableClass: scheduledClass,
      attentionItems: attention,
    );
  }

  static PendingCycleRollover? pendingCycleRollover({
    required AcademicCalendarConfig calendar,
    required GradingPeriodBook? book,
    required DateTime now,
  }) {
    final activePeriod = book?.active;
    if (book == null || activePeriod == null) return null;
    final matchedCycleId = AcademicCycleId.matchLabel(activePeriod.label);
    if (matchedCycleId == null) return null;
    final periodRange = calendar.cycleForId(matchedCycleId);
    final daysAfterClose = DateTime(now.year, now.month, now.day)
        .difference(periodRange.normalizedEnd)
        .inDays;
    if (daysAfterClose <= 0) return null;
    final nextCycle = calendar.suggestNextCycle(
      book.periods.map((p) => p.label),
    );
    if (nextCycle.id == matchedCycleId) return null;
    return PendingCycleRollover(
      currentPeriodId: activePeriod.periodId,
      currentPeriodLabel: activePeriod.label,
      currentCycleRange: periodRange,
      nextCycle: nextCycle,
    );
  }

  static List<ClassroomAttentionItem> buildAttentionItems({
    required Class classItem,
    required DateTime now,
    required AcademicCalendarConfig calendar,
    required AcademicCycleRange cycle,
    required GradingPeriodBook? book,
    required int rosterCount,
    CoverHandover? todayCover,
    AttendanceFollowUpService? attendanceService,
    ScheduledLessonBinding? activeLesson,
    List<GradeItem> legacyAssessments = const [],
    List<StudentScore> legacyScores = const [],
  }) {
    final items = <ClassroomAttentionItem>[];
    final activePeriod = book?.active;

    // 1. Check whether active grading period belongs to an older block whose calendar window closed.
    final pendingRollover = pendingCycleRollover(
      calendar: calendar,
      book: book,
      now: now,
    );
    if (pendingRollover != null) {
      items.add(ClassroomAttentionItem(
        kind: ClassroomAttentionKind.rolloverReady,
        title: 'Finalize ${pendingRollover.currentPeriodLabel}',
        detail:
            'Cycle window ended. Archive scores & start ${pendingRollover.nextCycle.label}.',
        actionLabel: 'Open Gradebook',
      ));
    } else if (activePeriod != null) {
      final matchedCycleId = AcademicCycleId.matchLabel(activePeriod.label);
      if (matchedCycleId != null) {
        final periodRange = calendar.cycleForId(matchedCycleId);
        final daysLeft = periodRange.daysRemainingFrom(now);
        if (daysLeft >= 0 && daysLeft <= 7) {
          items.add(ClassroomAttentionItem(
            kind: ClassroomAttentionKind.cycleClosingSoon,
            title: '${activePeriod.label} closing in ${daysLeft}d',
            detail: 'Check remaining scores and Exam marks before rollover.',
            actionLabel: 'Review Gradebook',
          ));
        }
      }
    } else {
      final daysLeft = cycle.daysRemainingFrom(now);
      if (daysLeft >= 0 && daysLeft <= 7) {
        items.add(ClassroomAttentionItem(
          kind: ClassroomAttentionKind.cycleClosingSoon,
          title: '${cycle.label} ends in ${daysLeft}d',
          detail: 'Review assessments and exam scores before starting next block.',
          actionLabel: 'Open Gradebook',
        ));
      }
    }

    // 2. Detect partially-entered assessments where some students are missing scores.
    if (rosterCount > 1) {
      final assessments = activePeriod != null
          ? activePeriod.dataset.assessments.where((a) => a.isActive).toList()
          : legacyAssessments.where((a) => a.isActive).toList();
      final scores =
          activePeriod != null ? activePeriod.dataset.scores : legacyScores;
      for (final item in assessments) {
        final enteredCount = scores
            .where((s) => s.gradeItemId == item.gradeItemId && s.score != null)
            .map((s) => s.studentId)
            .toSet()
            .length;
        if (enteredCount > 0 && enteredCount < rosterCount) {
          items.add(ClassroomAttentionItem(
            kind: ClassroomAttentionKind.missingScores,
            title: '${item.name} incomplete',
            detail: '$enteredCount/$rosterCount student marks entered.',
            actionLabel: 'Enter marks',
          ));
          break;
        }
      }

      if (activePeriod != null) {
        final daysLeft = cycle.daysRemainingFrom(now);
        final examCount =
            activePeriod.dataset.exams.where((e) => e.examScore != null).length;
        if (daysLeft <= 10 && examCount < rosterCount) {
          items.add(ClassroomAttentionItem(
            kind: ClassroomAttentionKind.missingExam,
            title: 'Exam marks pending ($examCount/$rosterCount)',
            detail: 'Enter exam results before archiving ${activePeriod.label}.',
            actionLabel: 'Open Gradebook',
          ));
        }
      }
    }

    // 3. Dated cover status still outstanding today.
    if (todayCover != null && todayCover.status == CoverStatus.outstanding) {
      items.add(ClassroomAttentionItem(
        kind: ClassroomAttentionKind.coverPending,
        title: 'Cover outstanding today',
        detail: 'Confirm cover teacher and status on ${todayCover.dateIso}.',
        actionLabel: 'Manage cover',
      ));
    }

    // 4. Attendance check when Staff Communication / Attendance is active during a scheduled lesson.
    if (activeLesson != null &&
        attendanceService != null &&
        attendanceService.hasAccess &&
        rosterCount > 0) {
      final todayIso = coverDateIso(now);
      final hasTodayRecordsForClass = attendanceService.records.any(
        (r) => r.classId == classItem.classId && r.dateIso == todayIso,
      );
      if (!hasTodayRecordsForClass) {
        items.add(ClassroomAttentionItem(
          kind: ClassroomAttentionKind.unmarkedAttendance,
          title: 'Take scheduled attendance',
          detail: 'Lesson ${activeLesson.timeLabel} is in session.',
          actionLabel: 'Attendance',
        ));
      }
    }

    return items;
  }
}
