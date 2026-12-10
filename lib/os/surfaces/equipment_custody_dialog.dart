import 'package:flutter/material.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/platform/equipment_camera_stub.dart'
    if (dart.library.js_interop) 'package:gradeflow/platform/equipment_camera_web.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';

class EquipmentCustodyDialog extends StatefulWidget {
  const EquipmentCustodyDialog({super.key, required this.booking, required this.student});
  final SharedEquipmentBooking booking;
  final String student;

  @override
  State<EquipmentCustodyDialog> createState() => _EquipmentCustodyDialogState();
}

class _EquipmentCustodyDialogState extends State<EquipmentCustodyDialog> {
  final device = TextEditingController();
  final slot = TextEditingController();
  String action = 'pickup', condition = 'good';
  String? feedback;

  @override
  void dispose() { device.dispose(); slot.dispose(); super.dispose(); }

  Future<void> scan() async {
    try {
      final label = await readEquipmentLabel();
      if (!mounted) return;
      final id = parseEquipmentQrPayload(label ?? '');
      if (id == null) {
        setState(() => feedback = 'No equipment label found. Enter the device code.');
      } else {
        device.text = id;
        setState(() => feedback = null);
      }
    } catch (_) {
      if (mounted) setState(() => feedback = 'Camera scanning unavailable. Enter the device code.');
    }
  }

  void confirm() {
    final id = parseEquipmentQrPayload(device.text);
    if (id == null || (action == 'return' && slot.text.trim().isEmpty)) {
      setState(() => feedback = 'Enter the device code and any required charging slot.');
      return;
    }
    Navigator.pop(context, <String,dynamic>{
      'action': action, 'deviceId': id, 'bookingId': widget.booking.id,
      if (action == 'assign') 'studentId': widget.student,
      if (action == 'return') 'slot': slot.text.trim().toUpperCase(),
      if (action == 'return') 'condition': condition,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Manage devices'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Wrap(children: [for (final item in {'pickup':'Pick up','assign':'Assign in class','return':'Return'}.entries)
        ChoiceChip(label: Text(item.value), selected: action == item.key,
            onSelected: (_) => setState(() { action = item.key; feedback = null; }))]),
      TextField(controller: device, decoration: const InputDecoration(labelText: 'Device code')),
      TextButton.icon(onPressed: scan, icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan label')),
      if (action == 'assign') Text('Assign to ${widget.student}'),
      if (action == 'return') ...[
        TextField(controller: slot, decoration: const InputDecoration(labelText: 'Charging slot')),
        DropdownButton<String>(value: condition,
          items: const [DropdownMenuItem(value:'good',child:Text('Good')),
            DropdownMenuItem(value:'damaged',child:Text('Damaged'))],
          onChanged: (v) => setState(() => condition = v!)),
      ],
      if (feedback != null) Text(feedback!),
    ])),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      FilledButton(onPressed: confirm, child: const Text('Confirm'))],
  );
}
