import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/class_note_item.dart';
import 'package:gradeflow/models/class_schedule_item.dart';
import 'package:gradeflow/services/class_note_service.dart';
import 'package:gradeflow/services/class_schedule_service.dart';
import 'package:gradeflow/services/dashboard_preferences_service.dart';
import 'package:gradeflow/services/user_cloud_list_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryUserCloudDocStore extends UserCloudDocStore {
  _InMemoryUserCloudDocStore({required this.signedInUserId});

  String? signedInUserId;
  final Map<String, Map<String, dynamic>> docs = {};

  String _path(String userId, String collection, String docId) =>
      '$userId/$collection/$docId';

  @override
  bool canSyncFor(String userId) =>
      signedInUserId != null && signedInUserId == userId;

  @override
  Future<Map<String, dynamic>?> readDoc({
    required String userId,
    required String collection,
    required String docId,
  }) async {
    final doc = docs[_path(userId, collection, docId)];
    if (doc == null) return null;
    return Map<String, dynamic>.from(doc);
  }

  @override
  Future<void> writeDoc({
    required String userId,
    required String collection,
    required String docId,
    required Map<String, dynamic> payload,
  }) async {
    docs[_path(userId, collection, docId)] = Map<String, dynamic>.from(payload);
  }

  @override
  Future<void> deleteDoc({
    required String userId,
    required String collection,
    required String docId,
  }) async {
    docs.remove(_path(userId, collection, docId));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('reminders, tasks, and calendar items sync across devices', () async {
    final cloud = _InMemoryUserCloudDocStore(signedInUserId: 'teacher-1');
    final sync = UserCloudListSync(cloudStore: cloud);
    const prefsService = DashboardPreferencesService();

    // Device A saves a task and a calendar event.
    await prefsService.writeSyncedReminders(
      userId: 'teacher-1',
      cloudSync: sync,
      items: [
        {
          'text': 'Submit Year 8 grades',
          'timestamp': '2026-12-15T00:00:00.000',
          'endDate': null,
          'kind': 'task',
          'done': false,
          'classIds': ['class-a'],
        },
        {
          'text': 'Staff briefing',
          'timestamp': '2026-12-16T00:00:00.000',
          'endDate': '2026-12-16T00:00:00.000',
          'kind': 'school_event',
          'done': false,
          'classIds': null,
        },
      ],
    );

    // Simulate opening on a second device (fresh SharedPreferences).
    SharedPreferences.setMockInitialValues({});
    final loadedOnDesktop = await prefsService.readSyncedReminders(
      userId: 'teacher-1',
      cloudSync: sync,
    );

    expect(loadedOnDesktop, hasLength(2));
    expect(loadedOnDesktop[0]['text'], 'Submit Year 8 grades');
    expect(loadedOnDesktop[0]['kind'], 'task');
    expect(loadedOnDesktop[1]['text'], 'Staff briefing');
    expect(loadedOnDesktop[1]['kind'], 'school_event');
  });

  test('class schedules sync and clear across devices', () async {
    final cloud = _InMemoryUserCloudDocStore(signedInUserId: 'teacher-1');
    final service = ClassScheduleService(
      cloudSync: UserCloudListSync(cloudStore: cloud),
    );

    const item = ClassScheduleItem(
      title: 'Fractions review',
      week: 16,
      details: {'homework': 'Worksheet 4B'},
      room: 'Room 204',
    );

    await service.save('class-a', [item], userId: 'teacher-1');

    // Second device with empty local storage loads from cloud.
    SharedPreferences.setMockInitialValues({});
    final loaded = await service.load('class-a', userId: 'teacher-1');
    expect(loaded, hasLength(1));
    expect(loaded.single.title, 'Fractions review');
    expect(loaded.single.details['homework'], 'Worksheet 4B');

    // Clearing removes from cloud as well.
    await service.clear('class-a', userId: 'teacher-1');
    SharedPreferences.setMockInitialValues({});
    final afterClear = await service.load('class-a', userId: 'teacher-1');
    expect(afterClear, isEmpty);
  });

  test('class notes sync across devices', () async {
    final cloud = _InMemoryUserCloudDocStore(signedInUserId: 'teacher-1');
    final service = ClassNoteService(
      cloudSync: UserCloudListSync(cloudStore: cloud),
    );

    final note = ClassNoteItem(
      id: 'note-1',
      text: 'Bring lab goggles',
      createdAt: DateTime.utc(2026, 12, 14),
      remindAt: DateTime.utc(2026, 12, 15),
      isDone: false,
    );

    await service.save(
      classId: 'class-a',
      userId: 'teacher-1',
      items: [note],
    );

    SharedPreferences.setMockInitialValues({});
    final loaded = await service.load(classId: 'class-a', userId: 'teacher-1');
    expect(loaded, hasLength(1));
    expect(loaded.single.text, 'Bring lab goggles');
  });

  test('existing local-only items merge into cloud on first sync', () async {
    final cloud = _InMemoryUserCloudDocStore(signedInUserId: 'teacher-1');
    cloud.docs['teacher-1/preferences/dashboardReminders'] = {
      'schemaVersion': 1,
      'updatedAt': '2026-12-14T00:00:00.000Z',
      'items': [
        {
          'text': 'Remote task',
          'timestamp': '2026-12-15T00:00:00.000',
          'kind': 'task',
          'done': false,
        },
      ],
    };

    SharedPreferences.setMockInitialValues({
      'dashboard_reminders_v1:teacher-1':
          '[{"text":"Local pre-sync task","timestamp":"2026-12-16T00:00:00.000","kind":"task","done":false}]',
    });

    const prefsService = DashboardPreferencesService();
    final sync = UserCloudListSync(cloudStore: cloud);
    final merged = await prefsService.readSyncedReminders(
      userId: 'teacher-1',
      cloudSync: sync,
    );

    expect(merged.map((e) => e['text']), containsAll([
      'Remote task',
      'Local pre-sync task',
    ]));
    final cloudItems = cloud
        .docs['teacher-1/preferences/dashboardReminders']?['items'] as List?;
    expect(cloudItems, hasLength(2));
  });
}
