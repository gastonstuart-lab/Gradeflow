import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _cached =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNwzO4BAAIpATkfxV4KAAAAAElFTkSuQmCC';
const _new =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOILsgGAAJgATfahbrCAAAAAElFTkSuQmCC';
const _id = 'synthetic-teacher';
const _key = 'teacher_appearance_payload_v2_$_id';

class _Auth extends AuthService {
  @override
  bool get isAuthenticated => true;

  @override
  User get currentUser => User(
        userId: _id,
        email: 'synthetic@example.invalid',
        fullName: 'Synthetic Teacher',
        createdAt: DateTime.utc(2020),
        updatedAt: DateTime.utc(2020),
      );
}

class _DelayedCloud implements UserAppearanceCloudStore {
  final request = Completer<void>();
  final result = Completer<Map<String, dynamic>?>();
  final saveComplete = Completer<void>();

  @override
  Future<Map<String, dynamic>?> load(String userId) {
    if (!request.isCompleted) request.complete();
    return result.future;
  }

  @override
  Future<void> save(String userId, Map<String, dynamic> payload) async {
    if (!saveComplete.isCompleted) saveComplete.complete();
  }
}

Map<String, dynamic> _payload(String image, DateTime updatedAt) => {
      'schemaVersion': 2,
      'background': 'custom',
      'customImageBase64': image,
      'updatedAt': updatedAt.toIso8601String(),
    };

Future<void> _flush() => Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('delayed older cloud photo cannot replace a new local selection',
      () async {
    SharedPreferences.setMockInitialValues({
      _key: jsonEncode(_payload(_cached, DateTime.utc(2020, 1, 1))),
    });
    final cloud = _DelayedCloud();
    final auth = _Auth();
    final appearance = TeacherAppearanceController(cloudStore: cloud);
    addTearDown(appearance.dispose);
    addTearDown(auth.dispose);
    appearance.syncAuth(auth);
    await cloud.request.future;
    expect(appearance.customImageBytes, orderedEquals(base64Decode(_cached)));

    appearance.setCustomBackgroundBytes(base64Decode(_new));
    await cloud.saveComplete.future;
    cloud.result.complete(_payload(_cached, DateTime.utc(2020, 1, 2)));
    await _flush();

    expect(appearance.customImageBytes, orderedEquals(base64Decode(_new)));
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString(_key)!) as Map<String, dynamic>;
    expect(saved['customImageBase64'], _new);
  });

  test('a newer cloud photo still replaces an unchanged stale device cache',
      () async {
    SharedPreferences.setMockInitialValues({
      _key: jsonEncode(_payload(_cached, DateTime.utc(2020, 1, 1))),
    });
    final cloud = _DelayedCloud();
    final auth = _Auth();
    final appearance = TeacherAppearanceController(cloudStore: cloud);
    addTearDown(appearance.dispose);
    addTearDown(auth.dispose);
    appearance.syncAuth(auth);
    await cloud.request.future;
    expect(appearance.customImageBytes, orderedEquals(base64Decode(_cached)));
    cloud.result.complete(_payload(_new, DateTime.utc(2020, 1, 2)));
    await _flush();
    expect(appearance.customImageBytes, orderedEquals(base64Decode(_new)));
  });
}
