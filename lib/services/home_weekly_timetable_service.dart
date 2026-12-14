import 'dart:convert';
import 'package:uuid/uuid.dart';
import 'package:gradeflow/models/class.dart' as school;
import 'package:gradeflow/services/timetable_import_plan.dart';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart';

import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/repositories/user_timetable_cloud_store.dart';
import 'package:gradeflow/services/dashboard_preferences_service.dart';
import 'package:gradeflow/services/file_import_service.dart';

/// One local timetable format shared with the existing teacher dashboard.
/// Only teacher-scoped preferences are read or changed; never student records.
class HomeWeeklyTimetable {
  final String name;
  final List<TimeSlotClass> classes;
  const HomeWeeklyTimetable({required this.name, required this.classes});
}

class HomeTeachingMoment {
  final String title;
  final DateTime startAt;
  final DateTime endAt;
  final int periodCount;
  final String? classId;

  const HomeTeachingMoment({
    required this.title,
    required this.startAt,
    required this.endAt,
    this.periodCount = 1,
    this.classId,
  });
}

class HomeTeachingSequence {
  final HomeTeachingMoment? current;
  final HomeTeachingMoment? next;
  final HomeTeachingMoment? following;

  const HomeTeachingSequence({this.current, this.next, this.following});

  factory HomeTeachingSequence.fromSchedule(
    List<TimeSlotClass> classes,
    DateTime now, {
    bool combineConsecutivePeriods = true,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: now.weekday - 1));
    final moments = <HomeTeachingMoment>[];
    for (final entry in classes) {
      if (entry.dayOfWeek < 0 ||
          entry.dayOfWeek > 6 ||
          entry.endMinutes <= entry.startMinutes) {
        continue;
      }
      for (final week in const [0, 7]) {
        final date = monday.add(Duration(days: week + entry.dayOfWeek));
        final dayStart = DateTime(date.year, date.month, date.day);
        moments.add(HomeTeachingMoment(
          title: entry.title,
          classId: entry.classId,
          startAt: dayStart.add(Duration(minutes: entry.startMinutes)),
          endAt: dayStart.add(Duration(minutes: entry.endMinutes)),
        ));
      }
    }
    moments.sort((a, b) => a.startAt.compareTo(b.startAt));

    // Merge presentation only. The saved timetable still contains its original
    // individual class periods, so imports and period counts remain intact.
    // A short supervised break (up to 15 minutes) between two periods counts
    // as one session if the class label is exactly the same after trimming.
    final sessions = <HomeTeachingMoment>[];
    for (final moment in moments) {
      if (combineConsecutivePeriods && sessions.isNotEmpty) {
        final previous = sessions.last;
        final gap = moment.startAt.difference(previous.endAt);
        final sameDay = previous.startAt.year == moment.startAt.year &&
            previous.startAt.month == moment.startAt.month &&
            previous.startAt.day == moment.startAt.day;
        final sameClass = previous.title.trim().toLowerCase() ==
            moment.title.trim().toLowerCase();
        if (sameDay &&
            sameClass &&
            previous.classId == moment.classId &&
            !gap.isNegative &&
            gap <= const Duration(minutes: 15)) {
          sessions[sessions.length - 1] = HomeTeachingMoment(
            title: previous.title,
            classId: previous.classId,
            startAt: previous.startAt,
            endAt: moment.endAt,
            periodCount: previous.periodCount + moment.periodCount,
          );
          continue;
        }
      }
      sessions.add(moment);
    }

    HomeTeachingMoment? current;
    final upcoming = <HomeTeachingMoment>[];
    for (final moment in sessions) {
      if (!now.isBefore(moment.startAt) && now.isBefore(moment.endAt)) {
        current ??= moment;
      } else if (!moment.startAt.isBefore(now)) {
        upcoming.add(moment);
      }
    }
    return HomeTeachingSequence(
      current: current,
      next: upcoming.isNotEmpty ? upcoming[0] : null,
      following: upcoming.length > 1 ? upcoming[1] : null,
    );
  }
}

class HomeWeeklyTimetableService {
  static const _timetablesKey = 'dashboard_timetables_v1';
  static Future<void> _writeTail = Future<void>.value();
  static int _outstandingWrites = 0;

  // Follow LocalRepository's queue contract, including immediate idle starts.
  static Future<T> _queue<T>(Future<T> Function() operation) {
    final wasIdle = _outstandingWrites == 0;
    _outstandingWrites++;
    final result = wasIdle
        ? Future<T>.sync(operation)
        : _writeTail.then((_) => operation());
    _writeTail =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result.whenComplete(() {
      _outstandingWrites--;
    });
  }

