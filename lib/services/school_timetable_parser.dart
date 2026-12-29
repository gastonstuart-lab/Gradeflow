import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:gradeflow/models/school_timetable_models.dart';

class ParsedMasterTimetableResult {
  const ParsedMasterTimetableResult({
    required this.semesterLabel,
    required this.teachers,
    required this.lessons,
    required this.warnings,
  });

  final String semesterLabel;
  final List<String> teachers;
  final List<SchoolTimetableLesson> lessons;
  final List<TimetableImportWarning> warnings;
}

/// Forgiving parser for school-wide multi-sheet `.xlsx` teacher timetables
/// (one tab per teacher, `Period | Time | Monday..Friday`).
///
/// Key resilience rule (per owner feedback):
/// - Never rejects or drops a period because of a time typo (e.g. a reversed or
///   malformed Period 8 time). Instead, matches by period number (`P1`–`P8`),
///   repairs the time using [kStandardPeriodTimes], and surfaces a clear
///   [TimetableImportWarning] to the Admin/uploader.
class SchoolTimetableParser {
  const SchoolTimetableParser._();

  static final RegExp _timePairRegex = RegExp(
    r'(\d{1,2})\s*[:：.]\s*(\d{2})\s*[~\-–—to]+\s*(\d{1,2})\s*[:：.]\s*(\d{2})',
    caseSensitive: false,
  );

  static ParsedMasterTimetableResult parseMasterXlsx(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    var semesterLabel = '';
    final teachers = <String>[];
    final lessons = <SchoolTimetableLesson>[];
    final warnings = <TimetableImportWarning>[];

    for (final entry in excel.tables.entries) {
      final sheetName = entry.key.trim();
      final sheet = entry.value;
      if (sheetName.isEmpty || sheet.rows.isEmpty) continue;

      // Scan top rows for semester title + weekday header row
      int headerRowIdx = -1;
      int periodCol = 0;
      int timeCol = 1;
      final dayCols = <int, int>{}; // dayOfWeek (0..4) -> column index

      final scanLimit = sheet.rows.length < 10 ? sheet.rows.length : 10;
      for (var r = 0; r < scanLimit; r++) {
        final row = sheet.rows[r];
        final foundDays = <int, int>{};
        int foundPeriod = -1;
        int foundTime = -1;
        for (var c = 0; c < row.length; c++) {
          final text = _cellText(row[c]);
          final lower = text.toLowerCase();
          if (semesterLabel.isEmpty &&
              (lower.contains('semester') || lower.contains('學期'))) {
            semesterLabel = text;
          }
          if (lower == 'period' || lower == '節次') foundPeriod = c;
          if (lower == 'time' || lower == '時間') foundTime = c;
          final dayIdx = _matchWeekday(lower);
          if (dayIdx != null) foundDays[dayIdx] = c;
        }
        if (foundDays.length >= 3) {
          headerRowIdx = r;
          if (foundPeriod >= 0) periodCol = foundPeriod;
          if (foundTime >= 0) timeCol = foundTime;
          dayCols.addAll(foundDays);
          break;
        }
      }

      if (headerRowIdx < 0) continue;
      teachers.add(sheetName);

      // Parse period rows below the header
      final maxRow = sheet.rows.length < headerRowIdx + 25
          ? sheet.rows.length
          : headerRowIdx + 25;
      for (var r = headerRowIdx + 1; r < maxRow; r++) {
        final row = sheet.rows[r];
        if (row.isEmpty) continue;
        final rawPeriod =
            periodCol < row.length ? _cellText(row[periodCol]) : '';
        if (rawPeriod.isEmpty) continue;
        if (rawPeriod.toLowerCase().contains('lunch') ||
            rawPeriod.contains('午休')) {
          continue;
        }
        final period = _normalizePeriod(rawPeriod);
        if (period == null) continue;

        final rawTime = timeCol < row.length ? _cellText(row[timeCol]) : '';
        final validatedTime = _validateOrRepairTime(
          sheetName: sheetName,
          period: period,
          rawTime: rawTime,
          warnings: warnings,
        );

        for (final dayEntry in dayCols.entries) {
          final dayIdx = dayEntry.key;
          final colIdx = dayEntry.value;
          if (colIdx >= row.length) continue;
          final rawCell = _cellText(row[colIdx]);
          if (rawCell.isEmpty) continue;

          final parsedCell = _parseLessonCell(rawCell);
          lessons.add(
            SchoolTimetableLesson(
              teacherName: sheetName,
              dayOfWeek: dayIdx,
              period: period,
              subject: parsedCell.subject,
              classLabel: parsedCell.classLabel,
              room: parsedCell.room,
              timeLabel: validatedTime,
            ),
          );
        }
      }
    }

    return ParsedMasterTimetableResult(
      semesterLabel: semesterLabel.isEmpty ? 'Current Semester' : semesterLabel,
      teachers: teachers,
      lessons: lessons,
      warnings: warnings,
    );
  }

