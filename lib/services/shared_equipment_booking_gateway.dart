/// Contract for the isolated shared equipment booking pilot.
///
/// This file intentionally has no Firebase implementation or production route.
/// An authenticated emulator-only implementation must be provided before
/// connecting the teacher UI. Local demo reservations are not authoritative.
library;

enum SharedBookingAction { day, availability, reserve, cancel }

class SharedEquipmentCounts {
  const SharedEquipmentCounts({required this.ipad, required this.laptop,
    this.additional = const {}});
  final int ipad;
  final int laptop;
  final Map<String, int> additional;
  int forType(String type) => type == 'ipad' ? ipad : type == 'laptop' ? laptop : additional[type] ?? 0;
  Map<String,int> get quantities => {'ipad':ipad, 'laptop':laptop, ...additional};
}

class SharedEquipmentCategory {
  const SharedEquipmentCategory({
    required this.id,
    required this.label,
    this.icon,
  });
  final String id, label;
  final String? icon;
  static const defaults = [
    SharedEquipmentCategory(id:'ipad', label:'iPad', icon:'tablet'),
    SharedEquipmentCategory(id:'laptop', label:'Laptop', icon:'laptop'),
  ];
}

class SharedEquipmentSlot {
  const SharedEquipmentSlot({
    required this.period,
    required this.remaining,
    required this.bookingOpen,
    this.startMinute,
    this.endMinute,
  });
  final int period;
  final SharedEquipmentCounts remaining;
  final bool bookingOpen;
  final int? startMinute;
  final int? endMinute;

  String? get timeRangeLabel {
    final s = startMinute;
    final e = endMinute;
    if (s == null || e == null) return null;
    String fmt(int m) {
      final c = m.clamp(0, 1440);
      final h = (c ~/ 60).toString().padLeft(2, '0');
      final min = (c % 60).toString().padLeft(2, '0');
      return '$h:$min';
    }
    return '${fmt(s)}–${fmt(e)}';
  }
}

class SharedEquipmentCustodyItem {
  const SharedEquipmentCustodyItem({
    required this.deviceId,
    required this.type,
    required this.state,
    this.studentId,
    this.assignedSlot,
    this.overdue = false,
    this.condition,
    this.placementVerified,
    this.segment,
  });

  final String deviceId, type, state;
  final String? studentId, assignedSlot, condition;
  final bool overdue;
  final bool? placementVerified;
  final int? segment;
}

class SharedEquipmentBooking {
  const SharedEquipmentBooking({
    required this.id,
    required this.date,
    required this.periods,
    this.classId,
    this.periodClasses = const {},
    required this.quantities,
    required this.status,
    this.custody = const [],
    this.custodyItems = const [],
    this.roster = const [],
  });
  final String id;
  final String date;
  final List<int> periods;
  final String? classId;
  final Map<int, String> periodClasses;
  final SharedEquipmentCounts quantities;
  final String status;
  final List<String> custody;
  final List<SharedEquipmentCustodyItem> custodyItems;
  final List<SharedEquipmentStudent> roster;
}

class SharedEquipmentStudent {
  const SharedEquipmentStudent({required this.id, required this.label});
  final String id;
  final String label;
}

class SharedEquipmentLesson {
  const SharedEquipmentLesson({required this.period, required this.classId, required this.label});
  final int period;
  final String classId, label;
}

class SharedEquipmentClassOption {
  const SharedEquipmentClassOption({required this.classId, required this.label});
  final String classId, label;
}

