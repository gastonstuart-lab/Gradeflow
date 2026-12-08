enum EquipmentType {
  ipad,
  laptop;

  String get label => switch (this) {
        EquipmentType.ipad => 'iPad',
        EquipmentType.laptop => 'Laptop',
      };

  String get pluralLabel => switch (this) {
        EquipmentType.ipad => 'iPads',
        EquipmentType.laptop => 'Laptops',
      };
}

enum EquipmentStatus {
  available,
  reserved,
  checkedOut,
  overdue,
  quarantined,
  maintenance;

  String get label => switch (this) {
        EquipmentStatus.available => 'Available',
        EquipmentStatus.reserved => 'Reserved',
        EquipmentStatus.checkedOut => 'Checked out',
        EquipmentStatus.overdue => 'Overdue',
        EquipmentStatus.quarantined => 'Quarantined',
        EquipmentStatus.maintenance => 'Maintenance',
      };

  bool get isBookablePool =>
      this == EquipmentStatus.available ||
      this == EquipmentStatus.reserved ||
      this == EquipmentStatus.checkedOut;
}

enum EquipmentReturnCondition {
  good,
  locked,
  damaged,
  missing;

  String get label => switch (this) {
        EquipmentReturnCondition.good => 'Good',
        EquipmentReturnCondition.locked => 'Locked / Passcode',
        EquipmentReturnCondition.damaged => 'Damaged',
        EquipmentReturnCondition.missing => 'Missing',
      };

  bool get triggersQuarantine => this != EquipmentReturnCondition.good;
}

enum EquipmentBookingStatus {
  reserved,
  active,
  completed,
  overdue,
  cancelled;

  String get label => switch (this) {
        EquipmentBookingStatus.reserved => 'Reserved',
        EquipmentBookingStatus.active => 'Active custody',
        EquipmentBookingStatus.completed => 'Returned',
        EquipmentBookingStatus.overdue => 'Overdue',
        EquipmentBookingStatus.cancelled => 'Cancelled',
      };

  bool get occupiesPeriodCapacity =>
      this == EquipmentBookingStatus.reserved ||
      this == EquipmentBookingStatus.active ||
      this == EquipmentBookingStatus.overdue;
}

class EquipmentStudentAssignment {
  final String studentId;
  final String studentName;

  const EquipmentStudentAssignment({
    required this.studentId,
    required this.studentName,
  });

  Map<String, dynamic> toJson() => {
        'studentId': studentId,
        'studentName': studentName,
      };

  factory EquipmentStudentAssignment.fromJson(Map<String, dynamic> json) =>
      EquipmentStudentAssignment(
        studentId: json['studentId'] as String? ?? '',
        studentName: json['studentName'] as String? ?? '',
      );
}

class EquipmentItem {
  final String deviceId;
  final String label;
  final EquipmentType type;
  final String cartName;
  final String slotLabel;
  final EquipmentStatus status;
  final EquipmentReturnCondition condition;
  final String? assignedBookingId;
  final String? assignedTeacherId;
  final String? assignedTeacherName;
  final String? assignedClassId;
  final String? assignedClassName;
  final String? leadStudentId;
  final String? leadStudentName;
  final String? issueNote;
  final DateTime updatedAt;

  const EquipmentItem({
    required this.deviceId,
    required this.label,
    required this.type,
    required this.cartName,
    required this.slotLabel,
    required this.status,
    this.condition = EquipmentReturnCondition.good,
    this.assignedBookingId,
    this.assignedTeacherId,
    this.assignedTeacherName,
    this.assignedClassId,
    this.assignedClassName,
    this.leadStudentId,
    this.leadStudentName,
    this.issueNote,
    required this.updatedAt,
  });

  /// Encodes strictly the hardware device identifier — never student PII.
  String get qrPayload => 'GF-EQ:$deviceId';

