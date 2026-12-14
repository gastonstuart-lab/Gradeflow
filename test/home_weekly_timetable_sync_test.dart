import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/repositories/user_timetable_cloud_store.dart';
import 'package:gradeflow/services/authenticated_equipment_gateway.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryTimetableCloudStore extends UserTimetableCloudStore {
  final Map<String, List<Map<String, dynamic>>> versionsByUser = {};
  final Map<String, String?> selectedByUser = {};
  int saveCount = 0;

  @override
  Future<List<Map<String, dynamic>>?> load(String userId) async {
    final existing = versionsByUser[userId];
    if (existing == null) return null;
    return [for (final v in existing) Map<String, dynamic>.from(v)];
  }

  @override
  Future<void> save(
    String userId,
    List<Map<String, dynamic>> versions,
    String? selectedId,
  ) async {
    saveCount++;
    versionsByUser[userId] = [
      for (final v in versions)
        {...Map<String, dynamic>.from(v), 'selected': v['id'] == selectedId},
    ];
    selectedByUser[userId] = selectedId;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('populated local timetable seeds cloud and loads on school desktop',
      () async {
    final cloud = _InMemoryTimetableCloudStore();
    final service = HomeWeeklyTimetableService(cloudStore: cloud);

    // Pre-existing populated local timetable on Device A (never uploaded yet).
    const existingVersion = {
      'id': 'tt-1',
      'name': 'Term 1 Timetable.xlsx',
      'uploadedAt': '2026-12-10T08:00:00.000Z',
      'selected': true,
      'lessons': [
        {
          'day': 0,
          'start': 510,
          'end': 560,
          'title': 'Year 8 Math',
          'classId': 'class-8a',
          'room': 'B201',
        },
      ],
    };
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'dashboard_timetables_v1:teacher-1',
      '[{"id":"tt-1","name":"Term 1 Timetable.xlsx","uploadedAt":"2026-12-10T08:00:00.000Z","selected":true,"lessons":[{"day":0,"start":510,"end":560,"title":"Year 8 Math","classId":"class-8a","room":"B201"}]}]',
    );

    // Loading on Device A preserves existing timetable and seeds cloud.
    final deviceAVersions = await service.loadVersions('teacher-1');
    expect(deviceAVersions, hasLength(1));
    expect(deviceAVersions.single['name'], existingVersion['name']);
    expect(cloud.saveCount, 1);

    // Opening on school desktop (fresh SharedPreferences) pulls from cloud.
    SharedPreferences.setMockInitialValues({});
    final desktopSelected = await service.loadSelected('teacher-1');
    expect(desktopSelected, isNotNull);
    expect(desktopSelected!.name, 'Term 1 Timetable.xlsx');
    expect(desktopSelected.classes, hasLength(1));
    expect(desktopSelected.classes.single.title, 'Year 8 Math');
  });

  test('desktop with older local timetable merges cloud timetable', () async {
    final cloud = _InMemoryTimetableCloudStore();
    cloud.versionsByUser['teacher-1'] = [
      {
        'id': 'tt-cloud',
        'name': 'Updated Term 1.xlsx',
        'uploadedAt': '2026-12-14T08:00:00.000Z',
        'selected': true,
        'lessons': [
          {
            'day': 1,
            'start': 540,
            'end': 590,
            'title': 'Year 9 Science',
            'classId': 'class-9s',
          },
        ],
      },
    ];

    SharedPreferences.setMockInitialValues({
      'dashboard_timetables_v1:teacher-1':
          '[{"id":"tt-old","name":"Old Timetable.xlsx","uploadedAt":"2026-11-01T08:00:00.000Z","selected":true,"lessons":[]}]',
    });

    final service = HomeWeeklyTimetableService(cloudStore: cloud);
    final merged = await service.loadVersions('teacher-1');

    expect(merged.map((v) => v['id']), containsAll(['tt-cloud', 'tt-old']));
    final selected = merged.where((v) => v['selected'] == true).toList();
    expect(selected, hasLength(1));
    expect(selected.single['id'], 'tt-cloud');
  });

  test('gateway preserves specific server denial reasons', () {
    final specific = AuthenticatedEquipmentGateway.mapFunctionsException(
      FirebaseFunctionsException(
        code: 'permission-denied',
        message: 'Pick up during a reserved open school period.',
        details: {'equipmentCode': 'denied'},
      ),
    );
    expect(specific.code, 'denied');
    expect(
      specific.message,
      'Pick up during a reserved open school period.',
    );

    final generic = AuthenticatedEquipmentGateway.mapFunctionsException(
      FirebaseFunctionsException(
        code: 'permission-denied',
        message: 'PERMISSION_DENIED',
      ),
    );
    expect(generic.code, 'denied');
    expect(
      generic.message,
      'Your equipment access is unavailable. Reopen Equipment Centre.',
    );
  });
}
