import 'dart:math' as math;
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:gradeflow/services/google_auth_service.dart';

class DriveFile {
  final String id;
  final String name;
  final String mimeType;
  final List<String> parents;
  final DateTime? modifiedTime;
  final int? size;

  const DriveFile({
    required this.id,
    required this.name,
    required this.mimeType,
    this.parents = const [],
    this.modifiedTime,
    this.size,
  });

  factory DriveFile.fromJson(Map<String, dynamic> json) {
    final mt = json['modifiedTime'];
    DateTime? parsed;
    if (mt is String) {
      parsed = DateTime.tryParse(mt);
    }

    final sizeStr = json['size'];
    int? size;
    if (sizeStr is String) {
      size = int.tryParse(sizeStr);
    } else if (sizeStr is num) {
      size = sizeStr.toInt();
    }

    final parents = (json['parents'] is List)
        ? (json['parents'] as List)
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];

    return DriveFile(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      mimeType: (json['mimeType'] ?? '').toString(),
      parents: parents,
      modifiedTime: parsed,
      size: size,
    );
  }

  bool get isFolder => mimeType == GoogleDriveService.folderMimeType;
}

class SharedDrive {
  const SharedDrive({required this.id, required this.name});

  final String id;
  final String name;
}

class GoogleDriveService {
  GoogleDriveService({http.Client? httpClient, GoogleAuthService? authService})
      : _http = httpClient ?? http.Client(),
        _auth = authService ?? GoogleAuthService();

  final http.Client _http;
  final GoogleAuthService _auth;

  static const String googleSheetMimeType =
      'application/vnd.google-apps.spreadsheet';
  static const String googleDocMimeType =
      'application/vnd.google-apps.document';
  static const String folderMimeType = 'application/vnd.google-apps.folder';
  static const String exportXlsxMimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  static const String exportDocxMimeType =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
  static const String exportCsvMimeType = 'text/csv';

