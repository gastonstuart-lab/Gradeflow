import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/equipment_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:provider/provider.dart';

enum _EquipmentTab { reserve, scan, custody, admin }

class EquipmentSurface extends StatefulWidget {
  const EquipmentSurface({super.key});

  @override
  State<EquipmentSurface> createState() => _EquipmentSurfaceState();
}

class _EquipmentSurfaceState extends State<EquipmentSurface> {
  _EquipmentTab _tab = _EquipmentTab.reserve;
  late DateTime _selectedDate;
  int _selectedPeriod = 1;
  EquipmentType _selectedType = EquipmentType.ipad;
  int _quantity = 10;
  String? _selectedClassId;
  String? _activeBookingId;
  String? _selectedLeadStudentId;
  EquipmentReturnCondition _returnCondition = EquipmentReturnCondition.good;
  EquipmentType? _inventoryFilter;

  final TextEditingController _notesCtrl = TextEditingController();
  final TextEditingController _checkoutQrCtrl = TextEditingController();
  final TextEditingController _returnQrCtrl = TextEditingController();
  final TextEditingController _returnSlotCtrl = TextEditingController();
  final TextEditingController _returnIssueCtrl = TextEditingController();

  String? _loadedRosterClassId;
  String? _feedbackBanner;
  bool _feedbackOk = true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<EquipmentService>().initialize();
    });
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    _checkoutQrCtrl.dispose();
    _returnQrCtrl.dispose();
    _returnSlotCtrl.dispose();
    _returnIssueCtrl.dispose();
    super.dispose();
  }

  String get _dateKey => EquipmentService.formatDateKey(_selectedDate);

  void _setFeedback(EquipmentActionResult result) {
    setState(() {
      _feedbackBanner = result.message;
      _feedbackOk = result.ok;
    });
  }

  Future<void> _ensureRosterLoaded(String? classId) async {
    if (classId == null || classId.isEmpty || _loadedRosterClassId == classId) {
      return;
    }
    _loadedRosterClassId = classId;
    await context.read<StudentService>().loadStudents(classId);
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final auth = context.watch<AuthService>();
    final classService = context.watch<ClassService>();
    final studentService = context.watch<StudentService>();
    final equipment = context.watch<EquipmentService>();

    final classes = classService.activeClasses;
    final Class? selectedClass = classes
            .where((c) => c.classId == _selectedClassId)
            .firstOrNull ??
        classes.firstOrNull;
    if (selectedClass != null && _loadedRosterClassId != selectedClass.classId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureRosterLoaded(selectedClass.classId);
      });
    }

    final bookings = equipment.bookings;
    final activeBooking = bookings
            .where((b) => b.bookingId == _activeBookingId)
            .firstOrNull ??
        bookings
            .where(
              (b) =>
                  b.status == EquipmentBookingStatus.reserved ||
                  b.status == EquipmentBookingStatus.active ||
                  b.status == EquipmentBookingStatus.overdue,
            )
            .firstOrNull;
    if (activeBooking != null && _loadedRosterClassId != activeBooking.classId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureRosterLoaded(activeBooking.classId);
      });
    }

    final roster = studentService.students;
    final Student? leadStudent =
        roster.where((s) => s.studentId == _selectedLeadStudentId).firstOrNull ??
            roster.firstOrNull;

    final ipadAvail = equipment.availableCountForSlot(
      dateKey: _dateKey,
      period: _selectedPeriod,
      type: EquipmentType.ipad,
    );
    final laptopAvail = equipment.availableCountForSlot(
      dateKey: _dateKey,
      period: _selectedPeriod,
      type: EquipmentType.laptop,
    );
    final ipadTotalFunc = equipment.functionalCapacityForType(EquipmentType.ipad);
    final laptopTotalFunc =
        equipment.functionalCapacityForType(EquipmentType.laptop);
    final quarantinedCount = equipment.quarantinedOrBrokenItems.length;
    final overdueBookings = bookings
        .where((b) => b.status == EquipmentBookingStatus.overdue)
        .toList(growable: false);

    return Scaffold(
      backgroundColor: OSColors.bg(dark),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 96),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1180),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(context, dark),
                  const SizedBox(height: 16),
                  _buildCapacityStrip(
                    dark: dark,
                    ipadAvail: ipadAvail,
                    ipadPool: ipadTotalFunc,
                    laptopAvail: laptopAvail,
                    laptopPool: laptopTotalFunc,
                    quarantinedCount: quarantinedCount,
                    overdueCount: overdueBookings.length,
                  ),
                  if (_feedbackBanner != null) ...[
                    const SizedBox(height: 12),
                    _FeedbackCallout(
                      message: _feedbackBanner!,
                      ok: _feedbackOk,
                      onDismiss: () => setState(() => _feedbackBanner = null),
                    ),
                  ],
                  const SizedBox(height: 16),
                  _buildTabBar(dark),
                  const SizedBox(height: 16),
                  switch (_tab) {
                    _EquipmentTab.reserve => _buildReserveTab(
                        context: context,
                        dark: dark,
                        auth: auth,
                        equipment: equipment,
                        classes: classes,
                        selectedClass: selectedClass,
                      ),
                    _EquipmentTab.scan => _buildScanTab(
                        context: context,
                        dark: dark,
                        auth: auth,
                        equipment: equipment,
                        bookings: bookings,
                        activeBooking: activeBooking,
                        roster: roster,
                        leadStudent: leadStudent,
                      ),
                    _EquipmentTab.custody => _buildCustodyTab(
                        context: context,
                        dark: dark,
                        equipment: equipment,
                        overdueBookings: overdueBookings,
                      ),
                    _EquipmentTab.admin => _buildAdminTab(
                        context: context,
                        dark: dark,
                        auth: auth,
                        equipment: equipment,
                      ),
                  },
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool dark) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 12,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Equipment Centre',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: OSColors.text(dark),
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              'Fictional school device carts (48 iPads · 15 Laptops · Periods 1–8 · QR custody without student PII)',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: OSColors.textSecondary(dark),
                  ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('equipment-open-planner-btn'),
              onPressed: () => context.go(AppRoutes.osPlanner),
              icon: const Icon(Icons.calendar_month_outlined, size: 18),
              label: const Text('Planner'),
            ),
            OutlinedButton.icon(
              key: const ValueKey('equipment-open-home-btn'),
              onPressed: () => context.go(AppRoutes.osHome),
              icon: const Icon(Icons.home_outlined, size: 18),
              label: const Text('Home'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCapacityStrip({
    required bool dark,
    required int ipadAvail,
    required int ipadPool,
    required int laptopAvail,
    required int laptopPool,
    required int quarantinedCount,
    required int overdueCount,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cards = [
          _StatTile(
            dark: dark,
            title: 'iPads · $_dateKey P$_selectedPeriod',
            value: '$ipadAvail / $ipadPool free',
            subtitle: '${EquipmentService.totalIpads} total fleet (Cart A & B)',
            icon: Icons.tablet_mac_rounded,
            accent: OSColors.blue,
          ),
          _StatTile(
            dark: dark,
            title: 'Laptops · $_dateKey P$_selectedPeriod',
            value: '$laptopAvail / $laptopPool free',
            subtitle: '${EquipmentService.totalLaptops} total fleet (Cabinet)',
            icon: Icons.laptop_mac_rounded,
            accent: OSColors.teachAccent,
          ),
          _StatTile(
            dark: dark,
            title: 'Quarantine & Overdue',
            value: '$quarantinedCount quarantined · $overdueCount overdue',
            subtitle: 'Blocked until returned or repaired',
            icon: Icons.build_circle_outlined,
            accent: (quarantinedCount > 0 || overdueCount > 0)
                ? OSColors.amber
                : OSColors.green,
          ),
        ];

        if (constraints.maxWidth < 820) {
          return Column(
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                cards[i],
                if (i < cards.length - 1) const SizedBox(height: 10),
              ],
            ],
          );
        }
        return Row(
          children: [
            for (int i = 0; i < cards.length; i++) ...[
              Expanded(child: cards[i]),
              if (i < cards.length - 1) const SizedBox(width: 12),
            ],
          ],
        );
      },
    );
  }

  Widget _buildTabBar(bool dark) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final entry in const [
          (_EquipmentTab.reserve, 'Reserve & Bookings', Icons.event_available_rounded),
          (_EquipmentTab.scan, 'QR Checkout & Return', Icons.qr_code_scanner_rounded),
          (_EquipmentTab.custody, 'Custody & Overdue', Icons.fact_check_outlined),
          (_EquipmentTab.admin, 'Admin Repair', Icons.admin_panel_settings_outlined),
        ])
          ChoiceChip(
            key: ValueKey('equipment-tab-${entry.$1.name}'),
            avatar: Icon(entry.$3, size: 17),
            label: Text(entry.$2),
            selected: _tab == entry.$1,
            onSelected: (_) => setState(() => _tab = entry.$1),
          ),
      ],
    );
  }

  Widget _buildReserveTab({
    required BuildContext context,
    required bool dark,
    required AuthService auth,
    required EquipmentService equipment,
    required List<Class> classes,
    required Class? selectedClass,
  }) {
    final availableForChoice = equipment.availableCountForSlot(
      dateKey: _dateKey,
      period: _selectedPeriod,
      type: _selectedType,
    );
    final user = auth.currentUser;
    final teacherId = user?.userId ?? 'fictional-teacher';
    final teacherName =
        (user?.fullName.trim().isNotEmpty ?? false) ? user!.fullName : 'Teacher';

    return LayoutBuilder(
      builder: (context, constraints) {
        final formCard = _SurfaceCard(
          dark: dark,
          title: 'Book shared devices',
          subtitle:
              'Reservations check live slot capacity across Periods 1–8 and protect confirmed bookings.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('equipment-date-btn'),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _selectedDate,
                        firstDate: DateTime(2025),
                        lastDate: DateTime(2030),
                      );
                      if (picked != null && mounted) {
                        setState(() => _selectedDate = picked);
                      }
                    },
                    icon: const Icon(Icons.today_rounded, size: 18),
                    label: Text('Date: $_dateKey'),
                  ),
                  DropdownButton<String>(
                    key: const ValueKey('equipment-class-dropdown'),
                    value: selectedClass?.classId ?? '__fictional_j2a__',
                    items: classes.isEmpty
                        ? const [
                            DropdownMenuItem(
                              value: '__fictional_j2a__',
                              child: Text('J2A Sample Class (fictional)'),
                            ),
                          ]
                        : [
                            for (final cls in classes)
                              DropdownMenuItem(
                                value: cls.classId,
                                child: Text('${cls.className} (${cls.subject})'),
                              ),
                          ],
                    onChanged: (val) {
                      setState(() => _selectedClassId = val);
                      _ensureRosterLoaded(val);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Period (1–8)',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (int p = 1; p <= EquipmentService.periodsPerDay; p++)
                    ChoiceChip(
                      key: ValueKey('equipment-period-$p'),
                      label: Text('P$p'),
                      selected: _selectedPeriod == p,
                      onSelected: (_) => setState(() => _selectedPeriod = p),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    key: const ValueKey('equipment-type-ipad'),
                    label: const Text('iPads (48 cart)'),
                    selected: _selectedType == EquipmentType.ipad,
                    onSelected: (_) =>
                        setState(() => _selectedType = EquipmentType.ipad),
                  ),
                  ChoiceChip(
                    key: const ValueKey('equipment-type-laptop'),
                    label: const Text('Laptops (15 cabinet)'),
                    selected: _selectedType == EquipmentType.laptop,
                    onSelected: (_) =>
                        setState(() => _selectedType = EquipmentType.laptop),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Quantity: $_quantity',
                          style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(width: 8),
                      IconButton(
                        key: const ValueKey('equipment-qty-minus'),
                        onPressed: _quantity > 1
                            ? () => setState(() => _quantity--)
                            : null,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      IconButton(
                        key: const ValueKey('equipment-qty-plus'),
                        onPressed: _quantity < EquipmentService.totalIpads
                            ? () => setState(() => _quantity++)
                            : null,
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                  Text(
                    '$availableForChoice available',
                    style: TextStyle(
                      color: availableForChoice >= _quantity
                          ? OSColors.green
                          : Colors.redAccent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Lesson note (optional, e.g. Listening Quiz)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const ValueKey('equipment-reserve-btn'),
                onPressed: () {
                  final res = equipment.reserveEquipment(
                    teacherId: teacherId,
                    teacherName: teacherName,
                    classId: selectedClass?.classId ?? 'fictional-j2a',
                    className: selectedClass?.className ?? 'J2A Sample',
                    dateKey: _dateKey,
                    period: _selectedPeriod,
                    type: _selectedType,
                    quantity: _quantity,
                    notes: _notesCtrl.text,
                  );
                  if (res.ok && res.booking != null) {
                    setState(() => _activeBookingId = res.booking!.bookingId);
                    _notesCtrl.clear();
                  }
                  _setFeedback(res);
                },
                icon: const Icon(Icons.check_circle_outline),
                label: Text(
                  'Confirm $_quantity ${_selectedType.pluralLabel} · P$_selectedPeriod',
                ),
              ),
            ],
          ),
        );

        final bookingsCard = _SurfaceCard(
          dark: dark,
          title: 'Confirmed & recent bookings (${equipment.bookings.length})',
          subtitle: 'Select a booking to scan QR codes out to students.',
          child: equipment.bookings.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('No equipment bookings yet.'),
                )
              : Column(
                  children: [
                    for (final b in equipment.bookings.take(12))
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(
                            '${b.className} · ${b.requestedQuantity} ${b.resourceType.pluralLabel} · ${b.dateKey} P${b.period}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${b.teacherName} · ${b.status.label} · ${b.checkedOutDeviceIds.length}/${b.requestedQuantity} checked out, ${b.outstandingCount} out',
                          ),
                          trailing: Wrap(
                            spacing: 6,
                            children: [
                              if (b.status == EquipmentBookingStatus.reserved ||
                                  b.status == EquipmentBookingStatus.active ||
                                  b.status == EquipmentBookingStatus.overdue)
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      _activeBookingId = b.bookingId;
                                      _tab = _EquipmentTab.scan;
                                    });
                                    _ensureRosterLoaded(b.classId);
                                  },
                                  child: const Text('Scan QR'),
                                ),
                              if (b.status == EquipmentBookingStatus.reserved &&
                                  b.outstandingCount == 0)
                                TextButton(
                                  onPressed: () => _setFeedback(
                                    equipment.cancelBooking(
                                      bookingId: b.bookingId,
                                      actorTeacherId: teacherId,
                                      actorTeacherName: teacherName,
                                    ),
                                  ),
                                  child: const Text('Cancel'),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        );

        if (constraints.maxWidth < 900) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [formCard, const SizedBox(height: 16), bookingsCard],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 5, child: formCard),
            const SizedBox(width: 16),
            Expanded(flex: 6, child: bookingsCard),
          ],
        );
      },
    );
  }

  Widget _buildScanTab({
    required BuildContext context,
    required bool dark,
    required AuthService auth,
    required EquipmentService equipment,
    required List<EquipmentBooking> bookings,
    required EquipmentBooking? activeBooking,
    required List<Student> roster,
    required Student? leadStudent,
  }) {
    final user = auth.currentUser;
    final teacherId = user?.userId ?? 'fictional-teacher';
    final teacherName =
        (user?.fullName.trim().isNotEmpty ?? false) ? user!.fullName : 'Teacher';
    final openBookings = bookings
        .where(
          (b) =>
              b.status == EquipmentBookingStatus.reserved ||
              b.status == EquipmentBookingStatus.active ||
              b.status == EquipmentBookingStatus.overdue,
        )
        .toList(growable: false);

    final fallbackStudent = leadStudent ??
        Student(
          studentId: 'fictional-stu-01',
          chineseName: '林子軒',
          englishFirstName: 'Ethan',
          englishLastName: 'Lin',
          seatNo: '01',
          classId: activeBooking?.classId ?? 'fictional-j2a',
          createdAt: DateTime(2026, 9, 1),
          updatedAt: DateTime(2026, 9, 1),
        );

    final checkoutCard = _SurfaceCard(
      dark: dark,
      title: 'QR Checkout · Assign 1 lead student',
      subtitle:
          'QR payloads store only the hardware code (e.g. GF-EQ:IPAD-01) with zero student PII.',
      child: openBookings.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('Reserve devices first to unlock QR checkout.'),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  key: const ValueKey('equipment-active-booking-select'),
                  initialValue: activeBooking?.bookingId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Active booking',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final b in openBookings)
                      DropdownMenuItem(
                        value: b.bookingId,
                        child: Text(
                          '${b.className} · ${b.dateKey} P${b.period} (${b.checkedOutDeviceIds.length}/${b.requestedQuantity} ${b.resourceType.pluralLabel})',
                        ),
                      ),
                  ],
                  onChanged: (id) {
                    setState(() => _activeBookingId = id);
                    final found =
                        openBookings.where((b) => b.bookingId == id).firstOrNull;
                    if (found != null) _ensureRosterLoaded(found.classId);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const ValueKey('equipment-lead-student-select'),
                  initialValue: fallbackStudent.studentId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Lead student responsible for device',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: roster.isEmpty
                      ? [
                          DropdownMenuItem(
                            value: fallbackStudent.studentId,
                            child: Text(
                              '${fallbackStudent.englishFullName} (${fallbackStudent.chineseName})',
                            ),
                          ),
                        ]
                      : [
                          for (final stu in roster)
                            DropdownMenuItem(
                              value: stu.studentId,
                              child: Text(
                                stu.chineseName.trim().isNotEmpty
                                    ? '${stu.englishFullName} (${stu.chineseName})'
                                    : stu.englishFullName,
                              ),
                            ),
                        ],
                  onChanged: (id) => setState(() => _selectedLeadStudentId = id),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('equipment-checkout-qr-input'),
                  controller: _checkoutQrCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Scan QR or enter Device ID (e.g. GF-EQ:IPAD-01 or iPad 01)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final sample in equipment
                        .itemsByType(
                          activeBooking?.resourceType ?? EquipmentType.ipad,
                        )
                        .where((i) => i.status == EquipmentStatus.available)
                        .take(4))
                      ActionChip(
                        label: Text('Sim scan ${sample.label}'),
                        onPressed: () {
                          _checkoutQrCtrl.text = sample.qrPayload;
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('equipment-checkout-btn'),
                  onPressed: activeBooking == null
                      ? null
                      : () {
                          final res = equipment.checkoutWithStudent(
                            bookingId: activeBooking.bookingId,
                            qrOrDeviceInput: _checkoutQrCtrl.text,
                            leadStudent: fallbackStudent,
                            actorTeacherId: teacherId,
                            actorTeacherName: teacherName,
                          );
                          if (res.ok) _checkoutQrCtrl.clear();
                          _setFeedback(res);
                        },
                  icon: const Icon(Icons.qr_code_2_rounded),
                  label: const Text('Check out device'),
                ),
              ],
            ),
    );

    final returnCard = _SurfaceCard(
      dark: dark,
      title: 'Scan-to-Return · Slot & Condition Check',
      subtitle:
          'Locked, Damaged, or Missing devices are automatically quarantined until IT clears them.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('equipment-return-qr-input'),
            controller: _returnQrCtrl,
            decoration: const InputDecoration(
              labelText: 'Scan returned QR or enter Device ID (e.g. GF-EQ:IPAD-01)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('equipment-return-slot-input'),
            controller: _returnSlotCtrl,
            decoration: const InputDecoration(
              labelText: 'Confirm charging slot (optional, e.g. Slot A-01)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final cond in EquipmentReturnCondition.values)
                ChoiceChip(
                  key: ValueKey('equipment-return-cond-${cond.name}'),
                  label: Text(cond.label),
                  selected: _returnCondition == cond,
                  onSelected: (_) => setState(() => _returnCondition = cond),
                ),
            ],
          ),
          if (_returnCondition.triggersQuarantine) ...[
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('equipment-return-issue-input'),
              controller: _returnIssueCtrl,
              decoration: const InputDecoration(
                labelText: 'Fault / passcode / missing location note',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('equipment-return-btn'),
            onPressed: () {
              final res = equipment.returnDevice(
                qrOrDeviceInput: _returnQrCtrl.text,
                condition: _returnCondition,
                confirmedSlotLabel: _returnSlotCtrl.text,
                issueNote: _returnIssueCtrl.text,
                actorTeacherId: teacherId,
                actorTeacherName: teacherName,
              );
              if (res.ok) {
                _returnQrCtrl.clear();
                _returnSlotCtrl.clear();
                _returnIssueCtrl.clear();
                setState(() => _returnCondition = EquipmentReturnCondition.good);
              }
              _setFeedback(res);
            },
            icon: const Icon(Icons.assignment_returned_outlined),
            label: const Text('Confirm return'),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 900) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [checkoutCard, const SizedBox(height: 16), returnCard],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: checkoutCard),
            const SizedBox(width: 16),
            Expanded(child: returnCard),
          ],
        );
      },
    );
  }

  Widget _buildCustodyTab({
    required BuildContext context,
    required bool dark,
    required EquipmentService equipment,
    required List<EquipmentBooking> overdueBookings,
  }) {
    final checkedOutItems = equipment.items
        .where(
          (i) =>
              i.status == EquipmentStatus.checkedOut ||
              i.status == EquipmentStatus.overdue,
        )
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SurfaceCard(
          dark: dark,
          title: 'Active custody (${checkedOutItems.length}) & overdue (${overdueBookings.length})',
          subtitle: 'Live teacher + lead student accountability and slot map.',
          trailing: OutlinedButton.icon(
            key: const ValueKey('equipment-check-overdue-btn'),
            onPressed: () {
              final marked = equipment.refreshOverdue();
              setState(() {
                _feedbackBanner = marked == 0
                    ? 'No newly overdue device checkouts.'
                    : 'Flagged $marked overdue booking(s).';
                _feedbackOk = marked == 0;
              });
            },
            icon: const Icon(Icons.schedule_outlined, size: 18),
            label: const Text('Check overdue'),
          ),
          child: checkedOutItems.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('All devices are currently accounted for in carts.'),
                )
              : Column(
                  children: [
                    for (final item in checkedOutItems)
                      ListTile(
                        leading: Icon(
                          item.status == EquipmentStatus.overdue
                              ? Icons.warning_amber_rounded
                              : Icons.devices_other_rounded,
                          color: item.status == EquipmentStatus.overdue
                              ? Colors.redAccent
                              : OSColors.blue,
                        ),
                        title: Text('${item.label} · ${item.cartName} (${item.slotLabel})'),
                        subtitle: Text(
                          '${item.assignedClassName ?? ''} · Lead student: ${item.leadStudentName ?? 'Unassigned'} · Teacher: ${item.assignedTeacherName ?? ''}',
                        ),
                        trailing: Chip(label: Text(item.status.label)),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 16),
        _SurfaceCard(
          dark: dark,
          title: 'Custody & Maintenance Audit Log (${equipment.history.length})',
          subtitle: 'Immutable log of bookings, QR checkouts, returns, and IT repairs.',
          child: equipment.history.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('No custody events recorded yet.'),
                )
              : Column(
                  children: [
                    for (final ev in equipment.history.take(25))
                      ListTile(
                        dense: true,
                        title: Text(ev.detail),
                        subtitle: Text(
                          '${ev.actorTeacherName} · ${ev.action.toUpperCase()} · ${ev.timestamp.toLocal().toString().substring(0, 16)}',
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildAdminTab({
    required BuildContext context,
    required bool dark,
    required AuthService auth,
    required EquipmentService equipment,
  }) {
    final user = auth.currentUser;
    final canManage = equipment.canManageMaintenance(user);
    final quarantined = equipment.quarantinedOrBrokenItems;
    final filteredItems = _inventoryFilter == null
        ? equipment.items
        : equipment.itemsByType(_inventoryFilter!);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!canManage)
          _SurfaceCard(
            dark: dark,
            title: 'Admin repair & fleet override',
            subtitle: 'Role-gated equipment control panel.',
            child: Padding(
              key: const ValueKey('equipment-admin-restricted'),
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.lock_outline_rounded, color: OSColors.amber),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Access restricted: standard teacher accounts can reserve and scan out devices, but only authorized equipment administrators may clear quarantine or change device availability.',
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          _SurfaceCard(
            dark: dark,
            title: 'Quarantine & Repair Queue (${quarantined.length})',
            subtitle: 'Restore repaired iPads/Laptops back into bookable cart pools.',
            child: quarantined.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Text('No devices are quarantined or in maintenance.'),
                  )
                : Column(
                    children: [
                      for (final item in quarantined)
                        ListTile(
                          title: Text('${item.label} · ${item.cartName} (${item.slotLabel})'),
                          subtitle: Text(
                            '${item.status.label} · ${item.condition.label} · ${item.issueNote ?? ''}',
                          ),
                          trailing: FilledButton.icon(
                            key: ValueKey('equipment-admin-repair-${item.deviceId}'),
                            onPressed: () => _setFeedback(
                              equipment.adminSetDeviceStatus(
                                actor: user,
                                deviceId: item.deviceId,
                                targetStatus: EquipmentStatus.available,
                                resolutionNote: 'Cleared after inspection',
                              ),
                            ),
                            icon: const Icon(Icons.verified_outlined, size: 18),
                            label: const Text('Mark repaired'),
                          ),
                        ),
                    ],
                  ),
          ),
        const SizedBox(height: 16),
        _SurfaceCard(
          dark: dark,
          title: 'School Device Directory (${filteredItems.length} units)',
          subtitle: 'Each unit carries a device-only QR ID (GF-EQ:<DEVICE-ID>).',
          trailing: Wrap(
            spacing: 6,
            children: [
              ChoiceChip(
                label: const Text('All (63)'),
                selected: _inventoryFilter == null,
                onSelected: (_) => setState(() => _inventoryFilter = null),
              ),
              ChoiceChip(
                label: const Text('iPads (48)'),
                selected: _inventoryFilter == EquipmentType.ipad,
                onSelected: (_) =>
                    setState(() => _inventoryFilter = EquipmentType.ipad),
              ),
              ChoiceChip(
                label: const Text('Laptops (15)'),
                selected: _inventoryFilter == EquipmentType.laptop,
                onSelected: (_) =>
                    setState(() => _inventoryFilter = EquipmentType.laptop),
              ),
            ],
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in filteredItems)
                Container(
                  width: 190,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: OSColors.surface(dark),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: OSColors.border(dark)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            item.type == EquipmentType.ipad
                                ? Icons.tablet_mac_rounded
                                : Icons.laptop_mac_rounded,
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              item.label,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${item.cartName} · ${item.slotLabel}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        item.qrPayload,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: OSColors.textSecondary(dark),
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.status.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: item.status == EquipmentStatus.available
                              ? OSColors.green
                              : item.status == EquipmentStatus.quarantined ||
                                      item.status == EquipmentStatus.overdue
                                  ? Colors.redAccent
                                  : OSColors.blue,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.dark,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accent,
  });

  final bool dark;
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OSColors.surface(dark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: OSColors.border(dark)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: accent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: OSColors.textSecondary(dark),
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SurfaceCard extends StatelessWidget {
  const _SurfaceCard({
    required this.dark,
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
  });

  final bool dark;
  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: OSColors.surface(dark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: OSColors.border(dark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: OSColors.textSecondary(dark),
                        ),
                  ),
                ],
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _FeedbackCallout extends StatelessWidget {
  const _FeedbackCallout({
    required this.message,
    required this.ok,
    required this.onDismiss,
  });

  final String message;
  final bool ok;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final color = ok ? OSColors.green : Colors.redAccent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_outline : Icons.error_outline,
            color: color,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 18),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}
