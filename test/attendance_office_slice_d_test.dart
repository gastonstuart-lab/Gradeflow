import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/attendance_office_workspace.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';

void main() {
  const claireGrant = NoticeAccessGrant(
    uid: 'uid_claire',
    schoolKey: 'school-a',
    displayName: 'Claire Lin',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'science-dept'],
    canPublishAudiences: [],
  );
  const graceOfficeGrant = NoticeAccessGrant(
    uid: 'uid_grace',
    schoolKey: 'school-a',
    displayName: 'Grace Office',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'attendance-office'],
    canPublishAudiences: [],
  );
  const samOtherTeacherGrant = NoticeAccessGrant(
    uid: 'uid_sam',
    schoolKey: 'school-a',
    displayName: 'Sam Wu',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'math-dept'],
    canPublishAudiences: [],
  );
  const kaiOtherSchoolGrant = NoticeAccessGrant(
    uid: 'uid_kai',
    schoolKey: 'school-b',
    displayName: 'Kai Sato',
    role: NoticeStaffRole.admin,
    audienceIds: ['all-staff', 'attendance-office'],
    canPublishAudiences: [],
  );

  group('Communication Centre Slice D & Admin Phase 1 — Restricted Attendance Follow-Up & Office Inbox', () {
    test(
      '1. Automatic Office visibility, neutral handled status (no parent-contact assertion), and private teacher note isolation',
      () async {
        final repo = InMemoryAttendanceFollowUpRepository(
          grants: {'uid_claire': claireGrant, 'uid_grace': graceOfficeGrant},
        );
        final claireSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final graceSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);

        await claireSvc.bindForUid('uid_claire');
        await graceSvc.bindForUid('uid_grace');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(claireSvc.canAccessOfficeView, isFalse);
        expect(graceSvc.canAccessOfficeView, isTrue);

        final rec = await claireSvc.recordLessonAttendance(
          classId: '7b-sci',
          className: '7B Science',
          dateIso: '2026-12-02',
          period: 'P2',
          studentCode: 'STU07',
          studentDisplayName: 'Maya Lin',
          status: LessonAttendanceStatus.late,
          privateTeacherNote: 'Private teacher note only.',
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Office automatically sees the operational record without double-entry.
        expect(graceSvc.records.length, 1);
        expect(graceSvc.openFollowUpCount, 1);

        // Office cannot read Claire's private note; Claire can read her own.
        expect(await graceSvc.loadMyPrivateNote(rec!.recordKey), isNull);
        final myNote = await claireSvc.loadMyPrivateNote(rec.recordKey);
        expect(myNote?.note, 'Private teacher note only.');

        // Mark as handled records strictly neutral factual status.
        final ok = await graceSvc.markHandled(rec.recordKey);
        expect(ok, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final handled = graceSvc.records.single;
        expect(handled.neutralStatusSummary, contains('Handled by Grace Office'));
        expect(handled.neutralStatusSummary.toLowerCase(), isNot(contains('parent')));
        expect(graceSvc.openFollowUpCount, 0);

        claireSvc.dispose();
        graceSvc.dispose();
        repo.dispose();
      },
    );

    testWidgets(
      '2. AttendanceOfficeWorkspace enforces Office role, neutral handled button, and full Teach Mode redaction',
      (tester) async {
        final repo = InMemoryAttendanceFollowUpRepository(
          grants: {'uid_claire': claireGrant, 'uid_grace': graceOfficeGrant},
        );
        final claireSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final graceSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final osCtrl = GradeFlowOSController();

        await tester.runAsync(() async {
          await claireSvc.bindForUid('uid_claire');
          await graceSvc.bindForUid('uid_grace');
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await claireSvc.recordLessonAttendance(
            classId: '7b-sci',
            className: '7B Science',
            dateIso: '2026-12-02',
            period: 'P2',
            studentCode: 'STU07',
            studentDisplayName: 'Maya Lin',
            status: LessonAttendanceStatus.absent,
          );
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        // Teacher role is denied Office View.
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AttendanceFollowUpService>.value(
                value: claireSvc,
              ),
              ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
            ],
            child: const MaterialApp(
              home: Scaffold(body: AttendanceOfficeWorkspace()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('office-access-denied')), findsOneWidget);
        expect(find.textContaining('Maya Lin'), findsNothing);

        // Office role sees Maya Lin (in queue & detail) and marks as handled neutrally.
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AttendanceFollowUpService>.value(
                value: graceSvc,
              ),
              ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
            ],
            child: const MaterialApp(
              home: Scaffold(body: AttendanceOfficeWorkspace()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Maya Lin'), findsWidgets);
        await tester.tap(find.text('Mark as handled'));
        await tester.pumpAndSettle();
        expect(find.text('Handled'), findsWidgets);

        // Teach Mode hides ALL sensitive attendance names & statuses completely.
        osCtrl.setSurface(OSSurface.teach);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('office-teach-mode-redacted')),
          findsOneWidget,
        );
        expect(find.textContaining('Maya Lin'), findsNothing);

        claireSvc.dispose();
        graceSvc.dispose();
        osCtrl.dispose();
        repo.dispose();
      },
    );

    test(
      '3. Phase 1 connected journey: reply + handled persists across teacher reload, correction reopens same canonical record without duplication, and Teacher B / School B are denied',
      () async {
        final repo = InMemoryAttendanceFollowUpRepository(
          grants: {
            'uid_claire': claireGrant,
            'uid_grace': graceOfficeGrant,
            'uid_sam': samOtherTeacherGrant,
            'uid_kai': kaiOtherSchoolGrant,
          },
        );
        final claireSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final graceSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final samSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final kaiSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);

        await claireSvc.bindForUid('uid_claire');
        await graceSvc.bindForUid('uid_grace');
        await samSvc.bindForUid('uid_sam');
        await kaiSvc.bindForUid('uid_kai');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Teacher A reports late + private note.
        final rec = await claireSvc.recordLessonAttendance(
          classId: 'j2a-sci',
          className: 'J2A Science',
          dateIso: '2027-01-06',
          period: 'P6',
          studentCode: 'STU14',
          studentDisplayName: 'Alex Chen',
          status: LessonAttendanceStatus.late,
          privateTeacherNote: 'Teacher A private context only.',
        );
        expect(rec, isNotNull);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Office sees record, replies, and marks handled.
        expect(graceSvc.records.length, 1);
        final replied = await graceSvc.sendFollowUpReply(
          'Received by Academic Affairs office.',
          recordKey: rec!.recordKey,
        );
        expect(replied, isTrue);
        final marked = await graceSvc.markHandled(rec.recordKey);
        expect(marked, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Teacher A reloads (fresh service bound to same repository) and sees
        // the exact same handled status and office reply.
        final claireReloaded =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        await claireReloaded.bindForUid('uid_claire');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(claireReloaded.records.length, 1);
        expect(claireReloaded.records.single.recordKey, rec.recordKey);
        expect(
          claireReloaded.records.single.followUpStatus,
          OfficeFollowUpStatus.handled,
        );
        expect(
          claireReloaded.records.single.neutralStatusSummary,
          contains('Handled by Grace Office'),
        );
        expect(
          claireReloaded.records.single.neutralStatusSummary.toLowerCase(),
          isNot(contains('official register')),
        );
        expect(claireReloaded.selectedMessages.length, 1);
        expect(
          claireReloaded.selectedMessages.single.body,
          'Received by Academic Affairs office.',
        );

        // Teacher A corrects status on the same lesson/student -> reopens the
        // SAME canonical record with incremented revision and zero duplicates.
        final corrected = await claireReloaded.recordLessonAttendance(
          classId: 'j2a-sci',
          className: 'J2A Science',
          dateIso: '2027-01-06',
          period: 'P6',
          studentCode: 'STU14',
          studentDisplayName: 'Alex Chen',
          status: LessonAttendanceStatus.absent,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(corrected?.recordKey, rec.recordKey);
        expect(corrected?.revision, 2);
        expect(graceSvc.records.length, 1);
        expect(graceSvc.records.single.status, LessonAttendanceStatus.absent);
        expect(
          graceSvc.records.single.followUpStatus,
          OfficeFollowUpStatus.open,
        );
        expect(graceSvc.openFollowUpCount, 1);

        // Correcting to present keeps the same single canonical record and
        // removes it from active late/absent follow-ups.
        final correctedPresent = await claireReloaded.recordLessonAttendance(
          classId: 'j2a-sci',
          className: 'J2A Science',
          dateIso: '2027-01-06',
          period: 'P6',
          studentCode: 'STU14',
          studentDisplayName: 'Alex Chen',
          status: LessonAttendanceStatus.present,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(correctedPresent?.recordKey, rec.recordKey);
        expect(correctedPresent?.revision, 3);
        expect(graceSvc.records.length, 1);
        expect(graceSvc.followUpRecords, isEmpty);

        // Teacher B (same school) and School B admin see ZERO records and
        // cannot read Teacher A's private note.
        expect(samSvc.canAccessOfficeView, isFalse);
        expect(samSvc.records, isEmpty);
        expect(await samSvc.loadMyPrivateNote(rec.recordKey), isNull);
        expect(kaiSvc.records, isEmpty);
        expect(await kaiSvc.loadMyPrivateNote(rec.recordKey), isNull);
        expect(await graceSvc.loadMyPrivateNote(rec.recordKey), isNull);
        expect(
          (await claireReloaded.loadMyPrivateNote(rec.recordKey))?.note,
          'Teacher A private context only.',
        );

        claireSvc.dispose();
        claireReloaded.dispose();
        graceSvc.dispose();
        samSvc.dispose();
        kaiSvc.dispose();
        repo.dispose();
      },
    );

    testWidgets(
      '4. V2 Office Inbox supports EN / Traditional Chinese toggle on desktop and mobile viewports without overflow',
      (tester) async {
        final repo = InMemoryAttendanceFollowUpRepository(
          grants: {
            'uid_claire': claireGrant,
            'uid_grace': graceOfficeGrant,
          },
        );
        final claireSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final graceSvc =
            AttendanceFollowUpService(repository: repo, useCloudBackend: true);
        final osCtrl = GradeFlowOSController();

        await tester.runAsync(() async {
          await claireSvc.bindForUid('uid_claire');
          await graceSvc.bindForUid('uid_grace');
          await Future<void>.delayed(const Duration(milliseconds: 20));
          final rec = await claireSvc.recordLessonAttendance(
            classId: 'j2a-sci',
            className: 'J2A Science',
            dateIso: '2027-01-06',
            period: 'P6',
            studentCode: 'STU14',
            studentDisplayName: 'Maya Lin',
            status: LessonAttendanceStatus.late,
          );
          await graceSvc.sendFollowUpReply(
            'Office noted arrival time.',
            recordKey: rec!.recordKey,
          );
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        // Desktop viewport (1280x800) + EN -> ZH toggle
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AttendanceFollowUpService>.value(
                value: graceSvc,
              ),
              ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: AttendanceOfficeWorkspace(
                  onBackToInbox: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Office Inbox'), findsOneWidget);
        expect(find.text('Academic Affairs'), findsOneWidget);
        expect(find.textContaining('Not the official register'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('office-locale-toggle')));
        await tester.pumpAndSettle();
        expect(find.text('行政收件匣'), findsOneWidget);
        expect(find.text('教務處'), findsOneWidget);
        expect(find.textContaining('非正式官方點名冊'), findsOneWidget);

        // Mobile viewport (390x844): queue -> detail drill-in & back
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(find.text('行政收件匣'), findsOneWidget);
        await tester.tap(find.text('Maya Lin').first);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('office-mobile-back-btn')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('office-mobile-back-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('office-mobile-back-btn')),
          findsNothing,
        );

        claireSvc.dispose();
        graceSvc.dispose();
        osCtrl.dispose();
        repo.dispose();
      },
    );
  });
}