class SharedEquipmentDay {
  const SharedEquipmentDay({
    required this.date,
    required this.slots,
    required this.ownBookings,
    required this.bookingOpen,
    this.categories = SharedEquipmentCategory.defaults,
    this.lessons = const [],
    this.ownClasses = const [],
    this.openPeriod,
    this.schoolMinute,
    this.schoolToday,
    this.schoolTimeZone,
    this.suggestedDeviceIds = const [],
    this.suggestedDeviceTypes = const {},
    this.recentReturnDeviceIds = const [],
  });
  final List<SharedEquipmentCategory> categories;
  final List<SharedEquipmentLesson> lessons;
  final List<SharedEquipmentClassOption> ownClasses;
  final String date;
  final List<SharedEquipmentSlot> slots;
  final List<SharedEquipmentBooking> ownBookings;
  final bool bookingOpen;
  final int? openPeriod;
  final int? schoolMinute;
  final String? schoolToday;
  final String? schoolTimeZone;
  final List<String> suggestedDeviceIds;
  final Map<String, String> suggestedDeviceTypes;
  final List<String> recentReturnDeviceIds;
}

/// Match the server's contiguous reserved period group. Return null outside
/// an open booked period, rather than advising pickup at the wrong time.
Map<String, int>? remainingEquipmentPickupByType(
    SharedEquipmentBooking booking, int? openPeriod) {
  if (openPeriod == null || !booking.periods.contains(openPeriod)) return null;
  final periods = booking.periods.toSet();
  var segment = openPeriod;
  while (periods.contains(segment - 1)) {
    segment--;
  }
  final remaining = Map<String, int>.of(booking.quantities.quantities);
  for (final item in booking.custodyItems) {
    // New payloads include the actual segment. For older payloads without a
    // segment, conservatively count all active items.
    if (item.segment != segment &&
        !(item.segment == null && item.state != 'returned')) continue;
    if (remaining.containsKey(item.type) && remaining[item.type]! > 0) {
      remaining[item.type] = remaining[item.type]! - 1;
    }
  }
  return remaining;
}

/// Select only actual inventory types, never infer types from an asset ID.
/// Account for previously collected and currently scanned devices; a missing
/// type on a scanned device makes the remaining suggestion uncertain.
List<String> selectSuggestedEquipmentIds({
  required SharedEquipmentBooking booking,
  required int? openPeriod,
  required List<String> suggestedDeviceIds,
  required Map<String, String> suggestedDeviceTypes,
  required List<String> scannedDeviceIds,
}) {
  final remaining = remainingEquipmentPickupByType(booking, openPeriod);
  if (remaining == null || openPeriod == null) return const [];
  final seen = <String>{};
  for (final id in scannedDeviceIds) {
    if (!seen.add(id)) continue;
    final type = suggestedDeviceTypes[id];
    if (type == null || (remaining[type] ?? 0) <= 0) return const [];
    remaining[type] = remaining[type]! - 1;
  }
  // A device returned within this same group cannot be picked up again.
  final periods = booking.periods.toSet();
  var segment = openPeriod;
  while (periods.contains(segment - 1)) {
    segment--;
  }
  seen.addAll(booking.custodyItems.where((item) =>
      item.segment == segment || item.state != 'returned').map((item) => item.deviceId));
  final picks = <String>[];
  for (final id in suggestedDeviceIds) {
    if (!seen.add(id)) continue;
    final type = suggestedDeviceTypes[id];
    if (type == null || (remaining[type] ?? 0) <= 0) continue;
    picks.add(id);
    remaining[type] = remaining[type]! - 1;
  }
  return picks;
}

