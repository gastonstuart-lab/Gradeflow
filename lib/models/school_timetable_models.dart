import 'package:cloud_firestore/cloud_firestore.dart';

/// Standard school bell times used as a forgiving fallback whenever an
/// uploaded spreadsheet has a malformed or reversed period time string.
const Map<String, String> kStandardPeriodTimes = {
  'P1': '08:00–08:50',
  'P2': '09:00–09:50',
  'P3': '10:00–10:50',
  'P4': '11:00–11:50',
  'P5': '12:55–13:45',
  'P6': '13:55–14:45',
  'P7': '14:55–15:45',
  'P8': '15:55–16:40',
};

const List<String> kStandardPeriods = [
  'P1',
  'P2',
  'P3',
  'P4',
  'P5',
  'P6',
  'P7',
  'P8',
];

DateTime _parseTimetableTs(dynamic value, DateTime fallback) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value) ?? fallback;
  return fallback;
}

/// One recurring weekly lesson slot parsed from the school's master timetable.
class SchoolTimetableLesson {
  const SchoolTimetableLesson({
    required this.teacherName,
    required this.dayOfWeek, // 0 = Mon .. 4 = Fri
    required this.period, // P1 .. P8
    required this.subject,
    required this.classLabel,
    this.room = '',
    this.timeLabel = '',
  });

  final String teacherName;
  final int dayOfWeek;
  final String period;
  final String subject;
  final String classLabel;
  final String room;
  final String timeLabel;

  String get shortLabel {
    if (subject.isNotEmpty && classLabel.isNotEmpty) {
      return '$subject · $classLabel';
    }
    return subject.isNotEmpty ? subject : classLabel;
  }

  Map<String, dynamic> toMap() => {
        'teacherName': teacherName,
        'dayOfWeek': dayOfWeek,
        'period': period,
        'subject': subject,
        'classLabel': classLabel,
        if (room.isNotEmpty) 'room': room,
        if (timeLabel.isNotEmpty) 'timeLabel': timeLabel,
      };

  static SchoolTimetableLesson? tryFromDynamic(dynamic raw) {
    if (raw is! Map) return null;
    final teacher = (raw['teacherName'] as String?)?.trim() ?? '';
    final period = (raw['period'] as String?)?.trim() ?? '';
    final day = (raw['dayOfWeek'] as num?)?.toInt();
    if (teacher.isEmpty || period.isEmpty || day == null || day < 0 || day > 4) {
      return null;
    }
    return SchoolTimetableLesson(
      teacherName: teacher,
      dayOfWeek: day,
      period: period,
      subject: (raw['subject'] as String?)?.trim() ?? '',
      classLabel: (raw['classLabel'] as String?)?.trim() ?? '',
      room: (raw['room'] as String?)?.trim() ?? '',
      timeLabel: (raw['timeLabel'] as String?)?.trim() ?? '',
    );
  }
}

/// Non-blocking validation warning surfaced to the Admin/uploader when a
/// spreadsheet cell had a typo (e.g. reversed P8 time) that was auto-repaired.
class TimetableImportWarning {
  const TimetableImportWarning({
    required this.sheetName,
    required this.period,
    required this.message,
  });

  final String sheetName;
  final String period;
  final String message;

  Map<String, dynamic> toMap() => {
        'sheetName': sheetName,
        'period': period,
        'message': message,
      };

  static TimetableImportWarning? tryFromDynamic(dynamic raw) {
    if (raw is! Map) return null;
    final msg = (raw['message'] as String?)?.trim() ?? '';
    if (msg.isEmpty) return null;
    return TimetableImportWarning(
      sheetName: (raw['sheetName'] as String?)?.trim() ?? '',
      period: (raw['period'] as String?)?.trim() ?? '',
      message: msg,
    );
  }
}

enum CoverAvailabilityKind {
  recommendedFreeSubject,
  free,
  teaching,
  coverConflict,
  timetableUnlinked,
}

class CoverCandidateAvailability {
  const CoverCandidateAvailability({
    required this.kind,
    this.dailyLoad = 0,
    this.busyLabel = '',
  });

  final CoverAvailabilityKind kind;
  final int dailyLoad;
  final String busyLabel;

  bool get isSelectable =>
      kind != CoverAvailabilityKind.coverConflict &&
      kind != CoverAvailabilityKind.teaching;
}

/// School-wide master timetable published by Administration / Head Teachers
/// (from Google Drive or `.xlsx` upload) and consumed live by all teachers
/// and Academic Affairs.
class PublishedSchoolTimetable {
  const PublishedSchoolTimetable({
    required this.schoolKey,
    required this.semesterLabel,
    required this.sourceFileName,
    required this.publishedByName,
    required this.publishedAt,
    required this.teachers,
    required this.lessons,
    this.warnings = const [],
    this.sourceDriveFileId,
    this.sourceDriveMimeType,
  });

  final String schoolKey;
  final String semesterLabel;
  final String sourceFileName;
  final String publishedByName;
  final DateTime publishedAt;
  final List<String> teachers;
  final List<SchoolTimetableLesson> lessons;
  final List<TimetableImportWarning> warnings;
  final String? sourceDriveFileId;
  final String? sourceDriveMimeType;

