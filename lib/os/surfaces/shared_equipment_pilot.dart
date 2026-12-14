import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:gradeflow/config/equipment_live_safety.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/os/surfaces/shared_equipment_theme.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import 'equipment_custody_dialog.dart';
import 'shared_equipment_admin_panel.dart';

/// This transport is usable only from the dedicated synthetic web build.
bool get localEquipmentPilot =>
    const bool.fromEnvironment('EQUIPMENT_PILOT') &&
    GradeFlowExistingProjectPreview.syntheticOnly &&
    Uri.base.scheme == 'http' &&
    Uri.base.host == '127.0.0.1' &&
    Uri.base.port == 7357;

class SharedEquipmentPilot extends StatefulWidget {
  const SharedEquipmentPilot({
    super.key,
    required this.date,
    required this.period,
    this.initialClassId,
    this.authenticatedGateway,
    this.authenticatedAdministrator = false,
  });

  final String date;
  final int period;
  final String? initialClassId;
  final IsolatedEquipmentBookingAdapter? authenticatedGateway;
  final bool authenticatedAdministrator;

  @override
  State<SharedEquipmentPilot> createState() => _SharedEquipmentPilotState();
}

class _SharedEquipmentPilotState extends State<SharedEquipmentPilot> {
  late String date = widget.date;
  late final periods = {widget.period};
  late String? plannerClassId = widget.initialClassId;
  String? manualClassId;
  final counts = <String, int>{'ipad': 1, 'laptop': 0};
  String? teacher, message;
  bool messageIsError = false;
  IsolatedEquipmentBookingAdapter? gateway;
  SharedEquipmentDay? day;
  bool busy = false;
  Timer? timer;
  Future<String> Function()? pending;

