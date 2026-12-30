import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/components/admin/cover_handover_workspace.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/repositories/cover_request_repository.dart';
import 'package:gradeflow/screens/admin_workspace_screen.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/cover_request_service.dart';

void main() {
  const claireGrant = NoticeAccessGrant(
    uid: 'uid_claire',
    schoolKey: 'school-a',
    displayName: 'Claire Lin',
    role: NoticeStaffRole.teacher,
    audienceIds: ['school_all', 'science-dept'],
    canPublishAudiences: [],
  );
  const graceOfficeGrant = NoticeAccessGrant(
    uid: 'uid_grace',
    schoolKey: 'school-a',
    displayName: 'Grace Office',
    role: NoticeStaffRole.teacher,
    audienceIds: ['school_all', 'attendance-office'],
    canPublishAudiences: [],
  );
  const samTeacherBGrant = NoticeAccessGrant(
    uid: 'uid_sam',
    schoolKey: 'school-a',
    displayName: 'Sam Wu',
    role: NoticeStaffRole.teacher,
    audienceIds: ['school_all', 'math-dept'],
    canPublishAudiences: [],
  );
  const unrelatedTeacherGrant = NoticeAccessGrant(
    uid: 'uid_other',
    schoolKey: 'school-a',
    displayName: 'Dana Park',
    role: NoticeStaffRole.teacher,
    audienceIds: ['school_all', 'art-dept'],
    canPublishAudiences: [],
  );
  const kaiOtherSchoolGrant = NoticeAccessGrant(
    uid: 'uid_kai',
    schoolKey: 'school-b',
    displayName: 'Kai Sato',
    role: NoticeStaffRole.admin,
    audienceIds: ['school_all', 'attendance-office'],
    canPublishAudiences: [],
  );

  const staffList = [
    StaffDirectoryCandidate(
      uid: 'uid_claire',
      displayName: 'Claire Lin',
      role: 'teacher',
      department: 'Science',
    ),
    StaffDirectoryCandidate(
      uid: 'uid_sam',
      displayName: 'Sam Wu',
      role: 'teacher',
      department: 'Mathematics',
    ),
    StaffDirectoryCandidate(
      uid: 'uid_other',
      displayName: 'Dana Park',
      role: 'teacher',
      department: 'Art',
    ),
  ];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Shared Cover Request Workflow — Teacher Default + Office Fallback', () {
    test(
      '1. Shared record lifecycle: teacher request -> office assignment -> reload -> colleague confirm -> double-booking blocked -> cross-teacher/school isolated',
      () async {
        final repo = InMemoryCoverRequestRepository(
          grants: {
            'uid_claire': claireGrant,
            'uid_grace': graceOfficeGrant,
            'uid_sam': samTeacherBGrant,
            'uid_other': unrelatedTeacherGrant,
            'uid_kai': kaiOtherSchoolGrant,
          },
          staffBySchool: {'school-a': staffList},
        );
        final claireSvc =
            CoverRequestService(repository: repo, useCloudBackend: true);
        final graceSvc =
            CoverRequestService(repository: repo, useCloudBackend: true);
        final samSvc =
            CoverRequestService(repository: repo, useCloudBackend: true);
        final otherSvc =
            CoverRequestService(repository: repo, useCloudBackend: true);
        final kaiSvc =
            CoverRequestService(repository: repo, useCloudBackend: true);

        await claireSvc.bindForUid('uid_claire');
        await graceSvc.bindForUid('uid_grace');
        await samSvc.bindForUid('uid_sam');
        await otherSvc.bindForUid('uid_other');
        await kaiSvc.bindForUid('uid_kai');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Teacher A submits unassigned cover request for Academic Affairs fallback
        final req = await claireSvc.submitCoverRequest(
          classId: 'j2b-sci',
          className: 'J2B Science',
          dateIso: '2026-12-29',
          period: 'P7',
          roomLabel: 'Room 207',
          reason: 'Sudden illness',
          handoverSummary: 'Worksheet on desk',
        );
        expect(req, isNotNull);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Office sees it immediately; unrelated teacher & other school see 0
        expect(graceSvc.unassignedCount, 1);
        expect(otherSvc.requests, isEmpty);
        expect(kaiSvc.requests, isEmpty);

        // Office assigns Sam Wu on the exact same shared record
        final assigned = await graceSvc.assignCover(
          requestKey: req!.requestKey,
          coverUid: 'uid_sam',
          coverName: 'Sam Wu',
        );
        expect(assigned, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Teacher A reloads and sees Sam Wu assigned on the same canonical record
        final claireReloaded =
            CoverRequestService(repository: repo, useCloudBackend: true);
        await claireReloaded.bindForUid('uid_claire');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(claireReloaded.requests.length, 1);
        expect(claireReloaded.requests.single.requestKey, req.requestKey);
        expect(claireReloaded.requests.single.assignedCoverName, 'Sam Wu');
        expect(
          claireReloaded.requests.single.assignedByRoleLabel,
          'Academic Affairs',
        );

        // Assigned colleague (Sam Wu) sees the lesson and confirms
        expect(samSvc.requests.length, 1);
        expect(await samSvc.confirmCover(req.requestKey), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          claireReloaded.requests.single.status,
          CoverRequestStatus.confirmed,
        );

        // Double-booking prevention: second lesson in same (dateIso, P7) cannot assign Sam Wu
        final req2 = await claireReloaded.submitCoverRequest(
          classId: 'j1a-sci',
          className: 'J1A Science',
          dateIso: '2026-12-29',
          period: 'P7',
          reason: 'School duty',
          handoverSummary: 'Lab safety review',
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          graceSvc.hasSlotConflict(
            candidateUid: 'uid_sam',
            dateIso: '2026-12-29',
            period: 'P7',
            excludeRequestKey: req2!.requestKey,
          ),
          isTrue,
        );
        final doubleBooked = await graceSvc.assignCover(
          requestKey: req2.requestKey,
          coverUid: 'uid_sam',
          coverName: 'Sam Wu',
        );
        expect(doubleBooked, isFalse);
        expect(graceSvc.error, contains('already has a cover assignment'));

        // Teacher-arranged default on a free period (P5)
        final selfArranged = await claireReloaded.submitCoverRequest(
          classId: 'j2a-sci',
          className: 'J2A Science',
          dateIso: '2026-12-29',
          period: 'P5',
          reason: 'Department meeting',
          handoverSummary: 'Quiz 3',
          initialCoverUid: 'uid_sam',
          initialCoverName: 'Sam Wu',
        );
        expect(selfArranged?.status, CoverRequestStatus.assigned);
        expect(selfArranged?.assignedByRoleLabel, 'Class Teacher');

        claireSvc.dispose();
        claireReloaded.dispose();
        graceSvc.dispose();
        samSvc.dispose();
        otherSvc.dispose();
        kaiSvc.dispose();
        repo.dispose();
      },
    );

    testWidgets(
      '2. V2 Admin Shell connects My Workspace -> Academic Affairs Cover Assignment end-to-end',
      (tester) async {
        final attRepo = InMemoryAttendanceFollowUpRepository(
          grants: {'uid_claire': claireGrant, 'uid_grace': graceOfficeGrant},
        );
        final coverRepo = InMemoryCoverRequestRepository(
          grants: {
            'uid_claire': claireGrant,
            'uid_grace': graceOfficeGrant,
            'uid_sam': samTeacherBGrant,
          },
          staffBySchool: {'school-a': staffList},
        );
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
        final osCtrl = GradeFlowOSController();

        await tester.runAsync(() async {
          await attGrace.bindForUid('uid_grace');
          await coverClaire.bindForUid('uid_claire');
          await coverGrace.bindForUid('uid_grace');
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await coverClaire.submitCoverRequest(
            classId: 'j2b-sci',
            className: 'J2B Science',
            dateIso: '2026-12-29',
            period: 'P7',
            roomLabel: 'Room 207',
            reason: 'Sudden illness',
            handoverSummary: 'Seating map and worksheet ready.',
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
              ChangeNotifierProvider<GradeFlowOSController>.value(
                value: osCtrl,
              ),
            ],
            child: MaterialApp(
              home: AdminWorkspaceScreen(
                nowOverride: DateTime(2026, 12, 29, 14, 15),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // My Workspace shows the live unassigned cover request in priority items
        expect(find.textContaining('J2B Science'), findsOneWidget);
        await tester.ensureVisible(find.textContaining('J2B Science').first);
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('J2B Science').first);
        await tester.pumpAndSettle();

        // Landed in Academic Affairs -> Cover Assignment pane with Sam Wu available
        expect(find.text('Cover candidates'), findsOneWidget);
        expect(find.text('Sam Wu'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('cover-candidate-uid_sam')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('confirm-one-lesson-cover-btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey('confirm-one-lesson-cover-btn')),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Assigned: Sam Wu'), findsOneWidget);
        expect(
          find.text('Recurring timetable remains unchanged.'),
          findsOneWidget,
        );
        expect(coverClaire.requests.single.assignedCoverName, 'Sam Wu');

        attGrace.dispose();
        coverClaire.dispose();
        coverGrace.dispose();
        osCtrl.dispose();
        attRepo.dispose();
        coverRepo.dispose();
      },
    );

    testWidgets(
      'A4 handover PDF, compact seating grid, handback note, and official register toggle share one record',
      (tester) async {
        final grants = {
          'uid_claire': claireGrant,
          'uid_grace': graceOfficeGrant,
          'uid_sam': samTeacherBGrant,
        };
        final coverRepo = InMemoryCoverRequestRepository(
          grants: grants,
          staffBySchool: {'school-a': staffList},
        );
        final attRepo = InMemoryAttendanceFollowUpRepository(grants: grants);
        final coverClaire = CoverRequestService(
          repository: coverRepo,
          useCloudBackend: true,
        );
        final coverSam = CoverRequestService(
          repository: coverRepo,
          useCloudBackend: true,
        );
        final coverGrace = CoverRequestService(
          repository: coverRepo,
          useCloudBackend: true,
        );
        final attSam = AttendanceFollowUpService(
          repository: attRepo,
          useCloudBackend: true,
        );

        late CoverRequestRecord created;
        await tester.runAsync(() async {
          await coverClaire.bindForUid('uid_claire');
          await coverSam.bindForUid('uid_sam');
          await coverGrace.bindForUid('uid_grace');
          await attSam.bindForUid('uid_sam');
          await Future<void>.delayed(const Duration(milliseconds: 20));

          created = (await coverClaire.submitCoverRequest(
            classId: 'j2b-sci',
            className: 'J2B Science',
            dateIso: '2026-12-29',
            period: 'P7',
            roomLabel: 'Room 207',
            reason: 'Medical appointment',
            handoverSummary: 'Finish Ch. 4 review.',
            lessonGoal: 'Complete Ch. 4 lab summary questions.',
            booksAndMaterials: 'Workbook pp. 42-43; handouts on front desk.',
            essentialNotes: 'No lab burners today; quiet group work.',
            seatingSnapshot: const [
              CoverSeatEntry(
                seatNo: '1',
                studentName: 'Ethan Wu',
                studentCode: 'stu-ethan-wu',
                row: 0,
                col: 0,
              ),
              CoverSeatEntry(
                seatNo: '2',
                studentName: 'Maya Lin',
                studentCode: 'stu-maya-lin',
                row: 0,
                col: 1,
              ),
            ],
            initialCoverUid: 'uid_sam',
            initialCoverName: 'Sam Wu',
          ))!;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        // Verify A4 PDF generation succeeds and starts with %PDF-
        final pdfBytes = await tester.runAsync(
          () => generateCoverHandoverA4Pdf(
            created,
            coverUrl: 'https://staging.example/cover/${created.requestKey}',
          ),
        );
        expect(pdfBytes, isNotNull);
        expect(pdfBytes!.length, greaterThan(500));
        expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');

        // Sam (covering teacher) opens the interactive CoverHandoverWorkspace
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<CoverRequestService>.value(
                value: coverSam,
              ),
              ChangeNotifierProvider<AttendanceFollowUpService>.value(
                value: attSam,
              ),
            ],
            child: MaterialApp(
              home: CoverHandoverWorkspace(requestKey: created.requestKey),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Complete Ch. 4 lab summary'), findsOneWidget);
        expect(find.text('Ethan Wu'), findsOneWidget);
        expect(find.text('Maya Lin'), findsOneWidget);
        // No on-screen QR card or Surface mention; Accept/Decline shown to invited colleague
        expect(find.textContaining('Surface'), findsNothing);
        expect(find.byKey(const ValueKey('handover-accept-cover-btn')), findsOneWidget);
        expect(find.byKey(const ValueKey('handover-decline-cover-btn')), findsOneWidget);

        // Sam clicks Accept cover
        await tester.tap(find.byKey(const ValueKey('handover-accept-cover-btn')));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pumpAndSettle();
        expect(
          coverClaire.findByKey(created.requestKey)?.status,
          CoverRequestStatus.confirmed,
        );

        // Sam writes a brief handback note on the shared record
        await tester.enterText(
          find.byKey(const ValueKey('handover-handback-input')),
          'Finished pp. 42-43; all calm and on task.',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('handover-save-handback-btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey('handover-save-handback-btn')),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        // Both Claire (original teacher) and Grace (office) see Sam's handback
        expect(
          coverClaire.findByKey(created.requestKey)?.handbackNote,
          'Finished pp. 42-43; all calm and on task.',
        );
        expect(
          coverGrace.findByKey(created.requestKey)?.handbackByName,
          'Sam Wu',
        );

        // Grace marks attendance officially submitted to the separate school register
        await tester.runAsync(() async {
          final ok = await coverGrace.setOfficialAttendanceSubmitted(
            requestKey: created.requestKey,
            submitted: true,
          );
          expect(ok, isTrue);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        expect(
          coverClaire.findByKey(created.requestKey)?.officialAttendanceSubmitted,
          isTrue,
        );

        // Verify decline flow clears assignment and records lastDeclinedByName
        await tester.runAsync(() async {
          final declined = await coverSam.declineCover(created.requestKey);
          expect(declined, isTrue);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        expect(
          coverClaire.findByKey(created.requestKey)?.status,
          CoverRequestStatus.unassigned,
        );
        expect(
          coverClaire.findByKey(created.requestKey)?.lastDeclinedByName,
          'Sam Wu',
        );

        coverClaire.dispose();
        coverSam.dispose();
        coverGrace.dispose();
        attSam.dispose();
        coverRepo.dispose();
        attRepo.dispose();
      },
    );

    testWidgets(
      '4. Cover teacher attendance flows back to BOTH Office and original class teacher; Teach Mode redacts CoverHandoverWorkspace; bilingual PDF renders',
      (tester) async {
        final attRepo = InMemoryAttendanceFollowUpRepository(
          grants: {
            'uid_claire': claireGrant,
            'uid_sam': samTeacherBGrant,
            'uid_grace': graceOfficeGrant,
          },
        );
        final coverRepo = InMemoryCoverRequestRepository(
          grants: {
            'uid_claire': claireGrant,
            'uid_sam': samTeacherBGrant,
            'uid_grace': graceOfficeGrant,
          },
        );
        final attClaire =
            AttendanceFollowUpService(repository: attRepo, useCloudBackend: true);
        final attSam =
            AttendanceFollowUpService(repository: attRepo, useCloudBackend: true);
        final attGrace =
            AttendanceFollowUpService(repository: attRepo, useCloudBackend: true);
        final coverSam =
            CoverRequestService(repository: coverRepo, useCloudBackend: true);
        final osCtrl = GradeFlowOSController();

        await tester.runAsync(() async {
          await attClaire.bindForUid('uid_claire');
          await attSam.bindForUid('uid_sam');
          await attGrace.bindForUid('uid_grace');
          await coverSam.bindForUid('uid_sam');
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        final rec = await tester.runAsync(() => attSam.recordLessonAttendance(
              classId: 'j2a-sci',
              className: 'J2A Science',
              dateIso: '2026-12-30',
              period: 'P7',
              studentCode: 'STU01',
              studentDisplayName: 'Maya Lin',
              status: LessonAttendanceStatus.late,
              classTeacherUid: 'uid_claire',
              coverRequestKey: 'j2a-sci__2026-12-30__P7',
            ));
        expect(rec, isNotNull);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );

        // Both Office AND original class teacher (Claire) see Sam's record!
        expect(attGrace.followUpRecords.any((r) => r.recordKey == rec!.recordKey), isTrue);
        expect(attClaire.followUpRecords.any((r) => r.recordKey == rec!.recordKey), isTrue);

        // Bilingual PDF renders without throwing (even offline in test env)
        final coverRec = CoverRequestRecord(
          requestKey: 'j2a-sci__2026-12-30__P7',
          schoolKey: 'school-a',
          classId: 'j2a-sci',
          className: 'J2A Science',
          dateIso: '2026-12-30',
          period: 'P7',
          requestedByUid: 'uid_claire',
          requestedByName: 'Claire Lin',
          reason: 'Conference',
          handoverSummary: 'Finish lab sheet',
          status: CoverRequestStatus.confirmed,
          revision: 1,
          createdAt: DateTime(2026, 12, 30),
          updatedAt: DateTime(2026, 12, 30),
        );
        final pdfZh = await generateCoverHandoverA4Pdf(coverRec, zh: true);
        expect(pdfZh.length, greaterThan(1000));

        // Teach Mode redacts CoverHandoverWorkspace completely
        osCtrl.setSurface(OSSurface.teach);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
              ChangeNotifierProvider<CoverRequestService>.value(value: coverSam),
              ChangeNotifierProvider<AttendanceFollowUpService>.value(value: attSam),
            ],
            child: const MaterialApp(
              home: CoverHandoverWorkspace(requestKey: 'j2a-sci__2026-12-30__P7'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('cover-teach-mode-redacted')),
          findsOneWidget,
        );

        attClaire.dispose();
        attSam.dispose();
        attGrace.dispose();
        coverSam.dispose();
        osCtrl.dispose();
        attRepo.dispose();
        coverRepo.dispose();
      },
    );
  });
}
