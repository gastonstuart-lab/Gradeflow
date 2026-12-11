import 'dart:async';

import 'package:flutter/material.dart';
import 'shared_equipment_admin_overview.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:printing/printing.dart';
import 'package:gradeflow/services/shared_equipment_labels.dart';
import 'package:uuid/uuid.dart';

/// Only mounted by the dedicated, authenticated loopback pilot.
class SharedEquipmentAdminPanel extends StatefulWidget {
  const SharedEquipmentAdminPanel({super.key, required this.gateway, required this.initialDate});
  final IsolatedEquipmentBookingAdapter gateway;
  final String initialDate;

  @override
  State<SharedEquipmentAdminPanel> createState() => _SharedEquipmentAdminPanelState();
}

class _SharedEquipmentAdminPanelState extends State<SharedEquipmentAdminPanel> {
  SharedEquipmentInventory? inventory;
  bool busy = false;
  String? feedback;
  Map<String, dynamic>? pending;
  String? operationId;
  final inventorySearchController = TextEditingController();
  String inventorySearch = '';
  String? categoryFilter;
  Timer? inventorySearchDebounce;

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
    setState(() { busy = true; feedback = null; });
    try {
      final result = await widget.gateway.loadInventory();
      if (mounted) setState(() => inventory = result);
    } on SharedEquipmentFailure catch (e) {
      if (mounted) setState(() { inventory = null; feedback = e.message; });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (busy || pending == null || operationId == null) return;
    setState(() { busy = true; feedback = null; });
    try {
      final result = await widget.gateway.changeInventory(pending!, operationId: operationId!);
      if (!mounted) return;
      setState(() {
        inventory = result;
        feedback = result.replayed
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
      builder: (_) => _InventoryChangeDialog(action: action, item: item,
        categories: inventory!.categories),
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
      context: context, builder: (_) => _CategoryDialog(category: category));
    if (!mounted || command == null) return;
    setState(() {
      pending = command;
      operationId = const Uuid().v4();
    });
    await submit();
  }

  Future<void> openOverview() async {
    if (busy || pending != null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => SharedEquipmentAdminOverview(gateway: widget.gateway,
        initialDate: widget.initialDate),
    ));
    if (mounted) await refresh();
  }

  Future<void> viewHistory(SharedEquipmentInventoryItem item) async {
    if (busy || pending != null) return;
    setState(() { busy = true; feedback = null; });
    SharedEquipmentItemHistory? history;
    try {
      history = await widget.gateway.loadItemHistory(item.id);
    } on SharedEquipmentFailure catch (e) {
      if (mounted) setState(() {
        feedback = e.message;
        if (e.code == 'denied') inventory = null;
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (!mounted || history == null) return;
    final current = history;
    await showDialog<void>(context: context,
      builder: (_) => _ItemHistoryDialog(history: current));
  }

  Future<void> printLabels({String? itemId, String? categoryId}) async {
    if (busy || pending != null) return;
    setState(() { busy = true; feedback = null; });
    try {
      // Always authorize and read the current shared inventory before exporting.
      final snapshot = await widget.gateway.loadInventory();
      if (!mounted) return;
      setState(() => inventory = snapshot);
      final items = selectSharedEquipmentLabels(snapshot, itemId: itemId, categoryId: categoryId);
      final bytes = await buildSharedEquipmentLabelPdf(items);
      if (!mounted) return;
      final submitted = await Printing.layoutPdf(
        name: 'GradeFlow equipment labels', onLayout: (_) async => bytes,
      );
      if (mounted) setState(() => feedback = submitted
          ? 'Label print request submitted.'
          : 'Printing closed or cancelled.');
    } on SharedEquipmentFailure catch (e) {
      if (mounted) setState(() {
        feedback = e.message;
        if (e.code == 'denied') inventory = null;
      });
    } catch (_) {
      if (mounted) setState(() => feedback = 'Unable to prepare or print labels.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> label(SharedEquipmentInventoryItem item) async {
    if (busy || pending != null) return;
    setState(() { busy = true; feedback = null; });
    SharedEquipmentInventoryItem? verified;
    try {
      final snapshot = await widget.gateway.loadInventory();
      if (!mounted) return;
      setState(() => inventory = snapshot);
      verified = selectSharedEquipmentLabels(snapshot, itemId: item.id).single;
    } on SharedEquipmentFailure catch (e) {
      if (mounted) setState(() {
        feedback = e.message;
        if (e.code == 'denied') inventory = null;
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (!mounted || verified == null) return;
    final current = verified;
    final print = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(current.id),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(color: Colors.white, padding: const EdgeInsets.all(12),
            child: QrImageView(data: current.qrPayload, size: 160)),
        const SizedBox(height: 12),
        Text(current.slot ?? 'Storage slot not configured'),
        SelectableText(current.qrPayload),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Close')),
        FilledButton.icon(onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.print_outlined), label: const Text('Print this label')),
      ],
    ));
    if (mounted && print == true) await printLabels(itemId: current.id);
  }

  Future<void> chooseLabelBatch(SharedEquipmentInventory snapshot) async {
    final scope = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(title: const Text('Print equipment labels'),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(context, '*'),
            child: Text('All equipment (${snapshot.items.length})')),
          for (final category in snapshot.categories)
            if (snapshot.items.any((i) => i.type == category.id))
              SimpleDialogOption(onPressed: () => Navigator.pop(context, category.id),
                child: Text('${category.label} (${snapshot.items.where((i) => i.type == category.id).length})')),
          SimpleDialogOption(onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ],
      ),
    );
    if (mounted && scope != null) {
      await printLabels(categoryId: scope == '*' ? null : scope);
    }
  }

  Future<void> chooseCategoryFilter(SharedEquipmentInventory snapshot) async {
    final result = await showDialog<String>(context: context,
      builder: (context) => SimpleDialog(title: const Text('Filter inventory by category'),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(context, '*'),
            child: const Text('Show all categories')),
          for (final category in snapshot.categories)
            SimpleDialogOption(onPressed: () => Navigator.pop(context, category.id),
              child: Text('Show ${category.label}')),
        ],
      ));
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
    final current = inventory;
    final editable = !busy && pending == null && current != null;
    final items = current?.items ?? const <SharedEquipmentInventoryItem>[];
    final held = current?.heldDeviceIds ?? const <String>{};
    final query = inventorySearch.trim().toLowerCase();
    final visibleItems = items.where((item) {
      final category = current?.categories.firstWhere((c) => c.id == item.type).label ?? '';
      if (categoryFilter != null && item.type != categoryFilter) return false;
      return query.isEmpty || [item.id, item.slot ?? '', item.type, category]
          .any((value) => value.toLowerCase().contains(query));
    }).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Inventory & repairs', style: Theme.of(context).textTheme.headlineSmall),
      const Text('Shared administrator pilot · verified school inventory'),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: editable ? openOverview : null,
          icon: const Icon(Icons.calendar_view_day), label: const Text('Booking calendar & exceptions')),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(onPressed: editable ? () => edit('adminAddItem') : null,
            icon: const Icon(Icons.add), label: const Text('Add equipment')),
        OutlinedButton.icon(onPressed: editable ? () => editCategory() : null,
            icon: const Icon(Icons.category_outlined), label: const Text('Add category')),
        OutlinedButton.icon(onPressed: editable && items.isNotEmpty ? () => chooseLabelBatch(current) : null,
            icon: const Icon(Icons.print_outlined), label: const Text('Print labels')),
        OutlinedButton.icon(onPressed: busy || pending != null ? null : refresh,
            icon: const Icon(Icons.refresh), label: const Text('Refresh inventory')),
        if (pending != null)
          OutlinedButton(onPressed: busy ? null : submit, child: const Text('Retry inventory request')),
      ]),
      if (busy) const LinearProgressIndicator(),
      if (feedback != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(feedback!)),
      if (current != null) ...[
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Chip(label: Text('${items.length} items')),
          Chip(label: Text('${items.where((i) => i.status == 'ready' && !held.contains(i.id)).length} ready (not held)')),
          Chip(label: Text('${held.length} in custody')),
          Chip(label: Text('${items.where((i) => i.status != 'ready').length} unavailable')),
        ]),
        const SizedBox(height: 12),
        Text('Resource categories', style: Theme.of(context).textTheme.titleMedium),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final category in current.categories)
            ActionChip(label: Text(category.label), avatar: const Icon(Icons.edit_outlined, size: 16),
              onPressed: editable ? () => editCategory(category) : null),
        ]),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: editable ? () => chooseCategoryFilter(current) : null,
          icon: const Icon(Icons.filter_list),
          label: Text(categoryFilter == null ? 'Filter by category' :
            'Filter: ${current.categories.firstWhere((c) => c.id == categoryFilter).label}')),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('shared-inventory-search'),
          controller: inventorySearchController,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(labelText: 'Search inventory',
            hintText: 'Hardware ID, slot or category', prefixIcon: const Icon(Icons.search),
            suffixIcon: query.isEmpty ? null : IconButton(tooltip: 'Clear inventory search',
              icon: const Icon(Icons.clear), onPressed: () {
                inventorySearchDebounce?.cancel();
                inventorySearchController.clear();
                setState(() => inventorySearch = '');
              })),
          onChanged: scheduleInventorySearch,
          onSubmitted: (value) {
            inventorySearchDebounce?.cancel();
            setState(() => inventorySearch = value);
          },
        ),
        const SizedBox(height: 8),
        if (query.isNotEmpty || categoryFilter != null) Text('${visibleItems.length} matching items'),
        if (visibleItems.isEmpty) const Text('No matching equipment'),
        for (final item in visibleItems)
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.id, style: Theme.of(context).textTheme.titleMedium),
              Text('${current.categories.firstWhere((c)=>c.id==item.type).label} · ${item.slot ?? 'No slot'} · '
                  '${held.contains(item.id) ? 'In custody' : item.status}'),
              Wrap(spacing: 8, children: [
                TextButton.icon(onPressed: editable ? () => label(item) : null,
                    icon: const Icon(Icons.qr_code), label: const Text('QR label')),
                TextButton.icon(onPressed: editable ? () => viewHistory(item) : null,
                    icon: const Icon(Icons.history), label: Text('History · ${item.id}')),
                if (item.status == 'ready' && !held.contains(item.id))
                  OutlinedButton(onPressed: editable ? () => edit('adminSetUnavailable', item) : null,
                      child: Text('Maintenance · ${item.id}')),
                if (item.status != 'ready' && !held.contains(item.id) && item.slot != null)
                  FilledButton.tonal(onPressed: editable ? () => edit('adminRepair', item) : null,
                      child: Text('Mark repaired · ${item.id}')),
                if (item.status != 'ready' && item.slot == null)
                  const Text('Verified storage slot required before release.'),
              ]),
            ],
          ))),
      ],
    ]);
  }
}