  Future<List<SharedDrive>> listSharedDrives({
    int pageSize = 50,
    bool interactiveAuth = false,
  }) async {
    final auth =
        await _auth.ensureAccessTokenDetailed(interactive: interactiveAuth);
    if (!auth.ok) {
      throw StateError(auth.userMessage());
    }
    final uri = Uri.https('www.googleapis.com', '/drive/v3/drives', {
      'pageSize': '$pageSize',
      'fields': 'drives(id,name)',
    });
    final resp = await _http.get(
      uri,
      headers: {'Authorization': 'Bearer ${auth.accessToken}'},
    );
    if (resp.statusCode >= 400) {
      throw StateError(_describeDriveFailure('Shared Drives list', resp));
    }
    final jsonBody = jsonDecode(resp.body);
    final rawDrives = (jsonBody is Map<String, dynamic>)
        ? (jsonBody['drives'] as List<dynamic>? ?? const [])
        : const <dynamic>[];
    final out = <SharedDrive>[];
    for (final item in rawDrives.whereType<Map<String, dynamic>>()) {
      final id = (item['id'] ?? '').toString().trim();
      final name = (item['name'] ?? '').toString().trim();
      if (id.isNotEmpty && name.isNotEmpty) {
        out.add(SharedDrive(id: id, name: name));
      }
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  Future<List<DriveFile>> _listFiles({
    required Map<String, String> queryParams,
    required bool interactiveAuth,
    int? maxResults,
  }) async {
    final auth =
        await _auth.ensureAccessTokenDetailed(interactive: interactiveAuth);
    if (!auth.ok) {
      throw StateError(auth.userMessage());
    }

    final out = <DriveFile>[];
    final seen = <String>{};
    String? pageToken;

    do {
      final remaining = maxResults == null ? null : (maxResults - out.length);
      if (remaining != null && remaining <= 0) {
        break;
      }

      final params = Map<String, String>.from(queryParams);
      final perPage = int.tryParse(params['pageSize'] ?? '');
      if (remaining != null) {
        final effectivePageSize =
            perPage == null ? remaining : math.min(perPage, remaining);
        params['pageSize'] = '$effectivePageSize';
      }
      if (pageToken != null && pageToken.isNotEmpty) {
        params['pageToken'] = pageToken;
      }
      final fields = (params['fields'] ?? '').trim();
      if (fields.isEmpty) {
        params['fields'] =
            'nextPageToken,files(id,name,mimeType,modifiedTime,size,parents)';
      } else if (!fields.contains('nextPageToken')) {
        params['fields'] = 'nextPageToken,$fields';
      }

      final uri = Uri.https('www.googleapis.com', '/drive/v3/files', params);
      final resp = await _http.get(
        uri,
        headers: {'Authorization': 'Bearer ${auth.accessToken}'},
      );

      if (resp.statusCode >= 400) {
        throw StateError(_describeDriveFailure('Drive list', resp));
      }

      final jsonBody = jsonDecode(resp.body);
      final files = (jsonBody is Map<String, dynamic>)
          ? (jsonBody['files'] as List<dynamic>? ?? const [])
          : const <dynamic>[];

      for (final map in files.whereType<Map<String, dynamic>>()) {
        final file = DriveFile.fromJson(map);
        if (file.id.isEmpty || file.name.isEmpty || seen.contains(file.id)) {
          continue;
        }
        seen.add(file.id);
        out.add(file);
        if (maxResults != null && out.length >= maxResults) {
          break;
        }
      }

      if (maxResults != null && out.length >= maxResults) {
        break;
      }

      pageToken = (jsonBody is Map<String, dynamic>)
          ? (jsonBody['nextPageToken']?.toString())
          : null;
    } while (pageToken != null && pageToken.isNotEmpty);

    return out;
  }

  String _describeDriveFailure(String action, http.Response resp) {
    String? message;
    try {
      final body = jsonDecode(resp.body);
      if (body is Map<String, dynamic>) {
        final error = body['error'];
        if (error is Map<String, dynamic>) {
          message = error['message']?.toString();
        } else {
          message = body['message']?.toString();
        }
      }
    } catch (_) {
      // Ignore non-JSON error bodies and fall back to the status code only.
    }

    if (resp.statusCode == 401) {
      return '$action failed (401): Drive authorization expired. Please sign in again.';
    }
    if (resp.statusCode == 403 &&
        message != null &&
        message.toLowerCase().contains('insufficient')) {
      return '$action failed (403): Your Google account does not have permission to read these Drive files.';
    }
    if (message == null || message.isEmpty) {
      return '$action failed (${resp.statusCode}).';
    }
    return '$action failed (${resp.statusCode}): $message';
  }

  Future<List<DriveFile>> listRecentFiles(
      {int pageSize = 25, bool interactiveAuth = true}) async {
    return _listFiles(
      interactiveAuth: interactiveAuth,
      maxResults: pageSize,
      queryParams: {
        'pageSize': '$pageSize',
        'orderBy': 'modifiedTime desc',
        'q': 'trashed=false',
        'fields': 'files(id,name,mimeType,modifiedTime,size,parents)',
        'spaces': 'drive',
        'corpora': 'user',
        'supportsAllDrives': 'true',
        'includeItemsFromAllDrives': 'true',
      },
    );
  }

  /// Lists the contents of a Drive folder (My Drive or a Shared Drive root/folder).
  ///
  /// Use [interactiveAuth]=true only from a user gesture.
  Future<List<DriveFile>> listFolder({
    String folderId = 'root',
    String? driveId,
    int pageSize = 200,
    bool interactiveAuth = false,
  }) async {
    final q = "'$folderId' in parents and trashed=false";
    final hasDriveId = driveId != null && driveId.isNotEmpty;
    final out = await _listFiles(
      interactiveAuth: interactiveAuth,
      maxResults: pageSize,
      queryParams: {
        'pageSize': '$pageSize',
        'q': q,
        'fields': 'files(id,name,mimeType,modifiedTime,size,parents)',
        'spaces': 'drive',
        'corpora': hasDriveId ? 'drive' : 'user',
        if (hasDriveId) 'driveId': driveId,
        'supportsAllDrives': 'true',
        'includeItemsFromAllDrives': 'true',
      },
    );

    out.sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return out;
  }

  Future<List<DriveFile>> searchFiles(
    String query, {
    int pageSize = 100,
    bool interactiveAuth = false,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final escaped = trimmed.replaceAll("'", r"\'");

    final out = await _listFiles(
      interactiveAuth: interactiveAuth,
      maxResults: pageSize,
      queryParams: {
        'pageSize': '$pageSize',
        'orderBy': 'modifiedTime desc',
        'q': "trashed=false and name contains '$escaped'",
        'fields': 'files(id,name,mimeType,modifiedTime,size,parents)',
        'spaces': 'drive',
        'corpora': 'user',
        'supportsAllDrives': 'true',
        'includeItemsFromAllDrives': 'true',
      },
    );

    out.sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  Future<Uint8List> downloadFileBytesFor(DriveFile file,
      {String preferredExportMimeType = exportXlsxMimeType}) async {
    if (file.mimeType == googleSheetMimeType) {
      return exportFileBytes(file.id, preferredExportMimeType);
    }
    if (file.mimeType == googleDocMimeType) {
      return exportFileBytes(file.id, exportDocxMimeType);
    }

    return downloadFileBytes(file.id);
  }

  Future<Uint8List> exportFileBytes(
      String fileId, String exportMimeType) async {
    final auth = await _auth.ensureAccessTokenDetailed(interactive: true);
    if (!auth.ok) {
      throw StateError(auth.userMessage());
    }

    final uri =
        Uri.https('www.googleapis.com', '/drive/v3/files/$fileId/export', {
      'mimeType': exportMimeType,
      'supportsAllDrives': 'true',
    });

    final resp = await _http.get(
      uri,
      headers: {'Authorization': 'Bearer ${auth.accessToken}'},
    );

    if (resp.statusCode >= 400) {
      throw StateError(_describeDriveFailure('Drive export', resp));
    }

    return resp.bodyBytes;
  }

  Future<Uint8List> downloadFileBytes(String fileId) async {
    final auth = await _auth.ensureAccessTokenDetailed(interactive: true);
    if (!auth.ok) {
      throw StateError(auth.userMessage());
    }

    final uri = Uri.https('www.googleapis.com', '/drive/v3/files/$fileId', {
      'alt': 'media',
      'supportsAllDrives': 'true',
    });

    final resp = await _http.get(
      uri,
      headers: {'Authorization': 'Bearer ${auth.accessToken}'},
    );

    if (resp.statusCode >= 400) {
      throw StateError(_describeDriveFailure('Drive download', resp));
    }

    return resp.bodyBytes;
  }
}
