enum EquipmentScanStatus {
  success,
  cancelled,
  noPhotoReceived,
  unsupported,
  unreadablePhoto,
  noQrFound,
  invalidLabel,
}

class EquipmentLabelScanResult {
  const EquipmentLabelScanResult({
    required this.status,
    this.rawValue,
    this.deviceId,
  });

  final EquipmentScanStatus status;
  final String? rawValue;
  final String? deviceId;
}

/// Restrict the QR centre to the middle half of the camera guide so a
/// neighbouring label clipped by the edge does not count as the target.
bool equipmentQrIsCentered(double x, double y) =>
    x >= 0.25 && x <= 0.75 && y >= 0.25 && y <= 0.75;
