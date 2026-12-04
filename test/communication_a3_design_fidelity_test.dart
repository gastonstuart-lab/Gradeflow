import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/communication/communication_centre_view.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/direct_message_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_notification_shade.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/repositories/direct_message_repository.dart';
import 'package:gradeflow/repositories/school_notice_repository.dart';
import 'package:gradeflow/repositories/staff_space_repository.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/communication_service.dart';
import 'package:gradeflow/services/direct_message_service.dart';
import 'package:gradeflow/services/global_system_shell_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';
import 'package:gradeflow/services/staff_space_service.dart';
import 'package:gradeflow/theme.dart';

void main() {
  const claire = NoticeAccessGrant(
    uid: 'uid_claire',
    schoolKey: 'school-a',
    displayName: 'Ms. Claire Lin',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'science-dept', 'class-7b'],
    canPublishAudiences: [],
  );
  const mei = NoticeAccessGrant(
    uid: 'uid_mei',
    schoolKey: 'school-a',
    displayName: 'Ms. Mei Lin',
    role: NoticeStaffRole.deptLead,
    audienceIds: ['all-staff', 'science-dept', 'class-7b'],
    canPublishAudiences: ['science-dept'],
  );
  const grace = NoticeAccessGrant(
    uid: 'uid_grace',
    schoolKey: 'school-a',
    displayName: 'Principal Grace Wu',
    role: NoticeStaffRole.admin,
    audienceIds: ['all-staff', 'attendance-office', 'science-dept'],
    canPublishAudiences: ['all-staff', 'science-dept'],
  );
  const sam = NoticeAccessGrant(
    uid: 'uid_sam',
    schoolKey: 'school-a',
    displayName: 'Mr. Sam Wu',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'math-dept'],
    canPublishAudiences: [],
  );

  group('Communication Centre A3 Design Fidelity & Backend Wiring', () {
    test(
      '1. Real %PDF-1.4 bytes load for authorized staff and deny unauthorized colleagues',
      () async {
        final doc = CanonicalStaffDocument(
          docId: 'doc_term2_practical_v1',
          schoolKey: 'school-a',
          displayTitle: 'Term 2 Practical Assessment Instructions',
          rawFileName: 'Science_Term2_Assessment_Instructions.pdf',
          versionLabel: 'v1',
          pageCount: 2,
          audienceIds: const ['science-dept'],
          spaceIds: const ['science-dept'],
          classIds: const [],
          uploadedByName: 'Ms. Mei Lin',
          updatedAt: DateTime(2026, 12, 3, 8, 25),
          summaryText: 'Standardized practical instructions.',
          previewPages: const [
            'Part A: Microscope setup.',
            'Part B: Moderation rubric.',
          ],
        );
        final repo = InMemoryStaffSpaceRepository(
          grants: {'uid_claire': claire, 'uid_sam': sam},
          documents: [doc],
        );
        final claireSvc = StaffSpaceService(repository: repo, useCloudBackend: true);
        final samSvc = StaffSpaceService(repository: repo, useCloudBackend: true);
        await claireSvc.bindForUid('uid_claire');
        await samSvc.bindForUid('uid_sam');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final bytes = await claireSvc.loadDocumentPdfBytes(doc);
        expect(bytes, isNotNull);
        expect(bytes!.length, greaterThan(200));
        expect(utf8.decode(bytes.sublist(0, 5)), '%PDF-');

        // Math-only teacher Sam is denied bytes cleanly.
        expect(await samSvc.loadDocumentPdfBytes(doc), isNull);

        claireSvc.dispose();
        samSvc.dispose();
        repo.dispose();
      },
    );

    test(
      '2. Teacher <-> Office attendance follow-up replies sync across roles while private notes stay isolated',
      () async {
        final repo = InMemoryAttendanceFollowUpRepository(
          grants: {'uid_claire': claire, 'uid_grace': grace, 'uid_sam': sam},
        );
        final claireSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final graceSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final samSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);

        await claireSvc.bindForUid('uid_claire');
        await graceSvc.bindForUid('uid_grace');
        await samSvc.bindForUid('uid_sam');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final rec = await claireSvc.recordLessonAttendance(
          classId: '7b-sci',
          className: 'Grade 7 Science · 7B',
          dateIso: '2026-12-03',
          period: 'P1',
          studentCode: 'STU-7B-02',
          studentDisplayName: 'Chloe Tsai',
          status: LessonAttendanceStatus.absent,
          privateTeacherNote: 'Teacher-only private reminder.',
        );
        expect(rec, isNotNull);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        claireSvc.selectRecord(rec!.recordKey);
        graceSvc.selectRecord(rec.recordKey);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Teacher posts initial follow-up; Office replies; both see the thread.
        await claireSvc.sendFollowUpReply(
          'Absent at Period 1 roll call.',
          recordKey: rec.recordKey,
        );
        await graceSvc.sendFollowUpReply(
          'Received by Attendance Office.',
          recordKey: rec.recordKey,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(claireSvc.selectedMessages.length, 2);
        expect(graceSvc.selectedMessages.length, 2);
        expect(graceSvc.repliedInProgressCount, 1);

        // Unauthorized teacher Sam sees zero records and cannot send replies.
        expect(samSvc.records, isEmpty);
        expect(
          await samSvc.sendFollowUpReply('Sneaky reply', recordKey: rec.recordKey),
          isFalse,
        );

        // Office still cannot read Claire's private note.
        expect(await graceSvc.loadMyPrivateNote(rec.recordKey), isNull);

        claireSvc.dispose();
        graceSvc.dispose();
        samSvc.dispose();
        repo.dispose();
      },
    );

    testWidgets(
      '3. Shared CommunicationCentreView renders A3 3-tab layout cleanly across Light/Dark and Desktop/Surface/Mobile',
      (tester) async {
        final now = DateTime(2026, 12, 3, 8, 52);
        final grants = {'uid_claire': claire, 'uid_mei': mei, 'uid_grace': grace};
        final noticeRepo = _SimpleNoticeRepo(grants: grants);
        final dmRepo = InMemoryDirectMessageRepository(
          grants: grants,
          directories: const {
            'school-a': [
              StaffDirectoryMember(
                uid: 'uid_claire',
                schoolKey: 'school-a',
                displayName: 'Ms. Claire Lin',
                roleLabel: 'Teacher',
                department: 'Science',
              ),
              StaffDirectoryMember(
                uid: 'uid_mei',
                schoolKey: 'school-a',
                displayName: 'Ms. Mei Lin',
                roleLabel: 'Science Dept Lead',
                department: 'Science',
              ),
            ],
          },
        );
        final spaceRepo = InMemoryStaffSpaceRepository(
          grants: grants,
          spaces: [
            StaffSpace(
              spaceId: 'science-dept',
              schoolKey: 'school-a',
              kind: StaffSpaceKind.department,
              name: 'Science Department',
              audienceId: 'science-dept',
              description: 'Science Department (7)',
              lastMessagePreview: 'Slide trays ready.',
              lastMessageAt: now,
              lastSenderUid: 'uid_mei',
            ),
            StaffSpace(
              spaceId: 'class-7b',
              schoolKey: 'school-a',
              kind: StaffSpaceKind.classSpace,
              name: 'Grade 7 Science · 7B',
              audienceId: 'class-7b',
              classId: '7b-sci',
              description: '7B Science staff (3)',
              lastMessagePreview: 'Station 4 lamp replaced.',
              lastMessageAt: now,
              lastSenderUid: 'uid_claire',
            ),
          ],
          documents: [
            CanonicalStaffDocument(
              docId: 'doc_lab3',
              schoolKey: 'school-a',
              displayTitle: '7B Lab 3 Safety & Rubric',
              rawFileName: '7B_Lab3_Safety_and_Rubric_v2.pdf',
              versionLabel: 'v2',
              pageCount: 2,
              audienceIds: const ['science-dept', 'class-7b'],
              spaceIds: const ['science-dept', 'class-7b'],
              classIds: const ['7b-sci'],
              uploadedByName: 'Ms. Mei Lin',
              updatedAt: now,
              summaryText: 'Safety checklist.',
              previewPages: const ['Page 1: Goggles required.'],
            ),
          ],
        );
        final attRepo = InMemoryAttendanceFollowUpRepository(grants: grants);

        final noticeSvc = SchoolNoticeService(repository: noticeRepo);
        final dmSvc = DirectMessageService(repository: dmRepo, useCloudBackend: true);
        final spaceSvc = StaffSpaceService(repository: spaceRepo, useCloudBackend: true);
        final attSvc = AttendanceFollowUpService(repository: attRepo, useCloudBackend: true);
        final osCtrl = GradeFlowOSController();

        await tester.runAsync(() async {
          await noticeRepo.publishNotice(
            grant: grace,
            draft: const NoticePublishDraft(
              clientNoticeId: 'ntc_1',
              title: 'Friday staff PD rooms',
              body: 'Science meets in Lab B.',
              audienceId: 'all-staff',
              requiresAck: false,
            ),
          );
          final th = await dmRepo.ensureDirectThread(
            senderGrant: claire,
            colleague: const StaffDirectoryMember(
              uid: 'uid_mei',
              schoolKey: 'school-a',
              displayName: 'Ms. Mei Lin',
              roleLabel: 'Science Dept Lead',
              department: 'Science',
            ),
          );
          await dmRepo.sendMessage(
            senderGrant: mei,
            threadId: th.threadId,
            body: 'Station 4 microscope lamp ready?',
            clientMessageId: 'm1',
          );
          await attRepo.upsertAttendanceRecord(
            teacherGrant: claire,
            classId: '7b-sci',
            className: 'Grade 7 Science · 7B',
            dateIso: '2026-12-03',
            period: 'P1',
            studentCode: 'STU-7B-09',
            studentDisplayName: 'Ethan Park',
            status: LessonAttendanceStatus.late,
          );
          await Future.wait([
            noticeSvc.bindForUid('uid_claire'),
            dmSvc.bindForUid('uid_claire'),
            spaceSvc.bindForUid('uid_claire'),
            attSvc.bindForUid('uid_claire'),
          ]);
          await Future<void>.delayed(const Duration(milliseconds: 30));
        });

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final themeMode in const [ThemeMode.light, ThemeMode.dark]) {
          for (final size in const [
            Size(1440, 900),
            Size(1280, 800),
            Size(390, 844),
          ]) {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;

            await tester.pumpWidget(
              MultiProvider(
                providers: [
                  ChangeNotifierProvider<SchoolNoticeService>.value(value: noticeSvc),
                  ChangeNotifierProvider<DirectMessageService>.value(value: dmSvc),
                  ChangeNotifierProvider<StaffSpaceService>.value(value: spaceSvc),
                  ChangeNotifierProvider<AttendanceFollowUpService>.value(value: attSvc),
                  ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
                ],
                child: MaterialApp(
                  theme: lightTheme,
                  darkTheme: darkTheme,
                  themeMode: themeMode,
                  home: const Scaffold(
                    body: Padding(
                      padding: EdgeInsets.all(12),
                      child: CommunicationCentreView(initialTab: 'messages'),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.byKey(const ValueKey('comm-tab-notices')), findsOneWidget);
            expect(find.byKey(const ValueKey('comm-tab-messages')), findsOneWidget);
            expect(find.byKey(const ValueKey('comm-tab-documents')), findsOneWidget);
            expect(find.text('DEPARTMENT SPACES'), findsOneWidget);
            expect(find.text('CLASS STAFF SPACES'), findsOneWidget);
          }
        }

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        noticeSvc.dispose();
        dmSvc.dispose();
        spaceSvc.dispose();
        attSvc.dispose();
        osCtrl.dispose();
        dmRepo.dispose();
        spaceRepo.dispose();
        attRepo.dispose();
      },
    );

    testWidgets(
      '4. OSNotificationShade surfaces Slice D attendance update without leaking student names',
      (tester) async {
        final attRepo = InMemoryAttendanceFollowUpRepository(
          grants: {'uid_claire': claire, 'uid_grace': grace},
        );
        final attSvc =
            AttendanceFollowUpService(repository: attRepo, useCloudBackend: true);
        final osCtrl = GradeFlowOSController();
        final commSvc = CommunicationService();
        final shellCtrl = GlobalSystemShellController();

        await tester.runAsync(() async {
          await attRepo.upsertAttendanceRecord(
            teacherGrant: claire,
            classId: '7b-sci',
            className: '7B Science',
            dateIso: '2026-12-03',
            period: 'P1',
            studentCode: 'STU09',
            studentDisplayName: 'Sensitive Student Name',
            status: LessonAttendanceStatus.absent,
          );
          await attSvc.bindForUid('uid_grace');
          await Future<void>.delayed(const Duration(milliseconds: 25));
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AttendanceFollowUpService>.value(value: attSvc),
              ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
              ChangeNotifierProvider<CommunicationService>.value(value: commSvc),
              ChangeNotifierProvider<GlobalSystemShellController>.value(
                value: shellCtrl,
              ),
            ],
            child: MaterialApp(
              home: Scaffold(body: OSNotificationShade(onDismiss: () {})),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Attendance follow-up update (7B Science)'), findsOneWidget);
        expect(find.textContaining('Sensitive Student Name'), findsNothing);

        osCtrl.setSurface(OSSurface.teach);
        await tester.pumpAndSettle();
        expect(find.text('Attendance follow-up update'), findsOneWidget);
        expect(find.textContaining('7B Science'), findsNothing);

        attSvc.dispose();
        osCtrl.dispose();
        attRepo.dispose();
      },
    );
  });
}

class _SimpleNoticeRepo implements SchoolNoticeRepository {
  _SimpleNoticeRepo({required this.grants});
  final Map<String, NoticeAccessGrant> grants;
  final List<SchoolNotice> _items = [];

  @override
  Future<NoticeAccessGrant?> loadAccessGrant({required String uid}) async =>
      grants[uid];

  @override
  Future<List<SchoolNotice>> loadNotices({required NoticeAccessGrant grant}) async =>
      List.unmodifiable(_items);

  @override
  Future<Map<String, NoticeReceipt>> loadMyReceipts({
    required NoticeAccessGrant grant,
    required List<String> noticeIds,
  }) async =>
      const {};

  @override
  Future<NoticeReceipt> markNoticeRead({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
    NoticeReceipt? existingReceipt,
  }) async =>
      NoticeReceipt(
        uid: grant.uid,
        readVersion: notice.version,
        readAt: DateTime.now(),
        ackedVersion: 0,
      );

  @override
  Future<NoticeReceipt> confirmNoticeVersion({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
    NoticeReceipt? existingReceipt,
  }) async =>
      NoticeReceipt(
        uid: grant.uid,
        readVersion: notice.version,
        readAt: DateTime.now(),
        ackedVersion: notice.version,
        ackedAt: DateTime.now(),
      );

  @override
  Future<SchoolNotice> publishNotice({
    required NoticeAccessGrant grant,
    required NoticePublishDraft draft,
  }) async {
    final now = DateTime.now();
    final n = SchoolNotice(
      noticeId: draft.clientNoticeId,
      schoolKey: grant.schoolKey,
      version: 1,
      status: SchoolNoticeStatus.active,
      title: draft.title,
      body: draft.body,
      audienceId: draft.audienceId,
      audienceLabel: SchoolNotice.audienceLabelFor(draft.audienceId),
      requiresAck: draft.requiresAck,
      urgent: draft.urgent,
      urgencyReason: draft.urgencyReason,
      publishedByUid: grant.uid,
      publishedByName: grant.displayName,
      publishedAt: now,
      updatedAt: now,
    );
    _items.insert(0, n);
    return n;
  }

  @override
  Future<SchoolNotice> issueSubstantiveCorrection({
    required NoticeAccessGrant grant,
    required SchoolNotice existing,
    required String updatedTitle,
    required String updatedBody,
    required String changeSummary,
    required bool requestFreshAck,
  }) async =>
      existing;

  @override
  Future<NoticeAckTally> loadPublisherTally({
    required NoticeAccessGrant grant,
    required SchoolNotice notice,
  }) async =>
      NoticeAckTally(
        noticeId: notice.noticeId,
        version: notice.version,
        readCount: 0,
        confirmedCount: 0,
      );
}
