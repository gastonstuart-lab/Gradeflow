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
    this.suggestedDeviceIds = const [],
    this.recentReturnDeviceIds = const [],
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
  final List<String> suggestedDeviceIds;
  final List<String> recentReturnDeviceIds;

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
  bool scanning = false;
  bool submitting = false;
  final List<String> scannedBatch = [];
  String? _pendingOperationId;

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

  int get _totalRequested {
    var total = 0;
    for (final v in widget.booking.quantities.quantities.values) {
      total += v;
    }
    return total;
  }

  int get _remainingToCollect {
    final activeCount = widget.booking.custodyItems
        .where((i) => i.state != 'returned')
        .length;
    final rem = _totalRequested - activeCount;
    return rem > 0 ? rem : _totalRequested;
  }

  bool get _isBatchMode => action == 'pickup' && _remainingToCollect > 1;

  void _addToBatch(String raw) {
    final id = resourceId(raw);
    if (id == null) {
      setState(() => feedback = 'Enter or scan a valid device code.');
      return;
    }
    if (scannedBatch.contains(id)) {
      setState(() {
        ackMessage = '$id already scanned (counted once).';
        feedback = null;
      });
      return;
    }
    setState(() {
      scannedBatch.add(id);
      _pendingOperationId = null;
      rejectedDeviceId = null;
      feedback = null;
      ackMessage = 'Accepted $id (${scannedBatch.length} of $_remainingToCollect)';
      device.clear();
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
      if (_isBatchMode) {
        final before = scannedBatch.length;
        final updated = await (widget.onScanBatch ??
            (target, initial) => scanEquipmentLabelsBatch(
                  targetCount: target,
                  initialScanned: initial,
                ))(_remainingToCollect, scannedBatch);
        if (!mounted) return;
        final unique = <String>[];
        final seen = <String>{};
        for (final raw in updated) {
          final id = resourceId(raw);
          if (id != null && seen.add(id)) unique.add(id);
        }
        setState(() {
          if (unique.length != scannedBatch.length ||
              !unique.asMap().entries.every((e) => scannedBatch[e.key] == e.value)) {
            _pendingOperationId = null;
            rejectedDeviceId = null;
          }
          scannedBatch
            ..clear()
            ..addAll(unique);
          if (unique.length > before) {
            ackMessage =
                'Accepted ${unique.length - before} label(s) (${unique.length} of $_remainingToCollect).';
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

  Future<void> confirm() async {
    if (submitting) return;
    Map<String, dynamic> command;
    if (_isBatchMode && scannedBatch.isNotEmpty) {
      final typed = device.text.trim();
      if (typed.isNotEmpty) {
        final id = resourceId(typed);
        if (id == null) {
          setState(() => feedback = 'Enter or scan a valid device code.');
          return;
        }
        if (!scannedBatch.contains(id)) {
          scannedBatch.add(id);
          _pendingOperationId = null;
        }
        device.clear();
      }
      command = <String, dynamic>{
        'action': 'pickup',
        'deviceIds': List<String>.from(scannedBatch),
        'bookingId': widget.booking.id,
      };
    } else {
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
      Navigator.pop(context, updated);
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
              if (action == 'pickup' && widget.suggestedDeviceIds.isNotEmpty) ...[
                const SizedBox(height: 8),
                Builder(
                  builder: (context) {
                    final recentSet = widget.recentReturnDeviceIds.toSet();
                    final needed = _remainingToCollect;
                    final picks = widget.suggestedDeviceIds
                        .where((id) => !scannedBatch.contains(id))
                        .take(needed)
                        .toList(growable: false);
                    final hasRecent = picks.any(recentSet.contains);
                    if (picks.isEmpty) return const SizedBox.shrink();
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: (hasRecent ? OSColors.amber : OSColors.cyan)
                            .withValues(alpha: dark ? 0.12 : 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: (hasRecent ? OSColors.amber : OSColors.cyan)
                              .withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  hasRecent
                                      ? 'Suggested from cart (includes recently returned · may need charging):'
                                      : 'Suggested from cart (stayed in cart):',
                                  style: TextStyle(
                                    color: OSColors.text(dark),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (_isBatchMode)
                                TextButton(
                                  onPressed: submitting
                                      ? null
                                      : () => setState(() {
                                            for (final id in picks) {
                                              if (!scannedBatch.contains(id)) {
                                                scannedBatch.add(id);
                                              }
                                            }
                                            _pendingOperationId = null;
                                            ackMessage =
                                                'Selected ${picks.length} suggested device(s) (${scannedBatch.length} of $_remainingToCollect).';
                                          }),
                                  child: const Text('Use suggested'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final id in picks)
                                ActionChip(
                                  label: Text(
                                    '${_formatDeviceLabel(id)}${recentSet.contains(id) ? ' · recent return' : ''}',
                                  ),
                                  onPressed: submitting
                                      ? null
                                      : () {
                                          if (_isBatchMode) {
                                            _addToBatch(id);
                                          } else {
                                            setState(() {
                                              device.value = TextEditingValue(
                                                text: id,
                                                selection:
                                                    TextSelection.collapsed(
                                                  offset: id.length,
                                                ),
                                              );
                                              feedback = null;
                                            });
                                          }
                                        },
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
              if (_isBatchMode) ...[
                const SizedBox(height: 10),
                Text(
                  '${scannedBatch.length} of $_remainingToCollect scanned',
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
                      for (final id in scannedBatch)
                        InputChip(
                          label: Text(_formatDeviceLabel(id)),
                          backgroundColor: id == rejectedDeviceId
                              ? OSColors.coral.withValues(alpha: 0.22)
                              : null,
                          side: id == rejectedDeviceId
                              ? const BorderSide(color: OSColors.coral)
                              : null,
                          onDeleted: submitting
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
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: device,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: _isBatchMode ? _addToBatch : null,
                      decoration: InputDecoration(
                        labelText: _isBatchMode
                            ? 'Device code (manual entry)'
                            : 'Device code',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  if (action == 'pickup' && widget.suggestedDeviceIds.isNotEmpty) ...[
                const SizedBox(height: 8),
                Builder(
                  builder: (context) {
                    final recentSet = widget.recentReturnDeviceIds.toSet();
                    final needed = _remainingToCollect;
                    final picks = widget.suggestedDeviceIds
                        .where((id) => !scannedBatch.contains(id))
                        .take(needed)
                        .toList(growable: false);
                    final hasRecent = picks.any(recentSet.contains);
                    if (picks.isEmpty) return const SizedBox.shrink();
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: (hasRecent ? OSColors.amber : OSColors.cyan)
                            .withValues(alpha: dark ? 0.12 : 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: (hasRecent ? OSColors.amber : OSColors.cyan)
                              .withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  hasRecent
                                      ? 'Suggested from cart (includes recently returned · may need charging):'
                                      : 'Suggested from cart (stayed in cart):',
                                  style: TextStyle(
                                    color: OSColors.text(dark),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (_isBatchMode)
                                TextButton(
                                  onPressed: submitting
                                      ? null
                                      : () => setState(() {
                                            for (final id in picks) {
                                              if (!scannedBatch.contains(id)) {
                                                scannedBatch.add(id);
                                              }
                                            }
                                            _pendingOperationId = null;
                                            ackMessage =
                                                'Selected ${picks.length} suggested device(s) (${scannedBatch.length} of $_remainingToCollect).';
                                          }),
                                  child: const Text('Use suggested'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final id in picks)
                                ActionChip(
                                  label: Text(
                                    '${_formatDeviceLabel(id)}${recentSet.contains(id) ? ' · recent return' : ''}',
                                  ),
                                  onPressed: submitting
                                      ? null
                                      : () {
                                          if (_isBatchMode) {
                                            _addToBatch(id);
                                          } else {
                                            setState(() {
                                              device.value = TextEditingValue(
                                                text: id,
                                                selection:
                                                    TextSelection.collapsed(
                                                  offset: id.length,
                                                ),
                                              );
                                              feedback = null;
                                            });
                                          }
                                        },
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
              if (_isBatchMode) ...[
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: submitting
                          ? null
                          : () => _addToBatch(device.text),
                      child: const Text('Add'),
                    ),
                  ],
                ],
              ),
              if (action == 'pickup' || _heldItems.isEmpty) ...[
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
          onPressed: submitting ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: submitting ? null : confirm,
          child: Text(
            submitting
                ? 'Confirming...'
                : action == 'return'
                    ? 'Confirm return'
                    : (_isBatchMode && scannedBatch.isNotEmpty)
                        ? 'Confirm pickup (${scannedBatch.length})'
                        : 'Confirm',
          ),
        ),
      ],
    );
  }
}
