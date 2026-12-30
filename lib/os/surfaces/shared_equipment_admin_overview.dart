import 'package:flutter/material.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/os/surfaces/shared_equipment_theme.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';

/// Read-only overview of the shared, school-scoped pilot.
class SharedEquipmentAdminOverview extends StatefulWidget {
  const SharedEquipmentAdminOverview({
    super.key,
    required this.gateway,
    required this.initialDate,
    this.embedded = false,
    this.onBack,
  });

  final IsolatedEquipmentBookingAdapter gateway;
  final String initialDate;
  final bool embedded;
  final VoidCallback? onBack;

  @override
  State<SharedEquipmentAdminOverview> createState() =>
      _SharedEquipmentAdminOverviewState();
}

class _SharedEquipmentAdminOverviewState
    extends State<SharedEquipmentAdminOverview> {
  late String date = widget.initialDate;
  SharedAdminDay? snapshot;
  bool loading = false;
  bool overdueOnly = false;
  String? error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
      snapshot = null;
    });
    try {
      final next = await widget.gateway.loadAdminDay(date);
      if (mounted) setState(() => snapshot = next);
    } on SharedEquipmentFailure catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String time(DateTime value) => formatEquipmentSchoolTime(
        value,
        timeZone: snapshot?.timeZone,
      );

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ambient = equipmentShowsWorkspaceWallpaper(context);
    final current = snapshot;
    final reservedCount = current == null
        ? 0
        : current.bookings.where((b) => b.booking.status == 'reserved').length;
    final overdueCount = current == null
        ? 0
        : current.outstanding.where((h) => h.overdue).length;

    final contentColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.embedded) ...[
          Row(
            children: [
              TextButton.icon(
                key: const ValueKey('equipment-overview-back-btn'),
                onPressed: widget.onBack,
                icon: const Icon(Icons.arrow_back, size: 18),
                label: const Text('Back to inventory'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Equipment overview',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    color: OSColors.text(dark),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
              equipmentCard(
                dark: dark,
                frosted: ambient,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.calendar_today, size: 17),
                          label: Text(date),
                          onPressed: loading
                              ? null
                              : () async {
                                  final selected = await showDatePicker(
                                    context: context,
                                    initialDate: DateTime.parse(date),
                                    firstDate: DateTime(2000),
                                    lastDate: DateTime(2100),
                                  );
                                  if (!mounted || selected == null) return;
                                  setState(
                                    () => date =
                                        selected.toIso8601String().substring(0, 10),
                                  );
                                  await refresh();
                                },
                        ),
                        OutlinedButton.icon(
                          onPressed: loading ? null : refresh,
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('Refresh overview'),
                        ),
                      ],
                    ),
                    if (current != null)
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          equipmentStatusPill(
                            current.bookingOpen
                                ? 'Bookings open'
                                : 'Bookings closed',
                            current.bookingOpen ? OSColors.green : OSColors.amber,
                            dark: dark,
                          ),
                          Text(
                            'School day: ${current.schoolToday} · ${current.timeZone}',
                            style: TextStyle(
                              color: OSColors.textSecondary(dark),
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              if (loading) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(minHeight: 3),
              ],
              if (error != null) ...[
                const SizedBox(height: 10),
                equipmentCard(
                  dark: dark,
                  frosted: ambient,
                  borderColor: OSColors.coral,
                  child: Text(error!),
                ),
              ],
              if (current != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    equipmentMetricTile(
                      label: '$reservedCount reserved',
                      icon: Icons.event_note_outlined,
                      accent: OSColors.cyan,
                      dark: dark,
                    ),
                    equipmentMetricTile(
                      label: '${current.outstanding.length} in custody',
                      icon: Icons.assignment_ind_outlined,
                      accent: OSColors.amber,
                      dark: dark,
                      highlight: current.outstanding.isNotEmpty,
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => overdueOnly = !overdueOnly),
                      child: equipmentMetricTile(
                        label: '$overdueCount overdue',
                        icon: Icons.warning_amber_rounded,
                        accent: OSColors.urgent,
                        dark: dark,
                        highlight: overdueOnly || overdueCount > 0,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                equipmentCard(
                  dark: dark,
                  frosted: ambient,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      equipmentSectionHeader(
                        title: 'Outstanding equipment · all dates',
                        subtitle: 'Active teacher custody and overdue devices',
                        icon: Icons.warning_amber_rounded,
                        accent:
                            overdueCount > 0 ? OSColors.urgent : OSColors.amber,
                        dark: dark,
                      ),
                      const SizedBox(height: 10),
                      if (current.outstanding.isEmpty)
                        Text(
                          'No outstanding equipment',
                          style: TextStyle(color: OSColors.textSecondary(dark)),
                        )
                      else
                        for (final h in current.outstanding.where(
                          (item) => !overdueOnly || item.overdue,
                        ))
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: OSColors.panelSurface(dark),
                              borderRadius: BorderRadius.circular(OSRadius.md),
                              border: Border.all(
                                color: (h.overdue
                                        ? OSColors.urgent
                                        : OSColors.amber)
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: ListTile(
                              leading: Icon(
                                h.overdue
                                    ? Icons.warning_amber
                                    : Icons.inventory_2_outlined,
                                color: h.overdue
                                    ? OSColors.urgent
                                    : OSColors.amber,
                              ),
                              title: Text(
                                '${h.deviceId} · ${h.overdue ? "Overdue" : "In custody"}',
                                style: TextStyle(
                                  color: OSColors.text(dark),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                'Teacher: ${h.displayTeacher}\nClass: ${h.displayClass} · ${h.date}\nDue: ${time(h.dueAt)}',
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                equipmentCard(
                  dark: dark,
                  frosted: ambient,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      equipmentSectionHeader(
                        title: 'Booking calendar · 8 periods',
                        subtitle: 'Availability and reservations per lesson period',
                        icon: Icons.calendar_view_day_outlined,
                        accent: OSColors.cyan,
                        dark: dark,
                      ),
                      const SizedBox(height: 10),
                      for (final slot in current.slots) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: OSColors.panelSurface(dark),
                            borderRadius: BorderRadius.circular(OSRadius.md),
                            border: Border.all(color: OSColors.border(dark)),
                          ),
                          child: ExpansionTile(
                            shape: const Border(),
                            title: Text(
                              'Period ${slot.period}',
                              style: TextStyle(
                                color: OSColors.text(dark),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              current.categories
                                  .map(
                                    (c) =>
                                        '${c.label}: ${slot.remaining.forType(c.id)} available',
                                  )
                                  .join(' · '),
                            ),
                            children: [
                              if (!current.bookings.any(
                                (b) => b.booking.periods.contains(slot.period),
                              ))
                                const ListTile(title: Text('No bookings')),
                              for (final b in current.bookings.where(
                                (b) => b.booking.periods.contains(slot.period),
                              ))
                                ListTile(
                                  title: Text(
                                    '${b.displayTeacher} · ${b.displayClass}',
                                  ),
                                  subtitle: Text(
                                    '${b.booking.status} · ${current.categories.where((c) => b.booking.quantities.forType(c.id) > 0).map((c) => '${b.booking.quantities.forType(c.id)} ${c.label}').join(', ')}',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              ],
    );
    if (widget.embedded) return contentColumn;
    return Scaffold(
      backgroundColor: equipmentScaffoldColor(context, dark),
      appBar: AppBar(
        toolbarHeight: 52,
        backgroundColor: equipmentChromeColor(context, dark),
        surfaceTintColor: Colors.transparent,
        foregroundColor: OSColors.text(dark),
        elevation: 0,
        title: const Text(
          'Equipment overview',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: contentColumn,
          ),
        ),
      ),
    );
  }
}
