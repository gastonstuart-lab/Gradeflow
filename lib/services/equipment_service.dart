import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/models/user.dart';
import 'package:shared_preferences/shared_preferences.dart';

class EquipmentActionResult {
  final bool ok;
  final String message;
  final EquipmentBooking? booking;
  final EquipmentItem? item;

  const EquipmentActionResult({
    required this.ok,
    required this.message,
    this.booking,
    this.item,
  });
}

/// Manages fictional school device carts (48 iPads, 15 laptops across 8 periods),
/// atomic capacity reservations, QR checkout without student PII, scan-in/return
/// quarantine, custody history, and role-gated repair controls.
class EquipmentService extends ChangeNotifier {
  static const String storageKey = 'gradeflow_equipment_centre_v1';
  static const int totalIpads = 48;
  static const int totalLaptops = 15;
  static const int periodsPerDay = 8;

  static const Set<String> _authorizedAdminIds = {
    'equipment-admin',
    'school-it-admin',
    'admin',
  };

  final List<EquipmentItem> _items = [];
  final List<EquipmentBooking> _bookings = [];
  final List<EquipmentCustodyEvent> _history = [];
  final Set<String> _elevatedAdminUserIds = <String>{};

  bool _loaded = false;
  int _sequence = 0;

  EquipmentService({bool seedDefaults = true}) {
    if (seedDefaults) {
      _seedDefaultInventory();
    }
  }

  bool get isLoaded => _loaded;
  List<EquipmentItem> get items => List.unmodifiable(_items);
  List<EquipmentBooking> get bookings => List.unmodifiable(_bookings);
  List<EquipmentCustodyEvent> get history => List.unmodifiable(_history);

  List<EquipmentItem> itemsByType(EquipmentType type) =>
      _items.where((item) => item.type == type).toList(growable: false);

  List<EquipmentItem> get quarantinedOrBrokenItems => _items
      .where(
        (item) =>
            item.status == EquipmentStatus.quarantined ||
            item.status == EquipmentStatus.maintenance,
      )
      .toList(growable: false);

  int functionalCapacityForType(EquipmentType type) => _items
      .where((item) => item.type == type && item.status.isBookablePool)
      .length;

  /// Explicit role gate for IT / equipment repair & maintenance actions.
  /// Regular teachers remain blocked unless explicitly authorized.
  bool canManageMaintenance(User? user) {
    if (user == null) return false;
    final uid = user.userId.trim().toLowerCase();
    final email = user.email.trim().toLowerCase();
    return _authorizedAdminIds.contains(uid) ||
        _elevatedAdminUserIds.contains(user.userId) ||
        email.startsWith('it-admin@') ||
        email.startsWith('equipment-admin@');
  }

  /// Grants temporary/test admin maintenance authorization for an explicit user ID.
  /// Intentionally NOT exposed on regular teacher screens in Presenter Mode.
  void grantAdminRoleForTesting(String userId, {bool allow = true}) {
    if (allow) {
      _elevatedAdminUserIds.add(userId);
    } else {
      _elevatedAdminUserIds.remove(userId);
    }
    notifyListeners();
  }

  Future<void> initialize() async {
    if (_loaded) return;
    await reload();
  }

