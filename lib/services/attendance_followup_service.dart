import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/firebase_service.dart';

/// Communication Centre Slice D — Restricted Attendance Follow-Up & Office View.
///
/// - Operational attendance statuses flow automatically to provisioned Office /
///   Admin roles (zero double-entry by teachers).
/// - Private teacher notes stay strictly under `/users/{uid}` and never enter
///   shared Office/Admin documents.
class AttendanceFollowUpService extends ChangeNotifier {
  AttendanceFollowUpService({
    AttendanceFollowUpRepository? repository,
    bool? useCloudBackend,
  })  : _repository = repository ?? FirestoreAttendanceFollowUpRepository(),
        _useCloudBackendOverride = useCloudBackend;

  final AttendanceFollowUpRepository _repository;
  final bool? _useCloudBackendOverride;

  String? _boundUid;
  int _generation = 0;
  bool _loading = false;
  bool _grantResolved = false;
  String? _resolvedUid;
  String? _error;
  int _seq = 0;

  NoticeAccessGrant? _grant;
  List<AttendanceFollowUpRecord> _records = const [];
  String? _selectedRecordKey;
  List<AttendanceFollowUpMessage> _selectedMessages = const [];
  final Set<String> _recordsWithReplies = <String>{};
  StreamSubscription<List<AttendanceFollowUpRecord>>? _recordsSub;
  StreamSubscription<List<AttendanceFollowUpMessage>>? _messagesSub;

  bool get _cloudEnabled =>
      _useCloudBackendOverride ?? FirebaseService.isAvailable;

  bool get isLoading => _loading;
  String? get error => _error;
  NoticeAccessGrant? get grant => _grant;
  bool get hasAccess => _grant != null;
  bool get canAccessOfficeView =>
      _grant != null && grantHasOfficeAccess(_grant!);

  /// True once the access grant for [uid] has finished resolving (including
  /// fail-closed null/error results), or immediately when signed out / local-only.
  bool isGrantResolvedFor(String? uid) {
    if (!_cloudEnabled) return true;
    final clean = uid?.trim() ?? '';
    if (clean.isEmpty) return true;
    return _grantResolved && _resolvedUid == clean;
  }
  List<AttendanceFollowUpRecord> get records => _records;
  String? get selectedRecordKey => _selectedRecordKey;
  List<AttendanceFollowUpMessage> get selectedMessages => _selectedMessages;

  List<AttendanceFollowUpRecord> get followUpRecords => _records
      .where((r) => r.status != LessonAttendanceStatus.present)
      .toList(growable: false);

  AttendanceFollowUpRecord? get selectedRecord {
    final key = _selectedRecordKey;
    if (key == null) return null;
    for (final r in _records) {
      if (r.recordKey == key) return r;
    }
    return null;
  }

  bool hasReply(String recordKey) => _recordsWithReplies.contains(recordKey);

  int get openFollowUpCount => _records
      .where(
        (r) =>
            r.status != LessonAttendanceStatus.present &&
            r.followUpStatus == OfficeFollowUpStatus.open,
      )
      .length;

  int get newFollowUpCount => followUpRecords
      .where(
        (r) =>
            r.followUpStatus == OfficeFollowUpStatus.open &&
            !_recordsWithReplies.contains(r.recordKey),
      )
      .length;

  int get repliedInProgressCount => followUpRecords
      .where(
        (r) =>
            r.followUpStatus == OfficeFollowUpStatus.open &&
            _recordsWithReplies.contains(r.recordKey),
      )
      .length;

  int get handledFollowUpCount => followUpRecords
      .where((r) => r.followUpStatus == OfficeFollowUpStatus.handled)
      .length;

  void syncAuth(AuthService auth) {
    final uid = auth.isAuthenticated ? auth.currentUser?.userId : null;
    if (uid == _boundUid) return;
    _boundUid = uid;
    _generation++;
    _resetState();
    if (uid == null || !_cloudEnabled) {
      _grantResolved = true;
      _resolvedUid = uid;
      notifyListeners();
      return;
    }
    unawaited(_bindUser(uid, _generation));
  }

  Future<void> bindForUid(String? uid) async {
    if (uid != null && uid == _boundUid && isGrantResolvedFor(uid)) {
      return;
    }
    _boundUid = uid;
    _generation++;
    _resetState();
    if (uid == null || !_cloudEnabled) {
      _grantResolved = true;
      _resolvedUid = uid;
      notifyListeners();
      return;
    }
    await _bindUser(uid, _generation);
  }

  void _resetState() {
    unawaited(_recordsSub?.cancel());
    _recordsSub = null;
    unawaited(_messagesSub?.cancel());
    _messagesSub = null;
    _loading = false;
    _grantResolved = false;
    _resolvedUid = null;
    _error = null;
    _grant = null;
    _records = const [];
    _selectedRecordKey = null;
    _selectedMessages = const [];
    _recordsWithReplies.clear();
  }