/// Errors are surfaced to teachers without claiming a booking succeeded.
class SharedEquipmentFailure implements Exception {
  const SharedEquipmentFailure(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

/// Implementations must derive school, role and teacher from verified auth,
/// never from a user-editable request body. They must reject production use
/// until a separate security review and owner-approved deployment.
abstract interface class SharedEquipmentBookingGateway {
  Future<SharedEquipmentDay> loadDay({required String date});

  Future<List<SharedEquipmentSlot>> availability({
    required String date,
    required List<int> periods,
  });

  /// One atomic reservation across all selected periods. The same operationId
  /// must be reused after network timeout or uncertain acknowledgement.
  Future<SharedEquipmentBooking> reserve({
    required String operationId,
    required String date,
    required List<int> periods,
    String? classId,
    Map<int, String>? periodClasses,
    required SharedEquipmentCounts quantities,
  });

  /// Cancellation must be owner-scoped and idempotent on the server.
  Future<void> cancel({
    required String operationId,
    required String bookingId,
  });
}

class SharedEquipmentInventoryItem {
  const SharedEquipmentInventoryItem({
    required this.id, required this.type, required this.status, this.slot,
  });
  final String id, type, status;
  final String? slot;
  String get qrPayload => 'GF-EQ:$id';
}

class SharedEquipmentInventory {
  const SharedEquipmentInventory({
    required this.items,
    required this.heldDeviceIds,
    required this.replayed,
    this.categories = SharedEquipmentCategory.defaults,
    this.addedIds = const [],
  });
  final List<SharedEquipmentCategory> categories;
  final List<SharedEquipmentInventoryItem> items;
  final Set<String> heldDeviceIds;
  final bool replayed;
  final List<String> addedIds;
}

/// Formats a UTC timestamp in the school's configured timezone when known
/// (supports `Asia/Taipei` UTC+8 without external tzdb dependencies),
/// falling back cleanly to browser-local time with the configured label.
String formatEquipmentSchoolTime(DateTime value, {String? timeZone}) {
  final tz = (timeZone ?? '').trim();
  final DateTime display;
  final String suffix;
  if (tz == 'Asia/Taipei' || tz == 'Asia/Hong_Kong' || tz == 'Asia/Shanghai') {
    display = value.toUtc().add(const Duration(hours: 8));
    suffix = tz == 'Asia/Taipei' ? 'TST' : tz;
  } else if (tz == 'Asia/Tokyo') {
    display = value.toUtc().add(const Duration(hours: 9));
    suffix = 'JST';
  } else if (tz == 'UTC' || tz == 'Etc/UTC') {
    display = value.toUtc();
    suffix = 'UTC';
  } else {
    display = value.toLocal();
    suffix = tz.isNotEmpty ? tz : 'local';
  }
  final mm = display.month.toString().padLeft(2, '0');
  final dd = display.day.toString().padLeft(2, '0');
  final hh = display.hour.toString().padLeft(2, '0');
  final min = display.minute.toString().padLeft(2, '0');
  return '${display.year}-$mm-$dd $hh:$min $suffix';
}

class SharedEquipmentCustodyInfo {
  const SharedEquipmentCustodyInfo({
    required this.teacherId,
    this.teacherName,
    required this.classId,
    this.className,
    required this.date,
    required this.periods,
    required this.collectedAt,
    required this.dueAt,
    required this.overdue,
  });
  final String teacherId, classId, date;
  final String? teacherName, className;
  final List<int> periods;
  final DateTime collectedAt, dueAt;
  final bool overdue;

  String get displayTeacher =>
      (teacherName != null && teacherName!.trim().isNotEmpty)
          ? teacherName!
          : teacherId;
  String get displayClass =>
      (className != null && className!.trim().isNotEmpty)
          ? className!
          : classId;
}

class SharedEquipmentHistoryEvent {
  const SharedEquipmentHistoryEvent({
    required this.action,
    required this.actorId,
    this.actorName,
    required this.actorRole,
    required this.at,
    this.classId,
    this.className,
    this.date,
    this.periods = const [],
    this.condition,
    this.placementVerified,
    this.reason,
    this.status,
  });
  final String action, actorId, actorRole;
  final String? actorName, className;
  final DateTime at;
  final String? classId, date, condition, reason, status;
  final bool? placementVerified;
  final List<int> periods;

  String get displayActor =>
      (actorName != null && actorName!.trim().isNotEmpty)
          ? actorName!
          : actorId;
  String? get displayClass =>
      (className != null && className!.trim().isNotEmpty)
          ? className!
          : classId;
}

class SharedEquipmentItemHistory {
  const SharedEquipmentItemHistory({
    required this.deviceId, required this.currentCustody,
    required this.events, required this.truncated,
  });
  final String deviceId;
  final SharedEquipmentCustodyInfo? currentCustody;
  final List<SharedEquipmentHistoryEvent> events;
  final bool truncated;
}

class SharedAdminBookingSummary {
  const SharedAdminBookingSummary({
    required this.teacherId,
    this.teacherName,
    this.className,
    required this.booking,
  });
  final String teacherId;
  final String? teacherName, className;
  final SharedEquipmentBooking booking;

  String get displayTeacher =>
      (teacherName != null && teacherName!.trim().isNotEmpty)
          ? teacherName!
          : teacherId;
  String get displayClass =>
      (className != null && className!.trim().isNotEmpty)
          ? className!
          : (booking.classId ?? 'No class');
}

class SharedAdminOutstanding {
  const SharedAdminOutstanding({
    required this.deviceId,
    required this.teacherId,
    this.teacherName,
    this.classId,
    this.className,
    required this.date,
    required this.dueAt,
    required this.overdue,
  });
  final String deviceId, teacherId, date;
  final String? teacherName, classId, className;
  final DateTime dueAt;
  final bool overdue;

  String get displayTeacher =>
      (teacherName != null && teacherName!.trim().isNotEmpty)
          ? teacherName!
          : teacherId;
  String get displayClass =>
      (className != null && className!.trim().isNotEmpty)
          ? className!
          : (classId ?? 'No class');
}

class SharedAdminDay {
  const SharedAdminDay({required this.date,required this.schoolToday,required this.timeZone,
    required this.categories,required this.slots,required this.bookings,
    required this.outstanding,required this.bookingOpen});
  final String date,schoolToday,timeZone;
  final List<SharedEquipmentCategory> categories;
  final List<SharedEquipmentSlot> slots;
  final List<SharedAdminBookingSummary> bookings;
  final List<SharedAdminOutstanding> outstanding;
  final bool bookingOpen;
}

typedef EquipmentPilotRequest = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> command,
);

/// Protocol adapter only. The injected request MUST be a verified,
/// separately gated authenticated emulator or staging transport. This does not enable production.
class IsolatedEquipmentBookingAdapter implements SharedEquipmentBookingGateway {
  const IsolatedEquipmentBookingAdapter({
    required this.schoolKey,
    required this.request,
  });

