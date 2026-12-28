import 'package:flutter/material.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/platform/equipment_camera_result.dart';
import 'package:gradeflow/platform/equipment_camera_stub.dart'
    if (dart.library.js_interop) 'package:gradeflow/platform/equipment_camera_web.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';
import 'package:uuid/uuid.dart';

class EquipmentCustodyDialog extends StatefulWidget {
  const EquipmentCustodyDialog({
    super.key,
    required this.booking,
    this.onScanLabel,
    this.onScanBatch,
    this.onSubmit,
    this.slots = const [],
    this.openPeriod,
  });

  final SharedEquipmentBooking booking;
  final Future<EquipmentLabelScanResult> Function()? onScanLabel;
  final Future<List<String>> Function(
    int targetCount,
    List<String> initialScanned,
  )? onScanBatch;
  final Future<SharedEquipmentBooking> Function(
    Map<String, dynamic> command,
    String operationId,
  )? onSubmit;
  final List<SharedEquipmentSlot> slots;
  final int? openPeriod;

  @override
  State<EquipmentCustodyDialog> createState() => _EquipmentCustodyDialogState();
}

class _EquipmentCustodyDialogState extends State<EquipmentCustodyDialog> {
  final device = TextEditingController();
  String action = 'pickup', condition = 'good';
  String? feedback;
  String? ackMessage;
  String? rejectedDeviceId;
  String? student;
  String? _deviceSelection;
  String? get _enteredId => _deviceSelection ?? resourceId(device.text);
  bool scanning = false;
  bool submitting = false;
  final _pickupIds = <String>[];
  final _returnIds = <String>[];
  final _returnConditions = <String, String>{};
  final _returnOperations = <String, String>{};
  final _returnFailures = <String, String>{};
  SharedEquipmentBooking? _updatedBooking;
  SharedEquipmentBooking get _booking => _updatedBooking ?? widget.booking;
  List<String> get scannedBatch => action == 'return' ? _returnIds : _pickupIds;
  static final _deviceParts = RegExp(r'[0-9]+|[^0-9]+');

  @override
  void initState() {
    super.initState();
    if (_heldItems.isNotEmpty && _remainingToCollect == 0) action = 'return';
  }

  int _compareIds(String left, String right) {
    final a = _deviceParts.allMatches(left.toUpperCase()).iterator;
    final b = _deviceParts.allMatches(right.toUpperCase()).iterator;
    while (a.moveNext()) {
      if (!b.moveNext()) return 1;
      final x = a.current.group(0)!;
      final y = b.current.group(0)!;
      final numX = BigInt.tryParse(x);
      final numY = BigInt.tryParse(y);
      final order =
          numX != null && numY != null ? numX.compareTo(numY) : x.compareTo(y);
      if (order != 0) return order;
    }
    return b.moveNext() ? -1 : left.compareTo(right);
  }

  List<String> get _orderedIds => scannedBatch.toList()..sort(_compareIds);
  bool get _editable => !scanning && !submitting;
  String? _pendingOperationId;

  @override
  void dispose() {
    device.dispose();
    super.dispose();
  }

  bool _validDeviceId(String id) =>
      RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(id) &&
      !['constructor', 'prototype', '__proto__'].contains(id);

