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
