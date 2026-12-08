import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_presenter_mode.dart';
import 'package:gradeflow/os/os_quick_navigator_state.dart';
import 'package:gradeflow/os/surfaces/equipment_surface.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/equipment_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeEquipmentAuth extends AuthService {
  User? _user;

  _FakeEquipmentAuth(this._user);

  @override
  bool get isInitialized => true;

  @override
  bool get isAuthenticated => _user != null;

  @override
  User? get currentUser => _user;

  void setUser(User? user) {
    _user = user;
    notifyListeners();
  }
}

User _makeUser(String uid, String name, {String? email}) {
  final now = DateTime(2026, 12, 8, 9, 0);
  return User(
    userId: uid,
    email: email ?? '$uid@school.edu.tw',
    fullName: name,
    createdAt: now,
    updatedAt: now,
  );
}

Student _makeStudent(String id, String first, String last, String classId) {
  final now = DateTime(2026, 9, 1);
  return Student(
    studentId: id,
    chineseName: '學生$id',
    englishFirstName: first,
    englishLastName: last,
    seatNo: id,
    classId: classId,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 4 Equipment Centre — Booking, QR Custody & Admin Gate', () {
    test(
        'seeds 48 iPads + 15 laptops across 8 periods, QR codes hold zero student PII, and booking prevents capacity overruns or queue-jumping',
        () {
      final service = EquipmentService();
      expect(service.itemsByType(EquipmentType.ipad), hasLength(48));
      expect(service.itemsByType(EquipmentType.laptop), hasLength(15));
      expect(EquipmentService.periodsPerDay, 8);

      // Device QR payloads contain only hardware device IDs (never student names or IDs).
      final ipad01 = service.items.firstWhere((i) => i.deviceId == 'IPAD-01');
      expect(ipad01.qrPayload, 'GF-EQ:IPAD-01');
      expect(parseEquipmentQrPayload('GF-EQ:IPAD-01'), 'IPAD-01');
      expect(parseEquipmentQrPayload('iPad 1'), 'IPAD-01');
      expect(parseEquipmentQrPayload('GF-EQ:IPAD-01|Ethan'), isNull);

      const dateKey = '2026-12-08';

      // Teacher A reserves 35 iPads for Period 2.
      final resA = service.reserveEquipment(
        teacherId: 'teacher-a',
        teacherName: 'Teacher A',
        classId: 'cls-j2a',
        className: 'J2A',
        dateKey: dateKey,
        period: 2,
        type: EquipmentType.ipad,
        quantity: 35,
      );
      expect(resA.ok, isTrue);
      expect(
        service.availableCountForSlot(
            dateKey: dateKey, period: 2, type: EquipmentType.ipad),
        13,
      );

      // Teacher B tries to reserve 14 (over remaining 13) -> rejected cleanly.
      final overrun = service.reserveEquipment(
        teacherId: 'teacher-b',
        teacherName: 'Teacher B',
        classId: 'cls-j2b',
        className: 'J2B',
        dateKey: dateKey,
        period: 2,
        type: EquipmentType.ipad,
        quantity: 14,
      );
      expect(overrun.ok, isFalse);
      // Teacher A's booking and remaining capacity remain protected.
      expect(
        service.availableCountForSlot(
            dateKey: dateKey, period: 2, type: EquipmentType.ipad),
        13,
      );

      // Adjacent Period 3 stays completely available (48 free).
      expect(
        service.availableCountForSlot(
            dateKey: dateKey, period: 3, type: EquipmentType.ipad),
        48,
      );

      // Valid Period 2 booking for remaining 13 succeeds, then cancelling restores pool.
      final resB = service.reserveEquipment(
        teacherId: 'teacher-b',
        teacherName: 'Teacher B',
        classId: 'cls-j2b',
        className: 'J2B',
        dateKey: dateKey,
        period: 2,
        type: EquipmentType.ipad,
        quantity: 13,
      );
      expect(resB.ok, isTrue);
      expect(
        service.availableCountForSlot(
            dateKey: dateKey, period: 2, type: EquipmentType.ipad),
        0,
      );

      final cancelled = service.cancelBooking(
        bookingId: resB.booking!.bookingId,
        actorTeacherId: 'teacher-b',
        actorTeacherName: 'Teacher B',
      );
      expect(cancelled.ok, isTrue);
      expect(
        service.availableCountForSlot(
            dateKey: dateKey, period: 2, type: EquipmentType.ipad),
        13,
      );
    });

    test(
        'QR checkout enforces single assignment, rejects double scans/wrong type, partial/overdue returns & auto-quarantines damaged hardware',
        () {
      final service = EquipmentService();
      const dateKey = '2026-12-08';

      final bk1 = service.reserveEquipment(
        teacherId: 'teacher-a',
        teacherName: 'Teacher A',
        classId: 'cls-j2a',
        className: 'J2A',
        dateKey: dateKey,
        period: 1,
        type: EquipmentType.ipad,
        quantity: 2,
      ).booking!;

      final bk2 = service.reserveEquipment(
        teacherId: 'teacher-b',
        teacherName: 'Teacher B',
        classId: 'cls-j2b',
        className: 'J2B',
        dateKey: dateKey,
        period: 2,
        type: EquipmentType.ipad,
        quantity: 2,
      ).booking!;

      final stu1 = _makeStudent('01', 'Ethan', 'Lin', 'cls-j2a');
      final stu2 = _makeStudent('02', 'Mia', 'Chen', 'cls-j2a');

      // Wrong device type rejected.
      final wrongType = service.checkoutWithStudent(
        bookingId: bk1.bookingId,
        qrOrDeviceInput: 'GF-EQ:LAPTOP-01',
        leadStudent: stu1,
        actorTeacherId: 'teacher-a',
        actorTeacherName: 'Teacher A',
      );
      expect(wrongType.ok, isFalse);

      // Valid QR checkout assigns 1 lead student.
      final out1 = service.checkoutWithStudent(
        bookingId: bk1.bookingId,
        qrOrDeviceInput: 'GF-EQ:IPAD-01',
        leadStudent: stu1,
        actorTeacherId: 'teacher-a',
        actorTeacherName: 'Teacher A',
      );
      expect(out1.ok, isTrue);
      expect(out1.item!.status, EquipmentStatus.checkedOut);
      expect(out1.item!.leadStudentId, '01');

      // Double scan of same device rejected cleanly.
      final doubleScan = service.checkoutWithStudent(
        bookingId: bk1.bookingId,
        qrOrDeviceInput: 'GF-EQ:IPAD-01',
        leadStudent: stu2,
        actorTeacherId: 'teacher-a',
        actorTeacherName: 'Teacher A',
      );
      expect(doubleScan.ok, isFalse);

      // Already checked-out device cannot be checked out to booking 2 either.
      final conflictScan = service.checkoutWithStudent(
        bookingId: bk2.bookingId,
        qrOrDeviceInput: 'GF-EQ:IPAD-01',
        leadStudent: stu2,
        actorTeacherId: 'teacher-b',
        actorTeacherName: 'Teacher B',
      );
      expect(conflictScan.ok, isFalse);

      // Second unit checked out to booking 1.
      final out2 = service.checkoutWithStudent(
        bookingId: bk1.bookingId,
        qrOrDeviceInput: 'GF-EQ:IPAD-02',
        leadStudent: stu2,
        actorTeacherId: 'teacher-a',
        actorTeacherName: 'Teacher A',
      );
      expect(out2.ok, isTrue);

      // Return into wrong slot rejected.
      final wrongSlot = service.returnDevice(
        qrOrDeviceInput: 'GF-EQ:IPAD-01',
        condition: EquipmentReturnCondition.good,
        confirmedSlotLabel: 'Slot B-09',
        actorTeacherId: 'teacher-a',
        actorTeacherName: 'Teacher A',
      );
      expect(wrongSlot.ok, isFalse);

      // Partial return with Damaged condition quarantines IPAD-01 and leaves IPAD-02 checked out.
      final damagedReturn = service.returnDevice(
        qrOrDeviceInput: 'GF-EQ:IPAD-01',
        condition: EquipmentReturnCondition.damaged,
        confirmedSlotLabel: 'Slot A-01',
        issueNote: 'Cracked screen bezel',
        actorTeacherId: 'teacher-a',
        actorTeacherName: 'Teacher A',
      );
      expect(damagedReturn.ok, isTrue);
      expect(damagedReturn.item!.status, EquipmentStatus.quarantined);
      expect(damagedReturn.booking!.status, EquipmentBookingStatus.active);
      expect(damagedReturn.booking!.outstandingCount, 1);
      expect(service.functionalCapacityForType(EquipmentType.ipad), 47);

      // Quarantined IPAD-01 cannot be checked out to booking 2.
      final quarantinedCheckout = service.checkoutWithStudent(
        bookingId: bk2.bookingId,
        qrOrDeviceInput: 'GF-EQ:IPAD-01',
        leadStudent: stu2,
        actorTeacherId: 'teacher-b',
        actorTeacherName: 'Teacher B',
      );
      expect(quarantinedCheckout.ok, isFalse);

      // Past-period overdue detection marks remaining unreturned device IPAD-02 overdue.
      final markedOverdue = service.refreshOverdue(
        now: DateTime(2026, 12, 8, 17, 0),
      );
      expect(markedOverdue, 1);
      final ipad02 = service.items.firstWhere((i) => i.deviceId == 'IPAD-02');
      expect(ipad02.status, EquipmentStatus.overdue);

      // Returning IPAD-02 in good condition completes booking 1 cleanly.
      final goodReturn = service.returnDevice(
        qrOrDeviceInput: 'GF-EQ:IPAD-02',
        condition: EquipmentReturnCondition.good,
        actorTeacherId: 'teacher-a',
        actorTeacherName: 'Teacher A',
      );
      expect(goodReturn.ok, isTrue);
      expect(goodReturn.booking!.status, EquipmentBookingStatus.completed);
    });

    test(
        'Admin repair gate blocks normal teachers, allows IT admin restore, and Presenter Mode blocks Equipment route',
        () {
      final service = EquipmentService();
      final regularTeacher = _makeUser('teacher-regular', 'Normal Teacher');
      final adminUser = _makeUser('equipment-admin', 'IT Admin');

      // Quarantine IPAD-05 directly through return flow after checkout.
      final bk = service.reserveEquipment(
        teacherId: regularTeacher.userId,
        teacherName: regularTeacher.fullName,
        classId: 'cls-j1',
        className: 'J1',
        dateKey: '2026-12-08',
        period: 1,
        type: EquipmentType.ipad,
        quantity: 1,
      ).booking!;
      service.checkoutDeviceToBooking(
        bookingId: bk.bookingId,
        qrOrDeviceInput: 'GF-EQ:IPAD-05',
        studentId: 's1',
        studentName: 'Sam',
        actorTeacherId: regularTeacher.userId,
        actorTeacherName: regularTeacher.fullName,
      );
      service.returnDevice(
        qrOrDeviceInput: 'GF-EQ:IPAD-05',
        condition: EquipmentReturnCondition.locked,
        issueNote: 'Student PIN lock',
        actorTeacherId: regularTeacher.userId,
        actorTeacherName: regularTeacher.fullName,
      );
      expect(service.functionalCapacityForType(EquipmentType.ipad), 47);

      // Regular teacher is denied admin repair access.
      final denied = service.adminSetDeviceStatus(
        actor: regularTeacher,
        deviceId: 'IPAD-05',
        targetStatus: EquipmentStatus.available,
      );
      expect(denied.ok, isFalse);
      expect(service.functionalCapacityForType(EquipmentType.ipad), 47);

      // Authorized admin restores device cleanly.
      final repaired = service.adminSetDeviceStatus(
        actor: adminUser,
        deviceId: 'IPAD-05',
        targetStatus: EquipmentStatus.available,
        resolutionNote: 'MDM passcode cleared',
      );
      expect(repaired.ok, isTrue);
      expect(repaired.item!.status, EquipmentStatus.available);
      expect(service.functionalCapacityForType(EquipmentType.ipad), 48);

      // Presenter Mode & Quick Navigator privacy gates:
      expect(
        PresenterModePolicy.presenterRedirectFor(
            Uri.parse(AppRoutes.osEquipment)),
        AppRoutes.osHome,
      );
      expect(
        QuickNavigatorRegistry.byId(QuickNavigatorId.equipment)!.presenterSafe,
        isFalse,
      );
      final presenterNav = QuickNavigatorPreferences.defaults()
          .orderedDestinations(
            teachMode: false,
            presenterMode: true,
          );
      expect(
        presenterNav.map((d) => d.id),
        isNot(contains(QuickNavigatorId.equipment)),
      );
    });

    testWidgets(
        'EquipmentSurface reserves, checks out by QR, enforces admin restriction UI, and fits Windows 1280x860 cleanly',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final teacher = _makeUser('teacher-ui', 'UI Teacher');
      final admin = _makeUser('equipment-admin', 'School IT Admin');
      final auth = _FakeEquipmentAuth(teacher);
      final classService = ClassService();
      await classService.addClass(
        Class(
          classId: 'cls-ui',
          className: 'J2A Computing',
          subject: 'ICT',
          schoolYear: '2026',
          term: 'Cycle 1',
          teacherId: teacher.userId,
          createdAt: DateTime(2026, 9, 1),
          updatedAt: DateTime(2026, 9, 1),
        ),
      );
      final studentService = StudentService();
      final equipmentService = EquipmentService();

      addTearDown(() {
        auth.dispose();
        classService.dispose();
        studentService.dispose();
        equipmentService.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<ClassService>.value(value: classService),
            ChangeNotifierProvider<StudentService>.value(value: studentService),
            ChangeNotifierProvider<EquipmentService>.value(
                value: equipmentService),
          ],
          child: MaterialApp(
            theme: darkTheme,
            home: const EquipmentSurface(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Equipment Centre'), findsOneWidget);
      expect(find.textContaining('48 / 48 free'), findsOneWidget);
      expect(find.textContaining('15 / 15 free'), findsOneWidget);

      // Reserve 10 iPads via UI.
      final reserveBtn = find.byKey(const ValueKey('equipment-reserve-btn'));
      await tester.ensureVisible(reserveBtn);
      await tester.tap(reserveBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('38 / 48 free'), findsOneWidget);

      // Switch to QR Checkout & Return tab and scan GF-EQ:IPAD-01.
      final scanTab = find.byKey(const ValueKey('equipment-tab-scan'));
      await tester.ensureVisible(scanTab);
      await tester.tap(scanTab);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('equipment-checkout-qr-input')),
        'GF-EQ:IPAD-01',
      );
      final checkoutBtn = find.byKey(const ValueKey('equipment-checkout-btn'));
      await tester.ensureVisible(checkoutBtn);
      await tester.tap(checkoutBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('iPad 01 checked out'), findsOneWidget);

      // Return IPAD-01 with Damaged flag -> auto-quarantines unit.
      final returnInput =
          find.byKey(const ValueKey('equipment-return-qr-input'));
      await tester.ensureVisible(returnInput);
      await tester.enterText(returnInput, 'GF-EQ:IPAD-01');
      final damagedChip =
          find.byKey(const ValueKey('equipment-return-cond-damaged'));
      await tester.ensureVisible(damagedChip);
      await tester.tap(damagedChip);
      await tester.pumpAndSettle();
      final returnBtn = find.byKey(const ValueKey('equipment-return-btn'));
      await tester.ensureVisible(returnBtn);
      await tester.tap(returnBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('quarantine'), findsWidgets);

      // Switch to Admin Repair tab -> normal teacher sees Access restricted.
      final adminTab = find.byKey(const ValueKey('equipment-tab-admin'));
      await tester.ensureVisible(adminTab);
      await tester.tap(adminTab);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('equipment-admin-restricted')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('equipment-admin-repair-IPAD-01')),
          findsNothing);

      // Elevate auth to equipment-admin -> repair button unlocks and restores capacity.
      auth.setUser(admin);
      await tester.pumpAndSettle();
      final repairBtn =
          find.byKey(const ValueKey('equipment-admin-repair-IPAD-01'));
      expect(repairBtn, findsOneWidget);
      await tester.ensureVisible(repairBtn);
      await tester.tap(repairBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('iPad 01 marked Available'), findsOneWidget);
    });
  });
}
