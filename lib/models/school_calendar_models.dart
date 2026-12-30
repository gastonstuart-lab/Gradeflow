import 'package:cloud_firestore/cloud_firestore.dart';

DateTime _parseCalTs(dynamic value, DateTime fallback) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value) ?? fallback;
  return fallback;
}

String formatCalIso(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// One shared school or department calendar event published by Administration.
class PublishedSchoolEvent {
  const PublishedSchoolEvent({
    required this.title,
    required this.startIso,
    required this.endIso,
    this.layer = 'school', // 'school' | 'department'
  });

  final String title;
  final String startIso;
  final String endIso;
  final String layer;

  DateTime? get startDate => DateTime.tryParse(startIso);
  DateTime? get endDate => DateTime.tryParse(endIso);

  bool occursOn(DateTime day) {
    final s = startDate;
    final e = endDate ?? s;
    if (s == null || e == null) return false;
    final target = DateTime(day.year, day.month, day.day);
    final sd = DateTime(s.year, s.month, s.day);
    final ed = DateTime(e.year, e.month, e.day);
    return !target.isBefore(sd) && !target.isAfter(ed);
  }

  Map<String, dynamic> toMap() => {
        'title': title,
        'startIso': startIso,
        'endIso': endIso,
        'layer': layer,
      };

  static PublishedSchoolEvent? tryFromDynamic(dynamic raw) {
    if (raw is! Map) return null;
    final title = (raw['title'] as String?)?.trim() ?? '';
    final startIso = (raw['startIso'] as String?)?.trim() ?? '';
    final endIso = (raw['endIso'] as String?)?.trim() ?? startIso;
    if (title.isEmpty || startIso.isEmpty) return null;
    return PublishedSchoolEvent(
      title: title,
      startIso: startIso,
      endIso: endIso.isEmpty ? startIso : endIso,
      layer: (raw['layer'] as String?)?.trim() ?? 'school',
    );
  }
}

/// School-wide semester calendar published by Administration from Google Drive
/// or `.xlsx`, consumed live by every teacher and office staff member.
class PublishedSchoolCalendar {
  const PublishedSchoolCalendar({
    required this.schoolKey,
    required this.sourceFileName,
    required this.publishedByName,
    required this.publishedAt,
    required this.events,
    this.sourceDriveFileId,
    this.sourceDriveMimeType,
  });

  final String schoolKey;
  final String sourceFileName;
  final String publishedByName;
  final DateTime publishedAt;
  final List<PublishedSchoolEvent> events;
  final String? sourceDriveFileId;
  final String? sourceDriveMimeType;

  List<PublishedSchoolEvent> eventsForDay(DateTime day) =>
      events.where((e) => e.occursOn(day)).toList(growable: false);

  List<PublishedSchoolEvent> eventsInWindow(DateTime start, int days) {
    final results = <PublishedSchoolEvent>[];
    for (final ev in events) {
      for (var d = 0; d < days; d++) {
        if (ev.occursOn(start.add(Duration(days: d)))) {
          results.add(ev);
          break;
        }
      }
    }
    return results;
  }

  Set<DateTime> eventDaysInMonth(int year, int month) {
    final days = <DateTime>{};
    for (final ev in events) {
      final s = ev.startDate;
      final e = ev.endDate ?? s;
      if (s == null || e == null) continue;
      var cur = DateTime(s.year, s.month, s.day);
      final end = DateTime(e.year, e.month, e.day);
      var guard = 0;
      while (!cur.isAfter(end) && guard < 180) {
        if (cur.year == year && cur.month == month) {
          days.add(cur);
        }
        cur = cur.add(const Duration(days: 1));
        guard++;
      }
    }
    return days;
  }

  Map<String, dynamic> toMap() => {
        'schoolKey': schoolKey,
        'sourceFileName': sourceFileName,
        'publishedByName': publishedByName,
        'publishedAt': Timestamp.fromDate(publishedAt),
        'events': events.map((e) => e.toMap()).toList(growable: false),
        if (sourceDriveFileId != null && sourceDriveFileId!.trim().isNotEmpty)
          'sourceDriveFileId': sourceDriveFileId!.trim(),
        if (sourceDriveMimeType != null && sourceDriveMimeType!.trim().isNotEmpty)
          'sourceDriveMimeType': sourceDriveMimeType!.trim(),
      };

  static PublishedSchoolCalendar? tryFromData(
    String expectedSchoolKey,
    Map<String, dynamic>? data,
  ) {
    if (data == null) return null;
    final schoolKey = (data['schoolKey'] as String?)?.trim() ?? '';
    if (schoolKey != expectedSchoolKey) return null;
    final events = <PublishedSchoolEvent>[];
    for (final item in (data['events'] as List? ?? const [])) {
      final parsed = PublishedSchoolEvent.tryFromDynamic(item);
      if (parsed != null) events.add(parsed);
    }
    return PublishedSchoolCalendar(
      schoolKey: schoolKey,
      sourceFileName: (data['sourceFileName'] as String?)?.trim() ?? '',
      publishedByName:
          (data['publishedByName'] as String?)?.trim() ?? 'Administration',
      publishedAt: _parseCalTs(data['publishedAt'], DateTime.now()),
      events: events,
      sourceDriveFileId: (data['sourceDriveFileId'] as String?)?.trim().isNotEmpty == true
          ? (data['sourceDriveFileId'] as String).trim()
          : null,
      sourceDriveMimeType: (data['sourceDriveMimeType'] as String?)?.trim().isNotEmpty == true
          ? (data['sourceDriveMimeType'] as String).trim()
          : null,
    );
  }
}
