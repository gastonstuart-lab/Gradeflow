import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/school_timetable_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/repositories/cover_request_repository.dart';
import 'package:gradeflow/screens/admin_workspace_screen.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/cover_request_service.dart';
import 'package:gradeflow/services/school_calendar_service.dart';
import 'package:gradeflow/services/school_timetable_parser.dart';
import 'package:gradeflow/services/school_timetable_service.dart';
import 'package:gradeflow/models/cover_request_models.dart';

Uint8List _buildFictionalMasterTimetableXlsx() {
  final excel = Excel.createExcel();
  // Remove default Sheet1 after creating teacher sheets
  void addTeacherSheet(
    String name,
    Map<String, Map<int, String>> slots, {
    String p8Time = '15:55 ~ 16:40',
  }) {
    final s = excel[name];
    s.appendRow([TextCellValue('Fall Semester, 2026'), TextCellValue(name)]);
    s.appendRow([
      TextCellValue('Period'),
      TextCellValue('Time'),
      TextCellValue('Monday'),
      TextCellValue('Tuesday'),
      TextCellValue('Wednesday'),
      TextCellValue('Thursday'),
      TextCellValue('Friday'),
    ]);
    final rows = [
      ('1.0', '08:00 ~ 08:50', 'P1'),
      ('2.0', '09:00 ~ 09:50', 'P2'),
      ('3.0', '10:00 ~ 10:50', 'P3'),
      ('4.0', '11:00 ~ 11:50', 'P4'),
      ('Lunch', '11:50 ~ 12:50', 'LUNCH'),
      ('5.0', '12:55 ~ 13:45', 'P5'),
      ('6.0', '13:55 ~ 14:45', 'P6'),
      ('7.0', '14:55 ~ 15:45', 'P7'),
      ('8.0', p8Time, 'P8'),
    ];
    for (final r in rows) {
      final map = slots[r.$3] ?? const <int, String>{};
      s.appendRow([
        TextCellValue(r.$1),
        TextCellValue(r.$2),
        for (var d = 0; d < 5; d++) TextCellValue(map[d] ?? ''),
      ]);
    }
  }

  // Tuesday = day 1 (2026-12-29 is Tuesday)
  addTeacherSheet(
    'Claire Lin',
    {
      'P1': {1: 'Science\nJ2A\nRoom 201'},
      'P7': {1: 'Science\nJ2B\nRoom 207'},
    },
    // Intentional reversed P8 time typo like real school spreadsheet!
    p8Time: '16:40 ~ 15:55',
  );
  addTeacherSheet('Sam Wu', {
    'P1': {1: 'Science\nJ1A\nRoom 104'},
    'P2': {1: 'Math\nJ1B\nRoom 105'},
    // Free P7 on Tuesday!
  });
  addTeacherSheet('Dana Park', {
    'P7': {1: 'Art\nJ3C\nArt Studio'},
  });

  excel.delete('Sheet1');
  return Uint8List.fromList(excel.encode()!);
}

