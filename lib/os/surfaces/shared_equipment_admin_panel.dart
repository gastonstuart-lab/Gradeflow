import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/os/surfaces/shared_equipment_theme.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';
import 'package:gradeflow/services/shared_equipment_labels.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';

import 'shared_equipment_admin_overview.dart';

/// Only mounted by the dedicated, authenticated loopback or staging pilot.
class SharedEquipmentAdminPanel extends StatefulWidget {
  const SharedEquipmentAdminPanel({
    super.key,
    required this.gateway,
    required this.initialDate,
    this.embedded = false,
  });

  final IsolatedEquipmentBookingAdapter gateway;
  final String initialDate;
  final bool embedded;

  @override
  State<SharedEquipmentAdminPanel> createState() =>
      _SharedEquipmentAdminPanelState();
}

class _SharedEquipmentAdminPanelState extends State<SharedEquipmentAdminPanel> {
  SharedEquipmentInventory? inventory;
  bool busy = false;
  String? feedback;
  Map<String, dynamic>? pending;
  String? operationId;
  List<String> lastAddedIds = const [];
  final inventorySearchController = TextEditingController();
  String inventorySearch = '';
  String? categoryFilter;
  String? statusFilter;
  Timer? inventorySearchDebounce;
  bool _showingOverview = false;

