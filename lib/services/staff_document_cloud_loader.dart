import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/services/firebase_service.dart';

/// Function signature matching `HttpsCallable` invocation so callers and
/// widget/unit tests can inject mock callable responses without touching Firebase.
typedef StaffDocumentCallableInvoker = Future<Map<String, dynamic>> Function({
  required String schoolKey,
  required String docId,
});

/// Loads authorized canonical staff PDF bytes from the server-enforced
/// `getAuthorizedStaffDocumentPdf` callable Cloud Function.
///
/// Direct Storage reads remain disabled for client code and signed URLs are
/// avoided for <= 6 MB PDFs so access revocation takes effect immediately
/// on the very next document open.
Future<Uint8List?> loadAuthorizedStaffDocumentPdfViaCloudFunction(
  NoticeAccessGrant grant,
  CanonicalStaffDocument document, {
  StaffDocumentCallableInvoker? invoker,
  bool? firebaseAvailableOverride,
}) async {
  if (document.schoolKey != grant.schoolKey ||
      !document.audienceIds.any(grant.canReadAudience)) {
    throw StateError('PERMISSION_DENIED: Not authorized for this document.');
  }

  final firebaseReady = firebaseAvailableOverride ?? FirebaseService.isAvailable;
  if (!firebaseReady && invoker == null) {
    return null;
  }

  Future<Map<String, dynamic>> callFn({
    required String schoolKey,
    required String docId,
  }) async {
    final callable = FirebaseFunctions.instance.httpsCallable(
      'getAuthorizedStaffDocumentPdf',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 20)),
    );
    final result = await callable.call<Map<String, dynamic>>({
      'schoolKey': schoolKey,
      'docId': docId,
    });
    return Map<String, dynamic>.from(result.data);
  }

  try {
    final payload = await (invoker ?? callFn)(
      schoolKey: grant.schoolKey,
      docId: document.docId,
    );
    final rawBase64 = payload['base64Bytes'];
    if (rawBase64 is! String || rawBase64.trim().isEmpty) {
      return null;
    }
    final decoded = base64Decode(rawBase64.trim());
    return decoded.isEmpty ? null : decoded;
  } on FirebaseFunctionsException catch (e) {
    if (e.code == 'permission-denied' || e.code == 'unauthenticated') {
      throw StateError(
        'PERMISSION_DENIED: ${e.message ?? 'Document access revoked or denied.'}',
      );
    }
    if (e.code == 'not-found') {
      return null;
    }
    rethrow;
  }
}

/// Function signature matching `publishStaffDocumentPdf` callable so callers
/// and unit tests can inject a mock invoker.
typedef PublishStaffDocumentCallableInvoker = Future<Map<String, dynamic>>
    Function(Map<String, dynamic> payload);

/// Uploads and publishes a canonical staff PDF through the server-authorized
/// `publishStaffDocumentPdf` callable Cloud Function (max 6 MB, `%PDF-`).
Future<Map<String, dynamic>> publishStaffDocumentPdfViaCloudFunction({
  required NoticeAccessGrant grant,
  required String docId,
  required String title,
  required String summary,
  required String fileName,
  required Uint8List pdfBytes,
  required List<String> audienceIds,
  List<String> spaceIds = const [],
  List<String> classIds = const [],
  PublishStaffDocumentCallableInvoker? invoker,
  bool? firebaseAvailableOverride,
}) async {
  final firebaseReady = firebaseAvailableOverride ?? FirebaseService.isAvailable;
  if (!firebaseReady && invoker == null) {
    throw StateError('Firebase backend is unavailable for publishing PDFs.');
  }

  final payload = <String, dynamic>{
    'schoolKey': grant.schoolKey,
    'docId': docId.trim(),
    'title': title.trim(),
    'summary': summary.trim(),
    'fileName': fileName.trim(),
    'audienceIds': audienceIds,
    'spaceIds': spaceIds,
    'classIds': classIds,
    'pdfBase64': base64Encode(pdfBytes),
  };

  Future<Map<String, dynamic>> callFn(Map<String, dynamic> data) async {
    final callable = FirebaseFunctions.instance.httpsCallable(
      'publishStaffDocumentPdf',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
    );
    final result = await callable.call<Map<String, dynamic>>(data);
    return Map<String, dynamic>.from(result.data);
  }

  final response = await (invoker ?? callFn)(payload);
  return response;
}
