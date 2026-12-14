import 'package:flutter/material.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/platform/equipment_camera_result.dart';
import 'package:gradeflow/platform/equipment_camera_stub.dart'
    if (dart.library.js_interop) 'package:gradeflow/platform/equipment_camera_web.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';

class EquipmentCustodyDialog extends StatefulWidget {
  const EquipmentCustodyDialog({
    super.key,
    required this.booking,
    this.onScanLabel,
  });

  final SharedEquipmentBooking booking;
  final Future<EquipmentLabelScanResult> Function()? onScanLabel;

  @override
  State<EquipmentCustodyDialog> createState() => _EquipmentCustodyDialogState();
}

class _EquipmentCustodyDialogState extends State<EquipmentCustodyDialog> {
  final device = TextEditingController();
  final slot = TextEditingController();
  String action = 'pickup', condition = 'good';
  String? feedback;
  String? student;
  bool scanning = false;

  @override
  void dispose() {
    device.dispose();
    slot.dispose();
    super.dispose();
  }

  String _messageForFailure(EquipmentLabelScanResult result) {
    switch (result.status) {
      case EquipmentScanStatus.cancelled:
        return 'Camera closed before a photo was taken. Tap Scan label to retry or enter the device code.';
      case EquipmentScanStatus.noPhotoReceived:
        return 'No photo reached the app. Tap Scan label to retry or enter the device code.';
      case EquipmentScanStatus.unsupported:
        return 'Camera scanning unavailable. Enter the device code.';
      case EquipmentScanStatus.unreadablePhoto:
        return 'Could not read the captured photo. Tap Scan label to retry or enter the device code.';
      case EquipmentScanStatus.noQrFound:
        return 'Photo received, but no QR code was found. Hold the label steady and tap Scan label to retry, or enter the device code.';
      case EquipmentScanStatus.invalidLabel:
        return 'QR code read, but it is not a GradeFlow device label. Tap Scan label to retry or enter the device code.';
      case EquipmentScanStatus.success:
        return '';
    }
  }

  Future<void> scan() async {
    if (scanning) return;
    setState(() {
      scanning = true;
      feedback = null;
    });
    try {
      final result = await (widget.onScanLabel ?? scanEquipmentLabel)();
      if (!mounted) return;
      if (result.status != EquipmentScanStatus.success) {
        setState(() => feedback = _messageForFailure(result));
        return;
      }
      final id = result.deviceId ??
          parseEquipmentQrPayload(result.rawValue ?? '');
      if (id == null || id.isEmpty) {
        setState(() => feedback =
            'QR code decoded, but no valid device code was found. Tap Scan label to retry or enter the device code.');
        return;
      }
      device.value = TextEditingValue(
        text: id,
        selection: TextSelection.collapsed(offset: id.length),
      );
      if (device.text != id) {
        setState(() => feedback =
            'Could not update the device field. Tap Scan label to retry or enter the device code.');
        return;
      }
      setState(() => feedback = null);
    } catch (_) {
      if (mounted) {
        setState(() =>
            feedback = 'Camera scanning unavailable. Enter the device code.');
      }
    } finally {
      if (mounted) {
        setState(() => scanning = false);
      }
    }
  }

  void confirm() {
    final id = parseEquipmentQrPayload(device.text);
    if (id == null || (action == 'return' && slot.text.trim().isEmpty)) {
      setState(() =>
          feedback = 'Enter the device code and any required charging slot.');
      return;
    }
    if (action == 'assign' &&
        !widget.booking.roster.any((s) => s.id == student)) {
      setState(() => feedback = 'Choose a lead student from this class.');
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'action': action,
      'deviceId': id,
      'bookingId': widget.booking.id,
      if (action == 'assign') 'studentId': student,
      if (action == 'return') 'slot': slot.text.trim().toUpperCase(),
      if (action == 'return') 'condition': condition,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Manage devices'),
        content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          Wrap(children: [
            for (final item in {
              'pickup': 'Pick up',
              'assign': 'Assign in class',
              'return': 'Return'
            }.entries)
              ChoiceChip(
                  label: Text(item.value),
                  selected: action == item.key,
                  onSelected: (_) => setState(() {
                        action = item.key;
                        feedback = null;
                      }))
          ]),
          TextField(
              controller: device,
              decoration: const InputDecoration(labelText: 'Device code')),
          TextButton.icon(
              onPressed: scanning ? null : scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(scanning ? 'Scanning...' : 'Scan label')),
          if (scanning) const LinearProgressIndicator(),
          if (action == 'assign') ...[
            if (widget.booking.roster.isEmpty)
              const Text(
                  'No active students in this class. You can still return devices.')
            else
              DropdownButtonFormField<String>(
                initialValue: student,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Lead student'),
                items: [
                  for (final s in widget.booking.roster)
                    DropdownMenuItem(value: s.id, child: Text(s.label))
                ],
                onChanged: (value) => setState(() => student = value),
              ),
          ],
          if (action == 'return') ...[
            TextField(
                controller: slot,
                decoration: const InputDecoration(labelText: 'Charging slot')),
            DropdownButton<String>(
                value: condition,
                items: const [
                  DropdownMenuItem(value: 'good', child: Text('Good')),
                  DropdownMenuItem(value: 'damaged', child: Text('Damaged')),
                  DropdownMenuItem(value: 'locked', child: Text('Locked'))
                ],
                onChanged: (v) => setState(() => condition = v!)),
          ],
          if (feedback != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                feedback!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
          FilledButton(onPressed: confirm, child: const Text('Confirm'))
        ],
      );
}
