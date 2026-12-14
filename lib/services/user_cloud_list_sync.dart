import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/services/firebase_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Abstraction over a user-scoped Firestore document holding a JSON list.
abstract class UserCloudDocStore {
  const UserCloudDocStore();

  bool canSyncFor(String userId);

  Future<Map<String, dynamic>?> readDoc({
    required String userId,
    required String collection,
    required String docId,
  });

  Future<void> writeDoc({
    required String userId,
    required String collection,
    required String docId,
    required Map<String, dynamic> payload,
  });

  Future<void> deleteDoc({
    required String userId,
    required String collection,
    required String docId,
  });
}

class FirestoreUserCloudDocStore extends UserCloudDocStore {
  const FirestoreUserCloudDocStore();

  @override
  bool canSyncFor(String userId) {
    if (!FirebaseService.isAvailable) return false;
    final clean = userId.trim();
    if (clean.isEmpty) return false;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid != null && uid == clean;
  }

  DocumentReference<Map<String, dynamic>> _doc({
    required String userId,
    required String collection,
    required String docId,
  }) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .collection(collection)
          .doc(docId);

  @override
  Future<Map<String, dynamic>?> readDoc({
    required String userId,
    required String collection,
    required String docId,
  }) async {
    final snap = await _doc(
      userId: userId,
      collection: collection,
      docId: docId,
    ).get();
    if (!snap.exists) return null;
    return snap.data();
  }

  @override
  Future<void> writeDoc({
    required String userId,
    required String collection,
    required String docId,
    required Map<String, dynamic> payload,
  }) async {
    await _doc(
      userId: userId,
      collection: collection,
      docId: docId,
    ).set(payload);
  }

  @override
  Future<void> deleteDoc({
    required String userId,
    required String collection,
    required String docId,
  }) async {
    await _doc(
      userId: userId,
      collection: collection,
      docId: docId,
    ).delete();
  }
}

/// Synchronizes a `SharedPreferences` JSON list with a private Firestore
/// document under `/users/{userId}/{collection}/{docId}` so teachers see the
/// same schedules, tasks, and calendar items across every device.
class UserCloudListSync {
  const UserCloudListSync({
    UserCloudDocStore cloudStore = const FirestoreUserCloudDocStore(),
  }) : _cloudStore = cloudStore;

  final UserCloudDocStore _cloudStore;

  static const int schemaVersion = 1;

  static String updatedAtKeyFor(String localKey) => '${localKey}_updated_at';

