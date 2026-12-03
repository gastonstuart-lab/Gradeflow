// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/repositories/direct_message_repository.dart';
import 'package:gradeflow/repositories/grading_period_repository.dart';
import 'package:gradeflow/repositories/school_notice_repository.dart';
import 'package:gradeflow/repositories/staff_space_repository.dart';
import 'package:gradeflow/services/emulator_classroom_participation.dart';
import 'package:gradeflow/services/grading_period_ui_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ThrowingDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _ThrowingDocRef(this.code);

  final String code;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) {
    throw FirebaseException(plugin: 'cloud_firestore', code: code);
  }
}

class _ThrowingCollectionRef extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _ThrowingCollectionRef(this.code);

  final String code;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _ThrowingDocRef(code);
}

class _ThrowingFirestore extends Fake implements FirebaseFirestore {
  _ThrowingFirestore(this.code);

  final String code;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _ThrowingCollectionRef(code);
}

class _FailingPeriodRepository implements GradingPeriodRepository {
  @override
  String get ownerId => 'owner-1';

  @override
  Future<GradingPeriodBook?> load(String classId) async {
    throw FirebaseException(plugin: 'cloud_functions', code: 'not-found');
  }

  @override
  Future<void> compareAndSet(GradingPeriodBook book,
          {required int? expectedRevision}) =>
      throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('production Hosting-only defaults keep inactive backend flags disabled',
      () {
    expect(EmulatorClassroomParticipation.cloudEnabledFlag, isFalse);
    expect(EmulatorClassroomParticipation.cloudPeriodsFlag, isFalse);
    expect(EmulatorClassroomParticipation.enabled, isFalse);
    expect(EmulatorClassroomParticipation.periodsAvailable, isFalse);
  });

  test(
      'all Communication repositories degrade permission-denied on closed production rules to null grant',
      () async {
    final deniedFs = _ThrowingFirestore('permission-denied');
    expect(
      await FirestoreSchoolNoticeRepository(firestore: deniedFs)
          .loadAccessGrant(uid: 'u1'),
      isNull,
    );
    expect(
      await FirestoreDirectMessageRepository(firestore: deniedFs)
          .loadAccessGrant('u1'),
      isNull,
    );
    expect(
      await FirestoreStaffSpaceRepository(firestore: deniedFs)
          .loadAccessGrant('u1'),
      isNull,
    );
    expect(
      await FirestoreAttendanceFollowUpRepository(firestore: deniedFs)
          .loadAccessGrant('u1'),
      isNull,
    );

    // Non-permission infrastructure errors still surface for diagnostics.
    final offlineFs = _ThrowingFirestore('unavailable');
    await expectLater(
      () => FirestoreSchoolNoticeRepository(firestore: offlineFs)
          .loadAccessGrant(uid: 'u1'),
      throwsA(isA<FirebaseException>()
          .having((e) => e.code, 'code', 'unavailable')),
    );
  });

  test(
      'GradingPeriodUiController surfaces teacher-safe message without emulator jargon on backend error',
      () async {
    SharedPreferences.setMockInitialValues({});
    final controller =
        GradingPeriodUiController(_FailingPeriodRepository(), 'class-1');
    addTearDown(controller.dispose);
    await controller.initialize();
    expect(controller.book, isNull);
    expect(controller.error, isNotNull);
    expect(controller.error!.toLowerCase(), isNot(contains('emulator')));
    expect(controller.error!, contains('safe and editable'));
  });
}