  final String schoolKey;
  final EquipmentPilotRequest request;

  Future<Map<String, dynamic>> _send(Map<String, dynamic> command) async {
    try {
      return await request({'schoolKey': schoolKey, ...command});
    } on SharedEquipmentFailure {
      rethrow;
    } catch (_) {
      throw const SharedEquipmentFailure(
        'unconfirmed',
        'The server did not confirm this operation. Refresh before trying again.',
      );
    }
  }

  static Map<String, dynamic> _object(Object? value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    throw const SharedEquipmentFailure('invalid', 'Invalid server response.');
  }

  static List<dynamic> _array(Object? value) {
    if (value is List) return value;
    throw const SharedEquipmentFailure('invalid', 'Invalid server list.');
  }

  static int _number(Object? value) {
    if (value is int && value >= 0) return value;
    throw const SharedEquipmentFailure('invalid', 'Invalid server count.');
  }

  static String _string(Object? value) {
    if (value is String && value.isNotEmpty) return value;
    throw const SharedEquipmentFailure('invalid', 'Invalid server identifier.');
  }

  static SharedEquipmentCounts _counts(Object? value) {
    final data = _object(value);
    if (data.isEmpty || data.length > 24) {
      throw const SharedEquipmentFailure('invalid', 'Invalid resource counts.');
    }
    return SharedEquipmentCounts(
      ipad: _number(data['ipad'] ?? 0),
      laptop: _number(data['laptop'] ?? 0),
      additional: {for (final entry in data.entries)
        if (entry.key != 'ipad' && entry.key != 'laptop')
          _resourceType(entry.key): _number(entry.value)},
    );
  }

  static String _resourceType(Object? value) {
    final type = _string(value);
    if (!RegExp(r'^[a-z][a-z0-9_-]{0,39}$').hasMatch(type) ||
        ['constructor','prototype','__proto__'].contains(type)) {
      throw const SharedEquipmentFailure('invalid', 'Invalid resource category.');
    }
    return type;
  }

