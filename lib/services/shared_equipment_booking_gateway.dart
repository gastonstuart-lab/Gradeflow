/// Contract for the isolated shared equipment booking pilot.
///
/// This file intentionally has no Firebase implementation or production route.
/// An authenticated emulator-only implementation must be provided before
/// connecting the teacher UI. Local demo reservations are not authoritative.
library;

enum SharedBookingAction { day, availability, reserve, cancel }

class SharedEquipmentCounts {
  const SharedEquipmentCounts({required this.ipad, required this.laptop});
  final int ipad;
  final int laptop;
}

class SharedEquipmentSlot {
  const SharedEquipmentSlot({
    required this.period,
    required this.remaining,
    required this.bookingOpen,
  });
  final int period;
  final SharedEquipmentCounts remaining;
  final bool bookingOpen;
}

class SharedEquipmentBooking {
  const SharedEquipmentBooking({
    required this.id,
    required this.date,
    required this.periods,
    required this.classId,
    required this.quantities,
    required this.status,
    this.custody = const [],
    this.roster = const [],
  });
  final String id;
  final String date;
  final List<int> periods;
  final String classId;
  final SharedEquipmentCounts quantities;
  final String status;
  final List<String> custody;
  final List<SharedEquipmentStudent> roster;
}

class SharedEquipmentStudent {
  const SharedEquipmentStudent({required this.id, required this.label});
  final String id;
  final String label;
}

class SharedEquipmentDay {
  const SharedEquipmentDay({
    required this.date,
    required this.slots,
    required this.ownBookings,
    required this.bookingOpen,
  });
  final String date;
  final List<SharedEquipmentSlot> slots;
  final List<SharedEquipmentBooking> ownBookings;
  final bool bookingOpen;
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
    required String classId,
    required SharedEquipmentCounts quantities,
  });

  /// Cancellation must be owner-scoped and idempotent on the server.
  Future<void> cancel({
    required String operationId,
    required String bookingId,
  });
}

typedef EquipmentPilotRequest = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> command,
);

/// Protocol adapter only. The injected request MUST be a verified,
/// emulator-only authenticated transport. This does not enable production.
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
    return SharedEquipmentCounts(
      ipad: _number(data['ipad']),
      laptop: _number(data['laptop']),
    );
  }

  static SharedEquipmentSlot _slot(Object? value, bool bookingOpen) {
    final data = _object(value);
    return SharedEquipmentSlot(
      period: _number(data['period']),
      remaining: _counts(data['remaining']),
      bookingOpen: bookingOpen,
    );
  }

  static SharedEquipmentBooking _booking(Object? value) {
    final data = _object(value);
    return SharedEquipmentBooking(
      id: _string(data['id']),
      date: _string(data['date']),
      periods: _array(data['periods']).map(_number).toList(growable: false),
      classId: _string(data['classId']),
      quantities: _counts(data['quantities']),
      status: _string(data['status']),
      roster: _array(data['roster'] ?? []).map((raw) {
        final student = _object(raw);
        return SharedEquipmentStudent(
            id: _string(student['id']), label: _string(student['label']));
      }).toList(growable: false),
      custody: _array(data['items'] ?? []).map((raw) {
        final item = _object(raw);
        final student = item['studentId'];
        return '${_string(item['deviceId'])} · ${_string(item['state'])}'
            '${student == null ? "" : " · ${_string(student)}"}'
            '${item['overdue'] == true ? " · overdue" : ""}';
      }).toList(growable: false),
    );
  }

  @override
  Future<SharedEquipmentDay> loadDay({required String date}) async {
    final result = await _send({'action': 'day', 'date': date});
    final open = result['bookingOpen'] == true;
    return SharedEquipmentDay(
      date: _string(result['date']),
      bookingOpen: open,
      slots: _array(result['slots'])
          .map((v) => _slot(v, open))
          .toList(growable: false),
      ownBookings:
          _array(result['bookings']).map(_booking).toList(growable: false),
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
    required String classId,
    required SharedEquipmentCounts quantities,
  }) async {
    final result = await _send({
      'action': 'reserve',
      'operationId': operationId,
      'date': date,
      'periods': periods,
      'classId': classId,
      'quantities': {'ipad': quantities.ipad, 'laptop': quantities.laptop},
    });
    return _booking(result['booking']);
  }

  Future<SharedEquipmentBooking> changeCustody(Map<String, dynamic> command,
      {required String operationId}) async {
    final result = await _send({...command, 'operationId': operationId});
    return _booking(result['booking']);
  }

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
