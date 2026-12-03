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

  group('Communication Centre Slice D — Restricted Attendance Follow-Up & Office View', () {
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
        expect(find.text('Handled'), findsOneWidget);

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
  });
}
