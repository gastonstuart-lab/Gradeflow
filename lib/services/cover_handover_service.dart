import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/models/cover_handover.dart';
import 'package:gradeflow/services/dashboard_preferences_service.dart';

class CoverHandoverService {
  static const String _baseKey = 'instructos_cover_handovers_v1';

  const CoverHandoverService({
    DashboardPreferencesService preferences =
        const DashboardPreferencesService(),
  }) : _preferences = preferences;

  final DashboardPreferencesService _preferences;

  Future<Map<String, CoverHandover>> loadForUser(String userId) async {
    if (userId.trim().isEmpty) return {};
    final key = _preferences.scopedKey(baseKey: _baseKey, userId: userId);
    final raw = await _preferences.readScopedString(scopedKey: key);
    return CoverHandover.decodeMap(raw);
  }

  static String lessonSlotKeyForBlock(List<TimeSlotClass> block) {
    if (block.isEmpty) return 'classroom-session';
    final sorted = [...block]
      ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    return sorted
        .map((slot) => '${slot.startMinutes}-${slot.endMinutes}')
        .join('+');
  }

  static CoverHandover? findForBlock(
    Map<String, CoverHandover> handovers, {
    required String classId,
    required DateTime date,
    List<TimeSlotClass> block = const [],
  }) {
    final dateIso = coverDateIso(date);
    if (block.isNotEmpty) {
      final slotKey = lessonSlotKeyForBlock(block);
      final exact = handovers[coverHandoverKey(
        classId: classId,
        dateIso: dateIso,
        lessonSlotKey: slotKey,
      )];
      if (exact != null) return exact;

      // Legacy fallback for records saved before lessonSlotKey existed.
      final legacy = handovers[coverHandoverKey(
        classId: classId,
        dateIso: dateIso,
      )];
      if (legacy != null && legacy.lessonSlotKey.trim().isEmpty) {
        final blockPeriodIds = {
          for (final slot in block) '${slot.startMinutes}-${slot.endMinutes}',
        };
        if (legacy.periods.isEmpty ||
            legacy.periods.any((p) => blockPeriodIds.contains(p.periodId))) {
          return legacy;
        }
      }
      return null;
    }

    final classroomSession = handovers[coverHandoverKey(
      classId: classId,
      dateIso: dateIso,
      lessonSlotKey: 'classroom-session',
    )];
    if (classroomSession != null) return classroomSession;

    final legacy = handovers[coverHandoverKey(
      classId: classId,
      dateIso: dateIso,
    )];
    if (legacy != null) return legacy;

    return handovers.values
        .where((h) => h.classId == classId && h.dateIso == dateIso)
        .firstOrNull;
  }

  Future<CoverHandover?> loadForClassDate({
    required String userId,
    required String classId,
    required DateTime date,
    List<TimeSlotClass> block = const [],
  }) async {
    final all = await loadForUser(userId);
    return findForBlock(
      all,
      classId: classId,
      date: date,
      block: block,
    );
  }

  Future<Map<String, CoverHandover>> saveHandover({
    required String userId,
    required CoverHandover handover,
  }) async {
    final all = await loadForUser(userId);
    all[handover.key] = handover;
    final key = _preferences.scopedKey(baseKey: _baseKey, userId: userId);
    await _preferences.writeString(
      key: key,
      value: CoverHandover.encodeMap(all),
    );
    return all;
  }

  Future<Map<String, CoverHandover>> deleteHandover({
    required String userId,
    required String classId,
    required String dateIso,
    String? lessonSlotKey,
  }) async {
    final all = await loadForUser(userId);
    all.remove(coverHandoverKey(
      classId: classId,
      dateIso: dateIso,
      lessonSlotKey: lessonSlotKey,
    ));
    final key = _preferences.scopedKey(baseKey: _baseKey, userId: userId);
    await _preferences.writeString(
      key: key,
      value: CoverHandover.encodeMap(all),
    );
    return all;
  }

  static String _hhmm(int minutes) {
    final h = (minutes ~/ 60).toString().padLeft(2, '0');
    final m = (minutes % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  static List<CoverPeriodSlot> buildPeriodSlots(
    List<TimeSlotClass> block, {
    CoverHandover? existing,
  }) {
    if (block.isEmpty) {
      final existingSlot = existing?.periods.firstOrNull;
      return [
        CoverPeriodSlot(
          periodId: existingSlot?.periodId ?? 'classroom-session',
          label: existingSlot?.label ?? 'Classroom session',
          startMinutes: existingSlot?.startMinutes ?? 0,
          endMinutes: existingSlot?.endMinutes ?? 0,
          selected: existingSlot?.selected ?? true,
        ),
      ];
    }

    final existingById = {
      for (final slot in existing?.periods ?? const <CoverPeriodSlot>[])
        slot.periodId: slot,
    };

    return [
      for (var i = 0; i < block.length; i++)
        () {
          final slot = block[i];
          final periodId = '${slot.startMinutes}-${slot.endMinutes}';
          final timeRange =
              '${_hhmm(slot.startMinutes)}–${_hhmm(slot.endMinutes)}';
          final prefix = block.length == 2
              ? (i == 0 ? '1st half' : '2nd half')
              : (block.length > 2 ? 'Part ${i + 1}' : 'Lesson');
          final saved = existingById[periodId];
          return CoverPeriodSlot(
            periodId: periodId,
            label: '$prefix • $timeRange',
            startMinutes: slot.startMinutes,
            endMinutes: slot.endMinutes,
            selected: saved?.selected ?? true,
          );
        }(),
    ];
  }
}
