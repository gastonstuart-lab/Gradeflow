import 'package:flutter/material.dart';
import 'shared_equipment_pilot.dart';
import 'authenticated_equipment_staging.dart';
import 'package:gradeflow/config/equipment_live_safety.dart';
import 'package:gradeflow/config/equipment_staging_safety.dart';
import 'package:go_router/go_router.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/equipment_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/widgets/teacher_appearance_overlay.dart';
import 'package:provider/provider.dart';

enum _TeacherFlowStep { reserve, collect, assign, returnDevices }

class EquipmentSurface extends StatefulWidget {
  /// Demo/local-only Equipment prototype gate. Production builds fail closed
  /// until multi-teacher backend rules, custom-claim roles and device checks
  /// are explicitly provisioned.
  static const bool demoRouteAvailable = GradeFlowExistingProjectPreview.enabled;
  static bool get routeAvailable =>
      demoRouteAvailable ||
      EquipmentStagingSafety.routeAvailable ||
      EquipmentLiveSafety.routeAvailable;

  const EquipmentSurface({
    super.key,
    this.initialDate,
    this.initialPeriod,
    this.initialClassId,
    this.embedded = false,
    this.allowPreviewForTest = false,
  });

  final DateTime? initialDate;
  final int? initialPeriod;
  final String? initialClassId;
  final bool embedded;
  @visibleForTesting
  final bool allowPreviewForTest;

  @override
  State<EquipmentSurface> createState() => _EquipmentSurfaceState();
}

class _EquipmentSurfaceState extends State<EquipmentSurface> {
  _TeacherFlowStep _step = _TeacherFlowStep.reserve;
  late DateTime _selectedDate;
  late int _selectedPeriod;
  bool _multiPeriodMode = false;
  final Set<int> _selectedPeriods = <int>{};
  EquipmentType _selectedType = EquipmentType.ipad;
  int _quantity = 10;
  String? _selectedClassId;
  String? _activeBookingId;
  EquipmentReturnCondition _returnCondition = EquipmentReturnCondition.good;

  final TextEditingController _notesCtrl = TextEditingController();
  final TextEditingController _quickScanCtrl = TextEditingController();
  final TextEditingController _checkoutQrCtrl = TextEditingController();
  final TextEditingController _returnQrCtrl = TextEditingController();
  final TextEditingController _returnSlotCtrl = TextEditingController();
  final TextEditingController _returnIssueCtrl = TextEditingController();

  String? _loadedRosterClassId;
  String? _feedbackBanner;
  bool _feedbackOk = true;

  bool get _accessAllowed =>
      widget.allowPreviewForTest || EquipmentSurface.routeAvailable;