  static List<SharedEquipmentCategory> _categories(Object? raw) {
    if (raw == null) return SharedEquipmentCategory.defaults;
    final categories = _array(raw).map((value) {
      final data = _object(value);
      return SharedEquipmentCategory(
        id: _resourceType(data['id']),
        label: _string(data['label']),
        icon: data['icon'] is String ? data['icon'] as String : null,
      );
    }).toList(growable:false);
    final ids = categories.map((c) => c.id).toSet();
    if (ids.length != categories.length || !ids.containsAll(['ipad','laptop']) || ids.length > 24) {
      throw const SharedEquipmentFailure('invalid', 'Invalid resource category list.');
    }
    return categories;
  }

  static List<SharedEquipmentLesson> _lessons(Object? value) {
    if (value == null) return const [];
    final lessons = _array(value).map((raw) {
      final lesson = _object(raw);
      return SharedEquipmentLesson(period:_number(lesson['period']),
        classId:_string(lesson['classId']), label:_string(lesson['label']));
    }).toList(growable:false);
    if (lessons.length > 8 || lessons.map((l)=>l.period).toSet().length != lessons.length ||
        lessons.any((l)=>l.period < 1 || l.period > 8)) {
      throw const SharedEquipmentFailure('invalid', 'Invalid linked lesson response.');
    }
    return lessons;
  }

  static List<SharedEquipmentClassOption> _ownClasses(Object? value) {
    if (value == null) return const [];
    return _array(value).map((raw) {
      final cls = _object(raw);
      return SharedEquipmentClassOption(
        classId: _string(cls['classId']),
        label: _string(cls['label']),
      );
    }).toList(growable: false);
  }

  static SharedEquipmentSlot _slot(Object? value, bool bookingOpen) {
    final data = _object(value);
    final rawStart = data['startMinute'];
    final rawEnd = data['endMinute'];
    return SharedEquipmentSlot(
      period: _number(data['period']),
      remaining: _counts(data['remaining']),
      bookingOpen: bookingOpen,
      startMinute: rawStart is int && rawStart >= 0 ? rawStart : null,
      endMinute: rawEnd is int && rawEnd >= 0 ? rawEnd : null,
    );
  }

  static SharedEquipmentBooking _booking(Object? value) {
    final data = _object(value);
    final rawItems = _array(data['items'] ?? []);
    final custodyItems = rawItems.map((raw) {
      final item = _object(raw);
      return SharedEquipmentCustodyItem(
        deviceId: _string(item['deviceId']),
        type: item['type'] is String ? item['type'] as String : '',
        state: _string(item['state']),
        studentId: item['studentId'] is String ? item['studentId'] as String : null,
        assignedSlot: item['assignedSlot'] is String ? item['assignedSlot'] as String : null,
        overdue: item['overdue'] == true,
        segment: item['segment'] is int ? item['segment'] as int : null,
        condition: item['condition'] is String ? item['condition'] as String : null,
        placementVerified: item['placementVerified'] is bool
            ? item['placementVerified'] as bool
            : null,
      );
    }).toList(growable: false);
    final rawPeriodClasses = data['periodClasses'];
    final periodClasses = <int, String>{};
    if (rawPeriodClasses is Map) {
      for (final entry in rawPeriodClasses.entries) {
        final p = int.tryParse(entry.key.toString());
        if (p != null && entry.value is String && (entry.value as String).isNotEmpty) {
          periodClasses[p] = entry.value as String;
        }
      }
    }
    return SharedEquipmentBooking(
      id: _string(data['id']),
      date: _string(data['date']),
      periods: _array(data['periods']).map(_number).toList(growable: false),
      classId: data['classId'] is String &&
              (data['classId'] as String).isNotEmpty &&
              data['classId'] != 'no-class'
          ? data['classId'] as String
          : null,
      periodClasses: periodClasses,
      quantities: _counts(data['quantities']),
      status: _string(data['status']),
      roster: _array(data['roster'] ?? []).map((raw) {
        final student = _object(raw);
        return SharedEquipmentStudent(
            id: _string(student['id']), label: _string(student['label']));
      }).toList(growable: false),
      custodyItems: custodyItems,
      custody: custodyItems.map((item) {
        final student = item.studentId;
        return '${item.deviceId} · ${item.state}'
            '${student == null ? "" : " · $student"}'
            '${item.overdue ? " · overdue" : ""}';
      }).toList(growable: false),
    );
  }