  static const _selectedKey = 'dashboard_selected_timetable_v1';
  const HomeWeeklyTimetableService({
    DashboardPreferencesService? preferences,
    UserTimetableCloudStore? cloudStore,
  })  : _preferences = preferences,
        _cloudStore = cloudStore;
  final DashboardPreferencesService? _preferences;
  final UserTimetableCloudStore? _cloudStore;

  DashboardPreferencesService get _prefs =>
      _preferences ?? const DashboardPreferencesService();

  UserTimetableCloudStore get _cloud =>
      _cloudStore ?? const FirestoreUserTimetableCloudStore();

  /// Single selection resolver shared by Home, Planner and version changes.
  /// Embedded selected flag is authoritative; the separate legacy key is
  /// read-only fallback. A missing selection uses the newest saved version.
  Future<({List<Map<String, dynamic>> versions, String? selectedId})>
      loadVersionState(String userId) async {
    final versions = await loadVersions(userId);
    final legacyId = await _prefs.readScopedString(
      scopedKey: _prefs.scopedKey(baseKey: _selectedKey, userId: userId),
    );
    final valid = versions.where((item) =>
        item['id'] is String && (item['id'] as String).trim().isNotEmpty &&
        item['name'] is String && (item['name'] as String).trim().isNotEmpty).toList();
    final chosen = valid.where((item) => item['selected'] == true).firstOrNull ??
        valid.where((item) => item['id'] == legacyId).firstOrNull ??
        valid.lastOrNull;
    return (versions: valid, selectedId: chosen?['id'] as String?);
  }

  Future<HomeWeeklyTimetable?> loadSelected(String userId) async {
    final state = await loadVersionState(userId);
    final chosen = state.versions.where((item) =>
        item['id'] == state.selectedId).firstOrNull;
    if (chosen == null) return null;
    final rawLessons = chosen['lessons'];
    final List<TimeSlotClass> classes;
    if (rawLessons is List && rawLessons.isNotEmpty) {
      classes = rawLessons
          .map((v) => lessonFromJson(Map<String, dynamic>.from(v as Map)))
          .toList();
    } else {
      final rawGrid = chosen['grid'];
      if (rawGrid is! List) return null;
      final grid = rawGrid.map((r) {
        if (r is! List) return <String>[];
        return r.map((value) => value?.toString() ?? '').toList();
      }).toList();
      classes = parseGridToTimeSlots(grid);
    }
    if (classes.isEmpty) return null;
    return HomeWeeklyTimetable(
      name: chosen['name']?.toString() ?? 'Timetable',
      classes: classes,
    );
  }

  static List<String> timetableSheetNames(String filename, Uint8List bytes) {
    if (!filename.toLowerCase().endsWith('.xlsx') ||
        bytes.isEmpty ||
        bytes.length > 2 * 1024 * 1024) {
      return const [];
    }
    try {
      return Excel.decodeBytes(bytes).tables.entries.where((entry) {
        return entry.value.rows.any((row) {
          final cells =
              row.map((cell) => cell?.value?.toString().trim() ?? '').toList();
          if (cells
                  .where((c) => TimetableImportPlan.weekday(c) != null)
                  .length ==
              5) {
            return true;
          }
          final lowered = cells.map((c) => c.toLowerCase()).toSet();
          return lowered.contains('day') &&
              lowered.contains('start') &&
              lowered.contains('end') &&
              lowered.contains('class');
        });
      }).map((entry) => entry.key).toList();
    } on Exception {
      return const [];
    }
  }

