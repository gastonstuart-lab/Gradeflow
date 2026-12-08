import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/communication/unified_messages_workspace.dart';
import 'package:gradeflow/components/cover_handover_dialog.dart';
import 'package:gradeflow/components/planner/planner_teaching_workspace.dart';
import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/cover_handover.dart';
import 'package:gradeflow/models/seating_layout.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/os/surfaces/class_directory_surface.dart';
import 'package:gradeflow/os/surfaces/classroom_surface.dart';
import 'package:gradeflow/repositories/repository_factory.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/communication_service.dart';
import 'package:gradeflow/services/cover_handover_service.dart';
import 'package:gradeflow/services/direct_message_service.dart';
import 'package:gradeflow/services/export_service.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:gradeflow/services/seating_service.dart';
import 'package:gradeflow/services/staff_space_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RepositoryFactory.useLocal();
  });

  Class sampleClass() {
    final now = DateTime(2026, 12, 7);
    return Class(
      classId: 'cls-j2-sci',
      className: 'J2 Science',
      subject: 'Science',
      schoolYear: '2026',
      term: 'Fall',
      teacherId: 'teacher-1',
      createdAt: now,
      updatedAt: now,
    );
  }

  List<Student> sampleStudents(String classId) {
    final now = DateTime(2026, 12, 7);
    return [
      Student(
        studentId: 'stu-1',
        chineseName: '陳小明',
        englishFirstName: 'Alex',
        englishLastName: 'Chen',
        seatNo: '1',
        classId: classId,
        createdAt: now,
        updatedAt: now,
      ),
      Student(
        studentId: 'stu-2',
        chineseName: '林小華',
        englishFirstName: 'Mia',
        englishLastName: 'Lin',
        seatNo: '2',
        classId: classId,
        createdAt: now,
        updatedAt: now,
      ),
    ];
  }

  List<TimeSlotClass> doubleLesson() => [
        TimeSlotClass(
          title: 'J2 Science',
          dayOfWeek: 0,
          startMinutes: 550,
          endMinutes: 600,
          classId: 'cls-j2-sci',
          room: 'Lab 2',
        ),
        TimeSlotClass(
          title: 'J2 Science',
          dayOfWeek: 0,
          startMinutes: 605,
          endMinutes: 655,
          classId: 'cls-j2-sci',
          room: 'Lab 2',
        ),
      ];

  testWidgets('Planner weekly timetable opens in compact view by default',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PlannerTeachingWorkspace(
              lessons: doubleLesson(),
              classes: [sampleClass()],
              date: DateTime(2026, 12, 7),
              todayView: false,
              onSelectDate: (_) {},
              onUpload: () {},
              onManage: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final compactChip = tester.widget<FilterChip>(
      find.widgetWithText(FilterChip, 'Compact'),
    );
    expect(compactChip.selected, isTrue);

    await tester.tap(find.text('Compact'));
    await tester.pumpAndSettle();

    final expandedChip = tester.widget<FilterChip>(
      find.widgetWithText(FilterChip, 'Compact'),
    );
    expect(expandedChip.selected, isFalse);
  });

  testWidgets(
      'Double lesson cover supports one half or both halves, outstanding vs agreed, reload, feedback, and leaves recurring timetable intact',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final classItem = sampleClass();
    final block = doubleLesson();
    final students = sampleStudents(classItem.classId);
    const timetableService = HomeWeeklyTimetableService();
    await timetableService.saveVersions(
      'teacher-1',
      [
        {
          'id': 'tt-1',
          'name': 'Fall Week',
          'uploadedAt': '2026-12-01T08:00:00.000',
          'grid': [
            ['Time', 'Monday'],
            ['09:10–10:00', 'J2 Science'],
            ['10:05–10:55', 'J2 Science'],
          ],
          'lessons': block.map(HomeWeeklyTimetableService.lessonToJson).toList(),
        }
      ],
      'tt-1',
    );
    const coverService = CoverHandoverService();
    final monday = DateTime(2026, 12, 7);
    final slotKey = CoverHandoverService.lessonSlotKeyForBlock(block);
    final key = coverHandoverKey(
      classId: classItem.classId,
      dateIso: coverDateIso(monday),
      lessonSlotKey: slotKey,
    );
    Map<String, CoverHandover> handovers = const {};

    Future<void> openWorkspace({required Map<String, CoverHandover> current}) {
      handovers = current;
      return tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: SingleChildScrollView(
                child: PlannerTeachingWorkspace(
                  lessons: block,
                  classes: [classItem],
                  date: monday,
                  todayView: false,
                  coverHandovers: handovers,
                  onOpenCover: (lessonDate, chosenBlock) async {
                    final existing = CoverHandoverService.findForBlock(
                      handovers,
                      classId: classItem.classId,
                      date: lessonDate,
                      block: chosenBlock,
                    );
                    final chosenSlotKey =
                        existing?.lessonSlotKey.trim().isNotEmpty == true
                            ? existing!.lessonSlotKey
                            : CoverHandoverService.lessonSlotKeyForBlock(
                                chosenBlock,
                              );
                    final res = await showCoverHandoverDialog(
                      context,
                      classItem: classItem,
                      lessonDate: lessonDate,
                      lessonBlock: chosenBlock,
                      students: students,
                      layout: null,
                      existing: existing,
                    );
                    if (res == null) return;
                    if (res.removed) {
                      final next = await coverService.deleteHandover(
                        userId: 'teacher-1',
                        classId: classItem.classId,
                        dateIso: coverDateIso(lessonDate),
                        lessonSlotKey: chosenSlotKey,
                      );
                      setState(() => handovers = next);
                    } else if (res.handover != null) {
                      final next = await coverService.saveHandover(
                        userId: 'teacher-1',
                        handover: res.handover!,
                      );
                      setState(() => handovers = next);
                    }
                  },
                  onSelectDate: (_) {},
                  onUpload: () {},
                  onManage: () {},
                ),
              ),
            ),
          ),
        ),
      );
    }

    await openWorkspace(current: const {});
    await tester.pumpAndSettle();

    // Open double lesson drawer -> Get cover, deselect 2nd half -> save Outstanding
    await tester.tap(find.byKey(const ValueKey('planner-lesson-0-550')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planner-get-cover-btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('cover-period-chip-605-655')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('cover-topic-field')),
      'Photosynthesis lab prep',
    );
    await tester.enterText(
      find.byKey(const ValueKey('cover-plan-field')),
      'Complete slide deck pages 1-4.',
    );
    await tester.tap(find.byKey(const ValueKey('cover-save-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Cover needed (1/2)'), findsOneWidget);

    // Reload from persisted local store and reopen to confirm Agreed + both halves + feedback
    final reloaded = await coverService.loadForUser('teacher-1');
    expect(reloaded[key]?.selectedPeriods, hasLength(1));
    expect(reloaded[key]?.status, CoverStatus.outstanding);

    await tester.pumpWidget(const SizedBox.shrink());
    await openWorkspace(current: reloaded);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('planner-lesson-0-550')));
    await tester.pumpAndSettle();
    expect(find.text('Topic: Photosynthesis lab prep'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('planner-get-cover-btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Select both halves'));
    await tester.tap(find.byKey(const ValueKey('cover-status-agreed')));
    await tester.enterText(
      find.byKey(const ValueKey('cover-teacher-field')),
      'Ms. Hsu',
    );
    await tester.enterText(
      find.byKey(const ValueKey('cover-feedback-field')),
      'Finished worksheets A and B.',
    );
    await tester.tap(find.byKey(const ValueKey('cover-save-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Cover agreed'), findsOneWidget);
    final updated = await coverService.loadForClassDate(
      userId: 'teacher-1',
      classId: classItem.classId,
      date: monday,
    );
    expect(updated?.selectedPeriods, hasLength(2));
    expect(updated?.status, CoverStatus.agreed);
    expect(updated?.coverTeacher, 'Ms. Hsu');
    expect(updated?.feedback, 'Finished worksheets A and B.');

    // Recurring timetable remains completely untouched
    final persistedTimetable = await timetableService.loadSelected('teacher-1');
    expect(persistedTimetable, isNotNull);
    expect(persistedTimetable!.classes, hasLength(2));
    expect(persistedTimetable.classes.first.startMinutes, 550);
    expect(persistedTimetable.classes.last.endMinutes, 655);
  });

  test(
      'ExportService generates both editable A4 handover PDF and Classroom packet PDF',
      () async {
    final classItem = sampleClass();
    final students = sampleStudents(classItem.classId);
    final layout = SeatingLayout(
      layoutId: 'layout-1',
      classId: classItem.classId,
      name: 'Lab 2',
      canvasWidth: 900,
      canvasHeight: 600,
      tables: [
        SeatingTable(
          tableId: 't-1',
          label: 'Table 1',
          type: SeatingTableType.singleDesk,
          x: 200,
          y: 180,
          seatCount: 1,
          width: 120,
          height: 80,
        ),
      ],
      seats: [
        SeatingSeat(
          seatId: 's-1',
          tableId: 't-1',
          studentId: 'stu-1',
          x: 200,
          y: 180,
          statusColor: SeatStatusColor.none,
        ),
      ],
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 1),
    );

    final exportService = ExportService();
    final handoverBytes =
        await exportService.generateEditableSubstituteHandoverPdf(
      classItem: classItem,
      students: students,
      layout: layout,
      coverTeacher: 'Ms. Hsu',
      lessonDate: 'Mon, Dec 7, 2026',
      periods: '1st half • 09:10–10:00',
      topic: 'Photosynthesis lab',
      lessonPlan: 'Review warm-up and lab stations.',
      materials: 'Green worksheets on front desk.',
      feedback: 'Completed Part 1 cleanly.',
      statusLabel: 'Agreed',
    );
    expect(handoverBytes, isNotEmpty);
    expect(String.fromCharCodes(handoverBytes.take(4)), '%PDF');

    final noLayoutHandoverBytes =
        await exportService.generateEditableSubstituteHandoverPdf(
      classItem: classItem,
      students: students,
      layout: null,
      coverTeacher: '',
      lessonDate: 'Mon, Dec 7, 2026',
      periods: 'Classroom session',
      topic: 'Reading review',
      lessonPlan: 'Quiet study',
      materials: 'Workbook p. 12',
    );
    expect(String.fromCharCodes(noLayoutHandoverBytes.take(4)), '%PDF');

    final packetBytes = await exportService.generateSubstitutePacketPdf(
      classItem: classItem,
      students: students,
      layout: layout,
    );
    expect(String.fromCharCodes(packetBytes.take(4)), '%PDF');
  });

  testWidgets('Classroom surface exposes cover handover action and dialog',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final classService = ClassService();
    final studentService = StudentService();
    final seatingService = SeatingService();
    await classService.addClass(sampleClass());
    for (final s in sampleStudents('cls-j2-sci')) {
      await studentService.addStudent(s);
    }
    await seatingService.loadRoomSetups();
    await seatingService.loadLayouts('cls-j2-sci', studentCount: 2);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>(create: (_) => AuthService()),
          ChangeNotifierProvider<ClassService>.value(value: classService),
          ChangeNotifierProvider<StudentService>.value(value: studentService),
          ChangeNotifierProvider<SeatingService>.value(value: seatingService),
        ],
        child: const MaterialApp(
          home: ClassroomSurface(
            classId: 'cls-j2-sci',
            plannerV2: true,
            cleanCanvas: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final coverButton = find.byKey(const ValueKey('classroom-cover-handover-btn'));
    expect(coverButton, findsOneWidget);
    await tester.tap(coverButton);
    await tester.pumpAndSettle();

    expect(find.text('Arrange cover & handover'), findsOneWidget);
    expect(find.byKey(const ValueKey('cover-preview-handover-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('cover-packet-btn')), findsOneWidget);
  });

  testWidgets(
      'Desktop Classes empty state offers Create or import CTA and unprovisioned Communication explains missing access',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var imported = false;
    await tester.pumpWidget(
      MaterialApp(
        home: ClassDirectoryDashboard(
          classes: const [],
          loading: false,
          onHome: () {},
          onRefresh: () {},
          onImport: () => imported = true,
          onClassroom: (_) {},
          onGradebook: (_) {},
          onStudents: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('classes-empty-create-btn')));
    expect(imported, isTrue);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DirectMessageService>(
            create: (_) => DirectMessageService(),
          ),
          ChangeNotifierProvider<StaffSpaceService>(
            create: (_) => StaffSpaceService(),
          ),
          ChangeNotifierProvider<CommunicationService>(
            create: (_) => CommunicationService(),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: UnifiedMessagesWorkspace()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Access unavailable'), findsOneWidget);
    expect(
      find.textContaining('Classes, Planner, Classroom, and Gradebook'),
      findsOneWidget,
    );
  });

  testWidgets(
      'Same-day same-class cover handovers save and reopen independently across morning single and afternoon half-double lessons',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final classItem = sampleClass();
    final students = sampleStudents(classItem.classId);
    final morningSingle = [
      TimeSlotClass(
        title: 'J2 Science',
        dayOfWeek: 0,
        startMinutes: 495,
        endMinutes: 540,
        classId: 'cls-j2-sci',
        room: 'Lab 2',
      ),
    ];
    final afternoonDouble = [
      TimeSlotClass(
        title: 'J2 Science',
        dayOfWeek: 0,
        startMinutes: 790,
        endMinutes: 840,
        classId: 'cls-j2-sci',
        room: 'Lab 2',
      ),
      TimeSlotClass(
        title: 'J2 Science',
        dayOfWeek: 0,
        startMinutes: 845,
        endMinutes: 895,
        classId: 'cls-j2-sci',
        room: 'Lab 2',
      ),
    ];
    final allLessons = [...morningSingle, ...afternoonDouble];

    const timetableService = HomeWeeklyTimetableService();
    await timetableService.saveVersions(
      'teacher-1',
      [
        {
          'id': 'tt-same-day',
          'name': 'Fall Same Day',
          'uploadedAt': '2026-12-01T08:00:00.000',
          'grid': [
            ['Time', 'Monday'],
            ['08:15–09:00', 'J2 Science'],
            ['13:10–14:00', 'J2 Science'],
            ['14:05–14:55', 'J2 Science'],
          ],
          'lessons':
              allLessons.map(HomeWeeklyTimetableService.lessonToJson).toList(),
        }
      ],
      'tt-same-day',
    );

    const coverService = CoverHandoverService();
    final monday = DateTime(2026, 12, 7);
    Map<String, CoverHandover> handovers = const {};

    Future<void> openWorkspace(Map<String, CoverHandover> current) {
      handovers = current;
      return tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: SingleChildScrollView(
                child: PlannerTeachingWorkspace(
                  lessons: allLessons,
                  classes: [classItem],
                  date: monday,
                  todayView: false,
                  coverHandovers: handovers,
                  onOpenCover: (lessonDate, chosenBlock) async {
                    final existing = CoverHandoverService.findForBlock(
                      handovers,
                      classId: classItem.classId,
                      date: lessonDate,
                      block: chosenBlock,
                    );
                    final chosenSlotKey =
                        existing?.lessonSlotKey.trim().isNotEmpty == true
                            ? existing!.lessonSlotKey
                            : CoverHandoverService.lessonSlotKeyForBlock(
                                chosenBlock,
                              );
                    final res = await showCoverHandoverDialog(
                      context,
                      classItem: classItem,
                      lessonDate: lessonDate,
                      lessonBlock: chosenBlock,
                      students: students,
                      layout: null,
                      existing: existing,
                    );
                    if (res == null) return;
                    if (res.removed) {
                      final next = await coverService.deleteHandover(
                        userId: 'teacher-1',
                        classId: classItem.classId,
                        dateIso: coverDateIso(lessonDate),
                        lessonSlotKey: chosenSlotKey,
                      );
                      setState(() => handovers = next);
                    } else if (res.handover != null) {
                      final next = await coverService.saveHandover(
                        userId: 'teacher-1',
                        handover: res.handover!,
                      );
                      setState(() => handovers = next);
                    }
                  },
                  onSelectDate: (_) {},
                  onUpload: () {},
                  onManage: () {},
                ),
              ),
            ),
          ),
        ),
      );
    }

    await openWorkspace(const {});
    await tester.pumpAndSettle();

    // 1. Save Agreed cover on morning single lesson (08:15–09:00)
    await tester.tap(find.byKey(const ValueKey('planner-lesson-0-495')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planner-get-cover-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cover-status-agreed')));
    await tester.enterText(
      find.byKey(const ValueKey('cover-teacher-field')),
      'Ms. Lin',
    );
    await tester.enterText(
      find.byKey(const ValueKey('cover-topic-field')),
      'Morning cell lab',
    );
    await tester.tap(find.byKey(const ValueKey('cover-save-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Cover agreed'), findsOneWidget);

    // 2. Save Outstanding cover for ONLY 1st half of afternoon double lesson (13:10–14:55)
    await tester.tap(find.byKey(const ValueKey('planner-lesson-0-790')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planner-get-cover-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cover-period-chip-845-895')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('cover-topic-field')),
      'Afternoon lab demo',
    );
    await tester.tap(find.byKey(const ValueKey('cover-save-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Cover needed (1/2)'), findsOneWidget);
    expect(find.text('Cover agreed'), findsOneWidget);

    // 3. Reload persisted map and verify both reopen independently
    final reloaded = await coverService.loadForUser('teacher-1');
    expect(reloaded.length, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    await openWorkspace(reloaded);
    await tester.pumpAndSettle();

    expect(find.text('Cover agreed'), findsOneWidget);
    expect(find.text('Cover needed (1/2)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('planner-lesson-0-495')));
    await tester.pumpAndSettle();
    expect(find.text('Topic: Morning cell lab'), findsOneWidget);
    await tester.tap(find.byTooltip('Close lesson details'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('planner-lesson-0-790')));
    await tester.pumpAndSettle();
    expect(find.text('Topic: Afternoon lab demo'), findsOneWidget);
    expect(find.text('1st half • 13:10–14:00'), findsOneWidget);

    // 4. Recurring timetable untouched
    final persistedTimetable = await timetableService.loadSelected('teacher-1');
    expect(persistedTimetable!.classes, hasLength(3));
    expect(persistedTimetable.classes[0].startMinutes, 495);
    expect(persistedTimetable.classes[1].startMinutes, 790);
    expect(persistedTimetable.classes[2].endMinutes, 895);
  });
}