  @override
  Future<SharedEquipmentDay> loadDay({required String date}) async {
    final result = await _send({'action': 'day', 'date': date});
    final open = result['bookingOpen'] == true;
    final rawOpenPeriod = result['openPeriod'];
    final rawSchoolMinute = result['schoolMinute'];
    final rawDeviceTypes = result['suggestedDeviceTypes'];
    final suggestedDeviceTypes = <String, String>{};
    if (rawDeviceTypes is Map) {
      for (final entry in rawDeviceTypes.entries) {
        if (entry.key is String && entry.value is String) {
          suggestedDeviceTypes[entry.key as String] = entry.value as String;
        }
      }
    }
    return SharedEquipmentDay(
      date: _string(result['date']),
      bookingOpen: open,
      categories: _categories(result['categories']),
      lessons: _lessons(result['lessons']),
      ownClasses: _ownClasses(result['ownClasses']),
      slots: _array(result['slots'])
          .map((v) => _slot(v, open))
          .toList(growable: false),
      ownBookings:
          _array(result['bookings']).map(_booking).toList(growable: false),
      openPeriod: rawOpenPeriod is int ? rawOpenPeriod : null,
      schoolMinute: rawSchoolMinute is int ? rawSchoolMinute : null,
      schoolToday: result['schoolToday'] is String
          ? result['schoolToday'] as String
          : null,
      schoolTimeZone: result['schoolTimeZone'] is String
          ? result['schoolTimeZone'] as String
          : null,
      suggestedDeviceIds: result['suggestedDeviceIds'] is List
          ? (result['suggestedDeviceIds'] as List)
              .whereType<String>()
              .toList(growable: false)
          : const [],
      suggestedDeviceTypes: suggestedDeviceTypes,
      recentReturnDeviceIds: result['recentReturnDeviceIds'] is List
          ? (result['recentReturnDeviceIds'] as List)
              .whereType<String>()
              .toList(growable: false)
          : const [],
    );
  }

  @override
  Future<List<SharedEquipmentSlot>> availability({
    required String date,
    required List<int> periods,
  }) async {
    final result = await _send({
      'action': 'availability',
      'date': date,
      'periods': periods,
    });
    // The availability response does not include calendar bookingOpen.
    // Call loadDay for an authoritative open/closed indicator.
    return _array(result['slots'])
        .map((v) => _slot(v, false))
        .toList(growable: false);
  }

  @override
  Future<SharedEquipmentBooking> reserve({
    required String operationId,
    required String date,
    required List<int> periods,
    String? classId,
    Map<int, String>? periodClasses,
    required SharedEquipmentCounts quantities,
  }) async {
    final result = await _send({
      'action': 'reserve',
      'operationId': operationId,
      'date': date,
      'periods': periods,
      if (classId != null && classId.isNotEmpty) 'classId': classId,
      if (periodClasses != null && periodClasses.isNotEmpty)
        'periodClasses': {
          for (final entry in periodClasses.entries) '${entry.key}': entry.value,
        },
      'quantities': quantities.quantities,
    });
    return _booking(result['booking']);
  }

  Future<SharedEquipmentBooking> changeCustody(Map<String, dynamic> command,
      {required String operationId}) async {
    final result = await _send({...command, 'operationId': operationId});
    return _booking(result['booking']);
  }