class _InventoryChangeDialog extends StatefulWidget {
  const _InventoryChangeDialog({required this.action, required this.categories, this.item});
  final List<SharedEquipmentCategory> categories;
  final String action;
  final SharedEquipmentInventoryItem? item;

  @override
  State<_InventoryChangeDialog> createState() => _InventoryChangeDialogState();
}

class _InventoryChangeDialogState extends State<_InventoryChangeDialog> {
  final device = TextEditingController();
  final slot = TextEditingController();
  final reason = TextEditingController();
  String type = 'ipad', status = 'maintenance';
  bool verified = false;
  String? error;
  bool get adding => widget.action == 'adminAddItem';
  bool get repairing => widget.action == 'adminRepair';

  @override
  void dispose() {
    device.dispose();
    slot.dispose();
    reason.dispose();
    super.dispose();
  }

  void confirm() {
    final id = adding ? device.text.trim().toUpperCase() : widget.item!.id;
    final storage = slot.text.trim().toUpperCase();
    final valid = RegExp(r'^[A-Za-z0-9_-]{1,100}$');
    if (!valid.hasMatch(id) || ((adding || repairing) && (!valid.hasMatch(storage) || !verified)) ||
        reason.text.trim().isEmpty || reason.text.trim().length > 300) {
      setState(() => error = 'Enter valid codes, a reason, and verify condition/placement where required.');
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'action': widget.action, 'deviceId': id, 'reason': reason.text.trim(),
      if (adding) 'type': type,
      if (adding || repairing) 'slot': storage,
      if (adding || repairing) 'condition': 'good',
      if (!adding && !repairing) 'status': status,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(adding ? 'Add equipment' : repairing ? 'Verify repair · ${widget.item!.id}' : 'Set unavailable · ${widget.item!.id}'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (adding) ...[
        TextField(controller: device, decoration: const InputDecoration(labelText: 'Hardware ID')),
        DropdownButtonFormField<String>(
          initialValue: type, decoration: const InputDecoration(labelText: 'Resource type'),
          items: [for (final category in widget.categories)
            DropdownMenuItem(value: category.id, child: Text(category.label))],
          onChanged: (value) => setState(() => type = value!)),
      ],
      if (repairing) Text('Expected storage slot: ${widget.item!.slot}'),
      if (adding || repairing) ...[
        TextField(controller: slot, decoration: const InputDecoration(labelText: 'Storage slot')),
        CheckboxListTile(contentPadding: EdgeInsets.zero, value: verified,
          title: const Text('I checked the condition and placed the item in this slot'),
          onChanged: (value) => setState(() => verified = value ?? false)),
      ] else
        DropdownButtonFormField<String>(
          initialValue: status, decoration: const InputDecoration(labelText: 'Status'),
          items: const [DropdownMenuItem(value: 'maintenance', child: Text('Maintenance')),
            DropdownMenuItem(value: 'quarantined', child: Text('Quarantine'))],
          onChanged: (value) => setState(() => status = value!)),
      TextField(controller: reason, maxLength: 300, decoration: const InputDecoration(labelText: 'Reason', helperText: 'Do not include student details.')),
      if (error != null) Text(error!),
    ])),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      FilledButton(onPressed: confirm, child: const Text('Confirm inventory change')),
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
  late final id = TextEditingController(text: widget.category?.id ?? '');
  late final label = TextEditingController(text: widget.category?.label ?? '');
  final reason = TextEditingController();
  String? error;

