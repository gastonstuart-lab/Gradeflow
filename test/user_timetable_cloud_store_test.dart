import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/models/class.dart' as school;
import 'package:gradeflow/repositories/user_timetable_cloud_store.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';

class _InMemoryTimetableCloudStore extends UserTimetableCloudStore {
  final Map<String, Map<String, dynamic>> docs = {};

  @override
  Future<List<Map<String, dynamic>>?> load(String userId) async {
    return FirestoreUserTimetableCloudStore.parseMinimizedPayload(
      docs[userId],
      expectedUserId: userId,
    );
  }

  @override
  Future<void> save(
    String userId,
    List<Map<String, dynamic>> versions,
    String? selectedId,
  ) async {
    docs[userId] = FirestoreUserTimetableCloudStore.buildMinimizedPayload(
      userId: userId,
      versions: versions,
      selectedId: selectedId,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const csvTimetable =
      'Time,Monday,Tuesday,Wednesday,Thursday,Friday\n'
      '08:10-09:00,Science 2B,English 1A,Science 2B,English 1A,Science 2B\n';

  List<school.Class> teacherClasses(String teacherId) {
    final now = DateTime.utc(2026, 12, 1);
    return [
      school.Class(
        classId: 'class-sci-2b',
        className: 'Science 2B',
        subject: 'Science',
        schoolYear: '2026-2027',
        term: 'Fall',
        teacherId: teacherId,
        createdAt: now,
        updatedAt: now,
      ),
      school.Class(
        classId: 'class-eng-1a',
        className: 'English 1A',
        subject: 'English',
        schoolYear: '2026-2027',
        term: 'Fall',
        teacherId: teacherId,
        createdAt: now,
        updatedAt: now,
      ),
    ];
  }

  const classMatches = {
    'Science 2B': 'class-sci-2b',
    'English 1A': 'class-eng-1a',
  };

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('cloud sync strips raw workbook bytes and hydrates a fresh device', () async {
    final cloud = _InMemoryTimetableCloudStore();
    final service = HomeWeeklyTimetableService(cloudStore: cloud);

    await service.importForTeacher(
      userId: 'teacher-uid-1',
      filename: 'fall-schedule.csv',
      bytes: Uint8List.fromList(utf8.encode(csvTimetable)),
      classMatches: classMatches,
      availableClasses: teacherClasses('teacher-uid-1'),
    );

    final stored = cloud.docs['teacher-uid-1'];
    expect(stored, isNotNull);
    expect(stored!['schemaVersion'], 1);
    expect(stored['ownerId'], 'teacher-uid-1');

    final storedVersion = (stored['versions'] as List).single as Map<String, dynamic>;
    expect(storedVersion.containsKey('base64'), isFalse);
    expect(storedVersion.containsKey('mimeType'), isFalse);
    expect((storedVersion['lessons'] as List).length, 5);

    // Simulate signing in on a brand-new browser/device with empty local storage.
    SharedPreferences.setMockInitialValues({});
    final reopened = await service.loadSelected('teacher-uid-1');
    expect(reopened, isNotNull);
    expect(reopened!.name, 'fall-schedule.csv');
    expect(reopened.classes.length, 5);
    expect(reopened.classes.first.title, 'Science 2B');
  });

  test('parseMinimizedPayload rejects mismatched ownerId', () {
    final payload = FirestoreUserTimetableCloudStore.buildMinimizedPayload(
      userId: 'teacher-a',
      versions: [
        {
          'id': 'v1',
          'name': 'fall.csv',
          'uploadedAt': '2026-12-01T00:00:00Z',
          'lessons': [
            {'title': 'Math 1A', 'day': 0, 'start': 490, 'end': 540},
          ],
        }
      ],
      selectedId: 'v1',
    );

    expect(
      FirestoreUserTimetableCloudStore.parseMinimizedPayload(
        payload,
        expectedUserId: 'teacher-b',
      ),
      isNull,
    );
    expect(
      FirestoreUserTimetableCloudStore.parseMinimizedPayload(
        payload,
        expectedUserId: 'teacher-a',
      ),
      hasLength(1),
    );
  });

  test('deleting a version updates cloud sync state', () async {
    final cloud = _InMemoryTimetableCloudStore();
    final service = HomeWeeklyTimetableService(cloudStore: cloud);

    await service.importForTeacher(
      userId: 'teacher-uid-2',
      filename: 'v1.csv',
      bytes: Uint8List.fromList(utf8.encode(csvTimetable)),
      classMatches: classMatches,
      availableClasses: teacherClasses('teacher-uid-2'),
    );
    final state = await service.loadVersionState('teacher-uid-2');
    expect(state.selectedId, isNotNull);

    await service.changeVersion(
      'teacher-uid-2',
      versionId: state.selectedId!,
      delete: true,
    );

    expect((cloud.docs['teacher-uid-2']!['versions'] as List), isEmpty);
    expect(cloud.docs['teacher-uid-2']!['selectedId'], isNull);
  });
}