  static SharedEquipmentInventory _inventory(Map<String, dynamic> result) {
    final categories = _categories(result['categories']);
    final categoryIds = categories.map((c) => c.id).toSet();
    final items = _array(result['inventory']).map((raw) {
      final data = _object(raw);
      final type = _string(data['type']);
      final status = _string(data['status']);
      if (!categoryIds.contains(type) ||
          !['ready', 'maintenance', 'quarantined', 'retired'].contains(status)) {
        throw const SharedEquipmentFailure('invalid', 'Invalid inventory response.');
      }
      final slot = data['slot'] == null ? null : _string(data['slot']);
      return SharedEquipmentInventoryItem(
        id: _string(data['id']), type: type, status: status, slot: slot,
      );
    }).toList(growable: false);
    final held = _array(result['heldDeviceIds']).map(_string).toSet();
    final ids = items.map((item) => item.id).toSet();
    if (ids.length != items.length || !ids.containsAll(held) ||
        result['replayed'] is! bool) {
      throw const SharedEquipmentFailure('invalid', 'Invalid inventory response.');
    }
    final addedIds = result['addedIds'] is List
        ? (result['addedIds'] as List).map(_string).toList(growable: false)
        : const <String>[];
    return SharedEquipmentInventory(items: items, heldDeviceIds: held,
        replayed: result['replayed'] as bool, categories: categories,
        addedIds: addedIds);
  }

  static DateTime _timestamp(Object? value) {
    final raw = _string(value);
    final parsed = DateTime.tryParse(raw);
    if (parsed == null || !parsed.isUtc || !raw.endsWith('Z')) {
      throw const SharedEquipmentFailure('invalid', 'Invalid history timestamp.');
    }
    return parsed;
  }

  static bool _boolean(Object? value) {
    if (value is bool) return value;
    throw const SharedEquipmentFailure('invalid', 'Invalid history response.');
  }

  static List<int> _historyPeriods(Object? value) {
    final periods = _array(value).map(_number).toList(growable: false);
    if (periods.isEmpty || periods.length > 8 || periods.toSet().length != periods.length ||
        periods.any((p) => p < 1 || p > 8)) {
      throw const SharedEquipmentFailure('invalid', 'Invalid history periods.');
    }
    return periods;
  }

  Future<SharedEquipmentItemHistory> loadItemHistory(String deviceId) async {
    final result = await _send({'action':'adminItemHistory','deviceId':deviceId});
    if (result['deviceId'] != deviceId || !result.containsKey('currentCustody')) {
      throw const SharedEquipmentFailure('invalid', 'Equipment history was not confirmed.');
    }
    SharedEquipmentCustodyInfo? current;
    if (result['currentCustody'] != null) {
      final data = _object(result['currentCustody']);
      current = SharedEquipmentCustodyInfo(
        teacherId: _string(data['teacherId']),
        teacherName: data['teacherName'] is String
            ? data['teacherName'] as String
            : null,
        classId: _string(data['classId']),
        className:
            data['className'] is String ? data['className'] as String : null,
        date: _string(data['date']),
        periods: _historyPeriods(data['periods']),
        collectedAt: _timestamp(data['collectedAt']),
        dueAt: _timestamp(data['dueAt']),
        overdue: _boolean(data['overdue']),
      );
    }
    final rawEvents = _array(result['events']);
    if (rawEvents.length > 25) {
      throw const SharedEquipmentFailure('invalid', 'Invalid history limit.');
    }
    final events = rawEvents.map((raw) {
      final event = _object(raw);
      final role = _string(event['actorRole']);
      final action = _string(event['action']);
      final teacher = role == 'teacher';
      if (!(teacher ? ['pickup','assign','return'].contains(action)
          : role == 'admin' && ['adminAddItem','adminAddBatch','adminSetUnavailable','adminRepair'].contains(action))) {
        throw const SharedEquipmentFailure('invalid', 'Invalid history event.');
      }
      return SharedEquipmentHistoryEvent(
        action: action,
        actorId: _string(event['actorId']),
        actorName:
            event['actorName'] is String ? event['actorName'] as String : null,
        actorRole: role,
        at: _timestamp(event['at']),
        classId:
            teacher && event['classId'] is String ? event['classId'] as String : null,
        className: teacher && event['className'] is String
            ? event['className'] as String
            : null,
        date: teacher ? _string(event['date']) : null,
        periods: teacher ? _historyPeriods(event['periods']) : const [],
        condition: event['condition'] == null ? null : _string(event['condition']),
        placementVerified: event['placementVerified'] is bool
            ? event['placementVerified'] as bool
            : null,
        reason: teacher ? null : _string(event['reason']),
        status: teacher ? null : _string(event['status']),
      );
    }).toList(growable:false);
    return SharedEquipmentItemHistory(deviceId:deviceId,currentCustody:current,
      events:events,truncated:_boolean(result['truncated']));
  }