  @override
  void initState() {
    super.initState();
    if (widget.authenticatedGateway != null) {
      gateway = widget.authenticatedGateway;
      teacher = widget.authenticatedAdministrator
          ? 'equipment-admin'
          : 'Signed-in teacher';
      // Staging uses manual and post-operation refresh rather than the
      // emulator's five-second full-roster polling.
      if (!widget.authenticatedAdministrator) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) refresh();
        });
      }
    }
  }

  Future<Map<String, dynamic>> post(
    Uri uri,
    Map<String, dynamic> body, [
    String? token,
  ]) async {
    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            if (token != null) 'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 10));
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw SharedEquipmentFailure(
        result['code'] as String? ?? 'unconfirmed',
        result['message'] as String? ?? 'Unable to confirm the request.',
      );
    }
    return result;
  }

  Future<void> signIn(String name) async {
    if (!localEquipmentPilot || widget.authenticatedGateway != null) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final result = await post(
        Uri.parse(
          'http://127.0.0.1:19096/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake',
        ),
        {
          'email': '$name@example.invalid',
          'password': 'SyntheticOnly123!',
          'returnSecureToken': true,
        },
      );
      final token = result['idToken'] as String;
      if (!mounted) return;
      teacher = name;
      gateway = IsolatedEquipmentBookingAdapter(
        schoolKey: 'demo-school',
        request: (command) =>
            post(Uri.parse('http://127.0.0.1:7358/booking'), command, token),
      );
      if (name != 'equipment-admin') {
        timer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
      }
    } catch (_) {
      message = 'Could not sign in to the equipment emulator.';
      messageIsError = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (name != 'equipment-admin') await refresh();
  }

  Future<void> refresh() async {
    if (!mounted || busy || gateway == null) return;
    setState(() => busy = true);
    try {
      final next = await gateway!.loadDay(date: date);
      if (mounted && next.date == date) setState(() => day = next);
    } on SharedEquipmentFailure catch (e) {
      if (mounted) {
        setState(() {
          day = null;
          message = e.message;
          messageIsError = true;
          if (e.code == 'denied') pending = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          day = null;
          message = 'Availability unavailable. Refresh to retry.';
          messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit(Future<String> Function() operation) async {
    setState(() {
      busy = true;
      pending = operation;
    });
    try {
      message = await operation();
      messageIsError = false;
      pending = null;
    } on SharedEquipmentFailure catch (e) {
      message = e.message;
      messageIsError = true;
      if (['capacity', 'conflict', 'denied'].contains(e.code)) pending = null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
    await refresh();
  }

  SharedEquipmentLesson? get selectedLesson {
    final snapshot = day;
    if (snapshot == null || snapshot.date != date || periods.isEmpty) {
      return null;
    }
    final matched =
        snapshot.lessons.where((l) => periods.contains(l.period)).toList();
    if (matched.isNotEmpty) {
      final firstClassId = matched.first.classId;
      if (matched.any((l) => l.classId != firstClassId)) {
        return null;
      }
      if (plannerClassId != null && plannerClassId != firstClassId) {
        return null;
      }
      return matched.first;
    }
    if (snapshot.ownClasses.isNotEmpty) {
      final preferredId = manualClassId ?? plannerClassId;
      final chosen = snapshot.ownClasses
              .where((c) => c.classId == preferredId)
              .firstOrNull ??
          (snapshot.ownClasses.length == 1
              ? snapshot.ownClasses.first
              : null);
      if (chosen == null) return null;
      return SharedEquipmentLesson(
        period: (periods.toList()..sort()).first,
        classId: chosen.classId,
        label: chosen.label,
      );
    }
    return null;
  }

  String _unmatchedPeriodReason(SharedEquipmentDay snapshot) {
    if (periods.isEmpty) {
      return 'Select one or more periods above to reserve equipment.';
    }
    final matched =
        snapshot.lessons.where((l) => periods.contains(l.period)).toList();
    if (matched.isNotEmpty) {
      final firstClassId = matched.first.classId;
      if (matched.any((l) => l.classId != firstClassId)) {
        return 'Selected periods are linked to different classes. Pick periods for one class.';
      }
      if (plannerClassId != null && plannerClassId != firstClassId) {
        return 'Selected period is linked to ${matched.first.label}, which differs from your Planner class.';
      }
    }
    if (snapshot.ownClasses.isEmpty) {
      return 'No active classes found in your account. Add or restore a class in Classes first.';
    }
    return 'No timetable lesson matches P${(periods.toList()..sort()).join(', ')}. Choose one of your active classes below.';
  }

  void reserve() {
    final lesson = selectedLesson;
    if (lesson == null || day?.bookingOpen != true || busy || pending != null) {
      return;
    }
    final id = const Uuid().v4();
    final selected = periods.toList()..sort();
    final quantities = SharedEquipmentCounts(
      ipad: counts['ipad'] ?? 0,
      laptop: counts['laptop'] ?? 0,
      additional: {
        for (final c in day!.categories)
          if (c.id != 'ipad' && c.id != 'laptop') c.id: counts[c.id] ?? 0,
      },
    );
    final selectedDate = date;
    submit(() async {
      final booking = await gateway!.reserve(
        operationId: id,
        date: selectedDate,
        periods: selected,
        classId: lesson.classId,
        quantities: quantities,
      );
      return 'Booking ${booking.status}';
    });
  }

  void cancel(String bookingId) {
    final id = const Uuid().v4();
    submit(() async {
      await gateway!.cancel(operationId: id, bookingId: bookingId);
      return 'Booking cancelled';
    });
  }

  Future<void> manageDevices(SharedEquipmentBooking booking) async {
    final command = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => EquipmentCustodyDialog(booking: booking),
    );
    if (!mounted || command == null) return;
    final id = const Uuid().v4();
    await submit(() async {
      final result = await gateway!.changeCustody(command, operationId: id);
      return 'Device update confirmed · ${result.status}';
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  int _activeStep(SharedEquipmentDay? snapshot) {
    if (snapshot == null) return 0;
    final active = snapshot.ownBookings
        .where((b) => b.status == 'reserved' || b.status == 'collected')
        .toList();
    if (active.isEmpty) return 0;
    final collected = active.where((b) => b.custody.isNotEmpty).toList();
    if (collected.isEmpty) return 1;
    if (collected.any((b) => b.custody.any((c) => c.contains('assigned')))) {
      return 3;
    }
    return 2;
  }

  int _availableAcrossSelected(SharedEquipmentDay snapshot, String typeId) {
    final targetSlots = periods.isEmpty
        ? snapshot.slots
        : snapshot.slots.where((s) => periods.contains(s.period)).toList();
    final check = targetSlots.isEmpty ? snapshot.slots : targetSlots;
    if (check.isEmpty) return 0;
    var minCount = check.first.remaining.forType(typeId);
    for (final slot in check.skip(1)) {
      minCount = math.min(minCount, slot.remaining.forType(typeId));
    }
    return minCount;
  }

  Color _statusColor(String status, bool hasOverdue) {
    if (hasOverdue) return OSColors.urgent;
    return switch (status) {
      'collected' => OSColors.amber,
      'completed' => OSColors.green,
      'cancelled' => OSColors.coral,
      _ => OSColors.cyan,
    };
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ambient = equipmentShowsWorkspaceWallpaper(context);
    final editable = !busy && pending == null;
    final lesson = selectedLesson;
    final currentDay = day;

    return Scaffold(
      backgroundColor: equipmentScaffoldColor(context, dark),
      appBar: AppBar(
        toolbarHeight: 46,
        backgroundColor: equipmentChromeColor(context, dark),
        surfaceTintColor: Colors.transparent,
        foregroundColor: OSColors.text(dark),
        elevation: 0,
        title: const Text(
          'Equipment Centre',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        leading: IconButton(
          tooltip: 'Planner',
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            final router = GoRouter.maybeOf(context);
            if (router != null) {
              router.go(AppRoutes.osPlanner);
            } else {
              Navigator.of(context).maybePop();
            }
          },
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 920;
          final compact = constraints.maxWidth < 520;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              compact ? 12 : 16,
              compact ? 12 : 16,
              compact ? 12 : 16,
              104,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1240),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  if (teacher == null &&
                      localEquipmentPilot &&
                      widget.authenticatedGateway == null)
                    _buildSignInCard(dark, ambient),
                  if (teacher == 'equipment-admin' && gateway != null)
                    SharedEquipmentAdminPanel(
                      gateway: gateway!,
                      initialDate: date,
                    ),
                  if (teacher != null && teacher != 'equipment-admin') ...[
                    _buildTeacherTopBar(dark, editable, ambient),
                    const SizedBox(height: 8),
                    equipmentWorkflowStrip(
                      activeStep: _activeStep(currentDay),
                      dark: dark,
                      frosted: ambient,
                    ),
                    if (busy) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: const LinearProgressIndicator(minHeight: 3),
                      ),
                    ],
                    if (message != null) ...[
                      const SizedBox(height: 8),
                      _buildMessageBanner(dark, message!, ambient),
                    ],
                    if (pending != null && !busy) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: () => submit(pending!),
                          icon: const Icon(Icons.replay_rounded, size: 18),
                          label: const Text('Retry request'),
                        ),
                      ),
                    ],
                    if (currentDay != null) ...[
                      if (!currentDay.bookingOpen) ...[
                        const SizedBox(height: 8),
                        _buildClosedBanner(dark, ambient),
                      ],
                      const SizedBox(height: 10),
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 11,
                              child: _buildBookingColumn(
                                dark: dark,
                                ambient: ambient,
                                currentDay: currentDay,
                                lesson: lesson,
                                editable: editable,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              flex: 9,
                              child: _buildBookingsAndCustodyColumn(
                                dark: dark,
                                ambient: ambient,
                                currentDay: currentDay,
                                editable: editable,
                              ),
                            ),
                          ],
                        )
                      else ...[
                        _buildBookingColumn(
                          dark: dark,
                          ambient: ambient,
                          currentDay: currentDay,
                          lesson: lesson,
                          editable: editable,
                        ),
                        const SizedBox(height: 14),
                        _buildBookingsAndCustodyColumn(
                          dark: dark,
                          ambient: ambient,
                          currentDay: currentDay,
                          editable: editable,
                        ),
                      ],
                    ],
                  ],
                  if ((teacher == null || teacher == 'equipment-admin') &&
                      busy) ...[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(),
                  ],
                  if ((teacher == null || teacher == 'equipment-admin') &&
                      message != null) ...[
                    const SizedBox(height: 10),
                    _buildMessageBanner(dark, message!, ambient),
                  ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSignInCard(bool dark, bool ambient) => equipmentCard(
        dark: dark,
        frosted: ambient,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            equipmentSectionHeader(
              title: 'Equipment pilot accounts',
              subtitle: 'Choose a synthetic classroom or administrator identity',
              icon: Icons.badge_outlined,
              accent: OSColors.cyan,
              dark: dark,
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final name in ['teacher-a', 'teacher-b', 'equipment-admin'])
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => signIn(name),
                    icon: Icon(
                      name == 'equipment-admin'
                          ? Icons.admin_panel_settings_outlined
                          : Icons.person_outline_rounded,
                      size: 18,
                    ),
                    label: Text('Sign in as $name'),
                  ),
              ],
            ),
          ],
        ),
      );

  Widget _buildTeacherTopBar(bool dark, bool editable, bool ambient) =>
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
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: OSColors.cyan.withValues(alpha: dark ? 0.18 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.devices_other_rounded,
                    color: OSColors.cyan,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.authenticatedGateway == null
                            ? 'Lesson booking · $teacher'
                            : EquipmentLiveSafety.routeAvailable
                                ? 'Lesson booking'
                                : 'Lesson booking · staging',
                        style: TextStyle(
                          color: OSColors.text(dark),
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Shared cart schedule and QR custody',
                        style: TextStyle(
                          color: OSColors.textSecondary(dark),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: editable
                      ? () async {
                          final chosen = await showDatePicker(
                            context: context,
                            initialDate: DateTime.parse(date),
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (!mounted || chosen == null) return;
                          setState(() {
                            date = chosen.toIso8601String().substring(0, 10);
                            day = null;
                            plannerClassId = null;
                          });
                          await refresh();
                        }
                      : null,
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(date),
                ),
                TextButton.icon(
                  onPressed: busy ? null : refresh,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Refresh availability'),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _buildClosedBanner(bool dark, bool ambient) => equipmentCard(
        dark: dark,
        frosted: ambient,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        borderColor: OSColors.amber.withValues(alpha: 0.65),
        backgroundColor: OSColors.amber.withValues(alpha: dark ? 0.12 : 0.08),
        child: Row(
          children: [
            const Icon(Icons.event_busy_rounded, color: OSColors.amber),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Bookings closed',
                    style: TextStyle(
                      color: OSColors.amber,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'New reservations are paused for this date, while existing custody checkouts and returns remain active.',
                    style: TextStyle(
                      color: OSColors.textSecondary(dark),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _buildMessageBanner(bool dark, String text, bool ambient) {
    final accent = messageIsError ? OSColors.coral : OSColors.green;
    return equipmentCard(
      dark: dark,
      frosted: ambient,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      borderColor: accent.withValues(alpha: 0.55),
      backgroundColor: accent.withValues(alpha: dark ? 0.12 : 0.08),
      child: Row(
        children: [
          Icon(
            messageIsError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline,
            color: accent,
            size: 19,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: OSColors.text(dark),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookingColumn({
    required bool dark,
    required bool ambient,
    required SharedEquipmentDay currentDay,
    required SharedEquipmentLesson? lesson,
    required bool editable,
  }) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          equipmentCard(
            dark: dark,
            frosted: ambient,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                equipmentSectionHeader(
                  title: '1. Select timetable periods',
                  subtitle: 'Live school cart availability per period',
                  icon: Icons.schedule_rounded,
                  accent: OSColors.cyan,
                  dark: dark,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final slot in currentDay.slots)
                      FilterChip(
                        label: Text(
                          'P${slot.period} · ${currentDay.categories.map((c) => '${slot.remaining.forType(c.id)} ${c.id == 'laptop' && c.label == 'Laptop' ? 'laptop' : c.label}').join(' · ')}',
                        ),
                        selected: periods.contains(slot.period),
                        onSelected: editable
                            ? (add) => setState(() {
                                  plannerClassId = null;
                                  if (add) {
                                    periods.add(slot.period);
                                  } else {
                                    periods.remove(slot.period);
                                  }
                                })
                            : null,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: (lesson != null ? OSColors.green : OSColors.amber)
                        .withValues(alpha: dark ? 0.12 : 0.08),
                    borderRadius: BorderRadius.circular(OSRadius.md),
                    border: Border.all(
                      color: (lesson != null ? OSColors.green : OSColors.amber)
                          .withValues(alpha: 0.45),
                    ),
                  ),
                  child: lesson != null
                      ? Row(
                          children: [
                            const Icon(
                              Icons.school_outlined,
                              color: OSColors.green,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                    Text(
                                      'Linked class: ${lesson.label}',
                                      style: TextStyle(
                                        color: OSColors.text(dark),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'P${(periods.toList()..sort()).join(', ')}',
                                      style: TextStyle(
                                        color: OSColors.textSecondary(dark),
                                        fontSize: 12.5,
                                      ),
                                    ),
                                    if (!currentDay.lessons.any(
                                            (l) => periods.contains(l.period)) &&
                                        currentDay.ownClasses.length > 1) ...[
                                      const SizedBox(height: 8),
                                      DropdownButtonFormField<String>(
                                        initialValue: lesson.classId,
                                        isDense: true,
                                        decoration: const InputDecoration(
                                          labelText: 'Class for this booking',
                                          border: OutlineInputBorder(),
                                          contentPadding: EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 8,
                                          ),
                                        ),
                                        items: [
                                          for (final cls in currentDay.ownClasses)
                                            DropdownMenuItem(
                                              value: cls.classId,
                                              child: Text(
                                                cls.label,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                        ],
                                        onChanged: editable
                                            ? (value) {
                                                if (value == null) return;
                                                setState(() =>
                                                    manualClassId = value);
                                              }
                                            : null,
                                      ),
                                    ],
                                ],
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.warning_amber_rounded,
                                  color: OSColors.amber,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _unmatchedPeriodReason(currentDay),
                                    style: TextStyle(
                                      color: OSColors.text(dark),
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (periods.isNotEmpty &&
                                !currentDay.lessons.any(
                                    (l) => periods.contains(l.period)) &&
                                currentDay.ownClasses.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              DropdownButtonFormField<String>(
                                initialValue: currentDay.ownClasses.any(
                                        (c) => c.classId == manualClassId)
                                    ? manualClassId
                                    : null,
                                isDense: true,
                                decoration: const InputDecoration(
                                  labelText: 'Class for this booking',
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                ),
                                items: [
                                  for (final cls in currentDay.ownClasses)
                                    DropdownMenuItem(
                                      value: cls.classId,
                                      child: Text(
                                        cls.label,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: editable
                                    ? (value) {
                                        if (value == null) return;
                                        setState(() => manualClassId = value);
                                      }
                                    : null,
                              ),
                            ],
                          ],
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          equipmentCard(
            dark: dark,
            frosted: ambient,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                equipmentSectionHeader(
                  title: '2. Choose resource quantities',
                  subtitle: 'Counts stay dynamic across school categories',
                  icon: Icons.devices_rounded,
                  accent: OSColors.blueSoft,
                  dark: dark,
                ),
                const SizedBox(height: 10),
                for (final category in currentDay.categories) ...[
                  _buildCategoryRow(
                    dark: dark,
                    currentDay: currentDay,
                    category: category,
                    editable: editable,
                  ),
                  const SizedBox(height: 6),
                ],
                const SizedBox(height: 4),
                FilledButton.icon(
                  onPressed: editable &&
                          currentDay.bookingOpen &&
                          lesson != null &&
                          counts.values.any((n) => n > 0)
                      ? reserve
                      : null,
                  icon: const Icon(Icons.bookmark_add_outlined, size: 19),
                  label: const Text('Reserve devices'),
                ),
              ],
            ),
          ),
        ],
      );

  Widget _buildCategoryRow({
    required bool dark,
    required SharedEquipmentDay currentDay,
    required SharedEquipmentCategory category,
    required bool editable,
  }) {
    final titleLabel = category.id == 'ipad' && category.label == 'iPad'
        ? 'iPads'
        : category.id == 'laptop' && category.label == 'Laptop'
            ? 'Laptops'
            : category.label;
    final tooltipTarget = category.id == 'ipad' && category.label == 'iPad'
        ? 'iPads'
        : category.id == 'laptop' && category.label == 'Laptop'
            ? 'laptops'
            : category.label;
    final free = _availableAcrossSelected(currentDay, category.id);
    final selectedCount = counts[category.id] ?? 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: OSColors.panelSurface(dark),
        borderRadius: BorderRadius.circular(OSRadius.md),
        border: Border.all(
          color: selectedCount > 0
              ? OSColors.cyan.withValues(alpha: 0.45)
              : OSColors.border(dark),
        ),
      ),
      child: Row(
        children: [
          Icon(
            equipmentCategoryIcon(category.id),
            size: 20,
            color: selectedCount > 0
                ? OSColors.cyan
                : OSColors.textSecondary(dark),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titleLabel,
                  style: TextStyle(
                    color: OSColors.text(dark),
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                Text(
                  '$free free in selected periods',
                  style: TextStyle(
                    color: OSColors.textSecondary(dark),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Fewer $tooltipTarget',
            onPressed: editable && selectedCount > 0
                ? () => setState(() => counts[category.id] = selectedCount - 1)
                : null,
            icon: const Icon(Icons.remove),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 28),
            alignment: Alignment.center,
            child: Text(
              '$selectedCount',
              style: TextStyle(
                color: OSColors.text(dark),
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
          ),
          IconButton(
            tooltip: 'More $tooltipTarget',
            onPressed: editable && counts.values.fold<int>(0, (a, b) => a + b) < 200
                ? () => setState(() => counts[category.id] = selectedCount + 1)
                : null,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }

  Widget _buildBookingsAndCustodyColumn({
    required bool dark,
    required bool ambient,
    required SharedEquipmentDay currentDay,
    required bool editable,
  }) =>
      equipmentCard(
        dark: dark,
        frosted: ambient,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            equipmentSectionHeader(
              title: 'My bookings & device custody',
              subtitle:
                  'Collect at cart, optionally assign in class, then return',
              icon: Icons.qr_code_2_rounded,
              accent: OSColors.amber,
              dark: dark,
            ),
            const SizedBox(height: 12),
            if (currentDay.ownBookings.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: OSColors.panelSurface(dark),
                  borderRadius: BorderRadius.circular(OSRadius.md),
                  border: Border.all(color: OSColors.border(dark)),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.event_available_outlined,
                      color: OSColors.textMuted(dark),
                      size: 30,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'No bookings for this date yet',
                      style: TextStyle(
                        color: OSColors.text(dark),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Choose periods and quantities on the left to reserve hardware.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: OSColors.textSecondary(dark),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              )
            else
              for (final booking in currentDay.ownBookings) ...[
                _buildBookingCard(
                  dark: dark,
                  currentDay: currentDay,
                  booking: booking,
                  editable: editable,
                ),
                const SizedBox(height: 10),
              ],
          ],
        ),
      );

  Widget _buildBookingCard({
    required bool dark,
    required SharedEquipmentDay currentDay,
    required SharedEquipmentBooking booking,
    required bool editable,
  }) {
    final hasOverdue = booking.custody.any((item) => item.contains('overdue'));
    final statusColor = _statusColor(booking.status, hasOverdue);
    final canManage = ['reserved', 'collected'].contains(booking.status);
    final quantitySummary = currentDay.categories
        .where((c) => booking.quantities.forType(c.id) > 0)
        .map((c) => '${booking.quantities.forType(c.id)} ${c.label}')
        .join(' · ');

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: OSColors.panelSurface(dark),
        borderRadius: BorderRadius.circular(OSRadius.md),
        border: Border.all(
          color: hasOverdue
              ? OSColors.urgent.withValues(alpha: 0.7)
              : statusColor.withValues(alpha: 0.42),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${booking.classId} · P${booking.periods.join(", ")} · ${booking.status}',
                  style: TextStyle(
                    color: OSColors.text(dark),
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              equipmentStatusPill(
                hasOverdue ? 'overdue' : booking.status,
                statusColor,
                dark: dark,
              ),
            ],
          ),
          if (quantitySummary.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              quantitySummary,
              style: TextStyle(
                color: OSColors.textSecondary(dark),
                fontSize: 12.5,
              ),
            ),
          ],
          if (booking.custody.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in booking.custody)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: (item.contains('overdue')
                              ? OSColors.urgent
                              : item.contains('returned')
                                  ? OSColors.green
                                  : OSColors.amber)
                          .withValues(alpha: dark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: (item.contains('overdue')
                                ? OSColors.urgent
                                : item.contains('returned')
                                    ? OSColors.green
                                    : OSColors.amber)
                            .withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      item,
                      style: TextStyle(
                        color: OSColors.text(dark),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (canManage || booking.status == 'reserved') ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (canManage)
                  OutlinedButton.icon(
                    onPressed: editable ? () => manageDevices(booking) : null,
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                    label: const Text('Manage devices'),
                  ),
                if (booking.status == 'reserved')
                  TextButton(
                    onPressed: editable ? () => cancel(booking.id) : null,
                    child: const Text('Cancel booking'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
