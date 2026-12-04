import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/models/class.dart' as school;

enum TimetableTimeIssueKind {
  missingTime,
  invalidTime,
  endBeforeOrAtStart,
  overlap,
}

class TimetableDraftLesson {
  final String entryId;
  final String title;
  final int dayOfWeek;
  final String? periodLabel;
  final String? periodGroupId;
  final String? room;
  final String? classId;
  final String originalTime;
  final String startText;
  final String endText;
  final String? scheduleName;

  const TimetableDraftLesson({
    required this.entryId,
    required this.title,
    required this.dayOfWeek,
    this.periodLabel,
    this.periodGroupId,
    this.room,
    this.classId,
    required this.originalTime,
    required this.startText,
    required this.endText,
    this.scheduleName,
  });

  int? get parsedStartMinutes => TimetableImportPlan.tryClock(startText);
  int? get parsedEndMinutes => TimetableImportPlan.tryClock(endText);

  bool get hasValidRange {
    final s = parsedStartMinutes;
    final e = parsedEndMinutes;
    return s != null && e != null && s >= 0 && e < 1440 && e > s;
  }

  String get displayRange {
    final s = parsedStartMinutes;
    final e = parsedEndMinutes;
    if (s != null && e != null) {
      return '${TimetableImportPlan.formatClock(s)}–${TimetableImportPlan.formatClock(e)}';
    }
    final st = startText.trim();
    final et = endText.trim();
    if (st.isEmpty && et.isEmpty) {
      return originalTime.isEmpty ? 'Missing time' : originalTime;
    }
    return '${st.isEmpty ? '?' : st}–${et.isEmpty ? '?' : et}';
  }

  TimetableDraftLesson copyWith({
    String? startText,
    String? endText,
  }) =>
      TimetableDraftLesson(
        entryId: entryId,
        title: title,
        dayOfWeek: dayOfWeek,
        periodLabel: periodLabel,
        periodGroupId: periodGroupId,
        room: room,
        classId: classId,
        originalTime: originalTime,
        startText: startText ?? this.startText,
        endText: endText ?? this.endText,
        scheduleName: scheduleName,
      );

  TimeSlotClass toTimeSlotClass() {
    final s = TimetableImportPlan.clock(startText);
    final e = TimetableImportPlan.clock(endText);
    return TimeSlotClass(
      title: title,
      dayOfWeek: dayOfWeek,
      startMinutes: s,
      endMinutes: e,
      classId: classId,
      room: room,
    );
  }
}

class TimetableTimeIssue {
  final String entryId;
  final TimetableTimeIssueKind kind;
  final int dayOfWeek;
  final String? periodLabel;
  final String title;
  final String originalTime;
  final String? conflictingEntryId;
  final String? conflictingPeriodLabel;
  final String? conflictingTitle;
  final String? conflictingRange;
  final String message;

  const TimetableTimeIssue({
    required this.entryId,
    required this.kind,
    required this.dayOfWeek,
    this.periodLabel,
    required this.title,
    required this.originalTime,
    this.conflictingEntryId,
    this.conflictingPeriodLabel,
    this.conflictingTitle,
    this.conflictingRange,
    required this.message,
  });
}

class TimetableImportDraft {
  final List<TimetableDraftLesson> entries;
  final List<TimetableTimeIssue> issues;
  final String? scheduleName;
  final bool hasEdits;

  const TimetableImportDraft._({
    required this.entries,
    required this.issues,
    this.scheduleName,
    this.hasEdits = false,
  });

  factory TimetableImportDraft.validated(
    List<TimetableDraftLesson> entries, {
    String? scheduleName,
    bool hasEdits = false,
  }) {
    final immutable = List<TimetableDraftLesson>.unmodifiable(entries);
    final issues = TimetableImportPlan.validateDraftEntries(immutable);
    return TimetableImportDraft._(
      entries: immutable,
      issues: List<TimetableTimeIssue>.unmodifiable(issues),
      scheduleName: scheduleName,
      hasEdits: hasEdits,
    );
  }

