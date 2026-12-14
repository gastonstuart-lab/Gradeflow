import 'package:gradeflow/platform/equipment_camera_result.dart';

Future<EquipmentLabelScanResult> scanEquipmentLabel() async =>
    const EquipmentLabelScanResult(status: EquipmentScanStatus.unsupported);

Future<String?> readEquipmentLabel() async => null;

Future<List<String>> scanEquipmentLabelsBatch({
  required int targetCount,
  List<String> initialScanned = const [],
}) async =>
    List<String>.from(initialScanned);
