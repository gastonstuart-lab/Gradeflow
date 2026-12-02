import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/staff_spaces_documents_workspace.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/repositories/staff_space_repository.dart';
import 'package:gradeflow/services/staff_space_service.dart';

void main() {
  const claireGrant = NoticeAccessGrant(
    uid: 'uid_claire',
    schoolKey: 'school-a',
    displayName: 'Claire Lin',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'science-dept', 'class-7b'],
    canPublishAudiences: [],
  );
  const samGrant = NoticeAccessGrant(
    uid: 'uid_sam',
    schoolKey: 'school-a',
    displayName: 'Sam Wu',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff', 'math-dept'],
    canPublishAudiences: [],
  );

  final now = DateTime(2026, 12, 2, 10, 0);
  final scienceSpace = StaffSpace(
    spaceId: 'science-dept',
    schoolKey: 'school-a',
    kind: StaffSpaceKind.department,
    name: 'Science Department',
    audienceId: 'science-dept',
    description: 'Lab planning & rubrics',
    lastMessagePreview: '',
    lastMessageAt: now,
    lastSenderUid: '',
  );
  final class7bSpace = StaffSpace(
    spaceId: 'class-7b',
    schoolKey: 'school-a',
    kind: StaffSpaceKind.classSpace,
    name: 'Grade 7 Science · 7B Staff',
    audienceId: 'class-7b',
    classId: '7b-sci',
    description: '7B teaching team',
    lastMessagePreview: '',
    lastMessageAt: now,
    lastSenderUid: '',
  );
  final canonicalDoc = CanonicalStaffDocument(
    docId: 'doc_lab3_rubric_v2',
    schoolKey: 'school-a',
    displayTitle: 'Lab 3 Safety & Rubric (v2)',
    rawFileName: '7B_Lab3_Safety_and_Rubric_v2.pdf',
    versionLabel: 'v2',
    pageCount: 2,
    audienceIds: const ['science-dept', 'class-7b'],
    spaceIds: const ['science-dept', 'class-7b'],
    classIds: const ['7b-sci'],
    uploadedByName: 'Mei Chen',
    updatedAt: now,
    summaryText: 'Updated goggles checklist and grading rubric.',
    previewPages: const [
      'Page 1: Safety goggles required for all bench stations.',
      'Page 2: Rubric criteria A-D for Lab 3.',
    ],
  );

  group('Communication Centre Slice C — Department/Class Spaces & Canonical PDFs', () {
    test(
      '1. Scoped access & canonical document identity across Department, Class 7B, and Documents',
      () async {
        final repo = InMemoryStaffSpaceRepository(
          grants: {'uid_claire': claireGrant, 'uid_sam': samGrant},
          spaces: [scienceSpace, class7bSpace],
          documents: [canonicalDoc],
        );
        final claireSvc =
            StaffSpaceService(repository: repo, useCloudBackend: true);
        final samSvc =
            StaffSpaceService(repository: repo, useCloudBackend: true);

        await claireSvc.bindForUid('uid_claire');
        await samSvc.bindForUid('uid_sam');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Claire sees both Science spaces and the exact same canonical document
        // across Department space, Class 7B resources, and Documents list.
        expect(claireSvc.spaces.length, 2);
        expect(claireSvc.documents.length, 1);
        final fromDept = claireSvc.documentsForSpace('science-dept').single;
        final fromClass = claireSvc.documentsForClass('7b-sci').single;
        final fromDocs = claireSvc.findDocumentById('doc_lab3_rubric_v2');
        expect(fromDept.docId, equals(fromClass.docId));
        expect(fromClass.docId, equals(fromDocs!.docId));

        // Math-only teacher Sam sees ZERO Science spaces and ZERO Science docs.
        expect(samSvc.spaces, isEmpty);
        expect(samSvc.documents, isEmpty);

        // Idempotent space message send (duplicate clientMessageId produces 1 message).
        claireSvc.selectSpace('science-dept');
        await claireSvc.sendMessage('Lab 3 benches ready', clientMessageId: 's_1');
        await claireSvc.sendMessage('Lab 3 benches ready', clientMessageId: 's_1');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(claireSvc.selectedMessages.length, 1);

        claireSvc.dispose();
        samSvc.dispose();
        repo.dispose();
      },
    );

    testWidgets(
      '2. Department -> canonical PDF reader -> Details (raw filename) -> Back + Teach Mode redaction',
      (tester) async {
        final repo = InMemoryStaffSpaceRepository(
          grants: {'uid_claire': claireGrant},
          spaces: [scienceSpace, class7bSpace],
          documents: [canonicalDoc],
        );
        final svc = StaffSpaceService(repository: repo, useCloudBackend: true);
        final osCtrl = GradeFlowOSController();
        await tester.runAsync(() async {
          await svc.bindForUid('uid_claire');
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<StaffSpaceService>.value(value: svc),
              ChangeNotifierProvider<GradeFlowOSController>.value(value: osCtrl),
            ],
            child: const MaterialApp(
              home: Scaffold(body: StaffSpacesWorkspace()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Raw filename is hidden on everyday surface; readable title is shown.
        expect(find.text('Lab 3 Safety & Rubric (v2)'), findsOneWidget);
        expect(find.text('7B_Lab3_Safety_and_Rubric_v2.pdf'), findsNothing);

        // Open expanded readable PDF modal from Department space resource chip.
        await tester.tap(find.byKey(const ValueKey('space-resource-doc_lab3_rubric_v2')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('doc-reader-title')), findsOneWidget);
        expect(find.textContaining('Safety goggles required'), findsOneWidget);

        // Open on-demand Details modal -> raw filename and visibility summary shown.
        await tester.tap(find.byKey(const ValueKey('doc-details-btn')));
        await tester.pumpAndSettle();
        expect(
          find.text('File name: 7B_Lab3_Safety_and_Rubric_v2.pdf'),
          findsOneWidget,
        );
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        // Close reader via Back button.
        await tester.tap(find.byKey(const ValueKey('doc-reader-close-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('doc-reader-title')), findsNothing);

        // Teach Mode redacts staff spaces completely.
        osCtrl.setSurface(OSSurface.teach);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('spaces-teach-mode-redacted')),
          findsOneWidget,
        );

        svc.dispose();
        osCtrl.dispose();
        repo.dispose();
      },
    );
  });
}