  String? resourceId(String raw) {
    if (_heldItems.any((item) => item.deviceId == raw.trim()))
      return raw.trim();
    final trimmed = raw.trim();
    // Existing device aliases remain supported. A resource can also have any
    // server-valid stable hardware ID, not just the original device prefixes.
    final parsed = parseEquipmentQrPayload(trimmed);
    final candidate =
        trimmed.startsWith('GF-EQ:') ? trimmed.substring(6) : parsed ?? trimmed;
    return _validDeviceId(candidate) ? candidate : null;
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

  int get _totalRequested {
    var total = 0;
    for (final v in widget.booking.quantities.quantities.values) {
      total += v;
    }
    return total;
  }

  int get _remainingToCollect {
    final byType = remainingEquipmentPickupByType(_booking, widget.openPeriod);
    if (byType != null) return byType.values.fold(0, (sum, n) => sum + n);
    if (_booking.status == 'completed') return 0;
    final remaining = _totalRequested - _heldItems.length;
    return remaining > 0 ? remaining : 0;
  }

  bool get _isBatchMode =>
      (action == 'pickup' && _remainingToCollect > 1) ||
      (action == 'return' && (_heldItems.length > 1 || _returnIds.isNotEmpty));

  int get _scanTarget =>
      action == 'return' ? _heldItems.length : _remainingToCollect;

  bool _canQueue(String id) {
    final held = _heldItems.any((item) => item.deviceId == id);
    return action == 'return' ? held : !held;
  }

  void _addToBatch(String raw) {
    final id = resourceId(raw);
    if (id == null) {
      setState(() => feedback = 'Enter or scan a valid device code.');
      return;
    }
    if (!_canQueue(id)) {
      setState(() => feedback = action == 'return'
          ? '$id is not in this booking’s custody.'
          : '$id is already in this booking’s custody.');
      return;
    }
    if (scannedBatch.contains(id)) {
      setState(() {
        ackMessage = '$id already scanned (counted once).';
        feedback = null;
      });
      return;
    }
    if (scannedBatch.length >= _scanTarget) {
      setState(() => feedback = 'The device list is full.');
      return;
    }
    setState(() {
      scannedBatch.add(id);
      _pendingOperationId = null;
      rejectedDeviceId = null;
      feedback = null;
      ackMessage = 'Accepted $id (${scannedBatch.length} of $_scanTarget)';
      device.clear();
      _deviceSelection = null;
    });
  }

  Future<void> scan() async {
    if (scanning || submitting) return;
    setState(() {
      scanning = true;
      feedback = null;
      ackMessage = null;
    });
    try {
      if (_scanTarget > 0 && widget.onScanLabel == null) {
        if (scannedBatch.length >= _scanTarget) return;
        final before = scannedBatch.length;
        final existing = scannedBatch.toList();
        final target = _scanTarget;
        final updated = await (widget.onScanBatch ??
            (target, initial) => scanEquipmentLabelsBatch(
                  targetCount: target,
                  initialScanned: initial,
                  acceptsDevice: _canQueue,
                ))(target, existing);
        if (!mounted) return;
        final unique = <String>[];
        final seen = <String>{};
        for (final id in [...existing, ...updated]) {
          if (unique.length >= target) break;
          if (_validDeviceId(id) && _canQueue(id) && seen.add(id)) {
            unique.add(id);
          }
        }
        if (!_isBatchMode && unique.isNotEmpty) {
          final id = unique.single;
          setState(() {
            if (_enteredId != id) _pendingOperationId = null;
            device.text = id;
            _deviceSelection = id;
          });
          return;
        }
        setState(() {
          if (unique.length != scannedBatch.length ||
              !unique
                  .asMap()
                  .entries
                  .every((e) => scannedBatch[e.key] == e.value)) {
            _pendingOperationId = null;
            rejectedDeviceId = null;
          }
          scannedBatch
            ..clear()
            ..addAll(unique);
          if (unique.length > before) {
            ackMessage =
                'Accepted ${unique.length - before} label(s) (${unique.length} of $target).';
          }
        });
        return;
      }
      final result = await (widget.onScanLabel ?? scanEquipmentLabel)();
      if (!mounted) return;
      if (result.status != EquipmentScanStatus.success) {
        setState(() => feedback = _messageForFailure(result));
        return;
      }
      final id = result.deviceId;
      if (_isBatchMode && id != null && _validDeviceId(id)) {
        _addToBatch(id);
        return;
      }
      if (id == null || !_validDeviceId(id)) {
        setState(() => feedback =
            'QR code decoded, but no valid device code was found. Tap Scan label to retry or enter the device code.');
        return;
      }
      if (_enteredId != id) _pendingOperationId = null;
      device.value = TextEditingValue(
        text: id,
        selection: TextSelection.collapsed(offset: id.length),
      );
      if (device.text != id) {
        setState(() => feedback =
            'Could not update the device field. Tap Scan label to retry or enter the device code.');
        return;
      }
      setState(() {
        _deviceSelection = id;
        feedback = null;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              feedback = 'Camera scanning unavailable. Enter the device code.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => scanning = false);
      }
    }
  }

  List<SharedEquipmentCustodyItem> get _heldItems =>
      _booking.custodyItems.where((item) => item.state != 'returned').toList()
        ..sort((a, b) => _compareIds(a.deviceId, b.deviceId));

  SharedEquipmentCustodyItem? _matchedCustodyItem() {
    final id = _enteredId;
    if (id == null) return null;
    for (final item in _booking.custodyItems) {
      if (item.deviceId == id && item.state != 'returned') return item;
    }
    for (final item in _booking.custodyItems) {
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

  Future<void> confirm() async {
    if (!_editable) return;
    if (action == 'return' && _isBatchMode && widget.onSubmit != null) {
      await _confirmReturns();
      return;
    }
    Map<String, dynamic> command;
    if (action == 'pickup' && _isBatchMode && scannedBatch.isNotEmpty) {
      if (device.text.trim().isNotEmpty) {
        setState(() => feedback = 'Tap Add to include the manual device code.');
        return;
      }
      command = <String, dynamic>{
        'action': 'pickup',
        'deviceIds': _orderedIds,
        'bookingId': widget.booking.id,
      };
    } else {
      final id = _enteredId;
      if (id == null) {
        setState(() => feedback = 'Enter or scan the device code.');
        return;
      }
      if (action == 'return' && _heldItems.isNotEmpty && !_canQueue(id)) {
        setState(() => feedback = '$id is not in this booking’s custody.');
        return;
      }
      if (action == 'assign' &&
          !widget.booking.roster.any((s) => s.id == student)) {
        setState(() => feedback = 'Choose a lead student from this class.');
        return;
      }
      command = <String, dynamic>{
        'action': action,
        'deviceId': id,
        'bookingId': widget.booking.id,
        if (action == 'assign') 'studentId': student,
        if (action == 'return') 'condition': condition,
      };
    }

    if (widget.onSubmit == null) {
      Navigator.pop(context, command);
      return;
    }

    _pendingOperationId ??= const Uuid().v4();
    setState(() {
      submitting = true;
      feedback = null;
    });
    try {
      final updated = await widget.onSubmit!(command, _pendingOperationId!);
      if (!mounted) return;
      if (action == 'pickup') {
        _updatedBooking = updated;
        if (_remainingToCollect == 0) {
          Navigator.pop(context, updated);
          return;
        }
        setState(() {
          _pickupIds.clear();
          _clearEntry();
          submitting = false;
          ackMessage = 'Pickup confirmed. $_remainingToCollect remaining.';
        });
      } else {
        Navigator.pop(context, updated);
      }
    } on SharedEquipmentFailure catch (e) {
      if (!mounted) return;
      final bad = scannedBatch.cast<String?>().firstWhere(
            (id) => id != null && e.message.contains(id),
            orElse: () => null,
          );
      setState(() {
        feedback = e.message;
        rejectedDeviceId = bad;
        submitting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        feedback =
            'Could not confirm the equipment update. Tap Confirm to retry safely.';
        submitting = false;
      });
    }
  }

  void _clearEntry() {
    device.clear();
    _deviceSelection = null;
    _pendingOperationId = null;
    rejectedDeviceId = null;
    feedback = null;
    ackMessage = null;
    condition = 'good';
  }

  Future<void> _confirmReturns() async {
    if (device.text.trim().isNotEmpty) {
      setState(() => feedback = 'Tap Add to include the manual device code.');
      return;
    }
    if (_returnIds.isEmpty) {
      setState(() => feedback = 'Scan or select the devices to return.');
      return;
    }

    final ids = _orderedIds;
    setState(() {
      submitting = true;
      feedback = null;
      ackMessage = null;
    });
    for (final id in ids) {
      try {
        final operationId = _returnOperations.putIfAbsent(
          id,
          () => const Uuid().v4(),
        );
        final updated = await widget.onSubmit!(
          {
            'action': 'return',
            'bookingId': widget.booking.id,
            'deviceId': id,
            'condition': _returnConditions[id] ?? 'good',
          },
          operationId,
        );
        if (!mounted) return;
        setState(() {
          _updatedBooking = updated;
          _returnIds.remove(id);
          _returnFailures.remove(id);
          _returnOperations.remove(id);
          _returnConditions.remove(id);
        });
      } catch (error) {
        if (!mounted) return;
        setState(() => _returnFailures[id] = error is SharedEquipmentFailure
            ? error.message
            : 'Return not confirmed. Retry this device.');
      }
    }
    if (!mounted) return;
    if (_returnFailures.isEmpty && _heldItems.isEmpty) {
      Navigator.pop(context, _updatedBooking);
      return;
    }
    setState(() {
      submitting = false;
      if (_returnFailures.isEmpty) {
        ackMessage =
            '${ids.length} returned. ${_heldItems.length} still in custody.';
      } else {
        final remaining = _returnIds.length;
        feedback =
            '${ids.length - remaining} returned. $remaining need attention.';
      }
    });
  }

  String? get _pickupWindowSummary {
    if (widget.slots.isEmpty) return null;
    final parts = <String>[];
    for (final p in widget.booking.periods) {
      final slot = widget.slots.where((s) => s.period == p).firstOrNull;
      final range = slot?.timeRangeLabel;
      parts.add(range == null ? 'P$p' : 'P$p ($range)');
    }
    return parts.isEmpty ? null : parts.join(', ');
  }

  String get _stepHint => switch (action) {
        'assign' =>
          'Optional: link an already collected device to a lead pupil for this lesson.',
        'return' =>
          'Scan or select devices, check their conditions, then confirm the return.',
        _ =>
          'Collect hardware into teacher custody at the cart (no pupil selection needed).',
      };

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final dialog = AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: const Text('Manage devices'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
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
                      onSelected: !_editable ||
                              action == item.key ||
                              (item.key == 'pickup' && _remainingToCollect == 0)
                          ? null
                          : (_) => setState(() {
                                action = item.key;
                                _clearEntry();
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
              if (action == 'pickup' && _pickupWindowSummary != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: OSColors.cyan.withValues(alpha: dark ? 0.12 : 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: OSColors.cyan.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    'Pickup window: $_pickupWindowSummary'
                    '${widget.openPeriod != null ? ' · Open now: P${widget.openPeriod}' : ''}',
                    style: TextStyle(
                      color: OSColors.text(dark),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              if (action != 'assign' &&
                  (action != 'pickup' || _remainingToCollect > 0)) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: (scanning || submitting) ? null : scan,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: Text(
                      scanning
                          ? 'Scanning...'
                          : (_isBatchMode ? 'Scan labels' : 'Scan label'),
                    ),
                  ),
                ),
              ],
              if (_isBatchMode && action == 'pickup') ...[
                const SizedBox(height: 10),
                Text(
                  '${scannedBatch.length} of $_scanTarget scanned',
                  style: TextStyle(
                    color: OSColors.text(dark),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (scannedBatch.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final id in _orderedIds)
                        InputChip(
                          label: Text(_formatDeviceLabel(id)),
                          backgroundColor: id == rejectedDeviceId
                              ? OSColors.coral.withValues(alpha: 0.22)
                              : null,
                          side: id == rejectedDeviceId
                              ? const BorderSide(color: OSColors.coral)
                              : null,
                          onDeleted: !_editable
                              ? null
                              : () => setState(() {
                                    scannedBatch.remove(id);
                                    _pendingOperationId = null;
                                    if (rejectedDeviceId == id) {
                                      rejectedDeviceId = null;
                                    }
                                  }),
                        ),
                    ],
                  ),
                ],
              ],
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
                        selected: _isBatchMode
                            ? _returnIds.contains(held.deviceId)
                            : _enteredId == held.deviceId,
                        onSelected: !_editable ||
                                _returnOperations.containsKey(held.deviceId)
                            ? null
                            : (selected) {
                                if (_isBatchMode && selected) {
                                  _addToBatch('GF-EQ:${held.deviceId}');
                                } else {
                                  setState(() {
                                    if (_isBatchMode) {
                                      _returnIds.remove(held.deviceId);
                                      _returnConditions.remove(held.deviceId);
                                    } else {
                                      _clearEntry();
                                      if (selected) {
                                        device.text = held.deviceId;
                                        _deviceSelection = held.deviceId;
                                      }
                                    }
                                  });
                                }
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: device,
                      enabled: _editable,
                      onChanged: (_) => setState(() {
                        _deviceSelection = null;
                        _pendingOperationId = null;
                      }),
                      onSubmitted: _isBatchMode ? _addToBatch : null,
                      decoration: InputDecoration(
                        labelText: _isBatchMode
                            ? 'Device code (manual entry)'
                            : 'Device code',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  if (_isBatchMode) ...[
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed:
                          !_editable ? null : () => _addToBatch(device.text),
                      child: const Text('Add'),
                    ),
                  ],
                ],
              ),
              if (ackMessage != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: OSColors.green.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: OSColors.green.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    ackMessage!,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
              if (scanning || submitting) ...[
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
                    onChanged: !_editable
                        ? null
                        : (value) => setState(() {
                              student = value;
                              _pendingOperationId = null;
                            }),
                  ),
              ],
              if (action == 'return' && _isBatchMode) ...[
                const SizedBox(height: 12),
                Text(
                    '${_returnIds.length} of ${_heldItems.length} selected for return'),
                for (final id in _orderedIds) ...[
                  const SizedBox(height: 8),
                  _returnDeviceRow(id),
                ],
              ],
              if (action == 'return' && !_isBatchMode) ...[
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
                          color: OSColors.cyan
                              .withValues(alpha: dark ? 0.14 : 0.10),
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
                      onChanged: !_editable
                          ? null
                          : (v) => setState(() {
                                condition = v!;
                                _pendingOperationId = null;
                              }),
                    ),
                  ),
                ),
              ],
                  ],
                ),
              ),
            ),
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
      actions: [
        TextButton(
          onPressed:
              !_editable ? null : () => Navigator.pop(context, _updatedBooking),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed:
              !_editable || (action == 'pickup' && _remainingToCollect == 0)
                  ? null
                  : confirm,
          child: Text(
            submitting
                ? 'Confirming...'
                : action == 'return'
                    ? (_isBatchMode && _returnIds.isNotEmpty
                        ? 'Confirm return (${_returnIds.length})'
                        : 'Confirm return')
                    : (_isBatchMode && scannedBatch.isNotEmpty)
                        ? 'Confirm pickup (${scannedBatch.length})'
                        : 'Confirm',
          ),
        ),
      ],
    );
    return PopScope(canPop: _editable, child: dialog);
  }

  Widget _returnDeviceRow(String id) {
    final item = _heldItems.where((held) => held.deviceId == id).firstOrNull;
    final slot = item?.assignedSlot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('return-condition-$id'),
          initialValue: _returnConditions[id] ?? 'good',
          isExpanded: true,
          decoration: InputDecoration(
            labelText: '${_formatDeviceLabel(id)} condition',
            helperText: slot == null ? null : 'Return to slot $slot',
            border: const OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'good', child: Text('Good')),
            DropdownMenuItem(value: 'damaged', child: Text('Damaged')),
            DropdownMenuItem(value: 'locked', child: Text('Locked')),
          ],
          onChanged: !_editable || _returnOperations.containsKey(id)
              ? null
              : (value) => setState(() => _returnConditions[id] = value!),
        ),
        if (_returnFailures[id] case final failure?)
          Text(failure,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    );
  }
}