  EquipmentItem copyWith({
    EquipmentStatus? status,
    EquipmentReturnCondition? condition,
    Object? assignedBookingId = _unset,
    Object? assignedTeacherId = _unset,
    Object? assignedTeacherName = _unset,
    Object? assignedClassId = _unset,
    Object? assignedClassName = _unset,
    Object? leadStudentId = _unset,
    Object? leadStudentName = _unset,
    Object? issueNote = _unset,
    DateTime? updatedAt,
  }) {
    return EquipmentItem(
      deviceId: deviceId,
      label: label,
      type: type,
      cartName: cartName,
      slotLabel: slotLabel,
      status: status ?? this.status,
      condition: condition ?? this.condition,
      assignedBookingId: assignedBookingId == _unset
          ? this.assignedBookingId
          : assignedBookingId as String?,
      assignedTeacherId: assignedTeacherId == _unset
          ? this.assignedTeacherId
          : assignedTeacherId as String?,
      assignedTeacherName: assignedTeacherName == _unset
          ? this.assignedTeacherName
          : assignedTeacherName as String?,
      assignedClassId: assignedClassId == _unset
          ? this.assignedClassId
          : assignedClassId as String?,
      assignedClassName: assignedClassName == _unset
          ? this.assignedClassName
          : assignedClassName as String?,
      leadStudentId: leadStudentId == _unset
          ? this.leadStudentId
          : leadStudentId as String?,
      leadStudentName: leadStudentName == _unset
          ? this.leadStudentName
          : leadStudentName as String?,
      issueNote: issueNote == _unset ? this.issueNote : issueNote as String?,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'label': label,
        'type': type.name,
        'cartName': cartName,
        'slotLabel': slotLabel,
        'status': status.name,
        'condition': condition.name,
        'assignedBookingId': assignedBookingId,
        'assignedTeacherId': assignedTeacherId,
        'assignedTeacherName': assignedTeacherName,
        'assignedClassId': assignedClassId,
        'assignedClassName': assignedClassName,
        'leadStudentId': leadStudentId,
        'leadStudentName': leadStudentName,
        'issueNote': issueNote,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory EquipmentItem.fromJson(Map<String, dynamic> json) => EquipmentItem(
        deviceId: json['deviceId'] as String,
        label: json['label'] as String,
        type: EquipmentType.values.byName(json['type'] as String),
        cartName: json['cartName'] as String,
        slotLabel: json['slotLabel'] as String,
        status: EquipmentStatus.values.byName(json['status'] as String),
        condition: EquipmentReturnCondition.values
            .byName(json['condition'] as String? ?? 'good'),
        assignedBookingId: json['assignedBookingId'] as String?,
        assignedTeacherId: json['assignedTeacherId'] as String?,
        assignedTeacherName: json['assignedTeacherName'] as String?,
        assignedClassId: json['assignedClassId'] as String?,
        assignedClassName: json['assignedClassName'] as String?,
        leadStudentId: json['leadStudentId'] as String?,
        leadStudentName: json['leadStudentName'] as String?,
        issueNote: json['issueNote'] as String?,
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );
}

class EquipmentBooking {
  final String bookingId;
  final String teacherId;
  final String teacherName;
  final String classId;
  final String className;
  final String dateKey;
  final int period;
  final EquipmentType resourceType;
  final int requestedQuantity;
  final List<String> checkedOutDeviceIds;
  final List<String> returnedDeviceIds;
  final Map<String, EquipmentStudentAssignment> studentAssignments;
  final EquipmentBookingStatus status;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const EquipmentBooking({
    required this.bookingId,
    required this.teacherId,
    required this.teacherName,
    required this.classId,
    required this.className,
    required this.dateKey,
    required this.period,
    required this.resourceType,
    required this.requestedQuantity,
    this.checkedOutDeviceIds = const [],
    this.returnedDeviceIds = const [],
    this.studentAssignments = const {},
    this.status = EquipmentBookingStatus.reserved,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  int get outstandingCount =>
      checkedOutDeviceIds.where((id) => !returnedDeviceIds.contains(id)).length;

  int get remainingToCheckoutCount =>
      (requestedQuantity - checkedOutDeviceIds.length).clamp(0, requestedQuantity);

  EquipmentBooking copyWith({
    List<String>? checkedOutDeviceIds,
    List<String>? returnedDeviceIds,
    Map<String, EquipmentStudentAssignment>? studentAssignments,
    EquipmentBookingStatus? status,
    Object? notes = _unset,
    DateTime? updatedAt,
  }) {
    return EquipmentBooking(
      bookingId: bookingId,
      teacherId: teacherId,
      teacherName: teacherName,
      classId: classId,
      className: className,
      dateKey: dateKey,
      period: period,
      resourceType: resourceType,
      requestedQuantity: requestedQuantity,
      checkedOutDeviceIds: checkedOutDeviceIds ?? this.checkedOutDeviceIds,
      returnedDeviceIds: returnedDeviceIds ?? this.returnedDeviceIds,
      studentAssignments: studentAssignments ?? this.studentAssignments,
      status: status ?? this.status,
      notes: notes == _unset ? this.notes : notes as String?,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'bookingId': bookingId,
        'teacherId': teacherId,
        'teacherName': teacherName,
        'classId': classId,
        'className': className,
        'dateKey': dateKey,
        'period': period,
        'resourceType': resourceType.name,
        'requestedQuantity': requestedQuantity,
        'checkedOutDeviceIds': checkedOutDeviceIds,
        'returnedDeviceIds': returnedDeviceIds,
        'studentAssignments': studentAssignments.map(
          (k, v) => MapEntry(k, v.toJson()),
        ),
        'status': status.name,
        'notes': notes,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory EquipmentBooking.fromJson(Map<String, dynamic> json) =>
      EquipmentBooking(
        bookingId: json['bookingId'] as String,
        teacherId: json['teacherId'] as String,
        teacherName: json['teacherName'] as String,
        classId: json['classId'] as String,
        className: json['className'] as String,
        dateKey: json['dateKey'] as String,
        period: json['period'] as int,
        resourceType: EquipmentType.values.byName(json['resourceType'] as String),
        requestedQuantity: json['requestedQuantity'] as int,
        checkedOutDeviceIds: List<String>.from(
          json['checkedOutDeviceIds'] as List? ?? const [],
        ),
        returnedDeviceIds: List<String>.from(
          json['returnedDeviceIds'] as List? ?? const [],
        ),
        studentAssignments: (json['studentAssignments'] as Map? ?? const {}).map(
          (k, v) => MapEntry(
            k.toString(),
            EquipmentStudentAssignment.fromJson(
              Map<String, dynamic>.from(v as Map),
            ),
          ),
        ),
        status: EquipmentBookingStatus.values.byName(json['status'] as String),
        notes: json['notes'] as String?,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );
}

class EquipmentCustodyEvent {
  final String eventId;
  final DateTime timestamp;
  final String actorTeacherId;
  final String actorTeacherName;
  final String action;
  final String? deviceId;
  final String? bookingId;
  final String? className;
  final String? leadStudentName;
  final String? slotLabel;
  final String detail;

  const EquipmentCustodyEvent({
    required this.eventId,
    required this.timestamp,
    required this.actorTeacherId,
    required this.actorTeacherName,
    required this.action,
    this.deviceId,
    this.bookingId,
    this.className,
    this.leadStudentName,
    this.slotLabel,
    required this.detail,
  });

  Map<String, dynamic> toJson() => {
        'eventId': eventId,
        'timestamp': timestamp.toIso8601String(),
        'actorTeacherId': actorTeacherId,
        'actorTeacherName': actorTeacherName,
        'action': action,
        'deviceId': deviceId,
        'bookingId': bookingId,
        'className': className,
        'leadStudentName': leadStudentName,
        'slotLabel': slotLabel,
        'detail': detail,
      };

  factory EquipmentCustodyEvent.fromJson(Map<String, dynamic> json) =>
      EquipmentCustodyEvent(
        eventId: json['eventId'] as String,
        timestamp: DateTime.parse(json['timestamp'] as String),
        actorTeacherId: json['actorTeacherId'] as String,
        actorTeacherName: json['actorTeacherName'] as String,
        action: json['action'] as String,
        deviceId: json['deviceId'] as String?,
        bookingId: json['bookingId'] as String?,
        className: json['className'] as String?,
        leadStudentName: json['leadStudentName'] as String?,
        slotLabel: json['slotLabel'] as String?,
        detail: json['detail'] as String,
      );
}

const Object _unset = Object();

/// Extracts a normalized hardware device ID from a QR payload or manual label.
/// Never reads or accepts embedded student PII.
String? parseEquipmentQrPayload(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('GF-EQ:')) {
    final rest = trimmed.substring(6).trim();
    if (rest.isEmpty || rest.contains('|') || rest.contains(' ')) return null;
    return rest.toUpperCase();
  }
  final upper = trimmed.toUpperCase();
  if (RegExp(r'^(IPAD|LAPTOP)-\d{2}$').hasMatch(upper)) {
    return upper;
  }
  final ipadSpace = RegExp(r'^IPAD\s*(\d{1,2})$').firstMatch(upper);
  if (ipadSpace != null) {
    final num = int.tryParse(ipadSpace.group(1)!);
    if (num != null && num >= 1 && num <= 48) {
      return 'IPAD-${num.toString().padLeft(2, '0')}';
    }
  }
  final laptopSpace = RegExp(r'^LAPTOP\s*(\d{1,2})$').firstMatch(upper);
  if (laptopSpace != null) {
    final num = int.tryParse(laptopSpace.group(1)!);
    if (num != null && num >= 1 && num <= 15) {
      return 'LAPTOP-${num.toString().padLeft(2, '0')}';
    }
  }
  return null;
}
