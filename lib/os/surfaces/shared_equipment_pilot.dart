import 'dart:async';
import 'equipment_custody_dialog.dart';
import 'shared_equipment_admin_panel.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';

/// This transport is usable only from the dedicated synthetic web build.
bool get localEquipmentPilot => const bool.fromEnvironment('EQUIPMENT_PILOT') &&
    GradeFlowExistingProjectPreview.syntheticOnly &&
    Uri.base.scheme == 'http' && Uri.base.host == '127.0.0.1' && Uri.base.port == 7357;

class SharedEquipmentPilot extends StatefulWidget {
  const SharedEquipmentPilot({super.key, required this.date, required this.period, this.initialClassId,
    this.authenticatedGateway, this.authenticatedAdministrator = false});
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
  final counts = <String,int>{'ipad':1,'laptop':0};
  String? teacher, message;
  IsolatedEquipmentBookingAdapter? gateway;
  SharedEquipmentDay? day;
  bool busy = false;
  Timer? timer;
  Future<String> Function()? pending;

  @override
  void initState() {
    super.initState();
    if(widget.authenticatedGateway != null) {
      gateway=widget.authenticatedGateway;
      teacher=widget.authenticatedAdministrator?'equipment-admin':'Signed-in teacher';
      // Staging uses manual and post-operation refresh rather than the
      // emulator's five-second full-roster polling.
      if(!widget.authenticatedAdministrator) {
        WidgetsBinding.instance.addPostFrameCallback((_) { if(mounted) refresh(); });
      }
    }
  }

