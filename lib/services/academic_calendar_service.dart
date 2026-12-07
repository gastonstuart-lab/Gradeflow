import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/academic_calendar.dart';
import 'package:gradeflow/services/dashboard_preferences_service.dart';
import 'package:gradeflow/services/firebase_service.dart';

class AcademicCalendarService {
  static const String _baseKey = 'instructos_academic_calendar_v1';

  const AcademicCalendarService({
    DashboardPreferencesService preferences =
        const DashboardPreferencesService(),
  }) : _preferences = preferences;

  final DashboardPreferencesService _preferences;

  Future<AcademicCalendarConfig> loadForUser(
    String userId, {
    DateTime? now,
  }) async {
    final fallback = AcademicCalendarConfig.defaultsFor(now ?? DateTime.now());
    final cleanUser = userId.trim();
    if (cleanUser.isEmpty) return fallback;

    AcademicCalendarConfig? local;
    final key = _preferences.scopedKey(baseKey: _baseKey, userId: cleanUser);
    final raw = await _preferences.readScopedString(scopedKey: key);
    local = AcademicCalendarConfig.decode(raw);

    if (FirebaseService.isAvailable) {
      try {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid == cleanUser) {
          final snap = await FirebaseFirestore.instance
              .collection('users')
              .doc(cleanUser)
              .collection('preferences')
              .doc('academicCalendar')
              .get();
          final data = snap.data();
          if (snap.exists && data != null) {
            final remote = AcademicCalendarConfig.fromJson(data);
            if (remote != null &&
                (local == null || remote.updatedAt.isAfter(local.updatedAt))) {
              await _preferences.writeString(key: key, value: remote.encode());
              return remote;
            }
          }
        }
      } catch (e) {
        debugPrint('Could not read remote academic calendar: $e');
      }
    }

    return local ?? fallback;
  }

  Future<AcademicCalendarConfig> saveForUser(
    String userId,
    AcademicCalendarConfig config,
  ) async {
    final cleanUser = userId.trim();
    final stamped = config.copyWith(updatedAt: DateTime.now().toUtc());
    if (cleanUser.isEmpty) return stamped;

    final key = _preferences.scopedKey(baseKey: _baseKey, userId: cleanUser);
    await _preferences.writeString(key: key, value: stamped.encode());

    if (FirebaseService.isAvailable) {
      try {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid == cleanUser) {
          await FirebaseFirestore.instance
              .collection('users')
              .doc(cleanUser)
              .collection('preferences')
              .doc('academicCalendar')
              .set(stamped.toJson());
        }
      } catch (e) {
        debugPrint('Could not sync academic calendar to Firestore: $e');
      }
    }
    return stamped;
  }
}