  static String _norm(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u4e00-\u9fff]+'), ' ').trim();

  /// Matches a staff displayName (e.g. "Sam Wu" or "Stuart") against a sheet
  /// teacher name (e.g. "Sam" or "Sam Wu" or "Stuart").
  String? resolveTeacherName(String staffDisplayName) {
    final target = _norm(staffDisplayName);
    if (target.isEmpty) return null;
    for (final t in teachers) {
      if (_norm(t) == target) return t;
    }
    final first = target.split(' ').first;
    for (final t in teachers) {
      final nt = _norm(t);
      if (nt == first || nt.startsWith('$first ') || target.startsWith('$nt ')) {
        return t;
      }
    }
    return null;
  }

  /// Returns the lesson [teacherName] is teaching at `(dayOfWeek, period)`, or
  /// `null` if free.
  SchoolTimetableLesson? lessonForTeacher(
    String staffDisplayName, {
    required int dayOfWeek,
    required String period,
  }) {
    final resolved = resolveTeacherName(staffDisplayName);
    if (resolved == null) return null;
    for (final l in lessons) {
      if (l.teacherName == resolved &&
          l.dayOfWeek == dayOfWeek &&
          l.period == period) {
        return l;
      }
    }
    return null;
  }

  int dailyLoadForTeacher(String staffDisplayName, {required int dayOfWeek}) {
    final resolved = resolveTeacherName(staffDisplayName);
    if (resolved == null) return 0;
    return lessons
        .where((l) => l.teacherName == resolved && l.dayOfWeek == dayOfWeek)
        .length;
  }

  Set<String> subjectsForTeacher(String staffDisplayName) {
    final resolved = resolveTeacherName(staffDisplayName);
    if (resolved == null) return const {};
    return {
      for (final l in lessons)
        if (l.teacherName == resolved && l.subject.trim().isNotEmpty)
          l.subject.trim().toLowerCase(),
    };
  }

  List<String> uniqueClassesForDay(int dayOfWeek) {
    final seen = <String>{};
    final out = <String>[];
    for (final l in lessons) {
      if (l.dayOfWeek != dayOfWeek) continue;
      final label = l.classLabel.trim().isNotEmpty
          ? l.classLabel.trim()
          : l.subject.trim();
      if (label.isNotEmpty && seen.add(label)) out.add(label);
    }
    out.sort();
    return out;
  }

  SchoolTimetableLesson? lessonForClass(
    String classLabel, {
    required int dayOfWeek,
    required String period,
  }) {
    for (final l in lessons) {
      if (l.dayOfWeek != dayOfWeek || l.period != period) continue;
      final label = l.classLabel.trim().isNotEmpty
          ? l.classLabel.trim()
          : l.subject.trim();
      if (label == classLabel) return l;
    }
    return null;
  }

  Map<String, dynamic> toMap() => {
        'schoolKey': schoolKey,
        'semesterLabel': semesterLabel,
        'sourceFileName': sourceFileName,
        'publishedByName': publishedByName,
        'publishedAt': Timestamp.fromDate(publishedAt),
        'teachers': teachers,
        'lessons': lessons.map((l) => l.toMap()).toList(growable: false),
        'warnings': warnings.map((w) => w.toMap()).toList(growable: false),
        if (sourceDriveFileId != null && sourceDriveFileId!.trim().isNotEmpty)
          'sourceDriveFileId': sourceDriveFileId!.trim(),
        if (sourceDriveMimeType != null && sourceDriveMimeType!.trim().isNotEmpty)
          'sourceDriveMimeType': sourceDriveMimeType!.trim(),
      };

  static PublishedSchoolTimetable? tryFromData(
    String expectedSchoolKey,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;
    final schoolKey = (data['schoolKey'] as String?)?.trim() ?? '';
    if (schoolKey != expectedSchoolKey) return null;
    final teachers = (data['teachers'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final lessons = <SchoolTimetableLesson>[];
    for (final item in (data['lessons'] as List? ?? const [])) {
      final parsed = SchoolTimetableLesson.tryFromDynamic(item);
      if (parsed != null) lessons.add(parsed);
    }
    final warnings = <TimetableImportWarning>[];
    for (final item in (data['warnings'] as List? ?? const [])) {
      final parsed = TimetableImportWarning.tryFromDynamic(item);
      if (parsed != null) warnings.add(parsed);
    }
    return PublishedSchoolTimetable(
      schoolKey: schoolKey,
      semesterLabel: (data['semesterLabel'] as String?)?.trim() ?? '',
      sourceFileName: (data['sourceFileName'] as String?)?.trim() ?? '',
      publishedByName:
          (data['publishedByName'] as String?)?.trim() ?? 'Administration',
      publishedAt: _parseTimetableTs(data['publishedAt'], DateTime.now()),
      teachers: teachers,
      lessons: lessons,
      warnings: warnings,
      sourceDriveFileId: (data['sourceDriveFileId'] as String?)?.trim().isNotEmpty == true
          ? (data['sourceDriveFileId'] as String).trim()
          : null,
      sourceDriveMimeType: (data['sourceDriveMimeType'] as String?)?.trim().isNotEmpty == true
          ? (data['sourceDriveMimeType'] as String).trim()
          : null,
    );
  }
}