  Future<Map<String, dynamic>> post(Uri uri, Map<String, dynamic> body, [String? token]) async {
    final response = await http.post(uri, headers: {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    }, body: jsonEncode(body)).timeout(const Duration(seconds: 10));
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw SharedEquipmentFailure(result['code'] as String? ?? 'unconfirmed',
          result['message'] as String? ?? 'Unable to confirm the request.');
    }
    return result;
  }

  Future<void> signIn(String name) async {
    if(!localEquipmentPilot || widget.authenticatedGateway!=null) return;
    setState(() { busy = true; message = null; });
    try {
      final result = await post(Uri.parse('http://127.0.0.1:19096/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake'), {
        'email': '$name@example.invalid', 'password': 'SyntheticOnly123!', 'returnSecureToken': true,
      });
      final token = result['idToken'] as String;
      if (!mounted) return;
      teacher = name;
      gateway = IsolatedEquipmentBookingAdapter(schoolKey: 'demo-school',
          request: (command) => post(Uri.parse('http://127.0.0.1:7358/booking'), command, token));
      if (name != 'equipment-admin') {
        timer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
      }
    } catch (_) {
      message = 'Could not sign in to the equipment emulator.';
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
    } on SharedEquipmentFailure catch(e) {
      if(mounted) setState(() { day=null; message=e.message; if(e.code=='denied') pending=null; });
    } catch (_) {
      if (mounted) setState(() { day = null; message = 'Availability unavailable. Refresh to retry.'; });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit(Future<String> Function() operation) async {
    setState(() { busy = true; pending = operation; });
    try {
      message = await operation();
      pending = null;
    } on SharedEquipmentFailure catch (e) {
      message = e.message;
      if (['capacity','conflict','denied'].contains(e.code)) pending = null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
    await refresh();
  }

  SharedEquipmentLesson? get selectedLesson {
    final snapshot = day;
    if (snapshot == null || snapshot.date != date || periods.isEmpty) return null;
    final lessons = snapshot.lessons.where((l) => periods.contains(l.period)).toList();
    if (lessons.length != periods.length ||
        lessons.any((l) => l.classId != lessons.first.classId) ||
        (plannerClassId != null && plannerClassId != lessons.first.classId)) return null;
    return lessons.first;
  }

  void reserve() {
    final lesson = selectedLesson;
    if (lesson == null || day?.bookingOpen != true || busy || pending != null) return;
    final id = const Uuid().v4();
    final selected = periods.toList()..sort();
    final quantities = SharedEquipmentCounts(ipad: counts['ipad'] ?? 0, laptop: counts['laptop'] ?? 0,
      additional: {for (final c in day!.categories) if (c.id != 'ipad' && c.id != 'laptop') c.id: counts[c.id] ?? 0});
    final selectedDate = date;
    submit(() async {
      final booking = await gateway!.reserve(operationId: id, date: selectedDate,
          periods: selected, classId: lesson.classId, quantities: quantities);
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
    final command = await showDialog<Map<String,dynamic>>(context: context,
      builder: (_) => EquipmentCustodyDialog(booking: booking));
    if (!mounted || command == null) return;
    final id = const Uuid().v4();
    await submit(() async {
      final result = await gateway!.changeCustody(command, operationId: id);
      return 'Device update confirmed · ${result.status}';
    });
  }

  @override
  void dispose() { timer?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final editable = !busy && pending == null;
    final lesson = selectedLesson;
    return Scaffold(appBar: AppBar(title: const Text('Equipment Centre'),
      leading: IconButton(tooltip: 'Planner', icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go(AppRoutes.osPlanner))), body: ListView(
      padding: const EdgeInsets.all(16), children: [
        if (teacher == null && localEquipmentPilot && widget.authenticatedGateway == null)
          for (final name in ['teacher-a', 'teacher-b', 'equipment-admin'])
            OutlinedButton(onPressed: busy ? null : () => signIn(name), child: Text('Sign in as $name')),
        if (teacher == 'equipment-admin' && gateway != null)
          SharedEquipmentAdminPanel(gateway: gateway!,initialDate:date),
        if (teacher != null && teacher != 'equipment-admin') ...[
          Text(widget.authenticatedGateway == null ? 'Lesson booking · $teacher' : 'Lesson booking · staging'),
          OutlinedButton(onPressed: editable ? () async {
            final chosen = await showDatePicker(context: context, initialDate: DateTime.parse(date),
                firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (!mounted || chosen == null) return;
            setState(() { date = chosen.toIso8601String().substring(0, 10); day = null; plannerClassId = null; });
            await refresh();
          } : null, child: Text(date)),
          TextButton(onPressed: busy ? null : refresh, child: const Text('Refresh availability')),
          if (day != null) ...[
            if (!day!.bookingOpen) const Text('Bookings closed'),
            Wrap(spacing: 8, children: [for (final slot in day!.slots)
              FilterChip(label: Text('P${slot.period} · ${day!.categories.map((c) => '${slot.remaining.forType(c.id)} ${c.id == 'laptop' && c.label == 'Laptop' ? 'laptop' : c.label}').join(' · ')}'),
                selected: periods.contains(slot.period), onSelected: editable ? (add) => setState(() {
                  plannerClassId = null;
                  if (add) { periods.add(slot.period); } else { periods.remove(slot.period); }
                }) : null)]),
            if (lesson != null)
              ListTile(leading: const Icon(Icons.school_outlined),
                title: Text('Linked class: ${lesson.label}'),
                subtitle: Text('P${(periods.toList()..sort()).join(', ')}'))
            else
              const Padding(padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Choose periods linked to the same confirmed class. If the Planner link does not match, choose the correct periods.')),
            for (final category in day!.categories)
              ListTile(
                title: Text(category.id == 'ipad' && category.label == 'iPad' ? 'iPads' :
                    category.id == 'laptop' && category.label == 'Laptop' ? 'Laptops' : category.label),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: 'Fewer ${category.id == 'ipad' && category.label == 'iPad' ? 'iPads' : category.id == 'laptop' && category.label == 'Laptop' ? 'laptops' : category.label}',
                    onPressed: editable && (counts[category.id] ?? 0) > 0
                        ? () => setState(() => counts[category.id] = (counts[category.id] ?? 0) - 1)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Text('${counts[category.id] ?? 0}'),
                  IconButton(
                    tooltip: 'More ${category.id == 'ipad' && category.label == 'iPad' ? 'iPads' : category.id == 'laptop' && category.label == 'Laptop' ? 'laptops' : category.label}',
                    onPressed: editable && counts.values.fold<int>(0,(a,b)=>a+b) < 200
                        ? () => setState(() => counts[category.id] = (counts[category.id] ?? 0) + 1)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                ]),
              ),
            FilledButton(onPressed: editable && day!.bookingOpen && lesson != null &&
                counts.values.any((n) => n > 0) ? reserve : null, child: const Text('Reserve devices')),
            for (final booking in day!.ownBookings) ...[
              ListTile(title: Text('${booking.classId} · P${booking.periods.join(", ")} · ${booking.status}'),
                trailing: booking.status == 'reserved' ? TextButton(onPressed: editable ?
                    () => cancel(booking.id) : null, child: const Text('Cancel booking')) : null),
              if (['reserved','collected'].contains(booking.status))
                OutlinedButton(onPressed: editable ? () => manageDevices(booking) : null,
                  child: const Text('Manage devices')),
              for (final item in booking.custody)
                Text(item),
            ],
          ],
          if (pending != null && !busy)
            OutlinedButton(onPressed: () => submit(pending!), child: const Text('Retry request')),
        ],
        if (busy) const LinearProgressIndicator(),
        if (message != null) Text(message!),
      ],
    ));
  }
}