  Future<SharedAdminDay> loadAdminDay(String date) async {
    final data=await _send({'action':'adminDay','date':date});
    if(data['date']!=date) throw const SharedEquipmentFailure('invalid','Overview date mismatch.');
    final open=_boolean(data['bookingOpen']);
    final slots=_array(data['slots']).map((s)=>_slot(s,open)).toList(growable:false);
    final records=_array(data['bookings']);
    final holds=_array(data['outstanding']);
    if(slots.length!=8 || slots.map((s)=>s.period).toSet().length!=8 ||
        slots.any((s)=>s.period<1||s.period>8)||records.length>200||holds.length>200) {
      throw const SharedEquipmentFailure('invalid','Invalid equipment overview.');
    }
    final bookings=records.map((raw){
      final b=_object(raw);
      if(!['reserved','collected','completed','cancelled'].contains(b['status'])) {
        throw const SharedEquipmentFailure('invalid','Invalid booking status.');
      }
      return SharedAdminBookingSummary(
        teacherId: _string(b['teacherId']),
        teacherName: b['teacherName'] is String
            ? b['teacherName'] as String
            : null,
        className: b['className'] is String ? b['className'] as String : null,
        booking: SharedEquipmentBooking(
          id: _string(b['id']),
          date: date,
          periods: _historyPeriods(b['periods']),
          classId: b['classId'] is String &&
                  (b['classId'] as String).isNotEmpty &&
                  b['classId'] != 'no-class'
              ? b['classId'] as String
              : null,
          quantities: _counts(b['quantities']),
          status: _string(b['status']),
        ),
      );
    }).toList(growable:false);
    return SharedAdminDay(date:date,schoolToday:_string(data['schoolToday']),
      timeZone:_string(data['timeZone']),categories:_categories(data['categories']),slots:slots,
      bookings:bookings,bookingOpen:open,outstanding:holds.map((raw){
        final h=_object(raw);
        return SharedAdminOutstanding(
          deviceId: _string(h['deviceId']),
          teacherId: _string(h['teacherId']),
          teacherName: h['teacherName'] is String
              ? h['teacherName'] as String
              : null,
          classId: h['classId'] is String &&
                  (h['classId'] as String).isNotEmpty &&
                  h['classId'] != 'no-class'
              ? h['classId'] as String
              : null,
          className: h['className'] is String ? h['className'] as String : null,
          date: _string(h['date']),
          dueAt: _timestamp(h['dueAt']),
          overdue: _boolean(h['overdue']),
        );
      }).toList(growable:false));
  }

  Future<SharedEquipmentInventory> loadInventory() async =>
      _inventory(await _send({'action': 'adminInventory'}));

  Future<SharedEquipmentInventory> changeInventory(
      Map<String, dynamic> command, {required String operationId}) async =>
      _inventory(await _send({...command, 'operationId': operationId}));

  @override
  Future<void> cancel({
    required String operationId,
    required String bookingId,
  }) async {
    final result = await _send({
      'action': 'cancel',
      'operationId': operationId,
      'bookingId': bookingId,
    });
    final booking = _booking(result['booking']);
    if (booking.id != bookingId || booking.status != 'cancelled') {
      throw const SharedEquipmentFailure(
        'invalid',
        'Cancellation was not confirmed by the server.',
      );
    }
  }
}
