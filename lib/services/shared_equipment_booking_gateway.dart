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
  });
  final String id;
  final String date;
  final List<int> periods;
  final String classId;
  final SharedEquipmentCounts quantities;
  final String status;
}

class SharedEquipmentDay {
  const SharedEquipmentDay({
    required this.date,
    required this.slots,
    required this.ownBookings,
  });
  final String date;
  final List<SharedEquipmentSlot> slots;
  final List<SharedEquipmentBooking> ownBookings;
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