  Future<void> _bindUser(String uid, int gen) async {
    _loading = true;
    _grantResolved = false;
    _resolvedUid = null;
    _error = null;
    notifyListeners();
    try {
      final grant = await _repository.loadAccessGrant(uid);
      if (gen != _generation) return;
      _grant = grant;
      _grantResolved = true;
      _resolvedUid = uid;
      if (grant == null) {
        _loading = false;
        notifyListeners();
        return;
      }
      // Notify immediately so role-gated routing does not wait for record stream.
      notifyListeners();
      _recordsSub = _repository.watchRecords(grant: grant).listen(
        (items) {
          if (gen != _generation) return;
          _records = items;
          final followUps = followUpRecords;
          if (_selectedRecordKey == null && followUps.isNotEmpty) {
            selectRecord(followUps.first.recordKey);
          } else if (_selectedRecordKey != null &&
              !_records.any((r) => r.recordKey == _selectedRecordKey)) {
            _selectedRecordKey =
                followUps.isNotEmpty ? followUps.first.recordKey : null;
            if (_selectedRecordKey != null) {
              _subscribeMessages(_selectedRecordKey!);
            } else {
              _selectedMessages = const [];
            }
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
    } catch (err) {
      if (gen != _generation) return;
      // Fail closed: clear grant and mark resolved so routing does not hang.
      _grant = null;
      _grantResolved = true;
      _resolvedUid = uid;
      _error = err.toString();
      _loading = false;
      notifyListeners();
    }
  }

  void selectRecord(String recordKey) {
    if (_grant == null) return;
    if (_selectedRecordKey == recordKey && _messagesSub != null) return;
    _selectedRecordKey = recordKey;
    _subscribeMessages(recordKey);
    notifyListeners();
  }

  void _subscribeMessages(String recordKey) {
    final g = _grant;
    if (g == null) return;
    _selectedMessages = const [];
    unawaited(_messagesSub?.cancel());
    final gen = _generation;
    _messagesSub = _repository
        .watchMessages(grant: g, recordKey: recordKey)
        .listen(
      (messages) {
        if (gen != _generation) return;
        _selectedMessages = messages;
        if (messages.isNotEmpty) {
          _recordsWithReplies.add(recordKey);
        }
        notifyListeners();
      },
      onError: (Object err) {
        if (gen != _generation) return;
        _error = err.toString();
        notifyListeners();
      },
    );
  }

  Future<bool> sendFollowUpReply(
    String rawBody, {
    String? recordKey,
    String? clientMessageId,
  }) async {
    final g = _grant;
    final targetKey = recordKey ?? _selectedRecordKey;
    final body = rawBody.trim();
    if (g == null || targetKey == null || body.isEmpty) return false;
    final id = clientMessageId ??
        'attmsg_${g.uid}_${DateTime.now().microsecondsSinceEpoch}_${++_seq}';
    try {
      await _repository.sendFollowUpMessage(
        senderGrant: g,
        recordKey: targetKey,
        body: body,
        clientMessageId: id,
      );
      _recordsWithReplies.add(targetKey);
      notifyListeners();
      return true;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return false;
    }
  }

  Future<AttendanceFollowUpRecord?> recordLessonAttendance({
    required String classId,
    required String className,
    required String dateIso,
    required String period,
    required String studentCode,
    required String studentDisplayName,
    required LessonAttendanceStatus status,
    String? privateTeacherNote,
    String? classTeacherUid,
    String? coverRequestKey,
  }) async {
    final g = _grant;
    final gen = _generation;
    if (g == null) return null;
    final record = await _repository.upsertAttendanceRecord(
      teacherGrant: g,
      classId: classId,
      className: className,
      dateIso: dateIso,
      period: period,
      studentCode: studentCode,
      studentDisplayName: studentDisplayName,
      status: status,
      classTeacherUid: classTeacherUid,
      coverRequestKey: coverRequestKey,
    );
    if (gen != _generation) return null;
    if (privateTeacherNote != null) {
      await _repository.savePrivateNote(
        ownerUid: g.uid,
        recordKey: record.recordKey,
        note: privateTeacherNote,
      );
    }
    return record;
  }

  Future<bool> markHandled(String recordKey) async {
    final g = _grant;
    if (g == null || !canAccessOfficeView) return false;
    try {
      await _repository.markRecordHandled(
        officeGrant: g,
        recordKey: recordKey,
      );
      return true;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> assignOfficeOwner({
    required String recordKey,
    required String? ownerUid,
    required String? ownerName,
  }) async {
    final g = _grant;
    if (g == null || !canAccessOfficeView) return false;
    try {
      await _repository.assignOfficeOwner(
        officeGrant: g,
        recordKey: recordKey,
        ownerUid: ownerUid,
        ownerName: ownerName,
      );
      return true;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return false;
    }
  }

  Future<PrivateAttendanceNote?> loadMyPrivateNote(String recordKey) async {
    final g = _grant;
    final gen = _generation;
    if (g == null) return null;
    final note = await _repository.loadPrivateNote(
      ownerUid: g.uid,
      recordKey: recordKey,
    );
    return gen == _generation ? note : null;
  }

  @override
  void dispose() {
    _resetState();
    super.dispose();
  }
}