  bool get isValid => entries.isNotEmpty && issues.isEmpty;

  List<TimetableTimeIssue> issuesFor(String entryId) =>
      issues.where((issue) => issue.entryId == entryId).toList();

  Set<String> get affectedEntryIds => {for (final i in issues) i.entryId};

  TimetableImportDraft withEditedTime(
    String entryId, {
    required String startText,
    required String endText,
  }) {
    final updated = [
      for (final entry in entries)
        if (entry.entryId == entryId)
          entry.copyWith(startText: startText, endText: endText)
        else
          entry,
    ];
    return TimetableImportDraft.validated(
      updated,
      scheduleName: scheduleName,
      hasEdits: true,
    );
  }

  TimetableImportDraft withEditedPeriodGroup(
    String periodGroupId, {
    required String startText,
    required String endText,
  }) {
    final updated = [
      for (final entry in entries)
        if (entry.periodGroupId == periodGroupId)
          entry.copyWith(startText: startText, endText: endText)
        else
          entry,
    ];
    return TimetableImportDraft.validated(
      updated,
      scheduleName: scheduleName,
      hasEdits: true,
    );
  }

  TimetableImportPlan toPlan() {
    if (entries.isEmpty) {
      throw const FormatException('No teaching periods found.');
    }
    if (issues.isNotEmpty) {
      throw FormatException(issues.first.message);
    }
    final lessons = entries.map((e) => e.toTimeSlotClass()).toList();
    TimetableImportPlan.validate(lessons);
    return TimetableImportPlan(List.unmodifiable(lessons));
  }
}

/// Pure validation and matching for the existing weekly timetable service.
class TimetableImportPlan {
  final List<TimeSlotClass> lessons;
  const TimetableImportPlan(this.lessons);

