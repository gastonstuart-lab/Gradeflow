import 'package:flutter/material.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/os/os_palette.dart';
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
  String action = 'pickup', condition = 'good';
  String? feedback;
  String? student;
  bool scanning = false;

  @override
  void dispose() {
    device.dispose();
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
            !['constructor', 'prototype', '__proto__'].contains(candidate)
        ? candidate
        : null;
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
      final id = resourceId(result.rawValue ?? result.deviceId ?? '');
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
        setState(
          () => feedback = 'Camera scanning unavailable. Enter the device code.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => scanning = false);
      }
    }
  }

  List<SharedEquipmentCustodyItem> get _heldItems => widget.booking.custodyItems
      .where((item) => item.state != 'returned')
      .toList(growable: false);

  SharedEquipmentCustodyItem? _matchedCustodyItem() {
    final id = resourceId(device.text);
    if (id == null) return null;
    for (final item in widget.booking.custodyItems) {
      if (item.deviceId == id && item.state != 'returned') return item;
    }
    for (final item in widget.booking.custodyItems) {
      if (item.deviceId == id) return item;
    }
    return null;
  }

  String _formatDeviceLabel(String deviceId) {
    final upper = deviceId.toUpperCase();
    if (upper.startsWith('IPAD-')) {
      return 'iPad ${deviceId.substring(5)}';
    }
    if (upper.startsWith('LAPTOP-')) {
      return 'Laptop ${deviceId.substring(7)}';
    }
    return deviceId;
  }

  void confirm() {
    final id = resourceId(device.text);
    if (id == null) {
      setState(() => feedback = 'Enter or scan the device code.');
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
      if (action == 'return') 'condition': condition,
    });
  }

  String get _stepHint => switch (action) {
        'assign' =>
          'Optional: link an already collected device to a lead pupil for this lesson.',
        'return' =>
          'Scan the device label, place it in its assigned slot, then confirm the return.',
        _ =>
          'Collect hardware into teacher custody at the cart (no pupil selection needed).',
      };

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AlertDialog(
      title: const Text('Manage devices'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final item in {
                    'pickup': 'Pick up',
                    'assign': 'Assign in class',
                    'return': 'Return',
                  }.entries)
                    ChoiceChip(
                      label: Text(item.value),
                      selected: action == item.key,
                      onSelected: (_) => setState(() {
                        action = item.key;
                        feedback = null;
                        if (action != 'pickup' &&
                            device.text.trim().isEmpty &&
                            _heldItems.length == 1) {
                          final only = _heldItems.first.deviceId;
                          device.value = TextEditingValue(
                            text: only,
                            selection:
                                TextSelection.collapsed(offset: only.length),
                          );
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _stepHint,
                style: TextStyle(
                  color: OSColors.textSecondary(dark),
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 12),
              if (action != 'pickup' && _heldItems.isNotEmpty) ...[
                Text(
                  action == 'assign'
                      ? 'Collected devices (tap to assign without re-scanning):'
                      : 'Collected devices (tap to return):',
                  style: TextStyle(
                    color: OSColors.textSecondary(dark),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final held in _heldItems)
                      ChoiceChip(
                        label: Text(_formatDeviceLabel(held.deviceId)),
                        selected: resourceId(device.text) == held.deviceId,
                        onSelected: (_) => setState(() {
                          device.value = TextEditingValue(
                            text: held.deviceId,
                            selection: TextSelection.collapsed(
                              offset: held.deviceId.length,
                            ),
                          );
                          feedback = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: device,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Device code',
                  border: OutlineInputBorder(),
                ),
              ),
              if (action == 'pickup' || _heldItems.isEmpty) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: scanning ? null : scan,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: Text(scanning ? 'Scanning...' : 'Scan label'),
                  ),
                ),
              ],
              if (scanning) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
              ],
              if (action == 'assign') ...[
                const SizedBox(height: 12),
                if (widget.booking.roster.isEmpty)
                  const Text(
                    'No active students in this class. You can still return devices.',
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: student,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Lead student',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final s in widget.booking.roster)
                        DropdownMenuItem(value: s.id, child: Text(s.label)),
                    ],
                    onChanged: (value) => setState(() => student = value),
                  ),
              ],
              if (action == 'return') ...[
                if (_matchedCustodyItem()?.assignedSlot != null) ...[
                  const SizedBox(height: 12),
                  Builder(
                    builder: (context) {
                      final item = _matchedCustodyItem()!;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: OSColors.cyan.withValues(alpha: dark ? 0.14 : 0.10),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: OSColors.cyan.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Please return ${_formatDeviceLabel(item.deviceId)} to slot ${item.assignedSlot}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Return records the device, teacher, time, and condition (slot placement is not verified).',
                              style: TextStyle(
                                color: OSColors.textSecondary(dark),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 12),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Return condition',
                    border: OutlineInputBorder(),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isDense: true,
                      isExpanded: true,
                      value: condition,
                      items: const [
                        DropdownMenuItem(value: 'good', child: Text('Good')),
                        DropdownMenuItem(
                          value: 'damaged',
                          child: Text('Damaged'),
                        ),
                        DropdownMenuItem(
                          value: 'locked',
                          child: Text('Locked'),
                        ),
                      ],
                      onChanged: (v) => setState(() => condition = v!),
                    ),
                  ),
                ),
              ],
              if (feedback != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: OSColors.coral.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: OSColors.coral.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    feedback!,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: confirm,
          child: Text(action == 'return' ? 'Confirm return' : 'Confirm'),
        ),
      ],
    );
  }
}
