import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/foundation.dart';
import 'package:gradeflow/services/firebase_service.dart';
import 'package:gradeflow/services/timetable_import_plan.dart';

/// Cloud persistence contract for a teacher's confirmed weekly timetables.
/// Stored strictly under `/users/{userId}/teacherTimetableSync/current` so it
/// inherits the existing private owner-only Firestore security boundary.
abstract class UserTimetableCloudStore {
  const UserTimetableCloudStore();

  Future<List<Map<String, dynamic>>?> load(String userId);

  Future<void> save(
    String userId,
    List<Map<String, dynamic>> versions,
    String? selectedId,
  );
}

class FirestoreUserTimetableCloudStore extends UserTimetableCloudStore {
  const FirestoreUserTimetableCloudStore();

  static const int schemaVersion = 1;
  static const int maxVersions = 12;
  static const int maxPayloadBytes = 180000;

  bool _canUseCloudFor(String userId) {
    if (!FirebaseService.isAvailable) return false;
    final currentUid = fb.FirebaseAuth.instance.currentUser?.uid;
    return currentUid != null && currentUid == userId;
  }

  DocumentReference<Map<String, dynamic>> _docRef(String userId) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .collection('teacherTimetableSync')
          .doc('current');

  /// Minimizes timetable versions for cloud storage: strips raw uploaded file
  /// bytes (`base64`, `mimeType`) and raw spreadsheet grids, regenerating a
  /// clean schedule grid solely from confirmed lessons.
  static Map<String, dynamic> buildMinimizedPayload({
    required String userId,
    required List<Map<String, dynamic>> versions,
    required String? selectedId,
  }) {
    final trimmedVersions = versions.length > maxVersions
        ? versions.sublist(versions.length - maxVersions)
        : versions;

    final minimized = <Map<String, dynamic>>[];
    for (final raw in trimmedVersions) {
      final id = raw['id']?.toString().trim() ?? '';
      final name = raw['name']?.toString().trim() ?? '';
      if (id.isEmpty || name.isEmpty) continue;
      final uploadedAt = raw['uploadedAt']?.toString().trim().isNotEmpty == true
          ? raw['uploadedAt'].toString()
          : DateTime.now().toUtc().toIso8601String();
      final rawLessons = raw['lessons'];
      final lessons = rawLessons is List
          ? rawLessons
              .whereType<Map>()
              .map((l) => Map<String, dynamic>.from(l))
              .toList()
          : <Map<String, dynamic>>[];
      minimized.add({
        'id': id,
        'name': name,
        'uploadedAt': uploadedAt,
        'selected': id == selectedId,
        'lessons': lessons,
        'grid': _safeGridFromLessons(lessons),
      });
    }

    final payload = <String, dynamic>{
      'schemaVersion': schemaVersion,
      'ownerId': userId,
      'selectedId': minimized.any((v) => v['id'] == selectedId)
          ? selectedId
          : (minimized.isEmpty ? null : minimized.last['id']),
      'versions': minimized,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };

    if (utf8.encode(jsonEncode(payload)).length > maxPayloadBytes) {
      throw const FormatException(
        'Confirmed timetable sync payload exceeds 180 KB.',
      );
    }
    return payload;
  }

  /// Validates and unpacks a cloud payload for `expectedUserId`.
  static List<Map<String, dynamic>>? parseMinimizedPayload(
    Map<String, dynamic>? data, {
    required String expectedUserId,
  }) {
    if (data == null) return null;
    if (data['schemaVersion'] != schemaVersion) return null;
    if (data['ownerId'] != expectedUserId) return null;
    final rawVersions = data['versions'];
    if (rawVersions is! List) return null;
    final selectedId = data['selectedId'] as String?;
    final parsed = <Map<String, dynamic>>[];
    for (final item in rawVersions) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = map['id']?.toString().trim() ?? '';
      final name = map['name']?.toString().trim() ?? '';
      if (id.isEmpty || name.isEmpty) continue;
      final rawLessons = map['lessons'];
      final lessons = rawLessons is List
          ? rawLessons
              .whereType<Map>()
              .map((l) => Map<String, dynamic>.from(l))
              .toList()
          : <Map<String, dynamic>>[];
      parsed.add({
        'id': id,
        'name': name,
        'uploadedAt': map['uploadedAt']?.toString() ??
            DateTime.now().toUtc().toIso8601String(),
        'selected': id == selectedId || map['selected'] == true,
        'lessons': lessons,
        'grid': map['grid'] is List
            ? map['grid']
            : _safeGridFromLessons(lessons),
      });
    }
    return parsed;
  }

  static List<List<String>> _safeGridFromLessons(
    List<Map<String, dynamic>> lessons,
  ) {
    final rows = <List<String>>[
      const ['Day', 'Start', 'End', 'Class', 'Class ID', 'Room'],
    ];
    for (final lesson in lessons) {
      final day = lesson['day'] is int ? lesson['day'] as int : 0;
      final start = lesson['start'] is int ? lesson['start'] as int : 0;
      final end = lesson['end'] is int ? lesson['end'] as int : 0;
      final dayLabel = (day >= 0 && day < TimetableImportPlan.weekdays.length)
          ? TimetableImportPlan.weekdays[day]
          : 'Monday';
      rows.add([
        dayLabel,
        _clock(start),
        _clock(end),
        lesson['title']?.toString() ?? '',
        lesson['classId']?.toString() ?? '',
        lesson['room']?.toString() ?? '',
      ]);
    }
    return rows;
  }

  static String _clock(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  @override
  Future<List<Map<String, dynamic>>?> load(String userId) async {
    if (!_canUseCloudFor(userId)) return null;
    try {
      final snapshot = await _docRef(userId).get();
      if (!snapshot.exists) return null;
      return parseMinimizedPayload(snapshot.data(), expectedUserId: userId);
    } catch (e) {
      debugPrint('Failed to load synced timetable from Firestore: $e');
      return null;
    }
  }

  @override
  Future<void> save(
    String userId,
    List<Map<String, dynamic>> versions,
    String? selectedId,
  ) async {
    if (!_canUseCloudFor(userId)) return;
    try {
      final payload = buildMinimizedPayload(
        userId: userId,
        versions: versions,
        selectedId: selectedId,
      );
      await _docRef(userId).set(payload);
    } catch (e) {
      debugPrint('Failed to sync timetable to Firestore: $e');
    }
  }
}