  static String _cellText(Data? cell) {
    final v = cell?.value;
    if (v == null) return '';
    return v.toString().trim();
  }

  static int? _matchWeekday(String lower) {
    if (lower == 'mon' || lower == 'monday' || lower == '週一' || lower == '星期一') {
      return 0;
    }
    if (lower == 'tue' ||
        lower == 'tues' ||
        lower == 'tuesday' ||
        lower == '週二' ||
        lower == '星期二') {
      return 1;
    }
    if (lower == 'wed' || lower == 'wednesday' || lower == '週三' || lower == '星期三') {
      return 2;
    }
    if (lower == 'thu' ||
        lower == 'thur' ||
        lower == 'thurs' ||
        lower == 'thursday' ||
        lower == '週四' ||
        lower == '星期四') {
      return 3;
    }
    if (lower == 'fri' || lower == 'friday' || lower == '週五' || lower == '星期五') {
      return 4;
    }
    return null;
  }

  static String? _normalizePeriod(String raw) {
    final cleaned = raw.trim().toUpperCase();
    final match = RegExp(r'^P?\s*(\d+)(?:\.0+)?$').firstMatch(cleaned);
    if (match == null) return null;
    final numVal = int.tryParse(match.group(1)!);
    if (numVal == null || numVal < 1 || numVal > 10) return null;
    return 'P$numVal';
  }

  static String _validateOrRepairTime({
    required String sheetName,
    required String period,
    required String rawTime,
    required List<TimetableImportWarning> warnings,
  }) {
    final fallback = kStandardPeriodTimes[period] ?? rawTime;
    if (rawTime.isEmpty) return fallback;
    final m = _timePairRegex.firstMatch(rawTime);
    if (m == null) {
      warnings.add(
        TimetableImportWarning(
          sheetName: sheetName,
          period: period,
          message:
              'Tab "$sheetName" $period: time "$rawTime" could not be parsed; used standard $fallback.',
        ),
      );
      return fallback;
    }
    final sh = int.parse(m.group(1)!);
    final sm = int.parse(m.group(2)!);
    final eh = int.parse(m.group(3)!);
    final em = int.parse(m.group(4)!);
    final startMin = sh * 60 + sm;
    final endMin = eh * 60 + em;
    if (sh > 23 || sm > 59 || eh > 23 || em > 59 || endMin <= startMin) {
      warnings.add(
        TimetableImportWarning(
          sheetName: sheetName,
          period: period,
          message:
              'Tab "$sheetName" $period: time "$rawTime" looked reversed or invalid; repaired to $fallback.',
        ),
      );
      return fallback;
    }
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(sh)}:${pad(sm)}–${pad(eh)}:${pad(em)}';
  }

  static ({String subject, String classLabel, String room}) _parseLessonCell(
    String rawCell,
  ) {
    final lines = rawCell
        .split(RegExp(r'[\r\n|]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      return (subject: '', classLabel: '', room: '');
    }
    if (lines.length == 1) {
      return (subject: lines[0], classLabel: lines[0], room: '');
    }
    if (lines.length == 2) {
      return (subject: lines[0], classLabel: lines[0], room: lines[1]);
    }
    return (subject: lines[0], classLabel: lines[1], room: lines[2]);
  }
}
