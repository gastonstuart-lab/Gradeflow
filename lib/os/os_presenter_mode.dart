/// Phase 2 Presenter Mode policy and per-account session persistence.
///
/// Display privacy guardrails only — never a replacement for server
/// authorization. When Presenter Mode is active, private surfaces, overlays,
/// personal wallpaper, and deep links to private data are suppressed while
/// preserving classroom-safe teaching tools and restoring the teacher's exact
/// workspace on exit.
library;

import 'dart:convert';

import 'package:gradeflow/nav.dart';
import 'package:gradeflow/services/dashboard_preferences_service.dart';

class PresenterModePolicy {
  const PresenterModePolicy._();

  static final RegExp _classPrefixPattern = RegExp(
    r'^/os/class/([^/]+)(?:/.*)?$',
  );
  static final RegExp _classroomRoutePattern = RegExp(
    r'^/os/class/([^/]+)/classroom$',
  );
  static final RegExp _seatingRoutePattern = RegExp(
    r'^/os/class/([^/]+)/seating$',
  );

  static String? classIdForPath(String path) {
    final match = _classPrefixPattern.firstMatch(path);
    if (match == null) return null;
    final raw = match.group(1);
    if (raw == null || raw.isEmpty) return null;
    return Uri.decodeComponent(raw);
  }

  static String? classroomClassId(String path) {
    final match = _classroomRoutePattern.firstMatch(path);
    if (match == null) return null;
    final raw = match.group(1);
    if (raw == null || raw.isEmpty) return null;
    return Uri.decodeComponent(raw);
  }

  static String? seatingClassId(String path) {
    final match = _seatingRoutePattern.firstMatch(path);
    if (match == null) return null;
    final raw = match.group(1);
    if (raw == null || raw.isEmpty) return null;
    return Uri.decodeComponent(raw);
  }

  static bool isPresenterSafeLocation(Uri uri) {
    final path = uri.path;
    if (path == AppRoutes.osHome ||
        path == AppRoutes.osTeach ||
        path == AppRoutes.whiteboard) {
      return true;
    }
    if (classroomClassId(path) != null) {
      return uri.queryParameters['setup'] != '1';
    }
    return false;
  }

  /// Returns the classroom-safe redirect target when Presenter Mode is active,
  /// or `null` when [uri] is already safe to render in Presenter Mode.
  static String? presenterRedirectFor(Uri uri) {
    final path = uri.path;
    if (path == AppRoutes.home) {
      return AppRoutes.osHome;
    }
    if (path == AppRoutes.osHome ||
        path == AppRoutes.osTeach ||
        path == AppRoutes.whiteboard) {
      return null;
    }

    final classroomId = classroomClassId(path);
    if (classroomId != null) {
      if (uri.queryParameters['presenter'] == '1' &&
          uri.queryParameters['setup'] != '1') {
        return null;
      }
      return Uri(
        path: AppRoutes.osClassroom(classroomId),
        queryParameters: const {'presenter': '1'},
      ).toString();
    }

    final classId = seatingClassId(path) ?? classIdForPath(path);
    if (classId != null) {
      return Uri(
        path: AppRoutes.osClassroom(classId),
        queryParameters: const {'presenter': '1'},
      ).toString();
    }

    return AppRoutes.osHome;
  }

  static String entryDestinationFor({
    required Uri currentUri,
  }) {
    if (currentUri.path == AppRoutes.home ||
        currentUri.path == AppRoutes.osHome) {
      return AppRoutes.osHome;
    }
    final classId = classIdForPath(currentUri.path);
    if (classId != null) {
      return Uri(
        path: AppRoutes.osClassroom(classId),
        queryParameters: const {'presenter': '1'},
      ).toString();
    }
    if (currentUri.path == AppRoutes.osTeach ||
        currentUri.path == AppRoutes.whiteboard) {
      return currentUri.path;
    }
    return AppRoutes.osHome;
  }

  static String sanitizeReturnLocation(String? rawLocation) {
    if (rawLocation == null) return AppRoutes.osHome;
    final trimmed = rawLocation.trim();
    if (trimmed.isEmpty || !trimmed.startsWith('/')) {
      return AppRoutes.osHome;
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null || parsed.hasScheme || parsed.hasAuthority) {
      return AppRoutes.osHome;
    }
    if (!parsed.path.startsWith('/') ||
        parsed.path.startsWith('//') ||
        parsed.path == AppRoutes.home ||
        parsed.path == AppRoutes.osTeach) {
      return AppRoutes.osHome;
    }
    if (parsed.queryParameters.isEmpty) {
      return parsed.path;
    }
    final filteredQuery = Map<String, String>.from(parsed.queryParameters)
      ..remove('presenter');
    return Uri(
      path: parsed.path,
      queryParameters: filteredQuery.isEmpty ? null : filteredQuery,
    ).toString();
  }
}

class PresenterModeStore {
  const PresenterModeStore({
    this.preferences = const DashboardPreferencesService(),
  });

  static const String _stateBaseKey = 'presenter_mode_state:v1';

  final DashboardPreferencesService preferences;

  Future<({bool active, String? returnRoute})> loadForUser(
    String? userId,
  ) async {
    final cleanUid = (userId ?? '').trim();
    if (cleanUid.isEmpty) {
      return (active: false, returnRoute: null);
    }
    try {
      final raw = await preferences.readScopedString(
        scopedKey: preferences.scopedKey(
          baseKey: _stateBaseKey,
          userId: cleanUid,
        ),
      );
      if (raw == null || raw.trim().isEmpty) {
        return (active: false, returnRoute: null);
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> || decoded['active'] != true) {
        return (active: false, returnRoute: null);
      }
      final rawReturn = decoded['returnRoute'];
      return (
        active: true,
        returnRoute: PresenterModePolicy.sanitizeReturnLocation(
          rawReturn is String ? rawReturn : null,
        ),
      );
    } catch (_) {
      return (active: false, returnRoute: null);
    }
  }

  Future<void> saveForUser(
    String? userId, {
    required bool active,
    String? returnRoute,
  }) async {
    final cleanUid = (userId ?? '').trim();
    if (cleanUid.isEmpty) return;
    try {
      await preferences.writeString(
        key: preferences.scopedKey(
          baseKey: _stateBaseKey,
          userId: cleanUid,
        ),
        value: jsonEncode(<String, Object?>{
          'active': active,
          'returnRoute': active
              ? PresenterModePolicy.sanitizeReturnLocation(returnRoute)
              : '',
        }),
      );
    } catch (_) {
      // In-memory state stays authoritative even when local prefs fail.
    }
  }
}