  Future<void> reload() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _applySnapshot(decoded);
          _loaded = true;
          notifyListeners();
          return;
        }
      }
    } catch (_) {
      // Keep seeded fictional inventory if storage cannot be parsed.
    }
    if (_items.isEmpty) {
      _seedDefaultInventory();
    }
    _loaded = true;
    notifyListeners();
  }

  void _seedDefaultInventory() {
    _items.clear();
    final now = DateTime.now();
    for (int i = 1; i <= totalIpads; i++) {
      final numStr = i.toString().padLeft(2, '0');
      final cart = i <= 24 ? 'Cart A' : 'Cart B';
      final slotNum = (i <= 24 ? i : i - 24).toString().padLeft(2, '0');
      final prefix = i <= 24 ? 'A' : 'B';
      _items.add(
        EquipmentItem(
          deviceId: 'IPAD-$numStr',
          label: 'iPad $numStr',
          type: EquipmentType.ipad,
          cartName: cart,
          slotLabel: 'Slot $prefix-$slotNum',
          status: EquipmentStatus.available,
          updatedAt: now,
        ),
      );
    }
    for (int i = 1; i <= totalLaptops; i++) {
      final numStr = i.toString().padLeft(2, '0');
      _items.add(
        EquipmentItem(
          deviceId: 'LAPTOP-$numStr',
          label: 'Laptop $numStr',
          type: EquipmentType.laptop,
          cartName: 'Laptop Cabinet',
          slotLabel: 'Slot L-$numStr',
          status: EquipmentStatus.available,
          updatedAt: now,
        ),
      );
    }
  }

  /// Remaining unbooked units of [type] on [dateKey] during [period].
  /// Adjacent periods on the same day do not consume one another's pool, except
  /// overdue or active custody items checked out in an earlier slot that remain unreturned.
  int availableCountForSlot({
    required String dateKey,
    required int period,
    required EquipmentType type,
  }) {
    final poolCount = functionalCapacityForType(type);
    final reservedInSlot = _bookings
        .where(
          (b) =>
              b.dateKey == dateKey &&
              b.period == period &&
              b.resourceType == type &&
              b.status.occupiesPeriodCapacity,
        )
        .fold<int>(0, (sum, b) => sum + b.requestedQuantity);
    return (poolCount - reservedInSlot).clamp(0, poolCount);
  }

  /// Atomically reserves [quantity] devices of [type] for [dateKey] / [period].
  /// Protects existing confirmed reservations against overbooking or queue-jumping.
  EquipmentActionResult reserveEquipment({
    required String teacherId,
    required String teacherName,
    required String classId,
    required String className,
    required String dateKey,
    required int period,
    required EquipmentType type,
    required int quantity,
    String? notes,
  }) {
    if (period < 1 || period > periodsPerDay) {
      return const EquipmentActionResult(
        ok: false,
        message: 'Select a valid period between Period 1 and Period 8.',
      );
    }
    if (quantity <= 0) {
      return const EquipmentActionResult(
        ok: false,
        message: 'Request at least 1 device.',
      );
    }
    final available = availableCountForSlot(
      dateKey: dateKey,
      period: period,
      type: type,
    );
    if (quantity > available) {
      return EquipmentActionResult(
        ok: false,
        message:
            'Only $available ${type.pluralLabel} left for $dateKey Period $period ($quantity requested).',
      );
    }

    final now = DateTime.now();
    final booking = EquipmentBooking(
      bookingId: 'bk-${now.microsecondsSinceEpoch}-${++_sequence}',
      teacherId: teacherId,
      teacherName: teacherName,
      classId: classId,
      className: className,
      dateKey: dateKey,
      period: period,
      resourceType: type,
      requestedQuantity: quantity,
      status: EquipmentBookingStatus.reserved,
      notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
      createdAt: now,
      updatedAt: now,
    );
    _bookings.insert(0, booking);
    _recordEvent(
      actorTeacherId: teacherId,
      actorTeacherName: teacherName,
      action: 'reserved',
      bookingId: booking.bookingId,
      className: className,
      detail:
          'Reserved $quantity ${quantity == 1 ? type.label : type.pluralLabel} for $dateKey Period $period.',
    );
    _commit();
    return EquipmentActionResult(
      ok: true,
      message: 'Confirmed $quantity ${type.pluralLabel} for Period $period.',
      booking: booking,
    );
  }

  EquipmentActionResult cancelBooking({
    required String bookingId,
    required String actorTeacherId,
    required String actorTeacherName,
  }) {
    final idx = _bookings.indexWhere((b) => b.bookingId == bookingId);
    if (idx == -1) {
      return const EquipmentActionResult(
          ok: false, message: 'Booking not found.');
    }
    final booking = _bookings[idx];
    if (booking.teacherId != actorTeacherId) {
      return const EquipmentActionResult(
        ok: false, message: 'This booking belongs to another teacher.');
    }
    if (booking.outstandingCount > 0) {
      return const EquipmentActionResult(
        ok: false,
        message: 'Return checked-out devices before cancelling this booking.',
      );
    }
    if (booking.status == EquipmentBookingStatus.cancelled ||
        booking.status == EquipmentBookingStatus.completed) {
      return const EquipmentActionResult(
        ok: false,
        message: 'Booking is already closed.',
      );
    }
    final updated = booking.copyWith(
      status: EquipmentBookingStatus.cancelled,
      updatedAt: DateTime.now(),
    );
    _bookings[idx] = updated;
    _recordEvent(
      actorTeacherId: actorTeacherId,
      actorTeacherName: actorTeacherName,
      action: 'cancelled',
      bookingId: booking.bookingId,
      className: booking.className,
      detail:
          'Cancelled ${booking.requestedQuantity} ${booking.resourceType.pluralLabel} booking.',
    );
    _commit();
    return EquipmentActionResult(
      ok: true,
      message: 'Booking cancelled and capacity restored.',
      booking: updated,
    );
  }

  /// Checks out a device (from scanned QR payload like `GF-EQ:IPAD-01` or manual ID)
  /// to a confirmed booking and links one lead student from class roster context.
  EquipmentActionResult checkoutDeviceToBooking({
    required String bookingId,
    required String qrOrDeviceInput,
    String? studentId,
    String? studentName,
    required String actorTeacherId,
    required String actorTeacherName,
  }) {
    final bookingIdx = _bookings.indexWhere((b) => b.bookingId == bookingId);
    if (bookingIdx == -1) {
      return const EquipmentActionResult(
          ok: false, message: 'Booking not found.');
    }
    final booking = _bookings[bookingIdx];
    if (booking.teacherId != actorTeacherId) {
      return const EquipmentActionResult(
          ok: false, message: 'This booking belongs to another teacher.');
    }
    if (booking.status == EquipmentBookingStatus.cancelled ||
        booking.status == EquipmentBookingStatus.completed) {
      return const EquipmentActionResult(
        ok: false,
        message: 'This booking is closed.',
      );
    }
    if (booking.remainingToCheckoutCount <= 0) {
      return EquipmentActionResult(
        ok: false,
        message:
            'All ${booking.requestedQuantity} reserved ${booking.resourceType.pluralLabel} are already checked out.',
      );
    }
    final deviceId = parseEquipmentQrPayload(qrOrDeviceInput);
    if (deviceId == null) {
      return const EquipmentActionResult(
        ok: false,
        message:
            'Unrecognized device code. Scan GF-EQ:<DEVICE-ID> or enter e.g. iPad 01.',
      );
    }
    final itemIdx = _items.indexWhere((i) => i.deviceId == deviceId);
    if (itemIdx == -1) {
      return EquipmentActionResult(
        ok: false,
        message: 'Device $deviceId is not in the school cart inventory.',
      );
    }
    final item = _items[itemIdx];
    if (item.type != booking.resourceType) {
      return EquipmentActionResult(
        ok: false,
        message:
            '${item.label} is an ${item.type.label}, but this booking is for ${booking.resourceType.pluralLabel}.',
      );
    }
    if (!item.status.isBookablePool) {
      return EquipmentActionResult(
        ok: false,
        message:
            '${item.label} is ${item.status.label.toLowerCase()} and cannot be checked out until repaired.',
      );
    }
    if (booking.checkedOutDeviceIds.contains(item.deviceId)) {
      return EquipmentActionResult(
        ok: false,
        message: '${item.label} was already scanned for this booking.',
      );
    }
    if (item.status == EquipmentStatus.checkedOut ||
        item.status == EquipmentStatus.overdue ||
        (item.assignedBookingId != null &&
            item.assignedBookingId != booking.bookingId)) {
      return EquipmentActionResult(
        ok: false,
        message:
            '${item.label} is currently checked out to ${item.assignedClassName ?? 'another class'}.',
      );
    }
    final trimmedStudent = studentName?.trim();
    final assignedStudentId = studentId?.trim();
    if ((studentId != null || studentName != null) &&
        (assignedStudentId == null ||
            assignedStudentId.isEmpty ||
            trimmedStudent == null ||
            trimmedStudent.isEmpty)) {
      return const EquipmentActionResult(
          ok: false, message: 'Incomplete student assignment.');
    }

    final now = DateTime.now();
    final updatedItem = item.copyWith(
      status: EquipmentStatus.checkedOut,
      assignedBookingId: booking.bookingId,
      assignedTeacherId: booking.teacherId,
      assignedTeacherName: booking.teacherName,
      assignedClassId: booking.classId,
      assignedClassName: booking.className,
      leadStudentId: assignedStudentId,
      leadStudentName: trimmedStudent,
      updatedAt: now,
    );
    _items[itemIdx] = updatedItem;

    final nextCheckedOut = [...booking.checkedOutDeviceIds, item.deviceId];
    final nextAssignments = {
      ...booking.studentAssignments,
      if (assignedStudentId != null && trimmedStudent != null)
        item.deviceId: EquipmentStudentAssignment(
            studentId: assignedStudentId, studentName: trimmedStudent),
    };
    final updatedBooking = booking.copyWith(
      checkedOutDeviceIds: nextCheckedOut,
      studentAssignments: nextAssignments,
      status: EquipmentBookingStatus.active,
      updatedAt: now,
    );
    _bookings[bookingIdx] = updatedBooking;

    _recordEvent(
      actorTeacherId: actorTeacherId,
      actorTeacherName: actorTeacherName,
      action: 'checked_out',
      deviceId: item.deviceId,
      bookingId: booking.bookingId,
      className: booking.className,
      leadStudentName: trimmedStudent,
      slotLabel: item.slotLabel,
      detail:
          '${item.label} collected by the teacher for ${booking.className}.',
    );
    _commit();
    return EquipmentActionResult(
      ok: true,
      message: '${item.label} collected. Assign it in class.',
      booking: updatedBooking,
      item: updatedItem,
    );
  }

  /// Records classroom assignment after the teacher has collected the device.
  EquipmentActionResult assignCollectedDevice({
    required String bookingId,
    required String deviceId,
    required Student student,
    required String actorTeacherId,
    required String actorTeacherName,
  }) {
    final bookingIdx = _bookings.indexWhere(
        (b) => b.bookingId == bookingId && b.teacherId == actorTeacherId);
    final itemIdx = _items.indexWhere(
        (i) => i.deviceId == deviceId && i.assignedBookingId == bookingId);
    if (bookingIdx < 0 || itemIdx < 0) {
      return const EquipmentActionResult(
          ok: false, message: 'Not a device in your active booking.');
    }
    final booking = _bookings[bookingIdx];
    final item = _items[itemIdx];
    final name = student.englishFullName.trim().isNotEmpty
        ? student.englishFullName.trim()
        : student.chineseName.trim();
    if ((booking.status != EquipmentBookingStatus.active &&
            booking.status != EquipmentBookingStatus.overdue) ||
        (item.status != EquipmentStatus.checkedOut &&
            item.status != EquipmentStatus.overdue) ||
        !booking.checkedOutDeviceIds.contains(deviceId) ||
        booking.returnedDeviceIds.contains(deviceId) ||
        student.classId != booking.classId ||
        student.studentId.trim().isEmpty ||
        name.isEmpty) {
      return const EquipmentActionResult(
          ok: false,
          message:
              'Choose a student in this booking’s class for an outstanding device.');
    }
    if (booking.studentAssignments[deviceId]?.studentId == student.studentId) {
      return EquipmentActionResult(
          ok: true,
          message: 'Already assigned to this student.',
          booking: booking,
          item: item);
    }
    final at = DateTime.now();
    final updatedItem = item.copyWith(
        leadStudentId: student.studentId, leadStudentName: name, updatedAt: at);
    final updatedBooking = booking.copyWith(
      studentAssignments: {
        ...booking.studentAssignments,
        deviceId: EquipmentStudentAssignment(
            studentId: student.studentId, studentName: name),
      },
      updatedAt: at,
    );
    _items[itemIdx] = updatedItem;
    _bookings[bookingIdx] = updatedBooking;
    _recordEvent(
      actorTeacherId: actorTeacherId,
      actorTeacherName: actorTeacherName,
      action: 'assigned_in_class',
      deviceId: deviceId,
      bookingId: bookingId,
      className: booking.className,
      leadStudentName: name,
      slotLabel: item.slotLabel,
      detail: '${item.label} assigned in class.',
    );
    _commit();
    return EquipmentActionResult(
        ok: true,
        message: '${item.label} assigned.',
        booking: updatedBooking,
        item: updatedItem);
  }

  /// Helper matching a [Student] directly without embedding PII into QR codes.
  EquipmentActionResult checkoutWithStudent({
    required String bookingId,
    required String qrOrDeviceInput,
    required Student leadStudent,
    required String actorTeacherId,
    required String actorTeacherName,
  }) {
    final name = leadStudent.chineseName.trim().isNotEmpty
        ? '${leadStudent.englishFullName} (${leadStudent.chineseName.trim()})'
        : leadStudent.englishFullName;
    return checkoutDeviceToBooking(
      bookingId: bookingId,
      qrOrDeviceInput: qrOrDeviceInput,
      studentId: leadStudent.studentId,
      studentName: name,
      actorTeacherId: actorTeacherId,
      actorTeacherName: actorTeacherName,
    );
  }

  /// Scans or checks in a returned device, validates expected cupboard/slot if provided,
  /// and automatically quarantines any Locked/Damaged/Missing device until IT repairs it.
  EquipmentActionResult returnDevice({
    required String qrOrDeviceInput,
    required EquipmentReturnCondition condition,
    String? expectedBookingId,
    String? confirmedSlotLabel,
    String? issueNote,
    required String actorTeacherId,
    required String actorTeacherName,
  }) {
    final deviceId = parseEquipmentQrPayload(qrOrDeviceInput);
    if (deviceId == null) {
      return const EquipmentActionResult(
        ok: false,
        message: 'Unrecognized device code.',
      );
    }
    final itemIdx = _items.indexWhere((i) => i.deviceId == deviceId);
    if (itemIdx == -1) {
      return EquipmentActionResult(
        ok: false,
        message: 'Device $deviceId is not in inventory.',
      );
    }
    final item = _items[itemIdx];
    if ((item.status != EquipmentStatus.checkedOut &&
            item.status != EquipmentStatus.overdue) ||
        item.assignedBookingId == null ||
        item.assignedTeacherId != actorTeacherId) {
      return const EquipmentActionResult(
        ok: false, message: 'This device is not in your active custody.');
    }
    if (confirmedSlotLabel == null || confirmedSlotLabel.trim().isEmpty) {
      return const EquipmentActionResult(
        ok: false, message: 'Confirm the device’s charging slot before returning.');
    }
    final bookingId = item.assignedBookingId;
    if (expectedBookingId != null &&
        item.assignedBookingId != null &&
        item.assignedBookingId != expectedBookingId) {
      return EquipmentActionResult(
        ok: false,
        message:
            '${item.label} belongs to ${item.assignedClassName ?? 'another booking'}, not this checkout.',
      );
    }
    if (confirmedSlotLabel.trim().toUpperCase() !=
        item.slotLabel.toUpperCase()) {
      return EquipmentActionResult(
        ok: false,
        message:
            'Wrong charging slot scanned: ${item.label} belongs in ${item.cartName} · ${item.slotLabel}.',
      );
    }

    final now = DateTime.now();
    final quarantined = condition.triggersQuarantine;
    final cleanNote = issueNote?.trim();
    final updatedItem = item.copyWith(
      status:
          quarantined ? EquipmentStatus.quarantined : EquipmentStatus.available,
      condition: condition,
      assignedBookingId: null,
      assignedTeacherId: null,
      assignedTeacherName: null,
      assignedClassId: null,
      assignedClassName: null,
      leadStudentId: null,
      leadStudentName: null,
      issueNote: quarantined
          ? (cleanNote?.isNotEmpty == true
              ? cleanNote
              : 'Flagged ${condition.label} on return')
          : null,
      updatedAt: now,
    );
    _items[itemIdx] = updatedItem;

    EquipmentBooking? updatedBooking;
    if (bookingId != null) {
      final bookingIdx = _bookings.indexWhere((b) => b.bookingId == bookingId);
      if (bookingIdx != -1) {
        final booking = _bookings[bookingIdx];
        final returnedSet = {
          ...booking.returnedDeviceIds,
          item.deviceId,
        }.toList();
        final allReturned = booking.checkedOutDeviceIds.every(
          returnedSet.contains,
        );
        updatedBooking = booking.copyWith(
          returnedDeviceIds: returnedSet,
          status:
              allReturned ? EquipmentBookingStatus.completed : booking.status,
          updatedAt: now,
        );
        _bookings[bookingIdx] = updatedBooking;
      }
    }

    _recordEvent(
      actorTeacherId: actorTeacherId,
      actorTeacherName: actorTeacherName,
      action: quarantined ? 'flagged' : 'returned',
      deviceId: item.deviceId,
      bookingId: bookingId,
      className: item.assignedClassName,
      leadStudentName: item.leadStudentName,
      slotLabel: item.slotLabel,
      detail: quarantined
          ? '${item.label} quarantined (${condition.label})${cleanNote?.isNotEmpty == true ? ': $cleanNote' : ''}.'
          : '${item.label} returned in good condition to ${item.cartName} ${item.slotLabel}.',
    );
    _commit();
    return EquipmentActionResult(
      ok: true,
      message: quarantined
          ? '${item.label} placed into quarantine (${condition.label}).'
          : '${item.label} returned to ${item.slotLabel}.',
      booking: updatedBooking,
      item: updatedItem,
    );
  }

  /// Evaluates past-due active bookings and surfaces overdue custody items cleanly.
  int refreshOverdue({
    DateTime? now,
    int Function(int period)? periodEndMinutesFromMidnight,
  }) {
    final clock = now ?? DateTime.now();
    final todayKey = formatDateKey(clock);
    final currentMinutes = clock.hour * 60 + clock.minute;
    int endMinute(int period) =>
        periodEndMinutesFromMidnight?.call(period) ?? (8 * 60 + period * 50);

    int overdueCount = 0;
    bool changed = false;
    for (int i = 0; i < _bookings.length; i++) {
      final b = _bookings[i];
      if (b.status != EquipmentBookingStatus.active ||
          b.outstandingCount == 0) {
        continue;
      }
      final isPastDate = b.dateKey.compareTo(todayKey) < 0;
      final isPastPeriodToday =
          b.dateKey == todayKey && currentMinutes > endMinute(b.period);
      if (isPastDate || isPastPeriodToday) {
        _bookings[i] = b.copyWith(
          status: EquipmentBookingStatus.overdue,
          updatedAt: clock,
        );
        changed = true;
        overdueCount++;
        for (int j = 0; j < _items.length; j++) {
          final item = _items[j];
          if (item.assignedBookingId == b.bookingId &&
              item.status == EquipmentStatus.checkedOut) {
            _items[j] = item.copyWith(
              status: EquipmentStatus.overdue,
              updatedAt: clock,
            );
          }
        }
      }
    }
    if (changed) _commit();
    return overdueCount;
  }

  /// Role-restricted Admin / IT repair action returning a quarantined or maintenance
  /// device back to the bookable inventory (or placing an available device into maintenance).
  EquipmentActionResult adminSetDeviceStatus({
    required User? actor,
    required String deviceId,
    required EquipmentStatus targetStatus,
    String? resolutionNote,
  }) {
    if (!canManageMaintenance(actor)) {
      return const EquipmentActionResult(
        ok: false,
        message:
            'Access restricted: equipment admin authorization is required.',
      );
    }
    final normalized =
        parseEquipmentQrPayload(deviceId) ?? deviceId.trim().toUpperCase();
    final idx = _items.indexWhere((item) => item.deviceId == normalized);
    if (idx == -1) {
      return EquipmentActionResult(
        ok: false,
        message: 'Device $deviceId not found.',
      );
    }
    final item = _items[idx];
    if (item.assignedBookingId != null &&
        (targetStatus == EquipmentStatus.available ||
            targetStatus == EquipmentStatus.maintenance)) {
      return EquipmentActionResult(
        ok: false,
        message:
            '${item.label} is still checked out and must be returned first.',
      );
    }

    final now = DateTime.now();
    final cleanNote = resolutionNote?.trim();
    final restored = item.copyWith(
      status: targetStatus,
      condition: targetStatus == EquipmentStatus.available
          ? EquipmentReturnCondition.good
          : item.condition,
      issueNote: targetStatus == EquipmentStatus.available
          ? null
          : (cleanNote?.isNotEmpty == true ? cleanNote : item.issueNote),
      updatedAt: now,
    );
    _items[idx] = restored;

    _recordEvent(
      actorTeacherId: actor!.userId,
      actorTeacherName: actor.fullName,
      action:
          targetStatus == EquipmentStatus.available ? 'repaired' : 'flagged',
      deviceId: restored.deviceId,
      slotLabel: restored.slotLabel,
      detail:
          '${restored.label} set to ${targetStatus.label} by ${actor.fullName}${cleanNote?.isNotEmpty == true ? ' ($cleanNote)' : ''}.',
    );
    _commit();
    return EquipmentActionResult(
      ok: true,
      message: '${restored.label} marked ${targetStatus.label}.',
      item: restored,
    );
  }

  static String formatDateKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  void _recordEvent({
    required String actorTeacherId,
    required String actorTeacherName,
    required String action,
    String? deviceId,
    String? bookingId,
    String? className,
    String? leadStudentName,
    String? slotLabel,
    required String detail,
  }) {
    final now = DateTime.now();
    _history.insert(
      0,
      EquipmentCustodyEvent(
        eventId: 'ev-${now.microsecondsSinceEpoch}-${++_sequence}',
        timestamp: now,
        actorTeacherId: actorTeacherId,
        actorTeacherName: actorTeacherName,
        action: action,
        deviceId: deviceId,
        bookingId: bookingId,
        className: className,
        leadStudentName: leadStudentName,
        slotLabel: slotLabel,
        detail: detail,
      ),
    );
    if (_history.length > 250) {
      _history.removeRange(250, _history.length);
    }
  }

  void _commit() {
    notifyListeners();
    unawaited(_persist());
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        jsonEncode({
          'items': _items.map((i) => i.toJson()).toList(growable: false),
          'bookings': _bookings.map((b) => b.toJson()).toList(growable: false),
          'history': _history.map((h) => h.toJson()).toList(growable: false),
        }),
      );
    } catch (_) {
      // Keep local runtime state responsive even if persistence is unavailable.
    }
  }

  void _applySnapshot(Map<String, dynamic> map) {
    final itemsRaw = map['items'] as List?;
    if (itemsRaw != null && itemsRaw.isNotEmpty) {
      _items
        ..clear()
        ..addAll(
          itemsRaw.map(
            (raw) =>
                EquipmentItem.fromJson(Map<String, dynamic>.from(raw as Map)),
          ),
        );
    } else {
      _seedDefaultInventory();
    }
    _bookings
      ..clear()
      ..addAll(
        (map['bookings'] as List? ?? const []).map(
          (raw) =>
              EquipmentBooking.fromJson(Map<String, dynamic>.from(raw as Map)),
        ),
      );
    _history
      ..clear()
      ..addAll(
        (map['history'] as List? ?? const []).map(
          (raw) => EquipmentCustodyEvent.fromJson(
            Map<String, dynamic>.from(raw as Map),
          ),
        ),
      );
  }
}