  DateTime? _parseTimestamp(Object? raw) {
    if (raw is Timestamp) return raw.toDate().toUtc();
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim())?.toUtc();
    }
    return null;
  }

  List<Map<String, dynamic>> _decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  List<Map<String, dynamic>> _mergeUnique(
    List<Map<String, dynamic>> primary,
    List<Map<String, dynamic>> secondary,
  ) {
    final seen = <String>{};
    final merged = <Map<String, dynamic>>[];
    for (final item in [...primary, ...secondary]) {
      final signature = jsonEncode(item);
      if (seen.add(signature)) {
        merged.add(item);
      }
    }
    return merged;
  }

  Future<void> _writeLocal(
    SharedPreferences prefs,
    String localKey,
    List<Map<String, dynamic>> items,
    DateTime updatedAt,
  ) async {
    await prefs.setString(localKey, jsonEncode(items));
    await prefs.setString(
      updatedAtKeyFor(localKey),
      updatedAt.toUtc().toIso8601String(),
    );
  }

  Future<List<Map<String, dynamic>>> load({
    required String userId,
    required String localKey,
    required String collection,
    required String docId,
    String? legacyLocalKey,
    String? migrationFlagKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    var localRaw = prefs.getString(localKey);
    if (localRaw == null &&
        legacyLocalKey != null &&
        legacyLocalKey != localKey) {
      final alreadyMigrated = migrationFlagKey != null
          ? (prefs.getBool(migrationFlagKey) ?? false)
          : false;
      if (!alreadyMigrated) {
        final legacyRaw = prefs.getString(legacyLocalKey);
        if (legacyRaw != null) {
          localRaw = legacyRaw;
          await prefs.setString(localKey, legacyRaw);
          if (migrationFlagKey != null) {
            await prefs.setBool(migrationFlagKey, true);
            await prefs.remove(legacyLocalKey);
          }
        }
      }
    }

    final localItems = _decodeList(localRaw);
    final localUpdatedAt =
        _parseTimestamp(prefs.getString(updatedAtKeyFor(localKey)));

    if (!_cloudStore.canSyncFor(userId)) {
      return localItems;
    }

    try {
      final remote = await _cloudStore.readDoc(
        userId: userId,
        collection: collection,
        docId: docId,
      );
      if (remote != null) {
        final remoteRawItems = remote['items'];
        final remoteItems = remoteRawItems is List
            ? remoteRawItems
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m))
                .toList()
            : <Map<String, dynamic>>[];
        final remoteUpdatedAt =
            _parseTimestamp(remote['updatedAt']) ?? DateTime.utc(1970);

        if (localUpdatedAt == null && localItems.isNotEmpty) {
          final merged = _mergeUnique(remoteItems, localItems);
          final now = DateTime.now().toUtc();
          await _writeLocal(prefs, localKey, merged, now);
          if (merged.length != remoteItems.length) {
            await _cloudStore.writeDoc(
              userId: userId,
              collection: collection,
              docId: docId,
              payload: {
                'schemaVersion': schemaVersion,
                'updatedAt': now.toIso8601String(),
                'items': merged,
              },
            );
          }
          return merged;
        }

        if (localUpdatedAt == null || remoteUpdatedAt.isAfter(localUpdatedAt)) {
          await _writeLocal(prefs, localKey, remoteItems, remoteUpdatedAt);
          return remoteItems;
        }

        if (localUpdatedAt.isAfter(remoteUpdatedAt)) {
          await _cloudStore.writeDoc(
            userId: userId,
            collection: collection,
            docId: docId,
            payload: {
              'schemaVersion': schemaVersion,
              'updatedAt': localUpdatedAt.toIso8601String(),
              'items': localItems,
            },
          );
        }
        return localItems;
      }

      if (localItems.isNotEmpty) {
        final now = localUpdatedAt ?? DateTime.now().toUtc();
        await _writeLocal(prefs, localKey, localItems, now);
        await _cloudStore.writeDoc(
          userId: userId,
          collection: collection,
          docId: docId,
          payload: {
            'schemaVersion': schemaVersion,
            'updatedAt': now.toIso8601String(),
            'items': localItems,
          },
        );
      }
    } catch (e) {
      debugPrint('Could not sync $collection/$docId from Firestore: $e');
    }

    return localItems;
  }

  Future<void> save({
    required String userId,
    required String localKey,
    required String collection,
    required String docId,
    required List<Map<String, dynamic>> items,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().toUtc();
    await _writeLocal(prefs, localKey, items, now);

    if (!_cloudStore.canSyncFor(userId)) return;

    try {
      await _cloudStore.writeDoc(
        userId: userId,
        collection: collection,
        docId: docId,
        payload: {
          'schemaVersion': schemaVersion,
          'updatedAt': now.toIso8601String(),
          'items': items,
        },
      );
    } catch (e) {
      debugPrint('Could not sync $collection/$docId to Firestore: $e');
    }
  }

  Future<void> clear({
    required String userId,
    required String localKey,
    required String collection,
    required String docId,
    String? legacyLocalKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(localKey);
    await prefs.remove(updatedAtKeyFor(localKey));
    if (legacyLocalKey != null && legacyLocalKey != localKey) {
      await prefs.remove(legacyLocalKey);
    }

    if (!_cloudStore.canSyncFor(userId)) return;

    try {
      await _cloudStore.deleteDoc(
        userId: userId,
        collection: collection,
        docId: docId,
      );
    } catch (e) {
      debugPrint('Could not clear $collection/$docId in Firestore: $e');
    }
  }
}
