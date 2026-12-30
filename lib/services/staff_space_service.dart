import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/repositories/staff_space_repository.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/firebase_service.dart';

/// Communication Centre Slice C — Scoped Department/Class Staff Spaces &
/// Shared Canonical Staff Documents.
class StaffSpaceService extends ChangeNotifier {
  StaffSpaceService({
    StaffSpaceRepository? repository,
    bool? useCloudBackend,
  })  : _repository = repository ?? FirestoreStaffSpaceRepository(),
        _useCloudBackendOverride = useCloudBackend;

  final StaffSpaceRepository _repository;
  final bool? _useCloudBackendOverride;

  String? _boundUid;
  int _generation = 0;
  bool _loading = false;
  String? _error;
  int _seq = 0;

  NoticeAccessGrant? _grant;
  List<StaffSpace> _spaces = const [];
  String? _selectedSpaceId;
  List<StaffSpaceMessage> _selectedMessages = const [];
  List<CanonicalStaffDocument> _documents = const [];

  StreamSubscription<List<StaffSpace>>? _spacesSub;
  StreamSubscription<List<StaffSpaceMessage>>? _messagesSub;
  StreamSubscription<List<CanonicalStaffDocument>>? _docsSub;

  bool get _cloudEnabled =>
      _useCloudBackendOverride ?? FirebaseService.isAvailable;

  bool get isLoading => _loading;
  String? get error => _error;
  NoticeAccessGrant? get grant => _grant;
  bool get hasAccess => _grant != null;
  bool get canPublishDocuments {
    final g = _grant;
    return g != null &&
        (g.role == NoticeStaffRole.admin ||
            g.role == NoticeStaffRole.deptLead);
  }

  Future<CanonicalStaffDocument?> publishDocumentPdf({
    required String docId,
    required String title,
    required String summary,
    required String fileName,
    required Uint8List pdfBytes,
    required List<String> audienceIds,
    List<String> spaceIds = const [],
    List<String> classIds = const [],
  }) async {
    final g = _grant;
    if (g == null || !canPublishDocuments) {
      _error = 'Only active school admins or department leads may publish PDFs.';
      notifyListeners();
      return null;
    }
    try {
      final doc = await _repository.publishDocumentPdf(
        grant: g,
        docId: docId,
        title: title,
        summary: summary,
        fileName: fileName,
        pdfBytes: pdfBytes,
        audienceIds: audienceIds,
        spaceIds: spaceIds,
        classIds: classIds,
      );
      if (!_documents.any((d) => d.docId == doc.docId)) {
        _documents = [doc, ..._documents];
        notifyListeners();
      }
      return doc;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return null;
    }
  }
  List<StaffSpace> get spaces => _spaces;
  String? get selectedSpaceId => _selectedSpaceId;
  List<StaffSpaceMessage> get selectedMessages => _selectedMessages;
  List<CanonicalStaffDocument> get documents => _documents;

  StaffSpace? get selectedSpace {
    final id = _selectedSpaceId;
    if (id == null) return null;
    for (final s in _spaces) {
      if (s.spaceId == id) return s;
    }
    return null;
  }

  List<CanonicalStaffDocument> documentsForSpace(String spaceId) {
    return _documents.where((d) => d.spaceIds.contains(spaceId)).toList();
  }

  List<CanonicalStaffDocument> documentsForClass(String classId) {
    return _documents.where((d) => d.classIds.contains(classId)).toList();
  }

  List<CanonicalStaffDocument> documentsForNotice(String noticeId) {
    return _documents.where((d) => d.noticeIds.contains(noticeId)).toList();
  }

  List<CanonicalStaffDocument> documentsForThread(String threadId) {
    return _documents.where((d) => d.threadIds.contains(threadId)).toList();
  }

  Future<Uint8List?> loadDocumentPdfBytes(
      CanonicalStaffDocument document) async {
    final g = _grant;
    final gen = _generation;
    if (g == null) return null;
    if (document.schoolKey != g.schoolKey ||
        !document.audienceIds.any(g.canReadAudience)) {
      return null;
    }
    try {
      final bytes = await _repository.loadDocumentPdfBytes(
        grant: g,
        document: document,
      );
      return gen == _generation ? bytes : null;
    } catch (err) {
      if (gen != _generation) return null;
      _error = err.toString();
      notifyListeners();
      return null;
    }
  }