  static const weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday'
  ];

  static String formatClock(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  static int? weekday(String value) {
    final token = value.trim().toLowerCase();
    const aliases = [
      ['mon', 'monday', '一', '星期一', '週一', '周一'],
      ['tue', 'tuesday', '二', '星期二', '週二', '周二'],
      ['wed', 'wednesday', '三', '星期三', '週三', '周三'],
      ['thu', 'thursday', '四', '星期四', '週四', '周四'],
      ['fri', 'friday', '五', '星期五', '週五', '周五'],
    ];
    for (var day = 0; day < aliases.length; day++) {
      if (aliases[day].contains(token)) return day;
    }
    return null;
  }

  static int? tryClock(String value) {
    final match =
        RegExp(r'^(\d{1,2}):(\d{2})(?::00)?$').firstMatch(value.trim());
    if (match == null) return null;
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    if (hour > 23 || minute > 59) return null;
    return hour * 60 + minute;
  }

  static int clock(String value) {
    final parsed = tryClock(value);
    if (parsed == null) {
      throw FormatException('Invalid clock time "$value". Use HH:mm.');
    }
    return parsed;
  }

  /// Parses a timetable grid into a non-persisted review draft, preserving
  /// valid rows while collecting all recoverable time validation errors at once.
  /// Structural errors (missing weekday headings, unsupported columns, invalid
  /// weekdays, conflicting rooms, empty file) still throw [FormatException].
  static TimetableImportDraft draftFromGrid(
    List<List<String>> grid, {
    String? scheduleName,
  }) {
    if (grid.isEmpty) throw const FormatException('No timetable table found.');
    final header = grid.indexWhere((row) =>
        row.any((c) => weekday(c) != null) ||
        row.any((c) => c.trim().toLowerCase() == 'day'));
    if (header < 0) {
      throw const FormatException(
          'Missing Monday–Friday headings or Day column.');
    }
    final names = grid[header]
        .map((c) => c.trim().toLowerCase().replaceAll(RegExp(r'\s*/\s*'), '/'))
        .toList();
    final dayColumn = names.indexOf('day');
    final entries = <TimetableDraftLesson>[];
    if (dayColumn >= 0) {
      final start = names.indexOf('start');
      final end = names.indexOf('end');
      final title = names.indexOf('class');
      final id = names.indexOf('class id');
      final room = names.indexOf('room');
      final periodCol = names.indexOf('period');
      if (start < 0 || end < 0 || title < 0) {
        throw const FormatException(
            'Use Day, Start, End and Class columns. Class ID is optional.');
      }
      for (var r = header + 1; r < grid.length; r++) {
        final row = grid[r];
        String cell(int c) => c >= 0 && c < row.length ? row[c].trim() : '';
        if (row.every((c) => c.trim().isEmpty)) continue;
        final day = weekday(cell(dayColumn));
        if (day == null) {
          throw FormatException('Row ${r + 1}: invalid or missing weekday.');
        }
        final label = cell(title);
        if (label.isEmpty) {
          throw const FormatException(
              'Every lesson needs a class label, weekday and valid start/end times.');
        }
        final rawStart = cell(start);
        final rawEnd = cell(end);
        final periodText = periodCol >= 0 ? cell(periodCol) : '';
        final original = rawStart.isEmpty && rawEnd.isEmpty
            ? ''
            : '$rawStart – $rawEnd'.trim();
        entries.add(TimetableDraftLesson(
          entryId: 'row-${r + 1}-d$day',
          title: label,
          dayOfWeek: day,
          periodLabel: periodText.isEmpty ? 'Row ${r + 1}' : periodText,
          room: cell(room).isEmpty ? null : cell(room),
          classId: cell(id).isEmpty ? null : cell(id),
          originalTime: original,
          startText: rawStart,
          endText: rawEnd,
          scheduleName: scheduleName,
        ));
      }
    } else {
      final days = <int, int>{};
      for (var c = 0; c < names.length; c++) {
        final day = weekday(names[c]);
        if (day != null) days[c] = day;
      }
      if (days.values.toSet().length != 5 || days.length != 5) {
        throw const FormatException(
            'Provide each weekday Monday–Friday exactly once.');
      }
      // Horizontal merged weekday headings may leave blank subcolumns.
      int? currentDay;
      for (var c = 0; c < names.length; c++) {
        if (days.containsKey(c)) currentDay = days[c];
        if (names[c].isEmpty && currentDay != null) days[c] = currentDay;
      }
      for (var c = 0; c < names.length; c++) {
        if (!days.containsKey(c) &&
            !const [
              '',
              'index',
              'period',
              'time',
              'period/time',
              'start',
              'end',
              '節次',
              '時間'
            ].contains(names[c])) {
          throw FormatException(
              'Unsupported timetable column "${grid[header][c]}". Use Monday–Friday with Period/Time or Start/End.');
        }
      }
      final range = RegExp(
          r'(\d{1,2}:\d{2}(?::\d{2})?)\s*[-~–—]\s*(\d{1,2}:\d{2}(?::\d{2})?)');
      final periodColumn = names.indexOf('period');
      final timeColumn = names.indexOf('time');
      final indexColumn = names.indexOf('index');
      final zhPeriodColumn = names.indexOf('節次');
      final idCol = periodColumn >= 0
          ? periodColumn
          : (indexColumn >= 0 ? indexColumn : zhPeriodColumn);

      List<String>? pending;
      int? schoolPeriodRow;
      List<String>? pendingRooms;
      String? pendingStartText;
      String? pendingEndText;
      String? pendingOriginalTime;
      String? pendingPeriodLabel;
      String? pendingGroupId;

      void appendPending() {
        final current = pending;
        if (current == null) return;
        final roomValues = pendingRooms!;
        for (var day = 0; day < 5; day++) {
          final label = [
            for (final entry in days.entries)
              if (entry.value == day && current[entry.key].trim().isNotEmpty)
                current[entry.key].trim()
          ].join(' ');
          final rooms = <String>{
            for (final entry in days.entries)
              if (entry.value == day && roomValues[entry.key].isNotEmpty)
                roomValues[entry.key]
          };
          if (rooms.length > 1) {
            throw FormatException('${weekdays[day]}: conflicting room values.');
          }
          if (label.isEmpty && rooms.isNotEmpty) {
            throw FormatException(
                '${weekdays[day]}: room information has no class.');
          }
          if (label.isEmpty) continue;
          entries.add(TimetableDraftLesson(
            entryId: '${pendingGroupId!}-d$day',
            title: label,
            dayOfWeek: day,
            periodLabel: pendingPeriodLabel,
            periodGroupId: pendingGroupId,
            room: rooms.firstOrNull,
            originalTime: pendingOriginalTime ?? '',
            startText: pendingStartText ?? '',
            endText: pendingEndText ?? '',
            scheduleName: scheduleName,
          ));
        }
      }

      void startPendingRow(
        int r,
        List<String> row, {
        required String startText,
        required String endText,
        required String originalTime,
      }) {
        appendPending();
        pending = row;
        final rooms = List.filled(names.length, '');
        pendingRooms = rooms;
        pendingStartText = startText;
        pendingEndText = endText;
        pendingOriginalTime = originalTime;
        final rawPeriod = idCol >= 0 && row[idCol].isNotEmpty ? row[idCol] : null;
        final normalizedPeriod = rawPeriod?.replaceFirst(RegExp(r'\.0+$'), '');
        pendingPeriodLabel = normalizedPeriod ?? 'Row ${r + 1}';
        pendingGroupId = 'grid-r${r + 1}';
        schoolPeriodRow = periodColumn >= 0 &&
                timeColumn >= 0 &&
                RegExp(r'^\d+(?:\.0+)?$').hasMatch(row[periodColumn])
            ? r
            : null;
        if (schoolPeriodRow != null) {
          for (final column in days.keys) {
            final lines = row[column]
                .split(RegExp(r'\r?\n'))
                .map((line) => line.trim())
                .where((line) => line.isNotEmpty)
                .toList();
            if (lines.length == 2 || lines.length == 3) {
              rooms[column] = lines.last;
              row[column] = lines.take(lines.length - 1).join(' ');
            }
          }
        }
      }

      for (var r = header + 1; r < grid.length; r++) {
        if (grid[r].length > names.length &&
            grid[r].skip(names.length).any((c) => c.trim().isNotEmpty)) {
          throw FormatException(
              'Row ${r + 1}: extra cells have no weekday heading.');
        }
        final row = List<String>.generate(
            names.length, (c) => c < grid[r].length ? grid[r][c].trim() : '');
        final metadata = [
          for (var c = 0; c < row.length; c++)
            if (!days.containsKey(c) &&
                (!const ['index', 'period', '節次'].contains(names[c]) ||
                    RegExp(r'^(subject|class|group|room|科目|班級|組別|教室)$',
                            caseSensitive: false)
                        .hasMatch(row[c])))
              row[c]
        ].join(' ').trim();
        final clocks = RegExp(r'\d{1,2}:\d{2}(?::\d{2})?')
            .allMatches(metadata)
            .map((m) => m[0]!)
            .toList();
        final match = range.firstMatch(metadata);
        final hasExplicitRange =
            (match != null || clocks.length == 2) && clocks.length <= 2;
        final hasLabels = days.keys.any((c) => row[c].isNotEmpty);
        final isBreak =
            RegExp(r'\b(lunch|break)\b|午餐|午休', caseSensitive: false)
                .hasMatch(row.join(' '));
        if (isBreak) {
          appendPending();
          pending = null;
          continue;
        }
        if (clocks.length > 2) {
          if (hasLabels) {
            startPendingRow(
              r,
              row,
              startText: '',
              endText: '',
              originalTime: metadata,
            );
            continue;
          }
          throw FormatException(
              'Row ${r + 1}: multiple time ranges are ambiguous.');
        }
        if (hasExplicitRange) {
          startPendingRow(
            r,
            row,
            startText: match?[1] ?? clocks[0],
            endText: match?[2] ?? clocks[1],
            originalTime: metadata,
          );
        } else if (clocks.length == 1) {
          // Single time without an end time — collect as recoverable missingTime.
          startPendingRow(
            r,
            row,
            startText: clocks.single,
            endText: '',
            originalTime: metadata,
          );
        } else if (hasLabels) {
          final hasIdentifier = List.generate(names.length, (i) => i).any((c) =>
              const ['index', 'period', '節次'].contains(names[c]) &&
              row[c].isNotEmpty);
          final continuation = (!hasIdentifier && metadata.isEmpty) ||
              RegExp(r'^(subject|class|group|room|科目|班級|組別|教室)$',
                      caseSensitive: false)
                  .hasMatch(metadata);
          if (pending == null || !continuation) {
            // Recoverable missing or unparseable time on a teaching period row.
            startPendingRow(
              r,
              row,
              startText: '',
              endText: '',
              originalTime: metadata,
            );
            continue;
          }
          // School multi-row periods put subject/group/room on separate rows.
          // Only untimed continuation rows join labels, never timed periods.
          final roomRow = RegExp(r'^(room|教室)$', caseSensitive: false)
              .hasMatch(metadata);
          // The school's Excel template uses three rows per numbered period:
          // subject, class group, then room. Only use this positional form when
          // the intervening row has a group for every populated room cell.
          final periodRow = schoolPeriodRow;
          final schoolRoomRow = periodRow != null &&
              r == periodRow + 2 &&
              metadata.isEmpty &&
              days.keys.where((c) => row[c].isNotEmpty).every((c) =>
                  c < grid[r - 1].length && grid[r - 1][c].trim().isNotEmpty);
          final roomValues = pendingRooms!;
          final currentPending = pending!;
          for (final c in days.keys) {
            if (row[c].isEmpty) continue;
            if (roomRow || schoolRoomRow) {
              if (roomValues[c].isNotEmpty && roomValues[c] != row[c]) {
                throw FormatException('Row ${r + 1}: conflicting room values.');
              }
              roomValues[c] = row[c];
            } else {
              currentPending[c] = '${currentPending[c]} ${row[c]}'.trim();
            }
          }
        }
      }
      appendPending();
    }
    if (entries.isEmpty) {
      throw const FormatException('No teaching periods found.');
    }
    return TimetableImportDraft.validated(
      entries,
      scheduleName: scheduleName,
    );
  }

  /// Collects all recoverable time issues across a draft without auto-shifting
  /// or mutating any lesson times. Adjacent periods (end == next start) and
  /// distinct schedules (different teachers/tabs) are treated as valid.
  static List<TimetableTimeIssue> validateDraftEntries(
      List<TimetableDraftLesson> entries) {
    final issues = <TimetableTimeIssue>[];
    final validEntries =
        <({TimetableDraftLesson entry, int start, int end})>[];

    String locationFor(TimetableDraftLesson entry) {
      final period = entry.periodLabel;
      final prefix = period == null || period.isEmpty
          ? 'Timetable entry'
          : (RegExp(r'^\d+$').hasMatch(period) ? 'Period $period' : period);
      return '$prefix (${weekdays[entry.dayOfWeek]}, ${entry.title})';
    }

    for (final entry in entries) {
      final rawStart = entry.startText.trim();
      final rawEnd = entry.endText.trim();
      final originalSuffix = entry.originalTime.isEmpty
          ? ''
          : ' Original workbook time: "${entry.originalTime}".';

      if (rawStart.isEmpty || rawEnd.isEmpty) {
        final detail = rawStart.isEmpty && rawEnd.isEmpty
            ? 'Missing start and end times.'
            : (rawStart.isEmpty ? 'Missing start time.' : 'Missing end time.');
        issues.add(TimetableTimeIssue(
          entryId: entry.entryId,
          kind: TimetableTimeIssueKind.missingTime,
          dayOfWeek: entry.dayOfWeek,
          periodLabel: entry.periodLabel,
          title: entry.title,
          originalTime: entry.originalTime,
          message:
              '${locationFor(entry)}: $detail Enter both start and end times in 24-hour HH:mm.$originalSuffix',
        ));
        continue;
      }

      final start = tryClock(rawStart);
      final end = tryClock(rawEnd);
      if (start == null || end == null) {
        final badValues = [
          if (start == null) '"$rawStart"',
          if (end == null) '"$rawEnd"',
        ].join(' and ');
        issues.add(TimetableTimeIssue(
          entryId: entry.entryId,
          kind: TimetableTimeIssueKind.invalidTime,
          dayOfWeek: entry.dayOfWeek,
          periodLabel: entry.periodLabel,
          title: entry.title,
          originalTime: entry.originalTime,
          message:
              '${locationFor(entry)}: Invalid clock time $badValues. Use 24-hour HH:mm between 00:00 and 23:59.$originalSuffix',
        ));
        continue;
      }

      if (end <= start) {
        issues.add(TimetableTimeIssue(
          entryId: entry.entryId,
          kind: TimetableTimeIssueKind.endBeforeOrAtStart,
          dayOfWeek: entry.dayOfWeek,
          periodLabel: entry.periodLabel,
          title: entry.title,
          originalTime: entry.originalTime,
          message:
              '${locationFor(entry)}: End time (${formatClock(end)}) must be after start time (${formatClock(start)}).$originalSuffix',
        ));
        continue;
      }

      validEntries.add((entry: entry, start: start, end: end));
    }

    // Group by (scheduleName, dayOfWeek) so parallel classes on different
    // teacher schedules never trigger false overlap errors.
    final byScheduleAndDay = <String,
        List<({TimetableDraftLesson entry, int start, int end})>>{};
    for (final item in validEntries) {
      final key = '${item.entry.scheduleName ?? ''}::${item.entry.dayOfWeek}';
      byScheduleAndDay.putIfAbsent(key, () => []).add(item);
    }

    for (final group in byScheduleAndDay.values) {
      group.sort((a, b) =>
          a.start != b.start ? a.start.compareTo(b.start) : a.end.compareTo(b.end));
      for (var i = 0; i < group.length; i++) {
        for (var j = i + 1; j < group.length; j++) {
          final a = group[i];
          final b = group[j];
          // Legitimate adjacent periods (a.end == b.start) do NOT overlap.
          if (b.start >= a.end) break;

          final aPeriod = a.entry.periodLabel;
          final bPeriod = b.entry.periodLabel;
          final aPeriodDesc = aPeriod == null || aPeriod.isEmpty
              ? a.entry.title
              : (RegExp(r'^\d+$').hasMatch(aPeriod)
                  ? 'Period $aPeriod (${a.entry.title})'
                  : '$aPeriod (${a.entry.title})');
          final bPeriodDesc = bPeriod == null || bPeriod.isEmpty
              ? b.entry.title
              : (RegExp(r'^\d+$').hasMatch(bPeriod)
                  ? 'Period $bPeriod (${b.entry.title})'
                  : '$bPeriod (${b.entry.title})');
          final aRange = '${formatClock(a.start)}–${formatClock(a.end)}';
          final bRange = '${formatClock(b.start)}–${formatClock(b.end)}';

          issues.add(TimetableTimeIssue(
            entryId: a.entry.entryId,
            kind: TimetableTimeIssueKind.overlap,
            dayOfWeek: a.entry.dayOfWeek,
            periodLabel: a.entry.periodLabel,
            title: a.entry.title,
            originalTime: a.entry.originalTime,
            conflictingEntryId: b.entry.entryId,
            conflictingPeriodLabel: b.entry.periodLabel,
            conflictingTitle: b.entry.title,
            conflictingRange: bRange,
            message:
                '${locationFor(a.entry)} ($aRange) overlaps with $bPeriodDesc ($bRange) on ${weekdays[a.entry.dayOfWeek]}.',
          ));
          issues.add(TimetableTimeIssue(
            entryId: b.entry.entryId,
            kind: TimetableTimeIssueKind.overlap,
            dayOfWeek: b.entry.dayOfWeek,
            periodLabel: b.entry.periodLabel,
            title: b.entry.title,
            originalTime: b.entry.originalTime,
            conflictingEntryId: a.entry.entryId,
            conflictingPeriodLabel: a.entry.periodLabel,
            conflictingTitle: a.entry.title,
            conflictingRange: aRange,
            message:
                '${locationFor(b.entry)} ($bRange) overlaps with $aPeriodDesc ($aRange) on ${weekdays[b.entry.dayOfWeek]}.',
          ));
        }
      }
    }

    return issues;
  }

  static TimetableImportPlan fromGrid(List<List<String>> grid) =>
      draftFromGrid(grid).toPlan();

  static void validate(List<TimeSlotClass> lessons) {
    if (lessons.isEmpty) {
      throw const FormatException('No teaching periods found.');
    }
    final sorted = [...lessons]..sort((a, b) => a.dayOfWeek != b.dayOfWeek
        ? a.dayOfWeek.compareTo(b.dayOfWeek)
        : a.startMinutes.compareTo(b.startMinutes));
    TimeSlotClass? previous;
    for (final lesson in sorted) {
      if (lesson.title.trim().isEmpty ||
          lesson.dayOfWeek < 0 ||
          lesson.dayOfWeek > 4 ||
          lesson.startMinutes < 0 ||
          lesson.endMinutes >= 1440 ||
          lesson.endMinutes <= lesson.startMinutes) {
        throw const FormatException(
            'Every lesson needs a class label, weekday and valid start/end times.');
      }
      if (previous != null &&
          previous.dayOfWeek == lesson.dayOfWeek &&
          lesson.startMinutes < previous.endMinutes) {
        throw FormatException(
            '${weekdays[lesson.dayOfWeek]}: duplicate or overlapping periods for "${previous.title}" and "${lesson.title}".');
      }
      previous = lesson;
    }
  }

  static String normalized(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u3400-\u9fff]'), '');

  static String matchKey(TimeSlotClass lesson) =>
      lesson.classId == null ? lesson.title : 'id:${lesson.classId}';

  static String draftMatchKey(TimetableDraftLesson lesson) =>
      lesson.classId == null ? lesson.title : 'id:${lesson.classId}';

  static List<school.Class> candidates(
      TimeSlotClass lesson, List<school.Class> classes) =>
      candidatesFor(
        title: lesson.title,
        classId: lesson.classId,
        classes: classes,
      );

  static List<school.Class> candidatesFor({
    required String title,
    String? classId,
    required List<school.Class> classes,
  }) {
    if (classId != null) {
      return classes.where((c) => c.classId == classId).toList();
    }
    final label = normalized(title);
    return classes
        .where((c) => [
              c.className,
              '${c.subject} ${c.className}',
              '${c.className} ${c.subject}',
              '${c.subject} ${c.className} ${c.groupNumber ?? ''}'
            ].any((alias) => normalized(alias) == label))
        .toList();
  }

  List<TimeSlotClass> confirmMatches(
      Map<String, String> choices, List<school.Class> classes, String userId) {
    final owned =
        classes.where((c) => c.teacherId == userId && !c.isArchived).toList();
    return lessons.map((lesson) {
      final id = choices[matchKey(lesson)];
      if (id == null ||
          !owned.any((c) => c.classId == id) ||
          (lesson.classId != null && lesson.classId != id)) {
        throw FormatException(
            'Confirm an existing class for "${lesson.title}".');
      }
      return TimeSlotClass(
          title: lesson.title,
          dayOfWeek: lesson.dayOfWeek,
          startMinutes: lesson.startMinutes,
          endMinutes: lesson.endMinutes,
          room: lesson.room,
          classId: id);
    }).toList();
  }
}
