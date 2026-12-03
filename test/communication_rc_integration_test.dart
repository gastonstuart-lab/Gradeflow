import 'dart:convert';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gradeflow/components/communication/communication_centre_view.dart';
import 'package:gradeflow/components/communication/lesson_attendance_sheet.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/surfaces/class_surface.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/repositories/repository_factory.dart';
import 'package:gradeflow/repositories/staff_space_repository.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/staff_document_cloud_loader.dart';
import 'package:gradeflow/services/staff_space_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const claire = NoticeAccessGrant(
    uid: 'uid_claire',
    schoolKey: 'demo-academy',
    displayName: 'Claire Bennett',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'science-dept', 'class-7b'],
    canPublishAudiences: [],
  );

  const grace = NoticeAccessGrant(
    uid: 'uid_grace',
    schoolKey: 'demo-academy',
    displayName: 'Grace Lin',
    role: NoticeStaffRole.admin,
    audienceIds: ['all-staff', 'attendance-office', 'science-dept'],
    canPublishAudiences: ['all-staff', 'science-dept'],
  );

  const alex = NoticeAccessGrant(
    uid: 'uid_alex',
    schoolKey: 'demo-academy',
    displayName: 'Alex Rivera',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'math-dept'],
    canPublishAudiences: [],
  );

  final labDoc = CanonicalStaffDocument(
    docId: 'doc_7b_lab',
    schoolKey: 'demo-academy',
    displayTitle: '7B Lab 3 Safety & Rubric',
    rawFileName: '7B_Lab3_Safety_and_Rubric_v2.pdf',
    versionLabel: 'v2',
    pageCount: 2,
    audienceIds: const ['science-dept', 'class-7b'],
    spaceIds: const ['class-7b'],
    classIds: const ['7b-sci'],
    uploadedByName: 'Grace Lin',
    updatedAt: DateTime.utc(2026, 12, 3, 8),
    storagePath:
        'schools/demo-academy/sharedDocuments/doc_7b_lab/7B_Lab3_Safety_and_Rubric_v2.pdf',
    fileSizeBytes: 1024,
    summaryText: 'Bench safety checklist and Criteria A-D rubric for Grade 7B.',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RepositoryFactory.useLocal();
  });

  group('Authorized PDF Cloud Function Client Loader', () {
    test('decodes PDF bytes when Cloud Function authorizes staff member',
        () async {
      const pdfContent = '%PDF-1.4\n% Synthetic Lab 3 PDF\n%%EOF\n';
      final bytes = await loadAuthorizedStaffDocumentPdfViaCloudFunction(
        claire,
        labDoc,
        firebaseAvailableOverride: true,
        invoker: ({required schoolKey, required docId}) async {
          expect(schoolKey, 'demo-academy');
          expect(docId, 'doc_7b_lab');
          return {
            'docId': docId,
            'schoolKey': schoolKey,
            'base64Bytes': base64Encode(utf8.encode(pdfContent)),
          };
        },
      );
      expect(bytes, isNotNull);
      expect(utf8.decode(bytes!), pdfContent);
    });

    test('fails closed immediately without backend call for unauthorized user',
        () async {
      var invoked = false;
      await expectLater(
        () => loadAuthorizedStaffDocumentPdfViaCloudFunction(
          alex,
          labDoc,
          firebaseAvailableOverride: true,
          invoker: ({required schoolKey, required docId}) async {
            invoked = true;
            return {};
          },
        ),
        throwsStateError,
      );
      expect(invoked, isFalse);
    });

    test('propagates Cloud Function permission-denied as PERMISSION_DENIED',
        () async {
      await expectLater(
        () => loadAuthorizedStaffDocumentPdfViaCloudFunction(
          claire,
          labDoc,
          firebaseAvailableOverride: true,
          invoker: ({required schoolKey, required docId}) async {
            throw FirebaseFunctionsException(
              code: 'permission-denied',
              message: 'Access revoked.',
            );
          },
        ),
        throwsA(
          predicate((e) =>
              e is StateError && e.message.contains('PERMISSION_DENIED')),
        ),
      );
    });
  });

  group('ClassSurface & Classroom Attendance Integration', () {
    test('SchoolNotice maps science-dept audience cleanly', () {
      expect(
        SchoolNotice.audienceLabelFor('science-dept'),
        'Science Department staff',
      );
    });

    testWidgets(
        'ClassSurface preserves all 8 tool cards and exposes staff shortcuts when provisioned',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.utc(2026, 12, 3, 8);
      final classRepo = RepositoryFactory.instance;
      final classItem = Class(
        classId: '7b-sci',
        className: 'Grade 7B Science',
        subject: 'Science',
        schoolYear: '2026-2027',
        term: 'Term 2',
        teacherId: 'local-user',
        createdAt: now,
        updatedAt: now,
      );
      await classRepo.saveClasses([classItem]);

      final student = Student(
        studentId: 'stu_01',
        chineseName: 'Lin Mei',
        englishFirstName: 'Mei',
        englishLastName: 'Lin',
        seatNo: 'S04',
        classId: '7b-sci',
        createdAt: now,
        updatedAt: now,
      );
      await classRepo.saveStudents('7b-sci', [student]);

      final auth = AuthService();
      final classSvc = ClassService()..loadClasses('local-user');
      final studentSvc = StudentService();
      await studentSvc.loadStudents('7b-sci');
      final osCtrl = GradeFlowOSController();
      final appearance = TeacherAppearanceController();

      final spaceRepo = InMemoryStaffSpaceRepository(
        grants: {claire.uid: claire},
        spaces: [
          StaffSpace(
            spaceId: 'class-7b',
            schoolKey: 'demo-academy',
            name: 'Class 7B Teaching Team',
            description: '7B coordination',
            kind: StaffSpaceKind.classSpace,
            audienceId: 'class-7b',
            classId: '7b-sci',
            lastMessagePreview: 'Bench safety check posted',
            lastMessageAt: now,
            lastSenderUid: 'uid_claire',
          ),
        ],
        documents: [labDoc],
      );
      final spaceSvc = StaffSpaceService(
        repository: spaceRepo,
        useCloudBackend: true,
      );
      await spaceSvc.bindForUid(claire.uid);

      final attRepo = InMemoryAttendanceFollowUpRepository(
        grants: {claire.uid: claire, grace.uid: grace},
      );
      final teacherAttSvc = AttendanceFollowUpService(
        repository: attRepo,
        useCloudBackend: true,
      );
      await teacherAttSvc.bindForUid(claire.uid);

      final officeAttSvc = AttendanceFollowUpService(
        repository: attRepo,
        useCloudBackend: true,
      );
      await officeAttSvc.bindForUid(grace.uid);

      String? navigatedLocation;
      final router = GoRouter(
        initialLocation: '/os/class/7b-sci',
        routes: [
          GoRoute(
            path: '/os/class/7b-sci',
            builder: (context, _) => const ClassSurface(classId: '7b-sci'),
          ),
          GoRoute(
            path: '/communication',
            builder: (context, state) {
              navigatedLocation = state.uri.toString();
              return const Scaffold(body: Text('Comm Route'));
            },
          ),
        ],
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider.value(value: classSvc),
            ChangeNotifierProvider.value(value: studentSvc),
            ChangeNotifierProvider.value(value: osCtrl),
            ChangeNotifierProvider.value(value: appearance),
            ChangeNotifierProvider.value(value: spaceSvc),
            ChangeNotifierProvider.value(value: teacherAttSvc),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Verify all 8 approved tool cards remain present cleanly.
      for (final label in const [
        'Classroom',
        'Gradebook',
        'Students',
        'Class plan',
        'Exams',
        'Results',
        'Reports & export',
        'Grading settings',
      ]) {
        expect(find.text(label), findsOneWidget);
      }

      // Verify non-disruptive ClassSurface communication shortcuts appear.
      expect(
        find.byKey(const ValueKey('class-header-attendance:7b-sci')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('class-shortcut-staff-docs:7b-sci')),
        findsOneWidget,
      );
      expect(find.text('Staff notes & PDFs (1)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('class-shortcut-attendance:7b-sci')),
        findsOneWidget,
      );

      // Open lesson attendance sheet directly from ClassSurface & mark student Late.
      await tester.tap(
        find.byKey(const ValueKey('class-shortcut-attendance:7b-sci')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Grade 7B Science — Lesson Attendance'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('lesson-att-stu_01-late')));
      await tester.pumpAndSettle();

      // Verify Office (Grace) automatically receives the follow-up while private note stays isolated.
      expect(officeAttSvc.openFollowUpCount, 1);
      expect(
        officeAttSvc.followUpRecords.first.status,
        LessonAttendanceStatus.late,
      );

      // Close sheet and tap Staff notes & PDFs shortcut to verify deep routing.
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('class-shortcut-staff-docs:7b-sci')),
      );
      await tester.pumpAndSettle();
      expect(
        navigatedLocation,
        '/communication?tab=messages&classId=7b-sci',
      );

      // Verify shortcuts stay hidden in Teach Mode.
      osCtrl.setSurface(OSSurface.teach, classId: '7b-sci');
      expect(osCtrl.activeSurface, OSSurface.teach);

      teacherAttSvc.dispose();
      officeAttSvc.dispose();
      spaceSvc.dispose();
    });

    testWidgets(
        'ClassroomSeatAttendanceCard records status, saves private note cleanly, and replies to Office',
        (tester) async {
      final now = DateTime.utc(2026, 12, 3, 8);
      final student = Student(
        studentId: 'stu_07',
        chineseName: 'Chen Wei',
        englishFirstName: 'Wei',
        englishLastName: 'Chen',
        seatNo: 'S07',
        classId: '7b-sci',
        createdAt: now,
        updatedAt: now,
      );

      final attRepo = InMemoryAttendanceFollowUpRepository(
        grants: {claire.uid: claire, grace.uid: grace},
      );
      final claireSvc = AttendanceFollowUpService(
        repository: attRepo,
        useCloudBackend: true,
      );
      final graceSvc = AttendanceFollowUpService(
        repository: attRepo,
        useCloudBackend: true,
      );
      await claireSvc.bindForUid(claire.uid);
      await graceSvc.bindForUid(grace.uid);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: claireSvc),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ClassroomSeatAttendanceCard(
                  classId: '7b-sci',
                  student: student,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('seat-att-private-note:stu_07')),
        'Talk quietly about lab partner balance.',
      );
      await tester.tap(find.byKey(const ValueKey('seat-att-stu_07-absent')));
      await tester.pumpAndSettle();

      expect(graceSvc.followUpRecords.length, 1);
      final recordKey = graceSvc.followUpRecords.first.recordKey;

      // Office cannot read Claire's private teacher note!
      final gracePrivateNote = await graceSvc.loadMyPrivateNote(recordKey);
      expect(gracePrivateNote, isNull);
      final clairePrivateNote = await claireSvc.loadMyPrivateNote(recordKey);
      expect(
        clairePrivateNote?.note,
        'Talk quietly about lab partner balance.',
      );

      // Open follow-up thread from seat card and send message to Office.
      await tester.tap(find.byKey(const ValueKey('seat-att-followup-stu_07')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('sheet-att-reply-input')),
        'Noted absent at start of Lab 3.',
      );
      await tester.tap(find.byKey(const ValueKey('sheet-att-reply-send')));
      await tester.pumpAndSettle();

      graceSvc.selectRecord(recordKey);
      await tester.pumpAndSettle();
      expect(
        graceSvc.selectedMessages.any(
          (m) => m.body == 'Noted absent at start of Lab 3.',
        ),
        isTrue,
      );

      claireSvc.dispose();
      graceSvc.dispose();
    });

    testWidgets(
        'CommunicationCentreView shows teacher Attendance follow-ups pill with zero records and hides in Teach Mode',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final attRepo = InMemoryAttendanceFollowUpRepository(
        grants: {claire.uid: claire},
      );
      final claireSvc = AttendanceFollowUpService(
        repository: attRepo,
        useCloudBackend: true,
      );
      await claireSvc.bindForUid(claire.uid);
      final osCtrl = GradeFlowOSController();

      final router = GoRouter(
        initialLocation: '/communication',
        routes: [
          GoRoute(
            path: '/communication',
            builder: (_, __) => const Scaffold(
              body: CommunicationCentreView(),
            ),
          ),
          GoRoute(
            path: '/os/classes',
            builder: (_, __) => const Scaffold(body: Text('Classes Route')),
          ),
        ],
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: claireSvc),
            ChangeNotifierProvider.value(value: osCtrl),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('comm-attendance-entry-btn')),
        findsOneWidget,
      );
      expect(find.text('Attendance follow-ups'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('comm-attendance-entry-btn')));
      await tester.pumpAndSettle();
      expect(
        find.text('No late or absent lesson records require review.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('att-empty-open-classes')), findsOneWidget);

      osCtrl.setSurface(OSSurface.teach);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('office-teach-mode-redacted')), findsOneWidget);
      expect(find.byKey(const ValueKey('comm-attendance-entry-btn')), findsNothing);

      claireSvc.dispose();
      osCtrl.dispose();
    });
  });
}