  static List<List<String>> _extractGrid({
    required String filename,
    required Uint8List bytes,
    String? sheetName,
  }) {
    if (bytes.isEmpty || bytes.lengthInBytes > 2 * 1024 * 1024) {
      throw const FormatException(
          'Choose a non-empty timetable smaller than 2 MB.');
    }
    final extension = filename.split('.').last.toLowerCase();
    final fileService = FileImportService();
    if (extension == 'docx') {
      return fileService.cleanTimetableGrid(
        fileService.extractDocxBestTableGrid(bytes),
      );
    } else if (extension == 'csv') {
      // The legacy generic CSV decoder can keep LF-only files in one row.
      // Parse CSV here with explicit LF boundaries (including CRLF exports).
      final text = utf8
          .decode(bytes)
          .replaceAll('\uFEFF', '')
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n');
      final rows = const CsvToListConverter(
        eol: '\n',
        shouldParseNumbers: false,
      ).convert(text);
      return fileService.cleanTimetableGrid(
        rows
            .map((row) => row.map((c) => c?.toString().trim() ?? '').toList())
            .toList(),
      );
    } else if (extension == 'xlsx') {
      if (sheetName == null) {
        return fileService.cleanTimetableGrid(fileService.rowsFromAnyBytes(bytes));
      } else {
        final sheet = Excel.decodeBytes(bytes).tables[sheetName];
        if (sheet == null) {
          throw FormatException('Missing worksheet "$sheetName".');
        }
        return fileService.cleanTimetableGrid([
          for (final row in sheet.rows)
            [for (final cell in row) cell?.value?.toString() ?? ''],
        ]);
      }
    } else {
      throw const FormatException('Use an Excel, CSV or Word timetable.');
    }
  }

  /// Parses a weekly timetable into a non-persisted review draft without
  /// storing anything. Recoverable time errors are collected on [draft.issues]
  /// so the review UI can highlight and edit them before confirmation.
  static ({List<List<String>> grid, TimetableImportDraft draft})
      inspectDraftBytes({
    required String filename,
    required Uint8List bytes,
    String? sheetName,
  }) {
    final grid = _extractGrid(
      filename: filename,
      bytes: bytes,
      sheetName: sheetName,
    );
    final draft = TimetableImportPlan.draftFromGrid(
      grid,
      scheduleName: sheetName,
    );
    return (grid: grid, draft: draft);
  }

  /// Validate a weekly schedule without storing anything. Use this result
  /// to show a confirmation preview before choosing to save the import.
  static ({List<List<String>> grid, List<TimeSlotClass> classes}) inspectBytes({
    required String filename,
    required Uint8List bytes,
    String? sheetName,
  }) {
    final grid = _extractGrid(
      filename: filename,
      bytes: bytes,
      sheetName: sheetName,
    );
    final classes = parseGridToTimeSlots(grid);
    if (classes.isEmpty) {
      throw const FormatException(
        'Could not find weekday headings and class times. '
        'Use a table with Monday–Friday columns and clock times.',
      );
    }

    return (grid: grid, classes: classes);
  }

  static TimeSlotClass lessonFromJson(Map<String, dynamic> item) =>
      TimeSlotClass(
          title: item['title'] as String,
          dayOfWeek: item['day'] as int,
          startMinutes: item['start'] as int,
          endMinutes: item['end'] as int,
          classId: item['classId'] as String?,
          room: item['room'] as String?);

  static Map<String, dynamic> lessonToJson(TimeSlotClass lesson) => {
        'title': lesson.title,
        'day': lesson.dayOfWeek,
        'start': lesson.startMinutes,
        'end': lesson.endMinutes,
        'classId': lesson.classId,
        'room': lesson.room,
      };

  Future<HomeWeeklyTimetable> importForTeacher({
    required String userId,
    required String filename,
    required Uint8List bytes,
    String? sheetName,
    Map<String, String> classMatches = const {},
    List<school.Class> availableClasses = const [],
    List<TimeSlotClass>? validatedLessons,
  }) =>
      _queue(() async {
        if (userId.trim().isEmpty || userId == 'local') {
          throw StateError('Sign in before saving a timetable.');
        }
        final List<List<String>> grid;
        final List<TimeSlotClass> rawLessons;
        if (validatedLessons != null) {
          grid = _extractGrid(
            filename: filename,
            bytes: bytes,
            sheetName: sheetName,
          );
          TimetableImportPlan.validate(validatedLessons);
          rawLessons = validatedLessons;
        } else {
          final parsed = inspectBytes(
            filename: filename,
            bytes: bytes,
            sheetName: sheetName,
          );
          grid = parsed.grid;
          rawLessons = parsed.classes;
        }
        final lessons = TimetableImportPlan(rawLessons)
            .confirmMatches(classMatches, availableClasses, userId);
        final previous = await loadVersions(userId);
        final id = const Uuid().v4();
        final item = <String, dynamic>{
          'id': id,
          'name': filename,
          'base64': base64Encode(bytes),
          'mimeType': filename.split('.').last.toLowerCase(),
          'uploadedAt': DateTime.now().toIso8601String(),
          'grid': grid,
          'lessons': lessons.map(lessonToJson).toList(),
        };
        await saveVersions(userId, [...previous, item], id);
        return HomeWeeklyTimetable(name: filename, classes: lessons);
      });

