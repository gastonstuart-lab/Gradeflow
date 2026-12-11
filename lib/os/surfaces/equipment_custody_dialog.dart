import 'package:flutter/material.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/platform/equipment_camera_stub.dart'
    if (dart.library.js_interop) 'package:gradeflow/platform/equipment_camera_web.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';

class EquipmentCustodyDialog extends StatefulWidget {
  const EquipmentCustodyDialog({super.key, required this.booking});
  final SharedEquipmentBooking booking;

  @override
  State<EquipmentCustodyDialog> createState() => _EquipmentCustodyDialogState();
}

class _EquipmentCustodyDialogState extends State<EquipmentCustodyDialog> {
  final device = TextEditingController();
  final slot = TextEditingController();
  String action = 'pickup', condition = 'good';
  String? feedback;
  String? student;

  @override
  void dispose() {
    device.dispose();
    slot.dispose();
    super.dispose();
  }

  String? resourceId(String raw) {
    final trimmed = raw.trim();
    // Existing device aliases remain supported. A resource can also have any
    // server-valid stable hardware ID, not just the original device prefixes.
    final parsed = parseEquipmentQrPayload(trimmed);
    final candidate = trimmed.startsWith('GF-EQ:')
        ? trimmed.substring(6)
        : parsed ?? trimmed.toUpperCase();
    return RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(candidate) &&
        !['constructor','prototype','__proto__'].contains(candidate)
        ? candidate : null;
  }

  Future<void> scan() async {
    try {
      final label = await readEquipmentLabel();
      if (!mounted) return;
      final id = resourceId(label ?? '');
      if (id == null) {
        setState(() =>
            feedback = 'No equipment label found. Enter the device code.');
      } else {
        device.text = id;
        setState(() => feedback = null);
      }
    } catch (_) {
      if (mounted)
        setState(() =>
            feedback = 'Camera scanning unavailable. Enter the device code.');
    }
  }

  void confirm() {
    final id = resourceId(device.text);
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
              onPressed: scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan label')),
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
          if (feedback != null) Text(feedback!),
        ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
          FilledButton(onPressed: confirm, child: const Text('Confirm'))
        ],
      );
}