  @override
  void initState() {
    super.initState();
    final base = widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(base.year, base.month, base.day);
    final p = widget.initialPeriod ?? 1;
    _selectedPeriod = p.clamp(1, EquipmentService.periodsPerDay);
    _selectedClassId = widget.initialClassId;
    if (_accessAllowed &&
        !localEquipmentPilot &&
        !EquipmentStagingSafety.enabled &&
        !EquipmentLiveSafety.enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<EquipmentService>().initialize();
      });
    }
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    _quickScanCtrl.dispose();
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

  Future<void> _openCameraScanner({
    required EquipmentBooking? booking,
    required List<EquipmentItem> candidates,
    required TextEditingController targetController,
  }) async {
    final scanned = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Scan device QR code'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            const Text(
              'Camera QR scanning uses device labels only (GF-EQ:<deviceId>) — zero student PII is ever stored in QR codes.',
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: OSColors.blue.withValues(alpha: 0.4)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.qr_code_scanner_rounded, size: 28),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Browser / headless preview camera permission unavailable — choose a nearby cart label below or type the label manually.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            if (candidates.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                booking != null
                    ? 'Quick scan from ${booking.resourceType.pluralLabel} cart:'
                    : 'Quick scan returned unit:',
                style: Theme.of(dialogContext).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in candidates.take(6))
                    ActionChip(
                      key: ValueKey('camera-sim-chip-${item.deviceId}'),
                      label: Text('${item.label} (${item.slotLabel})'),
                      onPressed: () =>
                          Navigator.pop(dialogContext, item.qrPayload),
                    ),
                ],
              ),
            ],
          ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (scanned != null && mounted) {
      setState(() => targetController.text = scanned);
    }
  }

  Future<void> _openRepairsAndAuditSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => FractionallySizedBox(
        heightFactor: 0.85,
        child: _RepairsAndCustodySheet(
          onFeedback: (res) {
            if (mounted) _setFeedback(res);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    if (!_accessAllowed) {
      return Scaffold(
        backgroundColor: OSColors.bg(dark),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              key: const ValueKey('equipment-production-blocked'),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_outline_rounded, size: 36),
                    const SizedBox(height: 12),
                    Text(
                      'Equipment Centre unavailable in live production',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Equipment booking and QR custody are held in preview mode until school backend rules, staff roles, and device checkout acceptance are approved for live rollout.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () {
                        final router = GoRouter.maybeOf(context);
                        if (router != null) {
                          router.go(AppRoutes.osHome);
                        } else {
                          Navigator.of(context).maybePop();
                        }
                      },
                      child: const Text('Back to Home'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (EquipmentStagingSafety.enabled || EquipmentLiveSafety.enabled) {
      return AuthenticatedEquipmentStaging(
        date: widget.initialDate == null ? null : _dateKey,
        period: _selectedPeriod,
        initialClassId: _selectedClassId,
        embedded: widget.embedded,
      );
    }
    if (localEquipmentPilot) {
      return SharedEquipmentPilot(
        date: _dateKey,
        period: _selectedPeriod,
        initialClassId: _selectedClassId,
        embedded: widget.embedded,
      );
    }
    final phone = MediaQuery.sizeOf(context).width < 680;
    final auth = context.watch<AuthService>();
    final classService = context.watch<ClassService>();
    final studentService = context.watch<StudentService>();
    final equipment = context.watch<EquipmentService>();

    final user = auth.currentUser;
    final teacherId = user?.userId ?? 'fictional-teacher';
    final teacherName =
        (user?.fullName.trim().isNotEmpty ?? false) ? user!.fullName : 'Teacher';

    final classes = classService.activeClasses;
    final Class? selectedClass =
        classes.where((c) => c.classId == _selectedClassId).firstOrNull ??
            classes.firstOrNull;
    final dayBookings = equipment.bookings
        .where((b) =>
            b.teacherId == teacherId &&
            b.dateKey == _dateKey &&
            b.status != EquipmentBookingStatus.cancelled &&
            b.status != EquipmentBookingStatus.completed)
        .toList(growable: false);

    final activeBooking = equipment.bookings
            .where((b) =>
                b.teacherId == teacherId && b.bookingId == _activeBookingId)
            .firstOrNull ??
        dayBookings.firstOrNull ??
        equipment.bookings
            .where(
              (b) =>
                  b.teacherId == teacherId &&
                  (b.status == EquipmentBookingStatus.reserved ||
                      b.status == EquipmentBookingStatus.active ||
                      b.status == EquipmentBookingStatus.overdue),
            )
            .firstOrNull;
    if (_step == _TeacherFlowStep.assign &&
        activeBooking != null &&
        _loadedRosterClassId != activeBooking.classId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureRosterLoaded(activeBooking.classId);
      });
    }

    final roster = studentService.students;
    return Scaffold(
      backgroundColor: TeacherAppearanceOverlay.scaffoldColor(
        context,
        OSColors.bg(dark),
      ),
      bottomNavigationBar: phone
          ? SafeArea(
              top: false,
              child: Container(
                key: const ValueKey('equipment-mobile-scan-bar'),
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                decoration: BoxDecoration(
                  color: dark ? const Color(0xFF131E30) : Colors.white,
                  border: Border(
                    top: BorderSide(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.10)
                          : const Color(0xFFD8E4EC),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        activeBooking == null
                            ? 'At the cart? Scan device QR'
                            : '${activeBooking.className} · ${activeBooking.checkedOutDeviceIds.length}/${activeBooking.requestedQuantity} out',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: () => _openSmartQuickScanner(
                        context: context,
                        equipment: equipment,
                        activeBooking: activeBooking,
                        teacherId: teacherId,
                        teacherName: teacherName,
                      ),
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                      label: const Text('Quick Scan QR'),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            phone ? 14 : 24,
            16,
            phone ? 14 : 24,
            96,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(
                    context,
                    dark,
                    equipment: equipment,
                    activeBooking: activeBooking,
                    teacherId: teacherId,
                    teacherName: teacherName,
                  ),
                  const SizedBox(height: 12),
                  _DemoIsolationNotice(dark: dark),
                  if (_feedbackBanner != null) ...[
                    const SizedBox(height: 12),
                    _FeedbackCallout(
                      message: _feedbackBanner!,
                      ok: _feedbackOk,
                      onDismiss: () => setState(() => _feedbackBanner = null),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (classes.isNotEmpty) ...[
                    _QuickLessonBookCard(
                      classes: classes,
                      selectedClass: selectedClass,
                      selectedPeriod: _selectedPeriod,
                      selectedType: _selectedType,
                      quantity: _quantity,
                      availableCount: equipment.availableCountForSlot(
                        dateKey: _dateKey,
                        period: _selectedPeriod,
                        type: _selectedType,
                      ),
                      onMoveClass: (delta) {
                        if (classes.length < 2) return;
                        final idx = classes.indexWhere(
                            (c) => c.classId == selectedClass?.classId);
                        final base = idx < 0 ? 0 : idx;
                        final next =
                            (base + delta + classes.length) % classes.length;
                        setState(() {
                          _selectedClassId = classes[next].classId;
                        });
                      },
                      onSelectType: (type) =>
                          setState(() => _selectedType = type),
                      onSelectQuantity: (q) => setState(() => _quantity = q),
                      onPickExactQuantity: () => _pickExactQuantity(context),
                      onQuickBook: () {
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
                          setState(() {
                            _activeBookingId = res.booking!.bookingId;
                            _step = _TeacherFlowStep.collect;
                          });
                        }
                        _setFeedback(res);
                      },
                    ),
                    const SizedBox(height: 14),
                  ],
                  // Teacher's next booking card with one obvious next action.
                  if (activeBooking != null) ...[
                    _NextBookingHero(
                      dark: dark,
                      booking: activeBooking,
                      onCollect: () {
                        setState(() {
                          _activeBookingId = activeBooking.bookingId;
                          _step = _TeacherFlowStep.collect;
                        });
                      },
                      onReturn: () {
                        setState(() {
                          _activeBookingId = activeBooking.bookingId;
                          _step = _TeacherFlowStep.returnDevices;
                        });
                      },
                      onCancel: activeBooking.outstandingCount == 0 &&
                              activeBooking.status == EquipmentBookingStatus.reserved
                          ? () => _setFeedback(
                                equipment.cancelBooking(
                                  bookingId: activeBooking.bookingId,
                                  actorTeacherId: teacherId,
                                  actorTeacherName: teacherName,
                                ),
                              )
                          : null,
                    ),
                    const SizedBox(height: 16),
                  ],
                  // Day selector + 8-period overview grid (iPads & Laptops).
                  _buildDayAndPeriodBoard(context, dark, equipment),
                  const SizedBox(height: 16),
                  // Guided teacher workflow bar: Pick a period -> Reserve -> Collect -> Return.
                  _buildFlowStepper(dark, activeBooking),
                  const SizedBox(height: 16),
                  switch (_step) {
                    _TeacherFlowStep.reserve => _buildReserveStep(
                        context: context,
                        dark: dark,
                        equipment: equipment,
                        classes: classes,
                        selectedClass: selectedClass,
                        teacherId: teacherId,
                        teacherName: teacherName,
                      ),
                    _TeacherFlowStep.collect => _buildCollectStep(
                        context: context,
                        dark: dark,
                        equipment: equipment,
                        booking: activeBooking,
                        teacherId: teacherId,
                        teacherName: teacherName,
                      ),
                    _TeacherFlowStep.assign => _buildAssignStep(
                        dark: dark,
                        equipment: equipment,
                        booking: activeBooking,
                        roster: roster,
                        teacherId: teacherId,
                        teacherName: teacherName,
                      ),
                    _TeacherFlowStep.returnDevices => _buildReturnStep(
                        context: context,
                        dark: dark,
                        equipment: equipment,
                        booking: activeBooking,
                        teacherId: teacherId,
                        teacherName: teacherName,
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

  Widget _buildHeader(
    BuildContext context,
    bool dark, {
    required EquipmentService equipment,
    required EquipmentBooking? activeBooking,
    required String teacherId,
    required String teacherName,
  }) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 10,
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
            const SizedBox(height: 2),
            Text(
              'Reserve · Collect · Assign in class · Return',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: OSColors.textSecondary(dark),
                  ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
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
            TextButton.icon(
              key: const ValueKey('equipment-open-repairs-btn'),
              onPressed: () => _openRepairsAndAuditSheet(context),
              icon: const Icon(Icons.build_outlined, size: 17),
              label: const Text('Repairs & custody log'),
            ),
            FilledButton.icon(
              key: const ValueKey('equipment-quick-scan-btn'),
              onPressed: () => _openSmartQuickScanner(
                context: context,
                equipment: equipment,
                activeBooking: activeBooking,
                teacherId: teacherId,
                teacherName: teacherName,
              ),
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
              label: const Text('Scan QR'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _pickExactQuantity(BuildContext context) async {
    final maxAllowed = _selectedType == EquipmentType.ipad
        ? EquipmentService.totalIpads
        : EquipmentService.totalLaptops;
    final ctrl = TextEditingController(text: '$_quantity');
    final form = GlobalKey<FormState>();
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'How many ${_selectedType == EquipmentType.ipad ? 'iPads' : 'laptops'}?',
        ),
        content: Form(
          key: form,
          child: TextFormField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Quantity (1–$maxAllowed)',
              border: const OutlineInputBorder(),
            ),
            validator: (v) {
              final n = int.tryParse((v ?? '').trim());
              if (n == null || n < 1 || n > maxAllowed) {
                return 'Enter a number from 1 to $maxAllowed';
              }
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              Navigator.pop(ctx, int.parse(ctrl.text.trim()));
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    ctrl.dispose();
    if (picked != null && mounted) {
      setState(() => _quantity = picked);
    }
  }

  Future<void> _openSmartQuickScanner({
    required BuildContext context,
    required EquipmentService equipment,
    required EquipmentBooking? activeBooking,
    required String teacherId,
    required String teacherName,
  }) async {
    _quickScanCtrl.clear();
    final samples = equipment.items
        .where((i) =>
            i.status == EquipmentStatus.available ||
            ((i.status == EquipmentStatus.checkedOut ||
                i.status == EquipmentStatus.overdue) &&
                i.assignedTeacherId == teacherId))
        .take(8)
        .toList(growable: false);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          24 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Quick Scan QR / Short Code',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Detects collection or return. Enter a device code or choose a simulated label. Returns require slot and condition confirmation.',
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('equipment-quick-scan-input'),
                    controller: _quickScanCtrl,
                    decoration: const InputDecoration(
                      labelText: 'QR payload or device code',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('equipment-quick-scan-submit'),
                  onPressed: () {
                    final raw = _quickScanCtrl.text.trim();
                    if (raw.isEmpty) return;
                    Navigator.pop(ctx);
                    _handleSmartScanCode(
                      rawCode: raw,
                      equipment: equipment,
                      activeBooking: activeBooking,
                      teacherId: teacherId,
                      teacherName: teacherName,
                    );
                  },
                  child: const Text('Go'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in samples)
                  ActionChip(
                    avatar: Icon(
                      item.status == EquipmentStatus.checkedOut
                          ? Icons.assignment_return_outlined
                          : Icons.qr_code_2_rounded,
                      size: 16,
                    ),
                    label: Text(
                      item.status == EquipmentStatus.checkedOut
                          ? '${item.label} (Return)'
                          : '${item.label} (Out)',
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _handleSmartScanCode(
                        rawCode: item.qrPayload,
                        equipment: equipment,
                        activeBooking: activeBooking,
                        teacherId: teacherId,
                        teacherName: teacherName,
                      );
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _handleSmartScanCode({
    required String rawCode,
    required EquipmentService equipment,
    required EquipmentBooking? activeBooking,
    required String teacherId,
    required String teacherName,
  }) {
    final parsed = parseEquipmentQrPayload(rawCode) ?? rawCode.trim().toUpperCase();
    final matched = equipment.items
        .where((i) => i.deviceId.toUpperCase() == parsed)
        .firstOrNull;
    if (matched != null &&
        (matched.status == EquipmentStatus.checkedOut ||
            matched.status == EquipmentStatus.overdue)) {
      if (matched.assignedTeacherId != teacherId ||
          matched.assignedBookingId == null) {
        _setFeedback(const EquipmentActionResult(
          ok: false, message: 'This device is in another teacher’s custody.'));
        return;
      }
      setState(() {
        _activeBookingId = matched.assignedBookingId;
        _returnQrCtrl.text = matched.qrPayload;
        _returnSlotCtrl.clear();
        _returnIssueCtrl.clear();
        _returnCondition = EquipmentReturnCondition.good;
        _step = _TeacherFlowStep.returnDevices;
      });
      _setFeedback(const EquipmentActionResult(
        ok: true, message: 'Confirm the charging slot and device condition to return.'));
      return;
    }
    if (activeBooking == null) {
      _setFeedback(const EquipmentActionResult(
        ok: false,
        message: 'Reserve a booking first before checking out devices.',
      ));
      return;
    }
    final res = equipment.checkoutDeviceToBooking(
      bookingId: activeBooking.bookingId,
      qrOrDeviceInput: rawCode,
      actorTeacherId: teacherId,
      actorTeacherName: teacherName,
    );
    if (res.ok) {
      setState(() => _step = _TeacherFlowStep.collect);
    }
    _setFeedback(res);
  }

  Widget _buildDayAndPeriodBoard(
    BuildContext context,
    bool dark,
    EquipmentService equipment,
  ) {
    final phone = MediaQuery.sizeOf(context).width < 680;
    return _SectionCard(
      dark: dark,
      title: 'Periods 1–8 availability · $_dateKey',
      subtitle: _multiPeriodMode
          ? 'Tap multiple periods to book a range or multiple classes at once.'
          : 'Tap any period to reserve iPads or laptops for your class.',
      trailing: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilterChip(
            key: const ValueKey('equipment-multi-period-toggle'),
            label: const Text('Multi-period range'),
            selected: _multiPeriodMode,
            onSelected: (enabled) {
              setState(() {
                _multiPeriodMode = enabled;
                if (enabled) {
                  _selectedPeriods.add(_selectedPeriod);
                } else {
                  if (_selectedPeriods.isNotEmpty) {
                    _selectedPeriod = _selectedPeriods.first;
                  }
                  _selectedPeriods.clear();
                }
              });
            },
          ),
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
            label: Text(_dateKey),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cols = phone ? 2 : (constraints.maxWidth >= 900 ? 4 : 2);
          final tileWidth = (constraints.maxWidth - (cols - 1) * 10) / cols;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (int p = 1; p <= EquipmentService.periodsPerDay; p++)
                SizedBox(
                  width: tileWidth,
                  child: _PeriodSlotCard(
                    key: ValueKey('equipment-period-$p'),
                    dark: dark,
                    period: p,
                    selected: _multiPeriodMode
                        ? _selectedPeriods.contains(p)
                        : _selectedPeriod == p,
                    ipadAvail: equipment.availableCountForSlot(
                      dateKey: _dateKey,
                      period: p,
                      type: EquipmentType.ipad,
                    ),
                    laptopAvail: equipment.availableCountForSlot(
                      dateKey: _dateKey,
                      period: p,
                      type: EquipmentType.laptop,
                    ),
                    onTap: () => setState(() {
                      if (_multiPeriodMode) {
                        if (_selectedPeriods.contains(p) &&
                            _selectedPeriods.length > 1) {
                          _selectedPeriods.remove(p);
                        } else {
                          _selectedPeriods.add(p);
                          _selectedPeriod = p;
                        }
                      } else {
                        _selectedPeriod = p;
                      }
                      _step = _TeacherFlowStep.reserve;
                    }),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFlowStepper(bool dark, EquipmentBooking? activeBooking) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          key: const ValueKey('equipment-step-reserve'),
          avatar: const Icon(Icons.event_available_rounded, size: 17),
          label: const Text('1. Reserve'),
          selected: _step == _TeacherFlowStep.reserve,
          onSelected: (_) => setState(() => _step = _TeacherFlowStep.reserve),
        ),
        ChoiceChip(
          key: const ValueKey('equipment-step-collect'),
          avatar: const Icon(Icons.qr_code_scanner_rounded, size: 17),
          label: Text(
            activeBooking == null
                ? '2. Collect'
                : '2. Collect (${activeBooking.checkedOutDeviceIds.length}/${activeBooking.requestedQuantity})',
          ),
          selected: _step == _TeacherFlowStep.collect,
          onSelected: (_) => setState(() => _step = _TeacherFlowStep.collect),
        ),
        ChoiceChip(
          key: const ValueKey('equipment-step-assign'),
          avatar: const Icon(Icons.person_add_alt_1_rounded, size: 17),
          label: const Text('3. Assign in class'),
          selected: _step == _TeacherFlowStep.assign,
          onSelected: (activeBooking?.outstandingCount ?? 0) > 0
              ? (_) => setState(() => _step = _TeacherFlowStep.assign)
              : null,
        ),
        ChoiceChip(
          key: const ValueKey('equipment-step-return'),
          avatar: const Icon(Icons.assignment_returned_outlined, size: 17),
          label: Text(
            activeBooking == null
                ? '4. Return'
                : '4. Return (${activeBooking.returnedDeviceIds.length} of ${activeBooking.checkedOutDeviceIds.length})',
          ),
          selected: _step == _TeacherFlowStep.returnDevices,
          onSelected: (_) =>
              setState(() => _step = _TeacherFlowStep.returnDevices),
        ),
      ],
    );
  }

  Widget _buildReserveStep({
    required BuildContext context,
    required bool dark,
    required EquipmentService equipment,
    required List<Class> classes,
    required Class? selectedClass,
    required String teacherId,
    required String teacherName,
  }) {
    final availableForChoice = equipment.availableCountForSlot(
      dateKey: _dateKey,
      period: _selectedPeriod,
      type: _selectedType,
    );
    return _SectionCard(
      dark: dark,
      title: 'Step 1 · Book devices for Period $_selectedPeriod ($_dateKey)',
      subtitle:
          'Pick your class and quantity. After booking, you go straight to device collection.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            key: const ValueKey('equipment-class-dropdown'),
            initialValue: selectedClass?.classId ?? '__fictional_j2a__',
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Class',
              border: OutlineInputBorder(),
              isDense: true,
            ),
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
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _DeviceImageCard(
                  key: const ValueKey('equipment-type-ipad'),
                  dark: dark,
                  selected: _selectedType == EquipmentType.ipad,
                  title: 'iPads',
                  subtitle: '${EquipmentService.totalIpads} total',
                  assetPath: 'assets/images/equipment_ipads.jpg',
                  onTap: () =>
                      setState(() => _selectedType = EquipmentType.ipad),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _DeviceImageCard(
                  key: const ValueKey('equipment-type-laptop'),
                  dark: dark,
                  selected: _selectedType == EquipmentType.laptop,
                  title: 'Laptops',
                  subtitle: '${EquipmentService.totalLaptops} total',
                  assetPath: 'assets/images/equipment_laptops.jpg',
                  onTap: () => setState(() {
                    _selectedType = EquipmentType.laptop;
                    if (_quantity > EquipmentService.totalLaptops) {
                      _quantity = EquipmentService.totalLaptops;
                    }
                  }),
                ),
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
              Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('How many:',
                      style: Theme.of(context).textTheme.titleSmall),
                  IconButton(
                    key: const ValueKey('equipment-qty-minus'),
                    onPressed: _quantity > 1
                        ? () => setState(() => _quantity--)
                        : null,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  ActionChip(
                    key: const ValueKey('equipment-qty-exact-btn'),
                    label: Text(
                      '$_quantity',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onPressed: () => _pickExactQuantity(context),
                  ),
                  IconButton(
                    key: const ValueKey('equipment-qty-plus'),
                    onPressed: _quantity <
                            (_selectedType == EquipmentType.ipad
                                ? EquipmentService.totalIpads
                                : EquipmentService.totalLaptops)
                        ? () => setState(() => _quantity++)
                        : null,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              Text(
                '$availableForChoice available in demo pool',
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
              labelText: 'Lesson note (optional)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('equipment-reserve-btn'),
            onPressed: () {
              final targetPeriods = _multiPeriodMode && _selectedPeriods.isNotEmpty
                  ? (_selectedPeriods.toList()..sort())
                  : <int>[_selectedPeriod];
              // The local demo has no cross-teacher transaction. Preflight every
              // selected period before changing the local snapshot.
              final unavailable = targetPeriods.where((p) =>
                  equipment.availableCountForSlot(
                    dateKey: _dateKey, period: p, type: _selectedType,
                  ) < _quantity).toList();
              if (unavailable.isNotEmpty) {
                _setFeedback(EquipmentActionResult(
                  ok: false,
                  message: 'Not enough devices in periods ${unavailable.join(', ')}. No periods reserved.',
                ));
                return;
              }
              EquipmentActionResult? lastResult;
              EquipmentBooking? firstBooking;
              for (final p in targetPeriods) {
                final res = equipment.reserveEquipment(
                  teacherId: teacherId,
                  teacherName: teacherName,
                  classId: selectedClass?.classId ?? 'fictional-j2a',
                  className: selectedClass?.className ?? 'J2A Sample',
                  dateKey: _dateKey,
                  period: p,
                  type: _selectedType,
                  quantity: _quantity,
                  notes: _notesCtrl.text,
                );
                lastResult = res;
                if (res.ok && res.booking != null && firstBooking == null) {
                  firstBooking = res.booking;
                }
                if (!res.ok) break;
              }
              if (firstBooking != null) {
                setState(() {
                  _activeBookingId = firstBooking!.bookingId;
                  // Teacher path: Reserve -> straight to Collect for that booking!
                  _step = _TeacherFlowStep.collect;
                });
                _notesCtrl.clear();
              }
              if (lastResult != null) _setFeedback(lastResult);
            },
            icon: const Icon(Icons.check_circle_outline),
            label: Text(
              'Reserve $_quantity ${_selectedType.pluralLabel} · P$_selectedPeriod',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCollectStep({
    required BuildContext context,
    required bool dark,
    required EquipmentService equipment,
    required EquipmentBooking? booking,
    required String teacherId,
    required String teacherName,
  }) {
    final openBookings = equipment.bookings
        .where(
          (b) =>
              b.teacherId == teacherId &&
              (b.status == EquipmentBookingStatus.reserved ||
                  b.status == EquipmentBookingStatus.active ||
                  b.status == EquipmentBookingStatus.overdue),
        )
        .toList(growable: false);
    final availableCandidates = booking == null
        ? const <EquipmentItem>[]
        : equipment
            .itemsByType(booking.resourceType)
            .where((i) => i.status == EquipmentStatus.available)
            .toList(growable: false);

    return _SectionCard(
      dark: dark,
      title: booking == null
          ? 'Step 2 · Collect devices'
          : 'Step 2 · Collect for ${booking.className} (P${booking.period})',
      subtitle: booking == null
          ? 'Reserve devices in Step 1 first to begin collecting.'
          : '${booking.checkedOutDeviceIds.length} of ${booking.requestedQuantity} collected · Scan each device now. Assign students in class.',
      trailing: booking != null && booking.checkedOutDeviceIds.isNotEmpty
          ? FilledButton.tonalIcon(
              key: const ValueKey('equipment-go-return-btn'),
              onPressed: () =>
                  setState(() => _step = _TeacherFlowStep.returnDevices),
              icon: const Icon(Icons.assignment_returned_outlined, size: 18),
              label: const Text('Ready to return'),
            )
          : null,
      child: openBookings.isEmpty
          ? OutlinedButton.icon(
              onPressed: () => setState(() => _step = _TeacherFlowStep.reserve),
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: const Text('Go to Step 1 · Pick a period & reserve'),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (openBookings.length > 1) ...[
                  DropdownButtonFormField<String>(
                    key: const ValueKey('equipment-active-booking-select'),
                    initialValue: booking?.bookingId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Selected booking',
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
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('equipment-checkout-qr-input'),
                        controller: _checkoutQrCtrl,
                        decoration: const InputDecoration(
                          labelText:
                              'Scan or enter device label (e.g. GF-EQ:IPAD-01)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: const ValueKey('equipment-camera-scan-btn'),
                      onPressed: () => _openCameraScanner(
                        booking: booking,
                        candidates: availableCandidates,
                        targetController: _checkoutQrCtrl,
                      ),
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      label: const Text('Camera'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('equipment-checkout-btn'),
                  onPressed: booking == null
                      ? null
                      : () {
                          final res = equipment.checkoutDeviceToBooking(
                            bookingId: booking.bookingId,
                            qrOrDeviceInput: _checkoutQrCtrl.text,
                            actorTeacherId: teacherId,
                            actorTeacherName: teacherName,
                          );
                          if (res.ok) _checkoutQrCtrl.clear();
                          _setFeedback(res);
                        },
                  icon: const Icon(Icons.qr_code_2_rounded),
                  label: const Text('Collect device'),
                ),
                if (booking != null &&
                    booking.checkedOutDeviceIds.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Collected in this booking (${booking.checkedOutDeviceIds.length} of ${booking.requestedQuantity}):',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final devId in booking.checkedOutDeviceIds)
                        Chip(
                          label: Text(
                            '$devId · ${booking.studentAssignments[devId]?.studentName ?? ''}',
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildAssignStep({
    required bool dark,
    required EquipmentService equipment,
    required EquipmentBooking? booking,
    required List<Student> roster,
    required String teacherId,
    required String teacherName,
  }) {
    final outstanding = booking?.checkedOutDeviceIds
            .where((id) => !booking.returnedDeviceIds.contains(id))
            .toList() ??
        const <String>[];
    final classmates =
        roster.where((student) => student.classId == booking?.classId).toList();
    return _SectionCard(
      dark: dark,
      title: 'Step 3: Assign in class',
      subtitle: 'Collect first. Then select one lead student per device.',
      child: booking == null || outstanding.isEmpty
          ? const Text('No collected devices to assign yet.')
          : classmates.isEmpty
              ? const Text(
                  'No students loaded for this class. You can still return devices.')
              : Column(
                  children: [
                    for (final id in outstanding)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('equipment-assign-$id'),
                          isExpanded: true,
                          initialValue: classmates.any((s) =>
                                  s.studentId ==
                                  booking.studentAssignments[id]?.studentId)
                              ? booking.studentAssignments[id]?.studentId
                              : null,
                          decoration: InputDecoration(
                            labelText: '$id lead student',
                            border: const OutlineInputBorder(),
                          ),
                          items: [
                            for (final student in classmates)
                              DropdownMenuItem(
                                value: student.studentId,
                                child: Text(
                                    student.englishFullName.trim().isNotEmpty
                                        ? student.englishFullName
                                        : student.chineseName),
                              ),
                          ],
                          onChanged: (value) {
                            if (value == null) return;
                            final student = classmates
                                .firstWhere((s) => s.studentId == value);
                            _setFeedback(equipment.assignCollectedDevice(
                              bookingId: booking.bookingId,
                              deviceId: id,
                              student: student,
                              actorTeacherId: teacherId,
                              actorTeacherName: teacherName,
                            ));
                          },
                        ),
                      ),
                  ],
                ),
    );
  }

  Widget _buildReturnStep({
    required BuildContext context,
    required bool dark,
    required EquipmentService equipment,
    required EquipmentBooking? booking,
    required String teacherId,
    required String teacherName,
  }) {
    final checkedOut = booking == null
        ? const <EquipmentItem>[]
        : equipment.items
            .where((i) =>
                i.assignedBookingId == booking.bookingId &&
                (i.status == EquipmentStatus.checkedOut ||
                    i.status == EquipmentStatus.overdue))
            .toList(growable: false);
    final totalOut = booking?.checkedOutDeviceIds.length ?? 0;
    final returnedCount = booking?.returnedDeviceIds.length ?? 0;

    return _SectionCard(
      dark: dark,
      title: booking == null
          ? 'Step 4 · Return devices'
          : 'Step 4 · Return · $returnedCount of $totalOut returned',
      subtitle:
          'Confirm each device is placed into its exact charging slot. Locked or damaged units are quarantined automatically.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (booking != null && totalOut > 0) ...[
            LinearProgressIndicator(
              value: returnedCount / totalOut,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 12),
          ],
          if (checkedOut.isNotEmpty) ...[
            Text(
              'Still out (${checkedOut.length}) — tap a device to fill its required charging slot:',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            for (final item in checkedOut)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(
                    '${item.label} - Required slot: ${item.cartName} · ${item.slotLabel}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text('Lead pupil: ${item.leadStudentName ?? 'Not assigned'}'),
                  trailing: TextButton(
                    onPressed: () {
                      setState(() {
                        _returnQrCtrl.text = item.qrPayload;
                        _returnSlotCtrl.text = item.slotLabel;
                      });
                    },
                    child: const Text('Select'),
                  ),
                ),
              ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('equipment-return-qr-input'),
                  controller: _returnQrCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Scan returned device QR (e.g. GF-EQ:IPAD-01)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const ValueKey('equipment-return-camera-btn'),
                onPressed: () => _openCameraScanner(
                  booking: null,
                  candidates: checkedOut,
                  targetController: _returnQrCtrl,
                ),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Camera'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('equipment-return-slot-input'),
            controller: _returnSlotCtrl,
            decoration: const InputDecoration(
              labelText: 'Required charging slot (e.g. Slot A-01)',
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
                labelText: 'Passcode lock / damage / missing note',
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
                expectedBookingId: booking?.bookingId,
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
            icon: const Icon(Icons.assignment_turned_in_outlined),
            label: const Text('Confirm return to slot'),
          ),
        ],
      ),
    );
  }
}

class _RepairsAndCustodySheet extends StatelessWidget {
  const _RepairsAndCustodySheet({required this.onFeedback});

  final ValueChanged<EquipmentActionResult> onFeedback;

  @override
  Widget build(BuildContext context) {
    final equipment = context.watch<EquipmentService>();
    final auth = context.watch<AuthService>();
    final user = auth.currentUser;
    final canManage = equipment.canManageMaintenance(user);
    final quarantined = equipment.quarantinedOrBrokenItems;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: ListView(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Repairs & Custody Log',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('equipment-check-overdue-btn'),
                  onPressed: () => equipment.refreshOverdue(),
                  icon: const Icon(Icons.schedule_outlined, size: 17),
                  label: const Text('Refresh overdue'),
                ),
              ],
            ),
            Builder(builder: (context) {
              final total = equipment.items.length;
              final checkedOut = equipment.items
                  .where((i) => i.status == EquipmentStatus.checkedOut)
                  .length;
              final overdueCount = equipment.bookings
                  .where((b) => b.status == EquipmentBookingStatus.overdue)
                  .length;
              final readyCount = total - checkedOut - quarantined.length;
              return Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 10),
                child: Text(
                  'Ready: $readyCount/$total · Checked out: $checkedOut · Overdue: $overdueCount · Quarantined: ${quarantined.length}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              );
            }),
            if (!canManage)
              Card(
                key: const ValueKey('equipment-admin-restricted'),
                child: const Padding(
                  padding: EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(Icons.lock_outline_rounded, color: OSColors.amber),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Access restricted: standard teacher accounts cannot clear quarantined hardware or override device status.',
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              Text(
                'Quarantined units (${quarantined.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (quarantined.isEmpty)
                const Text('No quarantined or maintenance devices.')
              else
                for (final item in quarantined)
                  Card(
                    child: ListTile(
                      title: Text('${item.label} · ${item.slotLabel}'),
                      subtitle: Text(
                        '${item.condition.label} · ${item.issueNote ?? ''}',
                      ),
                      trailing: FilledButton(
                        key: ValueKey('equipment-admin-repair-${item.deviceId}'),
                        onPressed: () {
                          final res = equipment.adminSetDeviceStatus(
                            actor: user,
                            deviceId: item.deviceId,
                            targetStatus: EquipmentStatus.available,
                            resolutionNote: 'Cleared after inspection',
                          );
                          onFeedback(res);
                        },
                        child: const Text('Mark repaired'),
                      ),
                    ),
                  ),
              const SizedBox(height: 14),
              _AdminQrLabelsCard(items: equipment.items),
            ],
            const SizedBox(height: 16),
            Text(
              'Recent custody history (${equipment.history.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final ev in equipment.history.take(20))
              ListTile(
                dense: true,
                title: Text(ev.detail),
                subtitle: Text('${ev.actorTeacherName} · ${ev.action.toUpperCase()}'),
              ),
          ],
        ),
      ),
    );
  }
}

class _DeviceImageCard extends StatelessWidget {
  const _DeviceImageCard({
    super.key,
    required this.dark,
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.assetPath,
    required this.onTap,
  });

  final bool dark;
  final bool selected;
  final String title;
  final String subtitle;
  final String assetPath;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final border = selected
        ? const Color(0xFF0F766E)
        : (dark
            ? Colors.white.withValues(alpha: 0.12)
            : const Color(0xFFD8E4EC));
    return Material(
      color: selected
          ? (dark
              ? const Color(0xFF0F766E).withValues(alpha: 0.22)
              : const Color(0xFFE6F4F3))
          : (dark ? const Color(0xFF131E30) : Colors.white),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border, width: selected ? 2 : 1),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(
                  assetPath,
                  width: 52,
                  height: 52,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    width: 52,
                    height: 52,
                    color: const Color(0xFFE2E8F0),
                    child: const Icon(Icons.devices_rounded),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickLessonBookCard extends StatelessWidget {
  const _QuickLessonBookCard({
    required this.classes,
    required this.selectedClass,
    required this.selectedPeriod,
    required this.selectedType,
    required this.quantity,
    required this.availableCount,
    required this.onMoveClass,
    required this.onSelectType,
    required this.onSelectQuantity,
    required this.onPickExactQuantity,
    required this.onQuickBook,
  });

  final List<Class> classes;
  final Class? selectedClass;
  final int selectedPeriod;
  final EquipmentType selectedType;
  final int quantity;
  final int availableCount;
  final ValueChanged<int> onMoveClass;
  final ValueChanged<EquipmentType> onSelectType;
  final ValueChanged<int> onSelectQuantity;
  final VoidCallback onPickExactQuantity;
  final VoidCallback onQuickBook;

  @override
  Widget build(BuildContext context) {
    final classLabel = selectedClass?.className ?? 'Select class';
    final typeLabel = selectedType == EquipmentType.ipad ? 'iPads' : 'Laptops';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F2942), Color(0xFF164E63), Color(0xFF0F766E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                'QUICK LESSON BOOK',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                  color: Color(0xFF99F6E4),
                ),
              ),
              const Spacer(),
              if (classes.length > 1) ...[
                IconButton(
                  key: const ValueKey('equipment-hero-prev-class'),
                  tooltip: 'Previous class',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onMoveClass(-1),
                  icon: const Icon(Icons.chevron_left_rounded,
                      color: Colors.white),
                ),
                IconButton(
                  key: const ValueKey('equipment-hero-next-class'),
                  tooltip: 'Next class',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onMoveClass(1),
                  icon: const Icon(Icons.chevron_right_rounded,
                      color: Colors.white),
                ),
              ],
            ],
          ),
          Text(
            '$classLabel · Period $selectedPeriod',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$availableCount $typeLabel available for Period $selectedPeriod',
            style: TextStyle(
              fontSize: 12.5,
              color: Colors.white.withValues(alpha: 0.80),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    key: const ValueKey('equipment-hero-type-ipad'),
                    label: const Text('iPads'),
                    selected: selectedType == EquipmentType.ipad,
                    onSelected: (_) => onSelectType(EquipmentType.ipad),
                  ),
                  ChoiceChip(
                    key: const ValueKey('equipment-hero-type-laptop'),
                    label: const Text('Laptops'),
                    selected: selectedType == EquipmentType.laptop,
                    onSelected: (_) => onSelectType(EquipmentType.laptop),
                  ),
                  IconButton(
                    tooltip: 'Decrease quantity',
                    visualDensity: VisualDensity.compact,
                    onPressed:
                        quantity > 1 ? () => onSelectQuantity(quantity - 1) : null,
                    icon: const Icon(Icons.remove_circle_outline,
                        color: Colors.white),
                  ),
                  ActionChip(
                    key: const ValueKey('equipment-hero-qty-btn'),
                    label: Text(
                      '$quantity',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onPressed: onPickExactQuantity,
                  ),
                  IconButton(
                    tooltip: 'Increase quantity',
                    visualDensity: VisualDensity.compact,
                    onPressed: quantity <
                            (selectedType == EquipmentType.ipad
                                ? EquipmentService.totalIpads
                                : EquipmentService.totalLaptops)
                        ? () => onSelectQuantity(quantity + 1)
                        : null,
                    icon: const Icon(Icons.add_circle_outline,
                        color: Colors.white),
                  ),
                ],
              ),
              FilledButton.icon(
                key: const ValueKey('equipment-hero-quick-book-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF5EEAD4),
                  foregroundColor: const Color(0xFF0F172A),
                ),
                onPressed: onQuickBook,
                icon: const Icon(Icons.flash_on_rounded, size: 17),
                label: Text('Book $quantity $typeLabel for P$selectedPeriod'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AdminQrLabelsCard extends StatefulWidget {
  const _AdminQrLabelsCard({required this.items});

  final List<EquipmentItem> items;

  @override
  State<_AdminQrLabelsCard> createState() => _AdminQrLabelsCardState();
}

class _AdminQrLabelsCardState extends State<_AdminQrLabelsCard> {
  late String _selectedDeviceId;

  @override
  void initState() {
    super.initState();
    _selectedDeviceId =
        widget.items.isNotEmpty ? widget.items.first.deviceId : 'IPAD-01';
  }

  Future<void> _printLabels(List<EquipmentItem> targetItems, String title) async {
    final doc = pw.Document();
    const perPage = 12;
    for (var i = 0; i < targetItems.length; i += perPage) {
      final chunk = targetItems.sublist(
        i,
        (i + perPage).clamp(0, targetItems.length),
      );
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(24),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'GradeFlow Equipment QR Labels · $title',
                style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 12),
              pw.Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final item in chunk)
                    pw.Container(
                      width: 170,
                      padding: const pw.EdgeInsets.all(10),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: PdfColors.grey400),
                        borderRadius: pw.BorderRadius.circular(8),
                      ),
                      child: pw.Row(
                        children: [
                          pw.BarcodeWidget(
                            barcode: pw.Barcode.qrCode(),
                            data: item.qrPayload,
                            width: 48,
                            height: 48,
                          ),
                          pw.SizedBox(width: 8),
                          pw.Expanded(
                            child: pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                pw.Text(
                                  item.label,
                                  style: pw.TextStyle(
                                    fontSize: 10,
                                    fontWeight: pw.FontWeight.bold,
                                  ),
                                ),
                                pw.Text(
                                  '${item.cartName} · ${item.slotLabel}',
                                  style: const pw.TextStyle(fontSize: 8),
                                ),
                                pw.Text(
                                  item.deviceId,
                                  style: const pw.TextStyle(
                                    fontSize: 8,
                                    color: PdfColors.grey700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  @override
  Widget build(BuildContext context) {
    final selectedItem = widget.items
            .where((i) => i.deviceId == _selectedDeviceId)
            .firstOrNull ??
        widget.items.firstOrNull;
    final ipads = widget.items
        .where((i) => i.type == EquipmentType.ipad)
        .toList(growable: false);
    final laptops = widget.items
        .where((i) => i.type == EquipmentType.laptop)
        .toList(growable: false);

    return Card(
      key: const ValueKey('equipment-admin-qr-labels'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Printable QR Labels (Admin)',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Print a single replacement sticker or batch-print all iPad/Laptop QR labels.',
            ),
            const SizedBox(height: 10),
            if (selectedItem != null)
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFD8E4EC)),
                    ),
                    child: QrImageView(
                      data: selectedItem.qrPayload,
                      size: 54,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: const ValueKey('equipment-admin-label-select'),
                      initialValue: selectedItem.deviceId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Single device label',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        for (final item in widget.items)
                          DropdownMenuItem(
                            value: item.deviceId,
                            child: Text(
                              '${item.label} · ${item.slotLabel}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedDeviceId = v);
                      },
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (selectedItem != null)
                  OutlinedButton.icon(
                    key: const ValueKey('equipment-print-single-label'),
                    onPressed: () => _printLabels(
                      [selectedItem],
                      selectedItem.label,
                    ),
                    icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                    label: Text('Print ${selectedItem.label}'),
                  ),
                FilledButton.tonalIcon(
                  key: const ValueKey('equipment-print-all-ipads'),
                  onPressed: ipads.isEmpty
                      ? null
                      : () => _printLabels(ipads, 'All iPads (${ipads.length})'),
                  icon: const Icon(Icons.print_outlined, size: 17),
                  label: Text('All iPads (${ipads.length})'),
                ),
                FilledButton.tonalIcon(
                  key: const ValueKey('equipment-print-all-laptops'),
                  onPressed: laptops.isEmpty
                      ? null
                      : () => _printLabels(
                          laptops, 'All Laptops (${laptops.length})'),
                  icon: const Icon(Icons.print_outlined, size: 17),
                  label: Text('All Laptops (${laptops.length})'),
                ),
                FilledButton.icon(
                  key: const ValueKey('equipment-print-all-devices'),
                  onPressed: widget.items.isEmpty
                      ? null
                      : () => _printLabels(
                          widget.items, 'All Devices (${widget.items.length})'),
                  icon: const Icon(Icons.print_rounded, size: 17),
                  label: Text('All (${widget.items.length})'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DemoIsolationNotice extends StatelessWidget {
  const _DemoIsolationNotice({required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: OSColors.blue.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: OSColors.blue.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 17, color: OSColors.blue),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Simulated demo equipment pool (48 iPads, 15 Laptops, Periods 1–8) saved locally in this session — not live school cart availability.',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _NextBookingHero extends StatelessWidget {
  const _NextBookingHero({
    required this.dark,
    required this.booking,
    required this.onCollect,
    required this.onReturn,
    this.onCancel,
  });

  final bool dark;
  final EquipmentBooking booking;
  final VoidCallback onCollect;
  final VoidCallback onReturn;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final hasCollected = booking.checkedOutDeviceIds.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: OSColors.surface(dark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: OSColors.blue.withValues(alpha: 0.45)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your active booking · ${booking.className}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                '${booking.dateKey} · Period ${booking.period} · ${booking.requestedQuantity} ${booking.resourceType.pluralLabel} · ${booking.checkedOutDeviceIds.length} collected, ${booking.returnedDeviceIds.length} returned',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: OSColors.textSecondary(dark),
                    ),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              FilledButton.icon(
                key: const ValueKey('equipment-hero-next-action'),
                onPressed: hasCollected ? onReturn : onCollect,
                icon: Icon(
                  hasCollected
                      ? Icons.assignment_returned_outlined
                      : Icons.qr_code_scanner_rounded,
                  size: 18,
                ),
                label: Text(hasCollected ? 'Return devices' : 'Collect devices'),
              ),
              if (onCancel != null)
                TextButton(
                  onPressed: onCancel,
                  child: const Text('Cancel'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PeriodSlotCard extends StatelessWidget {
  const _PeriodSlotCard({
    super.key,
    required this.dark,
    required this.period,
    required this.selected,
    required this.ipadAvail,
    required this.laptopAvail,
    required this.onTap,
  });

  final bool dark;
  final int period;
  final bool selected;
  final int ipadAvail;
  final int laptopAvail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? OSColors.blue.withValues(alpha: 0.14)
          : OSColors.surface(dark),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? OSColors.blue : OSColors.border(dark),
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Period $period',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 4),
              Text('$ipadAvail iPads · $laptopAvail Laptops',
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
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