  Future<void> changeVersion(String userId,
          {required String versionId, bool delete = false}) =>
      _queue(() async {
        final state = await loadVersionState(userId);
        final versions = await loadVersions(userId);
        if (!versions.any((v) => v['id'] == versionId))
          throw const FormatException(
              'Version no longer exists. Reload Planner.');
        final previousId = state.selectedId;
        final remaining =
            versions.where((v) => !delete || v['id'] != versionId).toList();
        final nextId = !delete
            ? versionId
            : previousId == versionId
                ? (remaining.isEmpty ? null : remaining.last['id'] as String)
                : previousId;
        await saveVersions(userId, remaining, nextId);
      });

  Future<List<Map<String, dynamic>>> loadVersions(String userId) async {
    if (userId.trim().isEmpty || userId == 'local')
      throw StateError('Sign in to manage timetables.');
    final scopedKey = _prefs.scopedKey(baseKey: _timetablesKey, userId: userId);
    final items = await _prefs.readScopedJsonList(scopedKey: scopedKey);
    final local = items.map((item) => Map<String, dynamic>.from(item as Map)).toList();

    final synced = await _cloud.load(userId);
    if (synced == null || synced.isEmpty) {
      // Seed cloud sync from an existing populated local timetable so other
      // devices receive it without requiring a manual re-import.
      if (local.isNotEmpty) {
        final selectedId = local
            .where((v) => v['selected'] == true)
            .map((v) => v['id']?.toString())
            .firstOrNull ??
            local.last['id']?.toString();
        await _cloud.save(userId, local, selectedId);
      }
      return local;
    }

    if (local.isEmpty) {
      try {
        await _prefs.writeJsonList(key: scopedKey, items: synced);
      } catch (_) {
        // Return synced timetables even if local caching is unavailable.
      }
      return synced;
    }

    final syncedIds = {
      for (final item in synced)
        if (item['id'] != null) item['id'].toString(),
    };
    final localOnly = [
      for (final item in local)
        if (!syncedIds.contains(item['id']?.toString())) item,
    ];
    final hasSyncedSelection = synced.any((v) => v['selected'] == true);
    final merged = <Map<String, dynamic>>[
      ...synced,
      for (final item in localOnly)
        if (hasSyncedSelection) {...item, 'selected': false} else item,
    ];

    try {
      await _prefs.writeJsonList(key: scopedKey, items: merged);
    } catch (_) {
      // Return merged timetables even if local caching is unavailable.
    }

    if (localOnly.isNotEmpty) {
      final selectedId = merged
              .where((v) => v['selected'] == true)
              .map((v) => v['id']?.toString())
              .firstOrNull ??
          merged.last['id']?.toString();
      await _cloud.save(userId, merged, selectedId);
    }
    return merged;
  }

  /// Versions and selection share one checked write. A failed write leaves the
  /// previous selection and all its versions intact. Legacy keys remain readable.
  Future<void> saveVersions(String userId, List<Map<String, dynamic>> versions,
      String? selectedId) async {
    if (userId.trim().isEmpty || userId == 'local')
      throw StateError('Sign in to manage timetables.');
    if (selectedId != null && !versions.any((v) => v['id'] == selectedId)) {
      throw const FormatException(
          'That timetable version is no longer available.');
    }
    final selected = versions.where((v) => v['id'] == selectedId).firstOrNull;
    if (selected != null) {
      final rawLessons = selected['lessons'];
      if (rawLessons is List && rawLessons.isNotEmpty) {
        final lessons = rawLessons
            .map((v) => lessonFromJson(Map<String, dynamic>.from(v as Map)))
            .toList();
        TimetableImportPlan.validate(lessons);
      } else {
        final grid = (selected['grid'] as List)
            .map((r) => (r as List).map((c) => c.toString()).toList())
            .toList();
        TimetableImportPlan.fromGrid(grid);
      }
    }
    final stamped = [
      for (final item in versions)
        {...item, 'selected': item['id'] == selectedId}
    ];
    await _prefs.writeJsonList(
      key: _prefs.scopedKey(baseKey: _timetablesKey, userId: userId),
      items: stamped,
    );
    await _cloud.save(userId, stamped, selectedId);
  }

  /// Strict parsing never invents an end time or combines timed periods.
  static List<TimeSlotClass> parseGridToTimeSlots(List<List<String>> grid) =>
      TimetableImportPlan.fromGrid(grid).lessons;
}