void main() {
  const claireGrant = NoticeAccessGrant(
    uid: 'uid_claire',
    schoolKey: 'school-a',
    displayName: 'Claire Lin',
    role: NoticeStaffRole.teacher,
    audienceIds: ['school_all'],
    canPublishAudiences: [],
  );
  const graceGrant = NoticeAccessGrant(
    uid: 'uid_grace',
    schoolKey: 'school-a',
    displayName: 'Grace Office',
    role: NoticeStaffRole.admin,
    audienceIds: ['school_all', 'attendance-office'],
    canPublishAudiences: [],
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'Forgiving parser imports multi-sheet teacher timetable, repairs reversed P8 time with clear warning, and computes real free periods',
    () async {
      final bytes = _buildFictionalMasterTimetableXlsx();
      final parsed = SchoolTimetableParser.parseMasterXlsx(bytes);

      expect(parsed.semesterLabel, 'Fall Semester, 2026');
      expect(parsed.teachers, containsAll(['Claire Lin', 'Sam Wu', 'Dana Park']));
      expect(parsed.lessons.length, 5);
      // Reversed P8 time on Claire Lin tab produces a clear non-blocking warning
      expect(parsed.warnings, hasLength(1));
      expect(parsed.warnings.first.sheetName, 'Claire Lin');
      expect(parsed.warnings.first.period, 'P8');
      expect(parsed.warnings.first.message, contains('15:55–16:40'));

      final ttRepo = InMemorySchoolTimetableRepository(
        grants: {'uid_grace': graceGrant, 'uid_claire': claireGrant},
      );
      final ttGrace = SchoolTimetableService(
        repository: ttRepo,
        useCloudBackend: true,
      );
      final ttClaire = SchoolTimetableService(
        repository: ttRepo,
        useCloudBackend: true,
      );

      await ttGrace.bindForUid('uid_grace');
      await ttClaire.bindForUid('uid_claire');

      final published = await ttGrace.parseAndPublishXlsx(
        bytes: bytes,
        fileName: 'fictional_schedule.xlsx',
      );
      expect(published, isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Teacher receives published timetable immediately
      expect(ttClaire.hasPublishedTimetable, isTrue);

      // Sam Wu is free P7 on Tuesday (2026-12-29) and teaches Science -> recommendedFreeSubject
      final samAvail = ttClaire.evaluateCandidate(
        staffDisplayName: 'Sam Wu',
        dateIso: '2026-12-29',
        period: 'P7',
        subjectHint: 'J2B Science',
        hasCoverConflict: false,
      );
      expect(samAvail.kind, CoverAvailabilityKind.recommendedFreeSubject);
      expect(samAvail.dailyLoad, 2);

      // Dana Park is teaching Art in P7 -> teaching (blocked)
      final danaAvail = ttClaire.evaluateCandidate(
        staffDisplayName: 'Dana Park',
        dateIso: '2026-12-29',
        period: 'P7',
        subjectHint: 'J2B Science',
        hasCoverConflict: false,
      );
      expect(danaAvail.kind, CoverAvailabilityKind.teaching);
      expect(danaAvail.isSelectable, isFalse);

      // Unknown teacher -> timetableUnlinked (never falsely claims free)
      final unknownAvail = ttClaire.evaluateCandidate(
        staffDisplayName: 'Grace Office',
        dateIso: '2026-12-29',
        period: 'P7',
        subjectHint: 'J2B Science',
        hasCoverConflict: false,
      );
      expect(unknownAvail.kind, CoverAvailabilityKind.timetableUnlinked);

      ttGrace.dispose();
      ttClaire.dispose();
      ttRepo.dispose();
    },
  );

  testWidgets(
    'Academic Affairs renders live P1..P8 School Timetable grid, import warning, and Recommended/Teaching badges',
    (tester) async {
      final grants = {'uid_grace': graceGrant, 'uid_claire': claireGrant};
      final attRepo = InMemoryAttendanceFollowUpRepository(grants: grants);
      final coverRepo = InMemoryCoverRequestRepository(
        grants: grants,
        staffBySchool: {
          'school-a': const [
            StaffDirectoryCandidate(
              uid: 'uid_sam',
              displayName: 'Sam Wu',
              role: 'teacher',
              department: 'Science',
            ),
            StaffDirectoryCandidate(
              uid: 'uid_dana',
              displayName: 'Dana Park',
              role: 'teacher',
              department: 'Art',
            ),
          ],
        },
      );
      final ttRepo = InMemorySchoolTimetableRepository(grants: grants);

      final attGrace = AttendanceFollowUpService(
        repository: attRepo,
        useCloudBackend: true,
      );
      final coverClaire = CoverRequestService(
        repository: coverRepo,
        useCloudBackend: true,
      );
      final coverGrace = CoverRequestService(
        repository: coverRepo,
        useCloudBackend: true,
      );
      final ttGrace = SchoolTimetableService(
        repository: ttRepo,
        useCloudBackend: true,
      );
      final osCtrl = GradeFlowOSController();

      await tester.runAsync(() async {
        await attGrace.bindForUid('uid_grace');
        await coverClaire.bindForUid('uid_claire');
        await coverGrace.bindForUid('uid_grace');
        await ttGrace.bindForUid('uid_grace');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await ttGrace.parseAndPublishXlsx(
          bytes: _buildFictionalMasterTimetableXlsx(),
          fileName: 'fictional_schedule.xlsx',
        );
        await coverClaire.submitCoverRequest(
          classId: 'j2b-sci',
          className: 'J2B Science',
          dateIso: '2026-12-29',
          period: 'P7',
          roomLabel: 'Room 207',
          reason: 'Sudden illness',
          handoverSummary: 'Review sheet on desk.',
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AttendanceFollowUpService>.value(
              value: attGrace,
            ),
            ChangeNotifierProvider<CoverRequestService>.value(
              value: coverGrace,
            ),
            ChangeNotifierProvider<SchoolTimetableService>.value(
              value: ttGrace,
            ),
            ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
          ],
          child: MaterialApp(
            home: AdminWorkspaceScreen(
              initialTab: 'academic',
              nowOverride: DateTime(2026, 12, 29, 14, 15),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Published timetable grid + import warning + Recommended vs Teaching badges
      expect(
        find.textContaining('Fall Semester, 2026'),
        findsAtLeastNWidgets(1),
      );
      expect(find.textContaining('Import check (1)'), findsOneWidget);
      expect(find.text('Recommended'), findsOneWidget);
      expect(find.textContaining('Teaching'), findsOneWidget);

      attGrace.dispose();
      coverClaire.dispose();
      coverGrace.dispose();
      ttGrace.dispose();
      osCtrl.dispose();
      attRepo.dispose();
      coverRepo.dispose();
      ttRepo.dispose();
    },
  );

  testWidgets(
    'Admin publishes semester calendar .xlsx and My Workspace renders live School calendar layer',
    (tester) async {
      final excel = Excel.createExcel();
      final sheet = excel['2026'];
      sheet.appendRow([
        TextCellValue('Month'),
        TextCellValue('Week'),
        TextCellValue('Sun.'),
        TextCellValue('Mon.'),
        TextCellValue('Tue.'),
        TextCellValue('Wed.'),
        TextCellValue('Thu.'),
        TextCellValue('Fri.'),
        TextCellValue('Sat.'),
        TextCellValue('Date: Event'),
      ]);
      sheet.appendRow([
        TextCellValue('Dec'),
        TextCellValue('18'),
        TextCellValue('27'),
        TextCellValue('28'),
        TextCellValue('29'),
        TextCellValue('30'),
        TextCellValue('31'),
        TextCellValue('1/1'),
        TextCellValue('1/2'),
        TextCellValue('29: Semester Science Exhibition\n30: Grade Submission Deadline'),
      ]);
      excel.delete('Sheet1');
      final calBytes = Uint8List.fromList(excel.encode()!);

      final grants = {'uid_grace': graceGrant, 'uid_claire': claireGrant};
      final attRepo = InMemoryAttendanceFollowUpRepository(grants: grants);
      final calRepo = InMemorySchoolCalendarRepository(grants: grants);
      final attGrace = AttendanceFollowUpService(
        repository: attRepo,
        useCloudBackend: true,
      );
      final calGrace = SchoolCalendarService(
        repository: calRepo,
        useCloudBackend: true,
      );
      final osCtrl = GradeFlowOSController();

      await tester.runAsync(() async {
        await attGrace.bindForUid('uid_grace');
        await calGrace.bindForUid('uid_grace');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final published = await calGrace.parseAndPublishXlsx(
          bytes: calBytes,
          fileName: '2026-F Calendar.xlsx',
        );
        expect(published, isNotNull);
        expect(published!.events.length, 2);
      });

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AttendanceFollowUpService>.value(
              value: attGrace,
            ),
            ChangeNotifierProvider<SchoolCalendarService>.value(
              value: calGrace,
            ),
            ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
          ],
          child: MaterialApp(
            home: AdminWorkspaceScreen(
              initialTab: 'workspace',
              nowOverride: DateTime(2026, 12, 29, 14, 15),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Semester Science Exhibition'), findsOneWidget);
      expect(find.text('Shared school calendar'), findsOneWidget);

      attGrace.dispose();
      calGrace.dispose();
      osCtrl.dispose();
      attRepo.dispose();
      calRepo.dispose();
    },
  );
}