  @override
  void dispose() {
    id.dispose(); label.dispose(); reason.dispose();
    super.dispose();
  }

  void save() {
    final key = id.text.trim().toLowerCase();
    final name = label.text.trim();
    if (!RegExp(r'^[a-z][a-z0-9_-]{0,39}$').hasMatch(key) ||
        ['constructor','prototype','__proto__'].contains(key) ||
        name.isEmpty || name.length > 60 || reason.text.trim().isEmpty) {
      setState(() => error = 'Enter a stable category ID, name and reason.');
      return;
    }
    Navigator.pop(context, <String,dynamic>{'action':'adminSaveCategory',
      'categoryId':key,'label':name,'reason':reason.text.trim()});
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.category == null ? 'Add resource category' : 'Rename resource category'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('Category IDs stay fixed so existing reservations remain valid.'),
      TextField(controller:id, readOnly:widget.category != null, maxLength:40,
          decoration:const InputDecoration(labelText:'Category ID')),
      TextField(controller:label,maxLength:60,decoration:const InputDecoration(labelText:'Category name')),
      TextField(controller:reason,maxLength:300,decoration:const InputDecoration(labelText:'Reason')),
      if(error != null) Text(error!),
    ])),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close')),
      FilledButton(onPressed:save,child:const Text('Save category')),
    ],
  );
}

