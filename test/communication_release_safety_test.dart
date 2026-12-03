import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/repositories/staff_space_repository.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/services/staff_space_service.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';

const grant = NoticeAccessGrant(
    uid: 'teacher',
    schoolKey: 'school',
    displayName: 'Synthetic',
    role: NoticeStaffRole.teacher,
    audienceIds: ['all-staff'],
    canPublishAudiences: []);

class DelayedPdfRepository extends InMemoryStaffSpaceRepository {
  DelayedPdfRepository() : super(grants: {'teacher': grant});
  final result = Completer<Uint8List?>();
  @override
  Future<Uint8List?> loadDocumentPdfBytes(
          {required NoticeAccessGrant grant,
          required CanonicalStaffDocument document}) =>
      result.future;
}

void main() {
  test('an in-flight PDF result cannot enter a signed-out session', () async {
    final repo = DelayedPdfRepository();
    final service = StaffSpaceService(repository: repo, useCloudBackend: true);
    await service.bindForUid('teacher');
    final doc = CanonicalStaffDocument(
        docId: 'pdf',
        schoolKey: 'school',
        displayTitle: 'Synthetic',
        rawFileName: 'test.pdf',
        versionLabel: 'v1',
        pageCount: 1,
        audienceIds: ['all-staff'],
        spaceIds: [],
        classIds: [],
        uploadedByName: 'Synthetic',
        updatedAt: DateTime(2026),
        summaryText: '');
    final request = service.loadDocumentPdfBytes(doc);
    await service.bindForUid(null);
    repo.result.complete(Uint8List.fromList([37, 80, 68, 70]));
    expect(await request, isNull);
    service.dispose();
  });

  test('clearing a private attendance note persists the empty note', () async {
    final repo =
        InMemoryAttendanceFollowUpRepository(grants: {'teacher': grant});
    final service =
        AttendanceFollowUpService(repository: repo, useCloudBackend: true);
    await service.bindForUid('teacher');
    Future<AttendanceFollowUpRecord?> save(String note) =>
        service.recordLessonAttendance(
            classId: 'class',
            className: 'Synthetic',
            dateIso: '2026-12-03',
            period: 'P1',
            studentCode: '1',
            studentDisplayName: 'Fictional',
            status: LessonAttendanceStatus.late,
            privateTeacherNote: note);
    final rec = await save('Private original');
    await save('');
    expect((await service.loadMyPrivateNote(rec!.recordKey))?.note, '');
    service.dispose();
  });
}