  void scheduleInventorySearch(String value) {
    inventorySearchDebounce?.cancel();
    inventorySearchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => inventorySearch = value);
    });
  }

  @override
  void dispose() {
    inventorySearchDebounce?.cancel();
    inventorySearchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    if (busy) return;
    setState(() {
      busy = true;
      feedback = null;
    });
    try {
      final result = await widget.gateway.loadInventory();
      if (mounted) setState(() => inventory = result);
    } on SharedEquipmentFailure catch (e) {
      if (mounted) {
        setState(() {
          inventory = null;
          feedback = e.message;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (busy || pending == null || operationId == null) return;
    setState(() {
      busy = true;
      feedback = null;
    });
    try {
      final result = await widget.gateway.changeInventory(
        pending!,
        operationId: operationId!,
      );
      if (!mounted) return;
      setState(() {
        inventory = result;
        lastAddedIds = result.addedIds;
        feedback = result.addedIds.isNotEmpty
            ? (result.replayed
                ? 'Batch already recorded (${result.addedIds.length} items).'
                : 'Added ${result.addedIds.length} item${result.addedIds.length == 1 ? '' : 's'} to inventory.')
            : result.replayed
                ? 'Request already recorded. Current inventory refreshed.'
                : 'Inventory update confirmed.';
        pending = null;
        operationId = null;
      });
    } on SharedEquipmentFailure catch (e) {
      if (!mounted) return;
      setState(() {
        feedback = e.message;
        if (['capacity', 'conflict', 'denied'].contains(e.code)) {
          pending = null;
          operationId = null;
        }
        if (e.code == 'denied') inventory = null;
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(String action, [SharedEquipmentInventoryItem? item]) async {
    final command = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _InventoryChangeDialog(
        action: action,
        item: item,
        categories: inventory!.categories,
      ),
    );
    if (!mounted || command == null) return;
    setState(() {
      pending = command;
      operationId = const Uuid().v4();
    });
    await submit();
  }

  Future<void> editCategory([SharedEquipmentCategory? category]) async {
    final command = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _CategoryDialog(category: category),
    );
    if (!mounted || command == null) return;
    setState(() {
      pending = command;
      operationId = const Uuid().v4();
    });
    await submit();
  }

  Future<void> openOverview() async {
    if (busy || pending != null) return;
    if (widget.embedded) {
      setState(() => _showingOverview = true);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SharedEquipmentAdminOverview(
          gateway: widget.gateway,
          initialDate: widget.initialDate,
        ),
      ),
    );
    if (mounted) await refresh();
  }

  Future<void> viewHistory(SharedEquipmentInventoryItem item) async {
    if (busy || pending != null) return;
    setState(() {
      busy = true;
      feedback = null;
    });
    SharedEquipmentItemHistory? history;
    try {
      history = await widget.gateway.loadItemHistory(item.id);
    } on SharedEquipmentFailure catch (e) {
      if (mounted) {
        setState(() {
          feedback = e.message;
          if (e.code == 'denied') inventory = null;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (!mounted || history == null) return;
    final current = history;
    await showDialog<void>(
      context: context,
      builder: (_) => _ItemHistoryDialog(history: current),
    );
  }

  Future<void> printLabels({
    String? itemId,
    String? categoryId,
    Set<String>? itemIds,
  }) async {
    if (busy || pending != null) return;
    setState(() {
      busy = true;
      feedback = null;
    });
    try {
      // Always authorize and read the current shared inventory before exporting.
      final snapshot = await widget.gateway.loadInventory();
      if (!mounted) return;
      setState(() => inventory = snapshot);
      final items = itemIds != null
          ? (snapshot.items
              .where((i) => itemIds.contains(i.id))
              .toList()
            ..sort((a, b) => a.id.compareTo(b.id)))
          : selectSharedEquipmentLabels(
              snapshot,
              itemId: itemId,
              categoryId: categoryId,
            );
      if (items.isEmpty) {
        throw const SharedEquipmentFailure(
          'conflict',
          'No matching equipment labels in the shared inventory.',
        );
      }
      final bytes = await buildSharedEquipmentLabelPdf(items);
      if (!mounted) return;
      final submitted = await Printing.layoutPdf(
        name: 'GradeFlow equipment labels',
        onLayout: (_) async => bytes,
      );
      if (mounted) {
        setState(
          () => feedback = submitted
              ? 'Label print request submitted.'
              : 'Printing closed or cancelled.',
        );
      }
    } on SharedEquipmentFailure catch (e) {
      if (mounted) {
        setState(() {
          feedback = e.message;
          if (e.code == 'denied') inventory = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => feedback = 'Unable to prepare or print labels.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> label(SharedEquipmentInventoryItem item) async {
    if (busy || pending != null) return;
    setState(() {
      busy = true;
      feedback = null;
    });
    SharedEquipmentInventoryItem? verified;
    try {
      final snapshot = await widget.gateway.loadInventory();
      if (!mounted) return;
      setState(() => inventory = snapshot);
      verified = selectSharedEquipmentLabels(snapshot, itemId: item.id).single;
    } on SharedEquipmentFailure catch (e) {
      if (mounted) {
        setState(() {
          feedback = e.message;
          if (e.code == 'denied') inventory = null;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (!mounted || verified == null) return;
    final current = verified;
    final print = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(current.id),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.all(14),
                child: QrImageView(data: current.qrPayload, size: 168),
              ),
              const SizedBox(height: 12),
              Text(current.slot ?? 'Storage slot not configured'),
              const SizedBox(height: 4),
              SelectableText(current.qrPayload),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.print_outlined),
            label: const Text('Print this label'),
          ),
        ],
      ),
    );
    if (mounted && print == true) await printLabels(itemId: current.id);
  }

  Future<void> chooseLabelBatch(SharedEquipmentInventory snapshot) async {
    final scope = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Print equipment labels'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, '*'),
            child: Text('All equipment (${snapshot.items.length})'),
          ),
          for (final category in snapshot.categories)
            if (snapshot.items.any((i) => i.type == category.id))
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, category.id),
                child: Text(
                  '${category.label} (${snapshot.items.where((i) => i.type == category.id).length})',
                ),
              ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (mounted && scope != null) {
      await printLabels(categoryId: scope == '*' ? null : scope);
    }
  }

  Future<void> chooseCategoryFilter(SharedEquipmentInventory snapshot) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Filter inventory by category'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, '*'),
            child: const Text('Show all categories'),
          ),
          for (final category in snapshot.categories)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, category.id),
              child: Text('Show ${category.label}'),
            ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    inventorySearchDebounce?.cancel();
    inventorySearchController.clear();
    setState(() {
      categoryFilter = result == '*' ? null : result;
      inventorySearch = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_showingOverview) {
      return SharedEquipmentAdminOverview(
        gateway: widget.gateway,
        initialDate: widget.initialDate,
        embedded: true,
        onBack: () {
          setState(() => _showingOverview = false);
          unawaited(refresh());
        },
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ambient = equipmentShowsWorkspaceWallpaper(context);
    final current = inventory;
    final editable = !busy && pending == null && current != null;
    final items = current?.items ?? const <SharedEquipmentInventoryItem>[];
    final held = current?.heldDeviceIds ?? const <String>{};
    final readyCount =
        items.where((i) => i.status == 'ready' && !held.contains(i.id)).length;
    final unavailableCount = items.where((i) => i.status != 'ready').length;
    final query = inventorySearch.trim().toLowerCase();
    final visibleItems = items.where((item) {
      final category =
          current?.categories.firstWhere((c) => c.id == item.type).label ?? '';
      if (categoryFilter != null && item.type != categoryFilter) return false;
      if (statusFilter == 'ready' &&
          (item.status != 'ready' || held.contains(item.id))) return false;
      if (statusFilter == 'custody' && !held.contains(item.id)) return false;
      if (statusFilter == 'unavailable' && item.status == 'ready') return false;
      if (statusFilter == 'retired' && item.status != 'retired') return false;
      return query.isEmpty ||
          [item.id, item.slot ?? '', item.type, category]
              .any((value) => value.toLowerCase().contains(query));
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        equipmentCard(
          dark: dark,
          frosted: ambient,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: OSColors.cyan.withValues(alpha: dark ? 0.18 : 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.inventory_2_outlined,
                          color: OSColors.cyan,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Inventory & repairs',
                              style: TextStyle(
                                color: OSColors.text(dark),
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Shared administrator pilot · verified school inventory',
                              style: TextStyle(
                                color: OSColors.textSecondary(dark),
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  FilledButton.tonalIcon(
                    onPressed: editable ? openOverview : null,
                    icon: const Icon(Icons.calendar_view_day_outlined, size: 18),
                    label: const Text('Booking calendar & exceptions'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: editable ? () => edit('adminAddItem') : null,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add equipment'),
                  ),
                  OutlinedButton.icon(
                    onPressed: editable ? () => editCategory() : null,
                    icon: const Icon(Icons.category_outlined, size: 18),
                    label: const Text('Add category'),
                  ),
                  OutlinedButton.icon(
                    onPressed: editable && items.isNotEmpty
                        ? () => chooseLabelBatch(current)
                        : null,
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: const Text('Print labels'),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy || pending != null ? null : refresh,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Refresh inventory'),
                  ),
                  if (pending != null)
                    OutlinedButton.icon(
                      onPressed: busy ? null : submit,
                      icon: const Icon(Icons.replay_rounded, size: 18),
                      label: const Text('Retry inventory request'),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (busy) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: const LinearProgressIndicator(minHeight: 3),
          ),
        ],
        if (feedback != null) ...[
          const SizedBox(height: 10),
          equipmentCard(
            dark: dark,
            frosted: ambient,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            borderColor: OSColors.cyan.withValues(alpha: 0.45),
            backgroundColor: OSColors.cyan.withValues(alpha: dark ? 0.12 : 0.08),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: OSColors.cyan, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    feedback!,
                    style: TextStyle(
                      color: OSColors.text(dark),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (lastAddedIds.isNotEmpty && inventory != null) ...[
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: busy
                        ? null
                        : () => printLabels(itemIds: lastAddedIds.toSet()),
                    icon: const Icon(Icons.qr_code_2_outlined, size: 17),
                    label: Text('Print labels (${lastAddedIds.length})'),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (current != null) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => statusFilter = null),
                child: equipmentMetricTile(
                  label: '${items.length} items',
                  icon: Icons.devices_other_rounded,
                  accent: OSColors.cyan,
                  dark: dark,
                  highlight: statusFilter == null,
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(
                  () => statusFilter = statusFilter == 'ready' ? null : 'ready',
                ),
                child: equipmentMetricTile(
                  label: '$readyCount ready (not held)',
                  icon: Icons.check_circle_outline_rounded,
                  accent: OSColors.green,
                  dark: dark,
                  highlight: statusFilter == 'ready',
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(
                  () => statusFilter =
                      statusFilter == 'custody' ? null : 'custody',
                ),
                child: equipmentMetricTile(
                  label: '${held.length} in custody',
                  icon: Icons.assignment_ind_outlined,
                  accent: OSColors.amber,
                  dark: dark,
                  highlight: statusFilter == 'custody' || held.isNotEmpty,
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(
                  () => statusFilter =
                      statusFilter == 'unavailable' ? null : 'unavailable',
                ),
                child: equipmentMetricTile(
                  label: '$unavailableCount unavailable',
                  icon: Icons.build_circle_outlined,
                  accent: OSColors.urgent,
                  dark: dark,
                  highlight:
                      statusFilter == 'unavailable' || unavailableCount > 0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          equipmentCard(
            dark: dark,
            frosted: ambient,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                equipmentSectionHeader(
                  title: 'Resource categories',
                  subtitle: 'Tap any category to rename its school label',
                  icon: Icons.category_outlined,
                  accent: OSColors.blueSoft,
                  dark: dark,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final category in current.categories)
                      ActionChip(
                        avatar: Icon(
                          equipmentCategoryIcon(category.id),
                          size: 16,
                        ),
                        label: Text(category.label),
                        onPressed:
                            editable ? () => editCategory(category) : null,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed:
                          editable ? () => chooseCategoryFilter(current) : null,
                      icon: const Icon(Icons.filter_list, size: 18),
                      label: Text(
                        categoryFilter == null
                            ? 'Filter by category'
                            : 'Filter: ${current.categories.firstWhere((c) => c.id == categoryFilter).label}',
                      ),
                    ),
                    if (query.isNotEmpty || categoryFilter != null)
                      equipmentStatusPill(
                        '${visibleItems.length} matching items',
                        OSColors.cyan,
                        dark: dark,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('shared-inventory-search'),
                  controller: inventorySearchController,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: 'Search inventory',
                    hintText: 'Hardware ID, slot or category',
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear inventory search',
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              inventorySearchDebounce?.cancel();
                              inventorySearchController.clear();
                              setState(() => inventorySearch = '');
                            },
                          ),
                  ),
                  onChanged: scheduleInventorySearch,
                  onSubmitted: (value) {
                    inventorySearchDebounce?.cancel();
                    setState(() => inventorySearch = value);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (visibleItems.isEmpty)
            equipmentCard(
              dark: dark,
              frosted: ambient,
              child: const Center(child: Text('No matching equipment')),
            )
          else
            LayoutBuilder(
              builder: (context, box) {
                final cols = box.maxWidth >= 820 ? 2 : 1;
                final width = (box.maxWidth - (cols - 1) * 12) / cols;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final item in visibleItems)
                      SizedBox(
                        width: width,
                        child: _buildItemCard(
                          dark: dark,
                          ambient: ambient,
                          current: current,
                          item: item,
                          isHeld: held.contains(item.id),
                          editable: editable,
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ],
    );
  }

  Widget _buildItemCard({
    required bool dark,
    required bool ambient,
    required SharedEquipmentInventory current,
    required SharedEquipmentInventoryItem item,
    required bool isHeld,
    required bool editable,
  }) {
    final categoryLabel =
        current.categories.firstWhere((c) => c.id == item.type).label;
    final statusText = isHeld ? 'In custody' : item.status;
    final accent = isHeld
        ? OSColors.amber
        : item.status == 'ready'
            ? OSColors.green
            : OSColors.urgent;

    return equipmentCard(
      dark: dark,
      frosted: ambient,
      padding: const EdgeInsets.all(14),
      borderColor: accent.withValues(alpha: dark ? 0.38 : 0.28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: dark ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  equipmentCategoryIcon(item.type),
                  size: 18,
                  color: accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.id,
                      style: TextStyle(
                        color: OSColors.text(dark),
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '$categoryLabel · ${item.slot ?? 'No slot'} · $statusText',
                      style: TextStyle(
                        color: OSColors.textSecondary(dark),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              equipmentStatusPill(statusText, accent, dark: dark),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              TextButton.icon(
                onPressed: editable ? () => label(item) : null,
                icon: const Icon(Icons.qr_code, size: 17),
                label: const Text('QR label'),
              ),
              TextButton.icon(
                onPressed: editable ? () => viewHistory(item) : null,
                icon: const Icon(Icons.history, size: 17),
                label: Text('History · ${item.id}'),
              ),
              if (item.status == 'ready' && !isHeld)
                OutlinedButton(
                  onPressed:
                      editable ? () => edit('adminSetUnavailable', item) : null,
                  child: Text('Maintenance · ${item.id}'),
                ),
              if (item.status != 'ready' && item.status != 'retired' && !isHeld)
                FilledButton.tonal(
                  onPressed: editable ? () => edit('adminRepair', item) : null,
                  child: Text('Mark repaired · ${item.id}'),
                ),
              if (!isHeld && item.status != 'retired')
                TextButton.icon(
                  onPressed: editable
                      ? () {
                          setState(() {
                            pending = {
                              'action': 'adminRemoveItem',
                              'deviceId': item.id,
                              'reason': 'Removed by administrator',
                            };
                            operationId = const Uuid().v4();
                          });
                          submit();
                        }
                      : null,
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: Text('Remove · ${item.id}'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InventoryChangeDialog extends StatefulWidget {
  const _InventoryChangeDialog({
    required this.action,
    required this.categories,
    this.item,
  });

  final List<SharedEquipmentCategory> categories;
  final String action;
  final SharedEquipmentInventoryItem? item;

  @override
  State<_InventoryChangeDialog> createState() => _InventoryChangeDialogState();
}

class _InventoryChangeDialogState extends State<_InventoryChangeDialog> {
  final quantityCtrl = TextEditingController(text: '1');
  final device = TextEditingController();
  final slot = TextEditingController();
  final reason = TextEditingController();
  late String type = widget.categories.isNotEmpty ? widget.categories.first.id : 'ipad';
  String status = 'maintenance';
  String? error;

  bool get adding => widget.action == 'adminAddItem';
  bool get repairing => widget.action == 'adminRepair';

  @override
  void initState() {
    super.initState();
    if (repairing && widget.item?.slot != null) {
      slot.text = widget.item!.slot!;
    }
  }

  @override
  void dispose() {
    quantityCtrl.dispose();
    device.dispose();
    slot.dispose();
    reason.dispose();
    super.dispose();
  }

  void confirm() {
    final valid = RegExp(r'^[A-Za-z0-9_-]{1,100}$');
    final storage = slot.text.trim().toUpperCase();
    if (storage.isNotEmpty && !valid.hasMatch(storage)) {
      setState(() => error = 'Enter a valid storage location or leave it blank.');
      return;
    }

    if (adding) {
      final qty = int.tryParse(quantityCtrl.text.trim());
      if (qty == null || qty < 1 || qty > 200) {
        setState(() => error = 'Enter a quantity between 1 and 200.');
        return;
      }
      final customId = device.text.trim().toUpperCase();
      if (customId.isNotEmpty) {
        if (qty != 1) {
          setState(() => error = 'Leave Asset tag blank when adding a batch (quantity > 1).');
          return;
        }
        if (!valid.hasMatch(customId)) {
          setState(() => error = 'Enter a valid asset tag or serial number.');
          return;
        }
      }
      Navigator.pop(context, <String, dynamic>{
        'action': 'adminAddBatch',
        'type': type,
        'quantity': qty,
        if (customId.isNotEmpty) 'deviceId': customId,
        if (storage.isNotEmpty) 'slot': storage,
        if (reason.text.trim().isNotEmpty) 'reason': reason.text.trim(),
      });
      return;
    }

    final id = widget.item!.id;
    if (!repairing && (reason.text.trim().isEmpty || reason.text.trim().length > 300)) {
      setState(() => error = 'Enter a reason (1–300 characters).');
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'action': widget.action,
      'deviceId': id,
      if (reason.text.trim().isNotEmpty) 'reason': reason.text.trim(),
      if (repairing && storage.isNotEmpty) 'slot': storage,
      if (repairing) 'condition': 'good',
      if (!repairing) 'status': status,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(
          adding
              ? 'Add equipment'
              : repairing
                  ? 'Verify repair · ${widget.item!.id}'
                  : 'Set unavailable · ${widget.item!.id}',
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (adding) ...[
                  DropdownButtonFormField<String>(
                    initialValue: type,
                    decoration: const InputDecoration(
                      labelText: 'Category',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final category in widget.categories)
                        DropdownMenuItem(
                          value: category.id,
                          child: Text(category.label),
                        ),
                    ],
                    onChanged: (value) => setState(() => type = value!),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: quantityCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Quantity',
                      helperText: 'Unique device IDs are generated automatically.',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: device,
                    decoration: const InputDecoration(
                      labelText: 'Asset tag or serial (optional, qty 1)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: slot,
                    decoration: const InputDecoration(
                      labelText: 'Storage location (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ] else if (repairing) ...[
                  if (widget.item!.slot != null) ...[
                    Text('Existing storage location: ${widget.item!.slot}'),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: slot,
                    decoration: const InputDecoration(
                      labelText: 'Storage location (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ] else ...[
                  DropdownButtonFormField<String>(
                    initialValue: status,
                    decoration: const InputDecoration(
                      labelText: 'Status',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'maintenance',
                        child: Text('Maintenance'),
                      ),
                      DropdownMenuItem(
                        value: 'quarantined',
                        child: Text('Quarantine'),
                      ),
                    ],
                    onChanged: (value) => setState(() => status = value!),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reason,
                    maxLength: 300,
                    decoration: const InputDecoration(
                      labelText: 'Reason',
                      helperText: 'Do not include student details.',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: OSColors.coral)),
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
            child: const Text('Confirm inventory change'),
          ),
        ],
      );
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({this.category});
  final SharedEquipmentCategory? category;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  static const _icons = <String, (String, IconData)>{
    'tablet': ('Tablet', Icons.tablet_mac_rounded),
    'laptop': ('Laptop', Icons.laptop_mac_rounded),
    'edit': ('Stylus', Icons.edit_rounded),
    'devices': ('Devices', Icons.devices_other_rounded),
    'headset': ('Audio', Icons.headset_rounded),
    'camera': ('Camera', Icons.photo_camera_outlined),
    'science': ('Lab', Icons.science_outlined),
    'router': ('Network', Icons.router_outlined),
  };

  late final label = TextEditingController(text: widget.category?.label ?? '');
  late String selectedIcon = widget.category?.icon ?? 'devices';
  String? error;

  @override
  void dispose() {
    label.dispose();
    super.dispose();
  }

  String _autoId(String raw) {
    final cleaned = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return '';
    final prefixed =
        RegExp(r'^[a-z]').hasMatch(cleaned) ? cleaned : 'cat_$cleaned';
    return prefixed.length > 40 ? prefixed.substring(0, 40) : prefixed;
  }

  void save() {
    final name = label.text.trim();
    final key = widget.category?.id ?? _autoId(name);
    if (!RegExp(r'^[a-z][a-z0-9_-]{0,39}$').hasMatch(key) ||
        ['constructor', 'prototype', '__proto__'].contains(key) ||
        name.isEmpty ||
        name.length > 60) {
      setState(() => error = 'Enter a category name (1–60 characters).');
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'action': 'adminSaveCategory',
      'categoryId': key,
      'label': name,
      'icon': selectedIcon,
      'reason': widget.category == null
          ? 'Added category'
          : 'Renamed category',
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(
          widget.category == null
              ? 'Add resource category'
              : 'Rename resource category',
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: label,
                  maxLength: 60,
                  onChanged: (_) => setState(() => error = null),
                  decoration: const InputDecoration(
                    labelText: 'Category name',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Icon',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final entry in _icons.entries)
                      ChoiceChip(
                        avatar: Icon(entry.value.$2, size: 16),
                        label: Text(entry.value.$1),
                        selected: selectedIcon == entry.key,
                        onSelected: (_) =>
                            setState(() => selectedIcon = entry.key),
                      ),
                  ],
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: OSColors.coral)),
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
          FilledButton(onPressed: save, child: const Text('Save category')),
        ],
      );
}

class _ItemHistoryDialog extends StatelessWidget {
  const _ItemHistoryDialog({required this.history});
  final SharedEquipmentItemHistory history;

  String _time(DateTime date) =>
      formatEquipmentSchoolTime(date, timeZone: 'Asia/Taipei');

  String _action(String action) =>
      const {
        'pickup': 'Collected',
        'assign': 'Assigned in class',
        'return': 'Returned',
        'adminAddItem': 'Added to inventory',
        'adminAddBatch': 'Added batch to inventory',
        'adminSetUnavailable': 'Marked unavailable',
        'adminRepair': 'Repair verified',
      }[action] ??
      action;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hold = history.currentCustody;
    return AlertDialog(
      title: Text('Equipment history · ${history.deviceId}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Current custody',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              if (hold == null)
                const Text('No outstanding custody')
              else
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: (hold.overdue ? OSColors.urgent : OSColors.amber)
                        .withValues(alpha: dark ? 0.16 : 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (hold.overdue ? OSColors.urgent : OSColors.amber)
                          .withValues(alpha: 0.5),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Teacher: ${hold.displayTeacher}'),
                      Text(
                        'Class: ${hold.displayClass} · ${hold.date} · P${hold.periods.join(', ')}',
                      ),
                      Text('Collected: ${_time(hold.collectedAt)}'),
                      Text('Due: ${_time(hold.dueAt)}'),
                      if (hold.overdue)
                        const Text(
                          'Overdue',
                          style: TextStyle(
                            color: OSColors.urgent,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                    ],
                  ),
                ),
              const Divider(height: 24),
              Text(
                'Recent activity',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              if (history.events.isEmpty) const Text('No recorded events'),
              for (final event in history.events)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: OSColors.panelSurface(dark),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: OSColors.border(dark)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _action(event.action),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        '${event.actorRole == 'teacher' ? 'Teacher' : 'Administrator'}: ${event.displayActor}',
                      ),
                      Text(_time(event.at)),
                      if (event.classId != null)
                        Text(
                          'Class: ${event.displayClass} · ${event.date} · P${event.periods.join(', ')}',
                        ),
                      if (event.condition != null)
                        Text('Condition: ${event.condition}'),
                      if (event.action == 'return' &&
                          event.placementVerified == false)
                        const Text('Slot placement: not verified'),
                      if (event.status != null) Text('Status: ${event.status}'),
                      if (event.reason != null) Text('Reason: ${event.reason}'),
                    ],
                  ),
                ),
              if (history.truncated)
                const Text(
                  'Showing the latest 25 events; earlier records are retained.',
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