class _ItemHistoryDialog extends StatelessWidget {
  const _ItemHistoryDialog({required this.history});
  final SharedEquipmentItemHistory history;

  String _time(DateTime date) =>
      '${date.toUtc().toIso8601String().substring(0,16).replaceFirst('T',' ')} UTC';

  String _action(String action) => const {
    'pickup':'Collected', 'assign':'Assigned in class', 'return':'Returned',
    'adminAddItem':'Added to inventory', 'adminSetUnavailable':'Marked unavailable',
    'adminRepair':'Repair verified',
  }[action] ?? action;

  @override
  Widget build(BuildContext context) {
    final hold = history.currentCustody;
    return AlertDialog(title: Text('Equipment history · ${history.deviceId}'),
      content: SizedBox(width: 480, child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Current custody', style: Theme.of(context).textTheme.titleMedium),
          if (hold == null) const Text('No outstanding custody')
          else ...[
            Text('Teacher: ${hold.teacherId}'),
            Text('Class: ${hold.classId} · ${hold.date} · P${hold.periods.join(', ')}'),
            Text('Collected: ${_time(hold.collectedAt)}'),
            Text('Due: ${_time(hold.dueAt)}'),
            if (hold.overdue) const Text('Overdue'),
          ],
          const Divider(height: 24),
          Text('Recent activity', style: Theme.of(context).textTheme.titleMedium),
          if (history.events.isEmpty) const Text('No recorded events'),
          for (final event in history.events)
            Padding(padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_action(event.action), style: Theme.of(context).textTheme.titleSmall),
                Text('${event.actorRole == 'teacher' ? 'Teacher' : 'Administrator'}: ${event.actorId}'),
                Text(_time(event.at)),
                if (event.classId != null)
                  Text('Class: ${event.classId} · ${event.date} · P${event.periods.join(', ')}'),
                if (event.condition != null) Text('Condition: ${event.condition}'),
                if (event.status != null) Text('Status: ${event.status}'),
                if (event.reason != null) Text('Reason: ${event.reason}'),
              ])),
          if (history.truncated) const Text('Showing the latest 25 events; earlier records are retained.'),
        ]),
      )),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))]);
  }
}