  CanonicalStaffDocument? findDocumentById(String docId) {
    for (final d in _documents) {
      if (d.docId == docId) return d;
    }
    return null;
  }

  void syncAuth(AuthService auth) {
    final uid = auth.isAuthenticated ? auth.currentUser?.userId : null;
    if (uid == _boundUid) return;
    _boundUid = uid;
    _generation++;
    _resetState();
    if (uid == null || !_cloudEnabled) {
      notifyListeners();
      return;
    }
    unawaited(_bindUser(uid, _generation));
  }

  Future<void> bindForUid(String? uid) async {
    _boundUid = uid;
    _generation++;
    _resetState();
    if (uid == null || !_cloudEnabled) {
      notifyListeners();
      return;
    }
    await _bindUser(uid, _generation);
  }

  void _resetState() {
    unawaited(_spacesSub?.cancel());
    _spacesSub = null;
    unawaited(_messagesSub?.cancel());
    _messagesSub = null;
    unawaited(_docsSub?.cancel());
    _docsSub = null;
    _loading = false;
    _error = null;
    _grant = null;
    _spaces = const [];
    _selectedSpaceId = null;
    _selectedMessages = const [];
    _documents = const [];
  }

  Future<void> _bindUser(String uid, int gen) async {
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final grant = await _repository.loadAccessGrant(uid);
      if (gen != _generation) return;
      if (grant == null) {
        _grant = null;
        _loading = false;
        notifyListeners();
        return;
      }
      _grant = grant;
      _spacesSub = _repository.watchSpaces(grant: grant).listen(
        (spaces) {
          if (gen != _generation) return;
          _spaces = spaces;
          if (_selectedSpaceId == null && spaces.isNotEmpty) {
            selectSpace(spaces.first.spaceId);
          }
          _loading = false;
          notifyListeners();
        },
        onError: (Object err) {
          if (gen != _generation) return;
          _error = err.toString();
          _loading = false;
          notifyListeners();
        },
      );
      _docsSub = _repository.watchDocuments(grant: grant).listen(
        (docs) {
          if (gen != _generation) return;
          _documents = docs;
          notifyListeners();
        },
        onError: (Object err) {
          if (gen != _generation) return;
          _error = err.toString();
          notifyListeners();
        },
      );
    } catch (err) {
      if (gen != _generation) return;
      _error = err.toString();
      _loading = false;
      notifyListeners();
    }
  }

  void selectSpace(String spaceId) {
    final g = _grant;
    if (g == null) return;
    if (_selectedSpaceId == spaceId) return;
    _selectedSpaceId = spaceId;
    _selectedMessages = const [];
    unawaited(_messagesSub?.cancel());
    final gen = _generation;
    _messagesSub = _repository
        .watchMessages(schoolKey: g.schoolKey, spaceId: spaceId)
        .listen(
      (messages) {
        if (gen != _generation) return;
        _selectedMessages = messages;
        notifyListeners();
      },
      onError: (Object err) {
        if (gen != _generation) return;
        _error = err.toString();
        notifyListeners();
      },
    );
    notifyListeners();
  }

  void selectSpaceForClass(String classId) {
    for (final s in _spaces) {
      if (s.classId == classId) {
        selectSpace(s.spaceId);
        return;
      }
    }
  }

  Future<bool> sendMessage(
    String rawBody, {
    String? spaceId,
    String? clientMessageId,
  }) async {
    final g = _grant;
    final targetSpaceId = spaceId ?? _selectedSpaceId;
    final body = rawBody.trim();
    if (g == null || targetSpaceId == null || body.isEmpty) return false;

    final id = clientMessageId ??
        'smsg_${g.uid}_${DateTime.now().microsecondsSinceEpoch}_${++_seq}';
    try {
      await _repository.sendMessage(
        senderGrant: g,
        spaceId: targetSpaceId,
        body: body,
        clientMessageId: id,
      );
      return true;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return false;
    }
  }

  @override
  void dispose() {
    _resetState();
    super.dispose();
  }
}
