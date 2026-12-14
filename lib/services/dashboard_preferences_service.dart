import 'dart:convert';

import 'package:gradeflow/services/user_cloud_list_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DashboardPreferencesService {
  const DashboardPreferencesService();

  String scopedKey({
    required String baseKey,
    required String userId,
  }) {
    return '$baseKey:$userId';
  }

  Future<String?> readScopedString({
    required String scopedKey,
    String? legacyKey,
    String? migrationFlagKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final scopedValue = prefs.getString(scopedKey);
    if (scopedValue != null) {
      return scopedValue;
    }

    if (legacyKey == null || migrationFlagKey == null) {
      return null;
    }

    final alreadyMigrated = prefs.getBool(migrationFlagKey) ?? false;
    if (alreadyMigrated) {
      return null;
    }

    final legacyValue = prefs.getString(legacyKey);
    if (legacyValue == null) {
      return null;
    }

    await prefs.setString(scopedKey, legacyValue);
    await prefs.setBool(migrationFlagKey, true);
    await prefs.remove(legacyKey);
    return legacyValue;
  }

  Future<List<dynamic>> readScopedJsonList({
    required String scopedKey,
    String? legacyKey,
    String? migrationFlagKey,
  }) async {
    final raw = await readScopedString(
      scopedKey: scopedKey,
      legacyKey: legacyKey,
      migrationFlagKey: migrationFlagKey,
    );
    if (raw == null || raw.trim().isEmpty) {
      return const <dynamic>[];
    }

    final decoded = jsonDecode(raw);
    if (decoded is List<dynamic>) {
      return decoded;
    }
    return const <dynamic>[];
  }

  Future<void> writeString({
    required String key,
    required String? value,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final saved = value == null
          ? await prefs.remove(key)
          : await prefs.setString(key, value);
      if (!saved) throw StateError('Local preferences could not be saved.');
    } catch (_) {
      // SharedPreferences updates its cache before the platform acknowledges
      // the write. Reload after failure so an unsaved value is not read as saved.
      await prefs.reload();
      rethrow;
    }
  }

  Future<void> writeJsonList({
    required String key,
    required List<Object?> items,
  }) async {
    await writeString(key: key, value: jsonEncode(items));
  }

  Future<List<Map<String, dynamic>>> readSyncedReminders({
    required String userId,
    String legacyKey = 'dashboard_reminders',
    String migrationFlagKey = 'dashboard_reminders_migrated_v1',
    UserCloudListSync cloudSync = const UserCloudListSync(),
  }) {
    final key = scopedKey(baseKey: 'dashboard_reminders_v1', userId: userId);
    return cloudSync.load(
      userId: userId,
      localKey: key,
      collection: 'preferences',
      docId: 'dashboardReminders',
      legacyLocalKey: legacyKey,
      migrationFlagKey: migrationFlagKey,
    );
  }

  Future<void> writeSyncedReminders({
    required String userId,
    required List<Object?> items,
    UserCloudListSync cloudSync = const UserCloudListSync(),
  }) {
    final key = scopedKey(baseKey: 'dashboard_reminders_v1', userId: userId);
    final normalized = [
      for (final raw in items)
        if (raw is Map) Map<String, dynamic>.from(raw),
    ];
    return cloudSync.save(
      userId: userId,
      localKey: key,
      collection: 'preferences',
      docId: 'dashboardReminders',
      items: normalized,
    );
  }
}
