import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_presenter_mode.dart';
import 'package:gradeflow/os/os_quick_navigator_state.dart';
import 'package:gradeflow/os/surfaces/equipment_custody_dialog.dart';
import 'package:gradeflow/os/surfaces/equipment_surface.dart';
import 'package:gradeflow/platform/equipment_camera_result.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/equipment_service.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';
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

class _PreviewRoster extends StudentService {
  int requests = 0;
  List<Student> _fixture = [];
  @override
  List<Student> get students => _fixture;
  @override
  Future<void> loadStudents(String classId) async {
    requests++;
    _fixture = [_makeStudent('sample', 'Sample', 'Pupil', classId)];
    notifyListeners();
  }
}

void main() {
  test('camera guide rejects QR centres near neighbouring label edges', () {
    expect(equipmentQrIsCentered(0.5, 0.5), isTrue);
    expect(equipmentQrIsCentered(0.24, 0.5), isFalse);
    expect(equipmentQrIsCentered(0.76, 0.5), isFalse);
    expect(equipmentQrIsCentered(0.5, 0.24), isFalse);
    expect(equipmentQrIsCentered(0.5, 0.76), isFalse);
  });

  for (final code in ['IPAD-01', 'GF-EQ:IPAD-01']) {
    testWidgets('custody dialog submits pickup for $code', (tester) async {
      const booking = SharedEquipmentBooking(
        id: 'booking-1',
        date: '2026-12-10',
        periods: [1],
        classId: 'class-1',
        quantities: SharedEquipmentCounts(ipad: 1, laptop: 0),
        status: 'reserved',
      );
      Map<String, dynamic>? pickup;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              pickup = await showDialog<Map<String, dynamic>>(
                context: context,
                builder: (_) => const EquipmentCustodyDialog(
                  booking: booking,
                ),
              );
            },
            child: const Text('Open devices'),
          ),
        ),
      ));

      await tester.tap(find.text('Open devices'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), code);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(pickup, {
        'action': 'pickup',
        'deviceId': 'IPAD-01',
        'bookingId': booking.id,
      });
    });
  }

  testWidgets('custody assignment requires an explicit class roster selection', (tester) async {
    const booking=SharedEquipmentBooking(id:'roster-booking',date:'2026-12-10',periods:[1],
      classId:'class-1',quantities:SharedEquipmentCounts(ipad:1,laptop:0),status:'collected',
      roster:[SharedEquipmentStudent(id:'student-1',label:'First sample'),
        SharedEquipmentStudent(id:'student-2',label:'Second sample')]);
    Map<String,dynamic>? result;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>TextButton(
      onPressed:() async { result=await showDialog<Map<String,dynamic>>(context:context,
        builder:(_)=>const EquipmentCustodyDialog(booking:booking)); },child:const Text('Open')))));
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    await tester.tap(find.text('Assign in class'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'GF-EQ:IPAD-01');
    await tester.tap(find.text('Confirm'));await tester.pumpAndSettle();
    expect(result,isNull);
    expect(find.text('Choose a lead student from this class.'),findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>));await tester.pumpAndSettle();
    await tester.tap(find.text('Second sample').last);await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));await tester.pumpAndSettle();
    expect(result?['studentId'],'student-2');
    expect(result?['action'],'assign');
  });

  testWidgets('assign in class lets teacher pick collected device without re-scanning',
      (tester) async {
    const booking = SharedEquipmentBooking(
      id: 'assign-no-rescan',
      date: '2026-12-10',
      periods: [1],
      classId: 'class-1',
      quantities: SharedEquipmentCounts(ipad: 1, laptop: 0),
      status: 'collected',
      custodyItems: [
        SharedEquipmentCustodyItem(
          deviceId: 'IPAD-01',
          type: 'ipad',
          state: 'collected',
          assignedSlot: 'A01',
        ),
      ],
      roster: [
        SharedEquipmentStudent(id: 'student-1', label: 'First sample'),
      ],
    );
    Map<String, dynamic>? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showDialog<Map<String, dynamic>>(
              context: context,
              builder: (_) => const EquipmentCustodyDialog(booking: booking),
            );
          },
          child: const Text('Open'),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Assign in class'));
    await tester.pumpAndSettle();

    expect(find.text('Scan label'), findsNothing);
    expect(find.text('iPad 01'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'iPad 01'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('First sample').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(result, {
      'action': 'assign',
      'deviceId': 'IPAD-01',
      'bookingId': 'assign-no-rescan',
      'studentId': 'student-1',
    });
  });

  testWidgets('scan label populates device field on success and submits pickup',
      (tester) async {
    const booking = SharedEquipmentBooking(
      id: 'scan-ok',
      date: '2026-12-10',
      periods: [1],
      classId: 'class-1',
      quantities: SharedEquipmentCounts(ipad: 1, laptop: 0),
      status: 'reserved',
    );
    Map<String, dynamic>? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showDialog<Map<String, dynamic>>(
              context: context,
              builder: (_) => EquipmentCustodyDialog(
                booking: booking,
                onScanLabel: () async => const EquipmentLabelScanResult(
                  status: EquipmentScanStatus.success,
                  rawValue: 'GF-EQ:IPAD-01',
                  deviceId: 'IPAD-01',
                ),
              ),
            );
          },
          child: const Text('Open'),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan label'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'IPAD-01',
    );
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(result, {
      'action': 'pickup',
      'deviceId': 'IPAD-01',
      'bookingId': 'scan-ok',
    });
  });

  for (final failure in [
    (
      EquipmentScanStatus.cancelled,
      'Camera closed before a photo was taken. Tap Scan label to retry or enter the device code.',
    ),
    (
      EquipmentScanStatus.noPhotoReceived,
      'No photo reached the app. Tap Scan label to retry or enter the device code.',
    ),
    (
      EquipmentScanStatus.unsupported,
      'Camera scanning unavailable. Enter the device code.',
    ),
    (
      EquipmentScanStatus.unreadablePhoto,
      'Could not read the captured photo. Tap Scan label to retry or enter the device code.',
    ),
    (
      EquipmentScanStatus.noQrFound,
      'Photo received, but no QR code was found. Hold the label steady and tap Scan label to retry, or enter the device code.',
    ),
    (
      EquipmentScanStatus.invalidLabel,
      'QR code read, but it is not a GradeFlow device label. Tap Scan label to retry or enter the device code.',
    ),
  ]) {
    testWidgets(
        'scan label shows clear retry message for ${failure.$1.name} and keeps manual return',
        (tester) async {
      const booking = SharedEquipmentBooking(
        id: 'scan-fail',
        date: '2026-12-10',
        periods: [1],
        classId: 'class-1',
        quantities: SharedEquipmentCounts(ipad: 1, laptop: 0),
        status: 'collected',
      );
      Map<String, dynamic>? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<Map<String, dynamic>>(
                context: context,
                builder: (_) => EquipmentCustodyDialog(
                  booking: booking,
                  onScanLabel: () async =>
                      EquipmentLabelScanResult(status: failure.$1),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan label'));
      await tester.pumpAndSettle();

      expect(find.text(failure.$2), findsOneWidget);

      await tester.tap(find.text('Return'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'IPAD-01');
      await tester.tap(find.text('Confirm return'));
      await tester.pumpAndSettle();

      expect(result, {
        'action': 'return',
        'deviceId': 'IPAD-01',
        'bookingId': 'scan-fail',
        'condition': 'good',
      });
    });
  }

  testWidgets('phone custody records deliberate IDs and retries only failed returns',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const ids = ['IPAD-2', 'IPAD-10', 'rack-A'];
    const quantities = SharedEquipmentCounts(ipad: 3, laptop: 0);
    final returned = <String>{};
    final attemptedReturns = <(String, String, String)>[];
    Map<String, dynamic>? pickup;
    var scanningReturn = false;
    SharedEquipmentBooking? finished;
    SharedEquipmentBooking booking(String status) => SharedEquipmentBooking(
          id: 'phone-booking',
          date: '2026-12-22',
          periods: const [1],
          quantities: quantities,
          status: status,
          custodyItems: pickup == null
              ? const []
              : [
                  for (final id in ids.reversed)
                    SharedEquipmentCustodyItem(
                      deviceId: id,
                      type: 'ipad',
                      state: returned.contains(id) ? 'returned' : 'collected',
                      segment: 1,
                    ),
                ],
        );

    var currentBooking = booking('reserved');

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              finished = await showDialog<SharedEquipmentBooking>(
                context: context,
                builder: (_) => EquipmentCustodyDialog(
                  booking: currentBooking,
                  openPeriod: 1,
                  onScanBatch: (target, initial) async {
                    expect(target, 3);
                    return scanningReturn
                        ? ['NEIGHBOUR', 'IPAD-10', 'rack-A', 'IPAD-2', 'IPAD-2']
                        : ['IPAD-10', 'IPAD-2', 'IPAD-2'];
                  },
                  onSubmit: (command, operationId) async {
                    if (command['action'] == 'pickup') {
                      pickup = command;
                      scanningReturn = true;
                      currentBooking = booking('collected');
                      return currentBooking;
                    }
                    final id = command['deviceId'] as String;
                    attemptedReturns.add(
                      (id, command['condition'] as String, operationId),
                    );
                    if (id == 'IPAD-10' &&
                        attemptedReturns.where((entry) => entry.$1 == id).length == 1) {
                      throw StateError('Lost confirmation');
                    }
                    returned.add(id);
                    currentBooking =
                        booking(returned.length == 3 ? 'completed' : 'collected');
                    return currentBooking;
                  },
                ),
              );
            },
            child: const Text('Open phone custody'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open phone custody'));
    await tester.pumpAndSettle();
    expect(find.text('Use suggested'), findsNothing);
    await tester.tap(find.text('Scan labels'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 3 scanned'), findsOneWidget);
    final field = find.byType(TextField);
    await tester.ensureVisible(field);
    await tester.enterText(field, 'GF-EQ:rack-A');
    await tester.tap(find.text('Confirm pickup (2)'));
    await tester.pumpAndSettle();
    expect(pickup, isNull);

    final add = find.widgetWithText(FilledButton, 'Add');
    // FilledButton.tonal uses the same button class.
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm pickup (3)'));
    await tester.pumpAndSettle();
    expect(pickup?['deviceIds'], ids);
    expect(finished?.status, 'collected');
    expect(find.text('Manage devices'), findsNothing);
    expect(attemptedReturns, isEmpty);

    await tester.tap(find.text('Open phone custody'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Return'),
    ).selected, isTrue);

    await tester.tap(find.text('Scan labels'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm return (3)'), findsOneWidget);
    final damaged = find.byKey(const ValueKey('return-condition-IPAD-10'));
    await tester.ensureVisible(damaged);
    await tester.tap(damaged);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Damaged').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Confirm return (3)'));
    await tester.pumpAndSettle();
    expect(attemptedReturns.map((record) => record.$1), ids);
    expect(attemptedReturns.map((record) => record.$2), ['good', 'damaged', 'good']);
    expect(find.text('Confirm return (1)'), findsOneWidget);

    await tester.tap(find.text('Confirm return (1)'));
    await tester.pumpAndSettle();
    expect(attemptedReturns, hasLength(4));
    expect(attemptedReturns.last, attemptedReturns[1]);
    expect(finished?.status, 'completed');
    expect(find.text('Manage devices'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'custody dialog stays open on failed or partial pickup and auto-closes only when complete',
      (tester) async {
    const quantities = SharedEquipmentCounts(ipad: 3, laptop: 0);
    final collected = <String>[];
    final pickupOps = <String>[];
    var failFirst = true;
    SharedEquipmentBooking? closedResult;

    SharedEquipmentBooking makeBooking() => SharedEquipmentBooking(
          id: 'partial-pickup',
          date: '2026-12-28',
          periods: const [5],
          quantities: quantities,
          status: collected.isEmpty ? 'reserved' : 'collected',
          custodyItems: [
            for (final id in collected)
              SharedEquipmentCustodyItem(
                deviceId: id,
                type: 'ipad',
                state: 'collected',
                segment: 5,
              ),
          ],
        );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              closedResult = await showDialog<SharedEquipmentBooking>(
                context: context,
                builder: (_) => EquipmentCustodyDialog(
                  booking: makeBooking(),
                  openPeriod: 5,
                  onScanBatch: (target, initial) async => target == 3
                      ? ['IPAD-01', 'IPAD-02']
                      : ['IPAD-04'],
                  onSubmit: (command, operationId) async {
                    pickupOps.add(operationId);
                    if (failFirst) {
                      failFirst = false;
                      throw StateError('Temporary network failure');
                    }
                    final ids = command['deviceIds'] is List
                        ? List<String>.from(command['deviceIds'] as List)
                        : [command['deviceId'] as String];
                    collected.addAll(ids);
                    return makeBooking();
                  },
                ),
              );
            },
            child: const Text('Open partial pickup'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open partial pickup'));
    await tester.pumpAndSettle();

    // Scan 2 of 3 devices; first submit fails -> dialog stays open with retry.
    await tester.tap(find.text('Scan labels'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm pickup (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Manage devices'), findsOneWidget);
    expect(
      find.text(
          'Could not confirm the equipment update. Tap Confirm to retry safely.'),
      findsOneWidget,
    );
    expect(closedResult, isNull);

    // Retry reuses the exact same operationId and succeeds, but 1 device remains -> stays open.
    await tester.tap(find.text('Confirm pickup (2)'));
    await tester.pumpAndSettle();
    expect(pickupOps, hasLength(2));
    expect(pickupOps[0], pickupOps[1]);
    expect(find.text('Manage devices'), findsOneWidget);
    expect(find.text('Pickup confirmed. 1 remaining.'), findsOneWidget);
    expect(closedResult, isNull);

    // Collect the remaining 1 device -> dialog auto-closes with updated booking.
    await tester.tap(find.text('Scan label'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Manage devices'), findsNothing);
    expect(closedResult?.custodyItems, hasLength(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'custody dialog stays open after partial batch return until all held devices are returned',
      (tester) async {
    const ids = ['IPAD-01', 'IPAD-02', 'IPAD-04'];
    const quantities = SharedEquipmentCounts(ipad: 3, laptop: 0);
    final returned = <String>{};
    SharedEquipmentBooking? closedResult;

    SharedEquipmentBooking makeBooking() => SharedEquipmentBooking(
          id: 'partial-return',
          date: '2026-12-28',
          periods: const [5],
          quantities: quantities,
          status: returned.length == ids.length ? 'completed' : 'collected',
          custodyItems: [
            for (final id in ids)
              SharedEquipmentCustodyItem(
                deviceId: id,
                type: 'ipad',
                state: returned.contains(id) ? 'returned' : 'collected',
                segment: 5,
              ),
          ],
        );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              closedResult = await showDialog<SharedEquipmentBooking>(
                context: context,
                builder: (_) => EquipmentCustodyDialog(
                  booking: makeBooking(),
                  openPeriod: 5,
                  onScanBatch: (target, initial) async => target == 3
                      ? ['IPAD-01', 'IPAD-02']
                      : ['IPAD-04'],
                  onSubmit: (command, operationId) async {
                    returned.add(command['deviceId'] as String);
                    return makeBooking();
                  },
                ),
              );
            },
            child: const Text('Open partial return'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open partial return'));
    await tester.pumpAndSettle();

    // Return 2 of 3 held devices -> succeeds but 1 still in custody, so dialog stays open.
    await tester.tap(find.text('Scan labels'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm return (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Manage devices'), findsOneWidget);
    expect(find.text('2 returned. 1 still in custody.'), findsOneWidget);
    expect(closedResult, isNull);

    // Return the final held device -> all returned, dialog auto-closes.
    await tester.tap(find.text('Scan label'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm return'));
    await tester.pumpAndSettle();
    expect(find.text('Manage devices'), findsNothing);
    expect(closedResult?.status, 'completed');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'phone custody error banner stays visible without scrolling after scanning 10 items',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tenIds = [
      for (var i = 4; i <= 13; i++) 'IPAD-${i.toString().padLeft(2, '0')}',
    ];
    const booking = SharedEquipmentBooking(
      id: 'phone-10-error',
      date: '2026-12-22',
      periods: [8],
      quantities: SharedEquipmentCounts(ipad: 10, laptop: 0),
      status: 'reserved',
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EquipmentCustodyDialog(
          booking: booking,
          openPeriod: 7,
          onScanBatch: (_, __) async => tenIds,
          onSubmit: (_, __) async => throw const SharedEquipmentFailure(
            'denied',
            'Pick up during a reserved open school period.',
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Scan labels'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm pickup (10)'));
    await tester.pumpAndSettle();

    final errorFinder =
        find.text('Pick up during a reserved open school period.');
    expect(errorFinder, findsOneWidget);
    final rect = tester.getRect(errorFinder);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(844));
    expect(tester.takeException(), isNull);
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('collect into teacher custody, then assign only in the booked class',
      () async {
    final service = EquipmentService();
    final booking = service
        .reserveEquipment(
          teacherId: 'teacher-a',
          teacherName: 'Teacher A',
          classId: 'sample-a',
          className: 'Sample A',
          dateKey: '2026-12-09',
          period: 3,
          type: EquipmentType.ipad,
          quantity: 1,
        )
        .booking!;
    expect(
        service
            .checkoutDeviceToBooking(
              bookingId: booking.bookingId,
              qrOrDeviceInput: 'IPAD-01',
              actorTeacherId: 'teacher-b',
              actorTeacherName: 'Teacher B',
            )
            .ok,
        isFalse);
    final pickup = service.checkoutDeviceToBooking(
      bookingId: booking.bookingId,
      qrOrDeviceInput: 'IPAD-01',
      actorTeacherId: 'teacher-a',
      actorTeacherName: 'Teacher A',
    );
    expect(pickup.ok, isTrue);
    expect(pickup.item!.assignedTeacherId, 'teacher-a');
    expect(pickup.item!.leadStudentId, isNull);
    expect(pickup.booking!.studentAssignments, isEmpty);
    expect(service.returnDevice(
      qrOrDeviceInput: 'IPAD-01',
      condition: EquipmentReturnCondition.good,
      confirmedSlotLabel: 'Slot A-01',
      actorTeacherId: 'teacher-b',
      actorTeacherName: 'Teacher B',
    ).ok, isFalse);
    expect(service.returnDevice(
      qrOrDeviceInput: 'IPAD-01',
      condition: EquipmentReturnCondition.good,
      actorTeacherId: 'teacher-a',
      actorTeacherName: 'Teacher A',
    ).ok, isFalse);
    expect(
        service
            .assignCollectedDevice(
              bookingId: booking.bookingId,
              deviceId: 'IPAD-01',
              student: _makeStudent('wrong', 'Wrong', 'Class', 'sample-b'),
              actorTeacherId: 'teacher-a',
              actorTeacherName: 'Teacher A',
            )
            .ok,
        isFalse);
    final assigned = service.assignCollectedDevice(
      bookingId: booking.bookingId,
      deviceId: 'IPAD-01',
      student: _makeStudent('right', 'Sample', 'Pupil', 'sample-a'),
      actorTeacherId: 'teacher-a',
      actorTeacherName: 'Teacher A',
    );
    expect(assigned.ok, isTrue);
    expect(assigned.item!.leadStudentId, 'right');
    expect(service.history.any((event) => event.action == 'assigned_in_class'),
        isTrue);
  });

  group(
      'Phase 4 Equipment Centre — Teacher-First Flow, Shared Periods 7 & 8 & Gates',
      () {
    test(
        'two fictional teachers sharing Periods 7 & 8 never displace confirmed bookings, QR holds zero PII, and locked return quarantines until IT repair',
        () {
      final sessionA = EquipmentService();
      expect(sessionA.itemsByType(EquipmentType.ipad), hasLength(48));
      expect(sessionA.itemsByType(EquipmentType.laptop), hasLength(15));
      expect(EquipmentService.periodsPerDay, 8);

      final ipad01 = sessionA.items.firstWhere((i) => i.deviceId == 'IPAD-01');
      expect(ipad01.qrPayload, 'GF-EQ:IPAD-01');
      expect(parseEquipmentQrPayload('GF-EQ:IPAD-01|Ethan'), isNull);

      const dateKey = '2026-12-08';

      // Teacher A confirms 40 iPads for Period 7; Period 8 still has 48.
      final resP7 = sessionA.reserveEquipment(
        teacherId: 'teacher-a',
        teacherName: 'Teacher A',
        classId: 'cls-j2a',
        className: 'J2A',
        dateKey: dateKey,
        period: 7,
        type: EquipmentType.ipad,
        quantity: 40,
      );
      expect(resP7.ok, isTrue);
      expect(
        sessionA.availableCountForSlot(
            dateKey: dateKey, period: 7, type: EquipmentType.ipad),
        8,
      );
      expect(
        sessionA.availableCountForSlot(
            dateKey: dateKey, period: 8, type: EquipmentType.ipad),
        48,
      );

      // Teacher B tries to displace Period 7 with 9 iPads -> rejected cleanly.
      final displaceAttempt = sessionA.reserveEquipment(
        teacherId: 'teacher-b',
        teacherName: 'Teacher B',
        classId: 'cls-j2b',
        className: 'J2B',
        dateKey: dateKey,
        period: 7,
        type: EquipmentType.ipad,
        quantity: 9,
      );
      expect(displaceAttempt.ok, isFalse);
      expect(resP7.booking!.status, EquipmentBookingStatus.reserved);

      // Teacher B books 10 laptops in Period 8 cleanly.
      final resP8 = sessionA.reserveEquipment(
        teacherId: 'teacher-b',
        teacherName: 'Teacher B',
        classId: 'cls-j2b',
        className: 'J2B',
        dateKey: dateKey,
        period: 8,
        type: EquipmentType.laptop,
        quantity: 10,
      );
      expect(resP8.ok, isTrue);
      expect(
        sessionA.availableCountForSlot(
            dateKey: dateKey, period: 8, type: EquipmentType.laptop),
        5,
      );

      // Checkout IPAD-01 & IPAD-02 to Teacher A with 1 lead student each; reject double scan.
      final stu1 = _makeStudent('01', 'Ethan', 'Lin', 'cls-j2a');
      final stu2 = _makeStudent('02', 'Mia', 'Chen', 'cls-j2a');
      expect(
        sessionA
            .checkoutWithStudent(
              bookingId: resP7.booking!.bookingId,
              qrOrDeviceInput: 'GF-EQ:IPAD-01',
              leadStudent: stu1,
              actorTeacherId: 'teacher-a',
              actorTeacherName: 'Teacher A',
            )
            .ok,
        isTrue,
      );
      expect(
        sessionA
            .checkoutWithStudent(
              bookingId: resP7.booking!.bookingId,
              qrOrDeviceInput: 'GF-EQ:IPAD-01',
              leadStudent: stu2,
              actorTeacherId: 'teacher-a',
              actorTeacherName: 'Teacher A',
            )
            .ok,
        isFalse,
      );
      expect(
        sessionA
            .checkoutWithStudent(
              bookingId: resP7.booking!.bookingId,
              qrOrDeviceInput: 'GF-EQ:IPAD-02',
              leadStudent: stu2,
              actorTeacherId: 'teacher-a',
              actorTeacherName: 'Teacher A',
            )
            .ok,
        isTrue,
      );

      // Wrong return slot rejected; locked return into exact slot A-01 quarantines IPAD-01.
      expect(
        sessionA
            .returnDevice(
              qrOrDeviceInput: 'GF-EQ:IPAD-01',
              condition: EquipmentReturnCondition.locked,
              confirmedSlotLabel: 'Slot B-09',
              actorTeacherId: 'teacher-a',
              actorTeacherName: 'Teacher A',
            )
            .ok,
        isFalse,
      );
      final lockedRet = sessionA.returnDevice(
        qrOrDeviceInput: 'GF-EQ:IPAD-01',
        condition: EquipmentReturnCondition.locked,
        confirmedSlotLabel: 'Slot A-01',
        issueNote: 'Passcode set by pupil',
        actorTeacherId: 'teacher-a',
        actorTeacherName: 'Teacher A',
      );
      expect(lockedRet.ok, isTrue);
      expect(lockedRet.item!.status, EquipmentStatus.quarantined);
      expect(sessionA.functionalCapacityForType(EquipmentType.ipad), 47);

      // Normal teacher blocked from clearing quarantine; IT admin restores to 48.
      final regularTeacher = _makeUser('teacher-a', 'Teacher A');
      final adminUser = _makeUser('equipment-admin', 'IT Admin');
      expect(
        sessionA
            .adminSetDeviceStatus(
              actor: regularTeacher,
              deviceId: 'IPAD-01',
              targetStatus: EquipmentStatus.available,
            )
            .ok,
        isFalse,
      );
      expect(
        sessionA
            .adminSetDeviceStatus(
              actor: adminUser,
              deviceId: 'IPAD-01',
              targetStatus: EquipmentStatus.available,
            )
            .ok,
        isTrue,
      );
      expect(sessionA.functionalCapacityForType(EquipmentType.ipad), 48);

      // Presenter Mode privacy gate stays active for Equipment.
      expect(
        PresenterModePolicy.presenterRedirectFor(
            Uri.parse(AppRoutes.osEquipment)),
        AppRoutes.osHome,
      );
      final presenterNav = QuickNavigatorPreferences.defaults()
          .orderedDestinations(teachMode: false, presenterMode: true);
      expect(
        presenterNav.map((d) => d.id),
        isNot(contains(QuickNavigatorId.equipment)),
      );
    });

    for (final viewport in const [Size(390, 844), Size(1280, 860)]) {
      testWidgets(
          'Teacher-first Equipment flow at ${viewport.width.toInt()}x${viewport.height.toInt()} completes Pick Period -> Reserve -> Collect (Camera) -> Return -> Role-Gated Repairs without digging through tabs',
          (tester) async {
        await tester.binding.setSurfaceSize(viewport);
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
        final studentService = _PreviewRoster();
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
              ChangeNotifierProvider<StudentService>.value(
                  value: studentService),
              ChangeNotifierProvider<EquipmentService>.value(
                  value: equipmentService),
            ],
            child: MaterialApp(
              theme: darkTheme,
              home: EquipmentSurface(
                initialDate: DateTime(2026, 12, 8),
                initialPeriod: 7,
                allowPreviewForTest: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // First screen shows Simulated notice + 8 periods + selected Period 7.
        expect(find.textContaining('Simulated demo equipment pool'),
            findsOneWidget);
        expect(
            find.byKey(const ValueKey('equipment-period-7')), findsOneWidget);
        expect(
            find.byKey(const ValueKey('equipment-period-8')), findsOneWidget);
        expect(find.textContaining('48 iPads · 15 Laptops'), findsWidgets);

        // Step 1: Reserve directly -> automatically transitions into Step 2 (Collect)!
        final reserveBtn = find.byKey(const ValueKey('equipment-reserve-btn'));
        await tester.ensureVisible(reserveBtn);
        await tester.tap(reserveBtn);
        await tester.pumpAndSettle();

        expect(find.textContaining('Step 2 · Collect for J2A Computing (P7)'),
            findsOneWidget);

        // Step 2: Camera scanner fallback dialog -> pick IPAD-01 -> Collect.
        final cameraBtn =
            find.byKey(const ValueKey('equipment-camera-scan-btn'));
        await tester.ensureVisible(cameraBtn);
        await tester.tap(cameraBtn);
        await tester.pumpAndSettle();

        final simChip = find.byKey(const ValueKey('camera-sim-chip-IPAD-01'));
        await tester.ensureVisible(simChip);
        await tester.tap(simChip);
        await tester.pumpAndSettle();

        final checkoutBtn =
            find.byKey(const ValueKey('equipment-checkout-btn'));
        await tester.ensureVisible(checkoutBtn);
        await tester.tap(checkoutBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('iPad 01 collected'), findsOneWidget);
        expect(studentService.requests, 0);
        expect(equipmentService.bookings.single.studentAssignments, isEmpty);
        expect(find.byKey(const ValueKey('equipment-assign-IPAD-01')),
            findsNothing);

        final assign = find.byKey(const ValueKey('equipment-step-assign'));
        await tester.ensureVisible(assign);
        await tester.tap(assign);
        await tester.pumpAndSettle();
        expect(studentService.requests, 1);
        final student = find.byKey(const ValueKey('equipment-assign-IPAD-01'));
        await tester.ensureVisible(student);
        await tester.tap(student);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sample Pupil').last);
        await tester.pumpAndSettle();
        expect(
            equipmentService
                .bookings.single.studentAssignments['IPAD-01']?.studentId,
            'sample');

        // Switch directly to Step 3 Return -> required slot & progress ("0 of 1 returned") visible.
        final goReturnBtn = find.byKey(const ValueKey('equipment-step-return'));
        await tester.ensureVisible(goReturnBtn);
        await tester.tap(goReturnBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('0 of 1 returned'), findsWidgets);
        expect(find.textContaining('Required slot: Cart A · Slot A-01'),
            findsOneWidget);

        // Tap "Select" on still-out device -> populates QR + Slot A-01; choose Locked -> Confirm return.
        final selectBtn = find.text('Select').first;
        await tester.ensureVisible(selectBtn);
        await tester.tap(selectBtn);
        await tester.pumpAndSettle();

        final lockedChip =
            find.byKey(const ValueKey('equipment-return-cond-locked'));
        await tester.ensureVisible(lockedChip);
        await tester.tap(lockedChip);
        await tester.pumpAndSettle();

        final returnBtn = find.byKey(const ValueKey('equipment-return-btn'));
        await tester.ensureVisible(returnBtn);
        await tester.tap(returnBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('1 of 1 returned'), findsWidgets);

        // Repairs & custody log tucked out of everyday flow -> restricted for teacher, allowed for IT admin.
        final repairsBtn =
            find.byKey(const ValueKey('equipment-open-repairs-btn'));
        await tester.ensureVisible(repairsBtn);
        await tester.tap(repairsBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('equipment-admin-restricted')),
            findsOneWidget);

        auth.setUser(admin);
        await tester.pumpAndSettle();
        final repairBtn =
            find.byKey(const ValueKey('equipment-admin-repair-IPAD-01'));
        await tester.ensureVisible(repairBtn);
        await tester.tap(repairBtn);
        await tester.pumpAndSettle();
        expect(
            equipmentService.functionalCapacityForType(EquipmentType.ipad), 48);
      });
    }

    testWidgets(
        'Production build blocks EquipmentSurface direct access, Planner shortcut, and QuickNavigator entry',
        (tester) async {
      final auth =
          _FakeEquipmentAuth(_makeUser('teacher-prod', 'Prod Teacher'));
      final classService = ClassService();
      final studentService = _PreviewRoster();
      final equipmentService = EquipmentService();

      addTearDown(() {
        auth.dispose();
        classService.dispose();
        studentService.dispose();
        equipmentService.dispose();
      });

      if (!EquipmentSurface.demoRouteAvailable) {
        expect(
          QuickNavigatorRegistry.all.map((d) => d.id),
          isNot(contains(QuickNavigatorId.equipment)),
        );
        expect(AppRouter.postAuthDestination(AppRoutes.osEquipment),
            AppRoutes.osHome);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthService>.value(value: auth),
              ChangeNotifierProvider<ClassService>.value(value: classService),
              ChangeNotifierProvider<StudentService>.value(
                  value: studentService),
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
        expect(find.byKey(const ValueKey('equipment-production-blocked')),
            findsOneWidget);
        expect(
            find.byKey(const ValueKey('equipment-reserve-btn')), findsNothing);
      }
    });
    testWidgets(
        'multi-period range booking, persistent Quick Scan QR shortcut, and Admin fleet KPIs work end-to-end',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final auth = _FakeEquipmentAuth(
          _makeUser('admin', 'IT Admin', email: 'it-admin@school.edu.tw'));
      final classService = ClassService();
      await classService.addClass(Class(
        classId: 'cls-10a',
        className: 'Grade 10A',
        subject: 'Math',
        schoolYear: '2026',
        term: 'Term 1',
        teacherId: 'admin',
        createdAt: DateTime(2026, 9, 1),
        updatedAt: DateTime(2026, 9, 1),
      ));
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
            theme: lightTheme,
            home: const EquipmentSurface(allowPreviewForTest: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('equipment-quick-scan-btn')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('equipment-mobile-scan-bar')),
          findsOneWidget);

      await tester.ensureVisible(
          find.byKey(const ValueKey('equipment-multi-period-toggle')));
      await tester
          .tap(find.byKey(const ValueKey('equipment-multi-period-toggle')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('equipment-period-2')));
      await tester.tap(find.byKey(const ValueKey('equipment-period-2')));
      await tester.pumpAndSettle();

      await tester
          .ensureVisible(find.byKey(const ValueKey('equipment-reserve-btn')));
      await tester.tap(find.byKey(const ValueKey('equipment-reserve-btn')));
      await tester.pumpAndSettle();

      expect(equipmentService.bookings, hasLength(2));

      await tester
          .ensureVisible(find.byKey(const ValueKey('equipment-quick-scan-btn')));
      await tester.tap(find.byKey(const ValueKey('equipment-quick-scan-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('equipment-quick-scan-input')), 'IPAD-01');
      await tester.tap(find.byKey(const ValueKey('equipment-quick-scan-submit')));
      await tester.pumpAndSettle();

      expect(
        equipmentService.items
            .firstWhere((i) => i.deviceId == 'IPAD-01')
            .status,
        EquipmentStatus.checkedOut,
      );

      // A quick scan of a collected device must open confirmation, not
      // silently return it or auto-confirm its slot.
      await tester.ensureVisible(
          find.byKey(const ValueKey('equipment-quick-scan-btn')));
      await tester.tap(find.byKey(const ValueKey('equipment-quick-scan-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('equipment-quick-scan-input')), 'IPAD-01');
      await tester.tap(find.byKey(const ValueKey('equipment-quick-scan-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('equipment-return-btn')), findsOneWidget);
      expect(equipmentService.items.firstWhere((i) => i.deviceId == 'IPAD-01').status,
          EquipmentStatus.checkedOut);
      final slot = tester.widget<TextField>(
          find.byKey(const ValueKey('equipment-return-slot-input')));
      expect(slot.controller!.text, isEmpty);

      await tester.ensureVisible(
          find.byKey(const ValueKey('equipment-open-repairs-btn')));
      await tester
          .tap(find.byKey(const ValueKey('equipment-open-repairs-btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Checked out: 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('equipment-admin-qr-labels')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('equipment-print-all-ipads')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('equipment-print-all-laptops')),
          findsOneWidget);
    });
  });
}
