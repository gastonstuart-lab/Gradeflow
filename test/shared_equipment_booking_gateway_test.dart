import 'package:flutter/material.dart';
import 'package:gradeflow/config/equipment_live_safety.dart';
import 'package:gradeflow/config/equipment_staging_safety.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/os/surfaces/equipment_custody_dialog.dart';
import 'package:gradeflow/os/surfaces/shared_equipment_admin_overview.dart';
import 'package:gradeflow/os/surfaces/shared_equipment_admin_panel.dart';
import 'package:gradeflow/os/surfaces/shared_equipment_pilot.dart';
import 'package:gradeflow/services/shared_equipment_labels.dart';
import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
import 'package:provider/provider.dart';

void main() {
  test('equipment staging requires an exact isolated HTTPS project and mode', () {
    bool allowed({bool enabled=true,bool staging=true,bool preview=false,bool synthetic=false,
      bool live=false,bool emulator=false,bool isWeb=true,
      String project='gradeflow-staging-20261204',String origin='https://gradeflow-staging-20261204.web.app'}) =>
      EquipmentStagingSafety.permitted(enabled:enabled,staging:staging,preview:preview,
        synthetic:synthetic,live:live,emulator:emulator,isWeb:isWeb,
        configuredProject:project,origin:Uri.parse(origin));
    expect(allowed(),isTrue);
    expect(allowed(origin:'https://gradeflow-staging-20261204.firebaseapp.com'),isTrue);
    expect(allowed(enabled:false),isFalse);
    expect(allowed(staging:false),isFalse);
    expect(allowed(preview:true),isFalse);
    expect(allowed(synthetic:true),isFalse);
    expect(allowed(live:true),isFalse);
    expect(allowed(emulator:true),isFalse);
    expect(allowed(isWeb:false),isFalse);
    expect(allowed(project:'gradeflow-20260113'),isFalse);
    expect(allowed(origin:'https://gradeflow-20260113.web.app'),isFalse);
    expect(allowed(origin:'https://gradeflow-staging-20261204.web.app.example.com'),isFalse);
    expect(allowed(origin:'http://gradeflow-staging-20261204.web.app'),isFalse);
  });

  test('live equipment safety permits only exact production HTTPS origin with live flag', () {
    bool liveAllowed({
      bool enabled = true,
      bool staging = false,
      bool preview = false,
      bool synthetic = false,
      bool emulator = false,
      bool isWeb = true,
      String project = 'gradeflow-20260113',
      String origin = 'https://gradeflow-20260113.web.app',
    }) =>
        EquipmentLiveSafety.permitted(
          enabled: enabled,
          staging: staging,
          preview: preview,
          synthetic: synthetic,
          emulator: emulator,
          isWeb: isWeb,
          configuredProject: project,
          origin: Uri.parse(origin),
        );
    expect(liveAllowed(), isTrue);
    expect(liveAllowed(origin: 'https://gradeflow-20260113.firebaseapp.com'), isTrue);
    expect(liveAllowed(enabled: false), isFalse);
    expect(liveAllowed(staging: true), isFalse);
    expect(liveAllowed(preview: true), isFalse);
    expect(liveAllowed(synthetic: true), isFalse);
    expect(liveAllowed(emulator: true), isFalse);
    expect(liveAllowed(isWeb: false), isFalse);
    expect(liveAllowed(project: 'gradeflow-staging-20261204'), isFalse);
    expect(liveAllowed(origin: 'https://gradeflow-staging-20261204.web.app'), isFalse);
    expect(liveAllowed(origin: 'https://gradeflow-20260113.web.app:8443'), isFalse);
    expect(liveAllowed(origin: 'http://gradeflow-20260113.web.app'), isFalse);
  });

  final slot = <String, dynamic>{
    'period': 3,
    'remaining': {'ipad': 8, 'laptop': 2},
  };
  final booking = <String, dynamic>{
    'id': 'booking-1',
    'date': '2026-12-10',
    'periods': [3, 4],
    'classId': 'class-1',
    'quantities': {'ipad': 10, 'laptop': 2},
    'status': 'reserved',
    'roster':[{'id':'student-1','label':'Sample lead'}],
    'items':[{'deviceId':'IPAD-01','type':'ipad','segment':3,'state':'collected','overdue':true}],
  };

  test('day maps authoritative availability, open flag and own bookings', () async {
    final sent = <Map<String, dynamic>>[];
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (command) async {
        sent.add(command);
        return {
          'date': '2026-12-10',
          'bookingOpen': true,
          'slots': [slot],
          'bookings': [booking],
          'suggestedDeviceIds': ['CUSTOM-LAPTOP', 'CUSTOM-TABLET'],
          'suggestedDeviceTypes': {'CUSTOM-LAPTOP': 'laptop', 'CUSTOM-TABLET': 'ipad'},
          'ownClasses': [
            {'classId': 'cls-1', 'label': '7A · Science'}
          ],
        };
      },
    );
    final day = await gateway.loadDay(date: '2026-12-10');
    expect(sent.single, {
      'schoolKey': 'pilot-school',
      'action': 'day',
      'date': '2026-12-10',
    });
    expect(day.bookingOpen, isTrue);
    expect(day.ownClasses.single.classId, 'cls-1');
    expect(day.ownClasses.single.label, '7A · Science');
    expect(day.slots.single.remaining.ipad, 8);
    expect(day.slots.single.remaining.laptop, 2);
    expect(day.slots.single.bookingOpen, isTrue);
    expect(day.ownBookings.single.periods, [3, 4]);
    expect(day.ownBookings.single.roster.single.id,'student-1');
    expect(day.ownBookings.single.custody.single,'IPAD-01 · collected · overdue');
    expect(day.ownBookings.single.custodyItems.single.segment,3);
    expect(day.suggestedDeviceTypes, {'CUSTOM-LAPTOP':'laptop','CUSTOM-TABLET':'ipad'});
  });

  test('suggestions use authoritative types and current segment quotas', () {
    const booking = SharedEquipmentBooking(
      id: 'mixed', date: '2026-12-10', periods: [1,3,4],
      quantities: SharedEquipmentCounts(ipad: 2, laptop: 2),
      status: 'collected',
      custodyItems: [
        SharedEquipmentCustodyItem(deviceId:'PREVIOUS',type:'ipad',state:'returned',segment:1),
        SharedEquipmentCustodyItem(deviceId:'HELD',type:'ipad',state:'collected',segment:3),
        SharedEquipmentCustodyItem(deviceId:'RETURNED',type:'laptop',state:'returned',segment:3),
      ],
    );
    const ids = ['RETURNED','IPAD-AS-LAPTOP','LAPTOP-AS-IPAD','EXTRA-IPAD','EXTRA-LAPTOP','UNKNOWN'];
    const types = {
      'RETURNED':'laptop','IPAD-AS-LAPTOP':'laptop','LAPTOP-AS-IPAD':'ipad',
      'EXTRA-IPAD':'ipad','EXTRA-LAPTOP':'laptop',
    };
    List<String> picks(int? period, List<String> scanned, {Map<String,String> map=types}) =>
        selectSuggestedEquipmentIds(booking:booking,openPeriod:period,
          suggestedDeviceIds:ids,suggestedDeviceTypes:map,scannedDeviceIds:scanned);
    expect(remainingEquipmentPickupByType(booking, 4), {'ipad':1,'laptop':1});
    expect(picks(4, []), ['IPAD-AS-LAPTOP','LAPTOP-AS-IPAD']);
    expect(picks(4, ['IPAD-AS-LAPTOP','IPAD-AS-LAPTOP']), ['LAPTOP-AS-IPAD']);
    expect(picks(4, ['UNKNOWN']), isEmpty);
    expect(picks(4, [], map: const {}), isEmpty);
    expect(picks(2, []), isEmpty);
    expect(picks(null, []), isEmpty);
  });

  testWidgets('one suggestion control selects only booked inventory types', (tester) async {
    const booking = SharedEquipmentBooking(
      id: 'only-laptops', date: '2026-12-10', periods: [3],
      quantities: SharedEquipmentCounts(ipad:0,laptop:2), status:'reserved');
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: EquipmentCustodyDialog(
        booking:booking, openPeriod:3,
        suggestedDeviceIds:['TABLET','LAP-1','LAP-2'],
        suggestedDeviceTypes:{'TABLET':'ipad','LAP-1':'laptop','LAP-2':'laptop'},
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Use suggested'), findsOneWidget);
    expect(find.text('TABLET'), findsNothing);
    await tester.tap(find.text('Use suggested'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 2 scanned'), findsOneWidget);
  });

  test('reserve sends a stable operation ID and mixed period quantities', () async {
    final sent = <Map<String, dynamic>>[];
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (command) async {
        sent.add(command);
        return {'booking': booking, 'replayed': false};
      },
    );
    final result = await gateway.reserve(
      operationId: 'stable-retry-id',
      date: '2026-12-10',
      periods: [3, 4],
      classId: 'class-1',
      quantities: const SharedEquipmentCounts(ipad: 10, laptop: 2),
    );
    expect(result.id, 'booking-1');
    expect(sent.single, {
      'schoolKey': 'pilot-school',
      'action': 'reserve',
      'operationId': 'stable-retry-id',
      'date': '2026-12-10',
      'periods': [3, 4],
      'classId': 'class-1',
      'quantities': {'ipad': 10, 'laptop': 2},
    });
  });

  test('cancel requires a matching confirmed cancellation', () async {
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (_) async => {'booking': {...booking, 'status': 'cancelled'}},
    );
    await gateway.cancel(operationId: 'cancel-1', bookingId: 'booking-1');
    final badGateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (_) async => {'booking': booking},
    );
    await expectLater(
      badGateway.cancel(operationId: 'cancel-1', bookingId: 'booking-1'),
      throwsA(isA<SharedEquipmentFailure>()),
    );
  });

  test('uncertain transport never reports success', () async {
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (_) async => throw StateError('network lost'),
    );
    await expectLater(
      gateway.reserve(
        operationId: 'retry-this-same-id',
        date: '2026-12-10',
        periods: [3],
        classId: 'class-1',
        quantities: const SharedEquipmentCounts(ipad: 1, laptop: 0),
      ),
      throwsA(isA<SharedEquipmentFailure>()
          .having((e) => e.code, 'code', 'unconfirmed')),
    );
  });

  test('administrator inventory uses server snapshots and stable operation IDs', () async {
    final sent = <Map<String, dynamic>>[];
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (command) async {
        sent.add(command);
        return {
          'inventory': [{'id':'IPAD-01','type':'ipad','status':'ready','slot':'A01'}],
          'heldDeviceIds':['IPAD-01'], 'replayed': false,
        };
      },
    );
    final initial = await gateway.loadInventory();
    expect(initial.items.single.qrPayload, 'GF-EQ:IPAD-01');
    expect(initial.heldDeviceIds, {'IPAD-01'});
    final command = {'action':'adminRepair','deviceId':'IPAD-01','slot':'A01',
      'condition':'good','reason':'Synthetic verification'};
    await gateway.changeInventory(command,operationId:'same-retry-id');
    await gateway.changeInventory(command,operationId:'same-retry-id');
    expect(sent[0], {'schoolKey':'pilot-school','action':'adminInventory'});
    expect(sent[1], sent[2]);
    expect(sent[1]['operationId'], 'same-retry-id');
  });

  test('configured categories retain independent quantity and labels', () async {
    final sent = <Map<String,dynamic>>[];
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey:'pilot-school',request:(command) async {
        sent.add(command);
        if(command['action']=='reserve') return {'booking':{
          ...booking,'quantities':{'pencil_set':2}},'replayed':false};
        return {'date':'2026-12-10','bookingOpen':true,'bookings':[],
          'categories':[{'id':'ipad','label':'iPad'},{'id':'laptop','label':'Laptop'},
            {'id':'pencil_set','label':'Colouring pencils'}],
          'slots':[{'period':1,'remaining':{'ipad':1,'laptop':1,'pencil_set':3}}]};
      });
    final day=await gateway.loadDay(date:'2026-12-10');
    expect(day.categories.last.label,'Colouring pencils');
    expect(day.slots.single.remaining.forType('pencil_set'),3);
    final booked=await gateway.reserve(operationId:'supply-booking',date:'2026-12-10',
      periods:[1],classId:'class-1',quantities:const SharedEquipmentCounts(ipad:0,laptop:0,
        additional:{'pencil_set':2}));
    expect(booked.quantities.forType('pencil_set'),2);
    expect(sent.last['quantities'],{'ipad':0,'laptop':0,'pencil_set':2});
  });

  test('shared label selection and multi-page PDF use hardware-only data', () async {
    final inventory = SharedEquipmentInventory(
      items: [
        for (var i = 1; i <= 13; i++)
          SharedEquipmentInventoryItem(id:'PENCIL-$i',type:'pencil_set',
            status:'ready',slot:'P$i'),
        const SharedEquipmentInventoryItem(id:'IPAD-01',type:'ipad',
          status:'quarantined',slot:'A01'),
      ],
      heldDeviceIds: const {}, replayed:false,
      categories: const [...SharedEquipmentCategory.defaults,
        SharedEquipmentCategory(id:'pencil_set',label:'Colouring pencils')],
    );
    final selected = selectSharedEquipmentLabels(inventory, categoryId:'pencil_set');
    expect(selected.length,13);
    expect(selected.first.qrPayload,'GF-EQ:PENCIL-1');
    expect(selectSharedEquipmentLabels(inventory,itemId:'IPAD-01').single.id,'IPAD-01');
    expect(selectSharedEquipmentLabels(inventory).length,14);
    expect(() => selectSharedEquipmentLabels(inventory,itemId:'MISSING'),throwsA(isA<SharedEquipmentFailure>()));
    expect(() => selectSharedEquipmentLabels(inventory,categoryId:'unknown'),throwsA(isA<SharedEquipmentFailure>()));
    expect(() => selectSharedEquipmentLabels(inventory,itemId:'IPAD-01',categoryId:'ipad'),throwsA(isA<SharedEquipmentFailure>()));
    final bytes=await buildSharedEquipmentLabelPdf(selected);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length,greaterThan(1000));
    final single=await buildSharedEquipmentLabelPdf(selectSharedEquipmentLabels(inventory,itemId:'IPAD-01'));
    expect(String.fromCharCodes(single.take(5)), '%PDF-');
    final long=await buildSharedEquipmentLabelPdf([
      SharedEquipmentInventoryItem(id:List.filled(100,'W').join(),type:'pencil_set',status:'ready',slot:List.filled(100,'S').join()),
    ]);
    expect(String.fromCharCodes(long.take(5)), '%PDF-');
    await expectLater(buildSharedEquipmentLabelPdf([]),throwsA(isA<SharedEquipmentFailure>()));
  });

  test('administrator item history parses a bounded custody and event view', () async {
    final sent = <Map<String,dynamic>>[];
    final gateway = IsolatedEquipmentBookingAdapter(schoolKey:'pilot-school',request:(command) async {
      sent.add(command);
      return {
        'deviceId':'PENCIL-01','truncated':false,
        'currentCustody':{'teacherId':'teacher-a','classId':'class-a','date':'2026-12-10',
          'periods':[1],'collectedAt':'2026-12-10T08:10:00.000Z',
          'dueAt':'2026-12-10T08:50:00.000Z','overdue':false},
        'events':[{'action':'pickup','actorId':'teacher-a','actorRole':'teacher',
          'classId':'class-a','date':'2026-12-10','periods':[1],'at':'2026-12-10T08:10:00.000Z'}],
      };
    });
    final view=await gateway.loadItemHistory('PENCIL-01');
    expect(sent.single,{'schoolKey':'pilot-school','action':'adminItemHistory','deviceId':'PENCIL-01'});
    expect(view.currentCustody!.teacherId,'teacher-a');
    expect(view.currentCustody!.dueAt,DateTime.utc(2026,12,10,8,50));
    expect(view.events.single.action,'pickup');
    expect(view.truncated,isFalse);
    final wrong = IsolatedEquipmentBookingAdapter(schoolKey:'pilot-school',request:(_) async => {
      'deviceId':'OTHER','currentCustody':null,'events':[],'truncated':false,
    });
    await expectLater(wrong.loadItemHistory('PENCIL-01'),throwsA(isA<SharedEquipmentFailure>()));
  });

  test('day exposes only explicit server-linked lesson context', () async {
    final gateway = IsolatedEquipmentBookingAdapter(schoolKey:'pilot-school',request:(_) async => {
      'date':'2026-12-10','bookingOpen':true,'slots':[slot],'bookings':[],
      'lessons':[{'period':3,'classId':'actual-class','label':'Science B'}],
    });
    final day=await gateway.loadDay(date:'2026-12-10');
    expect(day.lessons.single.classId,'actual-class');
    expect(day.lessons.single.period,3);
    expect(day.lessons.single.label,'Science B');
    final duplicate=IsolatedEquipmentBookingAdapter(schoolKey:'pilot-school',request:(_) async => {
      'date':'2026-12-10','bookingOpen':true,'slots':[slot],'bookings':[],
      'lessons':[{'period':3,'classId':'a','label':'A'},{'period':3,'classId':'b','label':'B'}],
    });
    await expectLater(duplicate.loadDay(date:'2026-12-10'),throwsA(isA<SharedEquipmentFailure>()));
  });

  testWidgets('inventory search retains a complete query and clears results', (tester) async {
    final gateway=IsolatedEquipmentBookingAdapter(schoolKey:'pilot-school',request:(_)async=>{
      'inventory':[
        {'id':'IPAD-01','type':'ipad','status':'ready','slot':'A01'},
        {'id':'PENCIL-01','type':'pencil_set','status':'ready','slot':'P01'},
      ],
      'categories':[{'id':'ipad','label':'iPad'},{'id':'laptop','label':'Laptop'},
        {'id':'pencil_set','label':'Colouring pencils'}],
      'heldDeviceIds':[], 'replayed':false,
    });
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:SharedEquipmentAdminPanel(gateway:gateway,initialDate:'2026-12-10'),
    ))));
    await tester.pumpAndSettle();
    final search=find.byKey(const ValueKey('shared-inventory-search'));
    await tester.enterText(search,'PENCIL-01');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text,'PENCIL-01');
    expect(find.text('1 matching items'),findsOneWidget);
    expect(find.text('History · PENCIL-01'),findsOneWidget);
    expect(find.text('History · IPAD-01'),findsNothing);
    await tester.tap(find.byTooltip('Clear inventory search'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text,isEmpty);
    expect(find.text('History · IPAD-01'),findsOneWidget);
    expect(find.text('History · PENCIL-01'),findsOneWidget);
    await tester.ensureVisible(find.text('Filter by category'));
    await tester.tap(find.text('Filter by category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show Colouring pencils'));
    await tester.pumpAndSettle();
    expect(find.text('History · PENCIL-01'),findsOneWidget);
    expect(find.text('History · IPAD-01'),findsNothing);
    await tester.ensureVisible(find.text('Filter: Colouring pencils'));
    await tester.tap(find.text('Filter: Colouring pencils'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show all categories'));
    await tester.pumpAndSettle();
    expect(find.text('History · IPAD-01'),findsOneWidget);
    expect(find.text('History · PENCIL-01'),findsOneWidget);
  });

  test('administrator day projects bookings and outstanding custody without rosters', () async {
    final sent=<Map<String,dynamic>>[];
    final response=<String,dynamic>{
      'date':'2026-12-10','schoolToday':'2026-12-10','timeZone':'Asia/Taipei',
      'bookingOpen':true,
      'slots':[for(var p=1;p<=8;p++) {'period':p,'remaining':{'ipad':1,'laptop':0}}],
      'bookings':[{'id':'booking-a','teacherId':'teacher-a','classId':'class-a',
        'status':'collected','periods':[1],'quantities':{'ipad':1,'laptop':0}}],
      'outstanding':[{'deviceId':'IPAD-01','teacherId':'teacher-b','classId':'class-b',
        'date':'2026-12-09','dueAt':'2026-12-09T08:50:00.000Z','overdue':true}],
    };
    final gateway=IsolatedEquipmentBookingAdapter(schoolKey:'pilot-school',request:(command)async{
      sent.add(command);return response;
    });
    final view=await gateway.loadAdminDay('2026-12-10');
    expect(sent.single,{'schoolKey':'pilot-school','action':'adminDay','date':'2026-12-10'});
    expect(view.slots.length,8);
    expect(view.bookings.single.teacherId,'teacher-a');
    expect(view.bookings.single.booking.roster,isEmpty);
    expect(view.bookings.single.booking.custody,isEmpty);
    expect(view.outstanding.single.overdue,isTrue);
    expect(view.outstanding.single.date,'2026-12-09');
    final wrong=IsolatedEquipmentBookingAdapter(schoolKey:'pilot-school',request:(_)async=>{...response,'slots':[slot]});
    await expectLater(wrong.loadAdminDay('2026-12-10'),throwsA(isA<SharedEquipmentFailure>()));
  });

  test('malformed admin inventory fails closed', () async {
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey:'pilot-school', request: (_) async => {
        'inventory':[{'id':'IPAD-01','type':'ipad','status':'invalid_status'}],
        'heldDeviceIds':[], 'replayed':false,
      },
    );
    await expectLater(gateway.loadInventory(), throwsA(isA<SharedEquipmentFailure>()));
  });

  test('malformed server response fails closed', () async {
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (_) async => {
        'date': '2026-12-10',
        'bookingOpen': true,
        'slots': [{'period': 3, 'remaining': {'ipad': -1, 'laptop': 2}}],
        'bookings': [],
      },
    );
    await expectLater(
      gateway.loadDay(date: '2026-12-10'),
      throwsA(isA<SharedEquipmentFailure>()),
    );
  });

  testWidgets(
      'teacher equipment view renders cleanly at desktop and phone and keeps returns active when bookings close',
      (tester) async {
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (_) async => {
        'date': '2026-12-10',
        'bookingOpen': false,
        'categories': [
          {'id': 'ipad', 'label': 'iPad'},
          {'id': 'laptop', 'label': 'Laptop'},
        ],
        'lessons': [
          {'period': 1, 'classId': 'class-a', 'label': 'Science A · Science'},
        ],
        'slots': [
          for (var p = 1; p <= 8; p++)
            {'period': p, 'remaining': {'ipad': 5, 'laptop': 3}},
        ],
        'bookings': [
          {
            'id': 'booking-closed-day',
            'date': '2026-12-10',
            'periods': [1],
            'classId': 'class-a',
            'quantities': {'ipad': 2, 'laptop': 0},
            'status': 'collected',
            'roster': [
              {'id': 'stu-1', 'label': 'Alex'},
            ],
            'items': [
              {'deviceId': 'IPAD-01', 'state': 'collected', 'overdue': true},
            ],
          },
        ],
      },
    );

    for (final size in [const Size(1440, 900), const Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(size),
          theme: ThemeData.dark(),
          home: SharedEquipmentPilot(
            date: '2026-12-10',
            period: 1,
            authenticatedGateway: gateway,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bookings closed'), findsOneWidget);
      expect(find.text('IPAD-01 · collected · overdue'), findsOneWidget);
      final manage = find.ancestor(
        of: find.text('Manage devices'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(manage, findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(manage).enabled, isTrue);
      final reserve = find.ancestor(
        of: find.text('Reserve devices'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(reserve, findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(reserve).enabled, isFalse);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'administrator overview renders overdue custody and 8 periods cleanly at desktop and phone',
      (tester) async {
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (_) async => {
        'date': '2026-12-10',
        'schoolToday': '2026-12-10',
        'timeZone': 'Asia/Taipei',
        'bookingOpen': true,
        'categories': [
          {'id': 'ipad', 'label': 'iPad'},
          {'id': 'laptop', 'label': 'Laptop'},
        ],
        'slots': [
          for (var p = 1; p <= 8; p++)
            {'period': p, 'remaining': {'ipad': 4, 'laptop': 2}},
        ],
        'bookings': [
          {
            'id': 'booking-a',
            'teacherId': 'teacher-a',
            'classId': 'class-a',
            'status': 'reserved',
            'periods': [2],
            'quantities': {'ipad': 2, 'laptop': 0},
          },
        ],
        'outstanding': [
          {
            'deviceId': 'IPAD-01',
            'teacherId': 'teacher-b',
            'classId': 'class-b',
            'date': '2026-12-09',
            'dueAt': '2026-12-09T08:50:00.000Z',
            'overdue': true,
          },
        ],
      },
    );

    for (final size in [const Size(1280, 800), const Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(size),
          theme: ThemeData.dark(),
          home: SharedEquipmentAdminOverview(
            gateway: gateway,
            initialDate: '2026-12-10',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 overdue'), findsOneWidget);
      expect(find.text('IPAD-01 · Overdue'), findsOneWidget);
      expect(find.text('Period 8'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'return flow shows assigned slot reminder without slot input and confirms in one tap',
      (tester) async {
    Map<String, dynamic>? submitted;
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (body) async {
        if (body['action'] == 'day') {
          return {
            'date': '2026-12-10',
            'schoolToday': '2026-12-10',
            'timeZone': 'Asia/Taipei',
            'bookingOpen': true,
            'categories': [
              {'id': 'ipad', 'label': 'iPad'},
              {'id': 'laptop', 'label': 'Laptop'},
            ],
            'slots': [
              for (var p = 1; p <= 8; p++)
                {'period': p, 'remaining': {'ipad': 1, 'laptop': 1}},
            ],
            'bookings': [
              {
                'id': 'b-return-1',
                'date': '2026-12-10',
                'periods': [1],
                'classId': 'class-a',
                'quantities': {'ipad': 1, 'laptop': 0},
                'status': 'collected',
                'items': [
                  {
                    'deviceId': 'IPAD-01',
                    'type': 'ipad',
                    'state': 'assigned',
                    'studentId': 'stu-1',
                    'assignedSlot': 'A01',
                  },
                ],
              },
            ],
          };
        }
        if (body['action'] == 'adminItemHistory') {
          return {
            'deviceId': 'IPAD-01',
            'currentCustody': null,
            'events': [
              {
                'action': 'return',
                'actorRole': 'teacher',
                'actorId': 'teacher-a',
                'at': '2026-12-10T09:00:00.000Z',
                'classId': 'class-a',
                'date': '2026-12-10',
                'periods': [1],
                'condition': 'good',
                'placementVerified': false,
              },
            ],
            'truncated': false,
          };
        }
        return {};
      },
    );

    final day = await gateway.loadDay(date: '2026-12-10');
    final booking = day.ownBookings.single;
    expect(booking.custodyItems.single.assignedSlot, 'A01');

    final history = await gateway.loadItemHistory('IPAD-01');
    expect(history.events.single.placementVerified, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                submitted = await showDialog<Map<String, dynamic>>(
                  context: context,
                  builder: (_) => EquipmentCustodyDialog(booking: booking),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Return'));
    await tester.pumpAndSettle();
    expect(find.text('Charging slot'), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextField, 'Device code'),
      'GF-EQ:IPAD-01',
    );
    await tester.pumpAndSettle();

    expect(find.text('Please return iPad 01 to slot A01'), findsOneWidget);
    expect(find.text('Confirm return'), findsOneWidget);

    await tester.tap(find.text('Confirm return'));
    await tester.pumpAndSettle();

    expect(submitted, {
      'action': 'return',
      'deviceId': 'IPAD-01',
      'bookingId': 'b-return-1',
      'condition': 'good',
    });
    expect(submitted!.containsKey('slot'), isFalse);
  });

  testWidgets('SharedEquipmentPilot exposes workspace wallpaper when ambient background is active',
      (tester) async {
    final appearance = TeacherAppearanceController()..setBackground('aurora');
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (command) async => {
        'date': '2026-12-10',
        'bookingOpen': true,
        'slots': [slot],
        'bookings': [],
        'ownClasses': [
          {'classId': 'cls-1', 'label': '7A · Science'}
        ],
      },
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<TeacherAppearanceController>.value(
        value: appearance,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: SharedEquipmentPilot(
            date: '2026-12-10',
            period: 1,
            authenticatedGateway: gateway,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, Colors.transparent);
  });

  testWidgets('unmatched period with synced timetable allows choosing own active class and reserving',
      (tester) async {
    final reservedCommands = <Map<String, dynamic>>[];
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (command) async {
        if (command['action'] == 'reserve') {
          reservedCommands.add(Map<String, dynamic>.from(command));
          return {
            'replayed': false,
            'booking': {
              'id': 'bk-unmatched',
              'teacherId': 't1',
              'classId': command['classId'],
              'date': command['date'],
              'periods': command['periods'],
              'quantities': command['quantities'],
              'status': 'reserved',
            },
          };
        }
        return {
          'date': '2026-12-10',
          'bookingOpen': true,
          'slots': [
            {
              'period': 1,
              'remaining': {'ipad': 5, 'laptop': 2},
            },
            {
              'period': 2,
              'remaining': {'ipad': 1, 'laptop': 0},
            },
          ],
          'bookings': [],
          'lessons': [
            {'period': 1, 'classId': 'cls-1', 'label': '7A · Math'},
          ],
          'ownClasses': [
            {'classId': 'cls-1', 'label': '7A · Math'},
            {'classId': 'cls-2', 'label': '9B · Science'},
          ],
        };
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SharedEquipmentPilot(
          date: '2026-12-10',
          period: 2,
          authenticatedGateway: gateway,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('P2 · No class'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('9B · Science').last);
    await tester.pumpAndSettle();

    expect(find.text('P2 · 9B · Science'), findsOneWidget);
    final reserveBtn = find.text('Reserve devices');
    await tester.ensureVisible(reserveBtn);
    await tester.tap(reserveBtn);
    await tester.pumpAndSettle();

    expect(reservedCommands, hasLength(1));
    expect(reservedCommands.single['classId'], 'cls-2');
    expect(reservedCommands.single['periods'], [2]);
    expect(find.text('Booking reserved'), findsOneWidget);
  });

  testWidgets('expired default P1 is omitted when reserving P2', (tester) async {
    final reservedCommands = <Map<String, dynamic>>[];
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (command) async {
        if (command['action'] == 'reserve') {
          reservedCommands.add(Map<String, dynamic>.from(command));
          return {
            'replayed': false,
            'booking': {
              'id': 'bk-p2',
              'teacherId': 't1',
              'classId': command['classId'],
              'date': command['date'],
              'periods': command['periods'],
              'quantities': command['quantities'],
              'status': 'reserved',
            },
          };
        }
        return {
          'date': '2026-12-22',
          'schoolToday': '2026-12-22',
          'schoolMinute': 530,
          'bookingOpen': true,
          'slots': [
            {
              'period': 1,
              'startMinute': 480,
              'endMinute': 530,
              'remaining': {'ipad': 3, 'laptop': 0},
            },
            {
              'period': 2,
              'startMinute': 540,
              'endMinute': 590,
              'remaining': {'ipad': 3, 'laptop': 0},
            },
          ],
          'bookings': [],
          'lessons': [
            {'period': 1, 'classId': 'cls-1', 'label': '7A · Math'},
            {'period': 2, 'classId': 'cls-2', 'label': '9B · Science'},
          ],
        };
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SharedEquipmentPilot(
          date: '2026-12-22',
          period: 1,
          authenticatedGateway: gateway,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final p1 = find.widgetWithText(
      FilterChip,
      'P1 (08:00–08:50) · Ended · 3 iPad · 0 laptop',
    );
    expect(tester.widget<FilterChip>(p1).onSelected, isNull);
    expect(tester.widget<FilterChip>(p1).selected, isFalse);
    expect(find.textContaining('7A · Math'), findsNothing);
    final reserve = find.ancestor(
      of: find.text('Reserve devices'),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    expect(tester.widget<ButtonStyleButton>(reserve).enabled, isFalse);

    await tester.tap(
      find.widgetWithText(FilterChip, 'P2 (09:00–09:50) · 3 iPad · 0 laptop'),
    );
    await tester.pumpAndSettle();
    expect(find.text('P2 · 9B · Science'), findsOneWidget);
    expect(find.textContaining('7A · Math'), findsNothing);

    await tester.ensureVisible(reserve);
    await tester.tap(reserve);
    await tester.pumpAndSettle();
    expect(reservedCommands, hasLength(1));
    expect(reservedCommands.single['periods'], [2]);
    expect(reservedCommands.single['classId'], 'cls-2');
    expect(reservedCommands.single['periodClasses'], {'2': 'cls-2'});
  });

  testWidgets('teacher with no classes can book equipment by date, period, and quantity',
      (tester) async {
    final reservedCommands = <Map<String, dynamic>>[];
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (command) async {
        if (command['action'] == 'reserve') {
          reservedCommands.add(Map<String, dynamic>.from(command));
          return {
            'replayed': false,
            'booking': {
              'id': 'bk-noclass',
              'teacherId': 't-noclass',
              'date': command['date'],
              'periods': command['periods'],
              'quantities': command['quantities'],
              'status': 'reserved',
            },
          };
        }
        return {
          'date': '2026-12-14',
          'bookingOpen': true,
          'slots': [
            {'period': 1, 'remaining': {'ipad': 3, 'laptop': 0}},
          ],
          'bookings': [],
          'lessons': [],
          'ownClasses': [],
        };
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SharedEquipmentPilot(
          date: '2026-12-14',
          period: 1,
          authenticatedGateway: gateway,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('P1 · No class'), findsOneWidget);
    final reserveBtn = find.text('Reserve devices');
    await tester.ensureVisible(reserveBtn);
    await tester.tap(reserveBtn);
    await tester.pumpAndSettle();

    expect(reservedCommands, hasLength(1));
    expect(reservedCommands.single.containsKey('classId'), isFalse);
    expect(find.text('Booking reserved'), findsOneWidget);
  });

  testWidgets('teacher sees P5 and P6 different classes separately and reserves both in one action',
      (tester) async {
    final reservedCommands = <Map<String, dynamic>>[];
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (command) async {
        if (command['action'] == 'reserve') {
          reservedCommands.add(Map<String, dynamic>.from(command));
          return {
            'replayed': false,
            'booking': {
              'id': 'bk-p5p6',
              'teacherId': 't1',
              'periodClasses': command['periodClasses'],
              'date': command['date'],
              'periods': command['periods'],
              'quantities': command['quantities'],
              'status': 'reserved',
            },
          };
        }
        return {
          'date': '2026-12-14',
          'bookingOpen': true,
          'slots': [
            {'period': 5, 'remaining': {'ipad': 4, 'laptop': 0}},
            {'period': 6, 'remaining': {'ipad': 4, 'laptop': 0}},
          ],
          'bookings': [],
          'lessons': [
            {'period': 5, 'classId': 'cls-5', 'label': '7A · Math'},
            {'period': 6, 'classId': 'cls-6', 'label': '9B · Science'},
          ],
          'ownClasses': [],
        };
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SharedEquipmentPilot(
          date: '2026-12-14',
          period: 5,
          authenticatedGateway: gateway,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('P6 · 4 iPad · 0 laptop'));
    await tester.pumpAndSettle();

    expect(find.text('P5: 7A · Math'), findsOneWidget);
    expect(find.text('P6: 9B · Science'), findsOneWidget);

    final reserveBtn = find.text('Reserve devices');
    await tester.ensureVisible(reserveBtn);
    await tester.tap(reserveBtn);
    await tester.pumpAndSettle();

    expect(reservedCommands, hasLength(1));
    expect(reservedCommands.single['periods'], [5, 6]);
    expect(reservedCommands.single['periodClasses'], {'5': 'cls-5', '6': 'cls-6'});
    expect(find.text('Booking reserved'), findsOneWidget);
  });

  testWidgets('admin adds 48 iPads in one operation without slot and offers Print labels (48)',
      (tester) async {
    final addedCommands = <Map<String, dynamic>>[];
    final generatedItems = [
      for (var i = 1; i <= 48; i++)
        {
          'id': 'IPAD-${i.toString().padLeft(2, '0')}',
          'type': 'ipad',
          'status': 'ready',
        },
    ];
    var added = false;
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (command) async {
        if (command['action'] == 'adminAddBatch') {
          addedCommands.add(Map<String, dynamic>.from(command));
          added = true;
          return {
            'categories': [
              {'id': 'ipad', 'label': 'iPad'},
              {'id': 'laptop', 'label': 'Laptop'},
            ],
            'inventory': generatedItems,
            'heldDeviceIds': [],
            'addedIds': [for (final item in generatedItems) item['id']],
            'replayed': false,
          };
        }
        return {
          'categories': [
            {'id': 'ipad', 'label': 'iPad'},
            {'id': 'laptop', 'label': 'Laptop'},
          ],
          'inventory': added ? generatedItems : [],
          'heldDeviceIds': [],
          'replayed': false,
        };
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SharedEquipmentAdminPanel(
              gateway: gateway,
              initialDate: '2026-12-14',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add equipment'));
    await tester.pumpAndSettle();

    // No mandatory slot checkbox or reason field in routine additions.
    expect(find.text('I checked the condition and placed the item in this slot'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, 'Quantity'), '48');
    await tester.tap(find.text('Confirm inventory change'));
    await tester.pumpAndSettle();

    expect(addedCommands, hasLength(1));
    expect(addedCommands.single['quantity'], 48);
    expect(addedCommands.single['type'], 'ipad');
    expect(addedCommands.single.containsKey('slot'), isFalse);
    expect(find.text('Added 48 items to inventory.'), findsOneWidget);
    expect(find.text('Print labels (48)'), findsOneWidget);

    // Prove 48 unique QR labels generate a valid multi-page PDF without slots.
    final pdfBytes = await buildSharedEquipmentLabelPdf([
      for (final item in generatedItems)
        SharedEquipmentInventoryItem(
          id: item['id']!,
          type: item['type']!,
          status: item['status']!,
        ),
    ]);
    expect(pdfBytes.length, greaterThan(1000));
  });

  testWidgets('maps no-class sentinel to null while preserving legacy single-class bookings',
      (tester) async {
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (command) async {
        return {
          'date': '2026-12-14',
          'bookingOpen': true,
          'slots': [
            {'period': 1, 'remaining': {'ipad': 3}},
          ],
          'bookings': [
            {
              'id': 'bk-noclass-compat',
              'teacherId': 't1',
              'classId': 'no-class',
              'date': '2026-12-14',
              'periods': [1],
              'quantities': {'ipad': 1},
              'status': 'reserved',
            },
            {
              'id': 'bk-legacy-compat',
              'teacherId': 't1',
              'classId': 'cls-legacy',
              'date': '2026-12-14',
              'periods': [2],
              'quantities': {'ipad': 1},
              'status': 'reserved',
            },
          ],
          'lessons': [],
          'ownClasses': [
            {'classId': 'cls-legacy', 'label': '7A Science'},
          ],
        };
      },
    );

    final day = await gateway.loadDay(date: '2026-12-14');
    expect(day.ownBookings, hasLength(2));
    expect(day.ownBookings[0].classId, isNull);
    expect(day.ownBookings[1].classId, 'cls-legacy');

    await tester.pumpWidget(
      MaterialApp(
        home: SharedEquipmentPilot(
          date: '2026-12-14',
          period: 1,
          authenticatedGateway: gateway,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('No class'), findsWidgets);
  });

  testWidgets('shows period time ranges, highlights open period, and handles 10-device batch pickup with retry',
      (tester) async {
    final seenOperationIds = <String>[];
    var failOnce = true;
    final gateway = IsolatedEquipmentBookingAdapter(
      schoolKey: 'pilot-school',
      request: (command) async {
        if (command['action'] == 'pickup') {
          seenOperationIds.add(command['operationId'] as String);
          final ids = List<String>.from(command['deviceIds'] as List);
          if (failOnce) {
            failOnce = false;
            throw SharedEquipmentFailure(
                'conflict', 'Device ${ids[8]} is unavailable.');
          }
          return {
            'replayed': false,
            'booking': {
              'id': 'bk-10',
              'teacherId': 't1',
              'classId': 'no-class',
              'date': '2026-12-14',
              'periods': [5],
              'quantities': {'ipad': 10},
              'status': 'collected',
              'items': [
                for (final id in ids)
                  {'deviceId': id, 'type': 'ipad', 'state': 'collected'},
              ],
            },
          };
        }
        return {
          'date': '2026-12-14',
          'bookingOpen': true,
          'openPeriod': 5,
          'schoolMinute': 864,
          'schoolTimeZone': 'Asia/Taipei',
          'slots': [
            {
              'period': 5,
              'startMinute': 720,
              'endMinute': 900,
              'remaining': {'ipad': 12},
            },
            {
              'period': 6,
              'startMinute': 900,
              'endMinute': 1080,
              'remaining': {'ipad': 12},
            },
          ],
          'bookings': [
            {
              'id': 'bk-10',
              'teacherId': 't1',
              'classId': 'no-class',
              'date': '2026-12-14',
              'periods': [5],
              'quantities': {'ipad': 10},
              'status': 'reserved',
            },
          ],
          'lessons': [],
          'ownClasses': [],
        };
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SharedEquipmentPilot(
          date: '2026-12-14',
          period: 5,
          authenticatedGateway: gateway,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('P5 (12:00–15:00) · Now'), findsNWidgets(2));
    expect(find.textContaining('P6 (15:00–18:00)'), findsOneWidget);
    expect(find.textContaining('Teacher responsibility'), findsWidgets);
    expect(find.text('Copy booking reference'), findsOneWidget);

    // Verify batch pickup dialog preserves list on error and reuses operationId on retry.
    const booking = SharedEquipmentBooking(
      id: 'bk-10',
      date: '2026-12-14',
      periods: [5],
      quantities: SharedEquipmentCounts(ipad: 10, laptop: 0),
      status: 'reserved',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: EquipmentCustodyDialog(
              booking: booking,
              slots: const [
                SharedEquipmentSlot(
                  period: 5,
                  remaining: SharedEquipmentCounts(ipad: 12, laptop: 0),
                  bookingOpen: true,
                  startMinute: 720,
                  endMinute: 900,
                ),
              ],
              openPeriod: 5,
              onScanBatch: (target, initial) async => [
                for (var i = 1; i <= 10; i++) 'IPAD-${i.toString().padLeft(2, '0')}',
                'IPAD-01', // duplicate must be counted once
              ],
              onSubmit: (command, operationId) =>
                  gateway.changeCustody(command, operationId: operationId),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Scan labels'));
    await tester.pumpAndSettle();
    expect(find.text('10 of 10 scanned'), findsOneWidget);

    await tester.tap(find.text('Confirm pickup (10)'));
    await tester.pumpAndSettle();
    expect(find.text('Device IPAD-09 is unavailable.'), findsOneWidget);
    expect(find.text('10 of 10 scanned'), findsOneWidget);

    // Retry with same list -> same operationId reused.
    await tester.tap(find.text('Confirm pickup (10)'));
    await tester.pumpAndSettle();
    expect(seenOperationIds, hasLength(2));
    expect(seenOperationIds[0], seenOperationIds[1]);
  });
}
