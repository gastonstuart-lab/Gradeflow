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
  String? _error;

  NoticeAccessGrant? _grant;
  List<AttendanceFollowUpRecord> _records = const [];
  StreamSubscription<List<AttendanceFollowUpRecord>>? _recordsSub;

  bool get _cloudEnabled =>
      _useCloudBackendOverride ?? FirebaseService.isAvailable;

  bool get isLoading => _loading;
  String? get error => _error;
  NoticeAccessGrant? get grant => _grant;
  bool get hasAccess => _grant != null;
  bool get canAccessOfficeView =>
      _grant != null && grantHasOfficeAccess(_grant!);
  List<AttendanceFollowUpRecord> get records => _records;

  int get openFollowUpCount => _records
      .where(
        (r) =>
            r.status != LessonAttendanceStatus.present &&
            r.followUpStatus == OfficeFollowUpStatus.open,
      )
      .length;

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
    unawaited(_recordsSub?.cancel());
    _recordsSub = null;
    _loading = false;
    _error = null;
    _grant = null;
    _records = const [];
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
      _recordsSub = _repository.watchRecords(grant: grant).listen(
        (items) {
          if (gen != _generation) return;
          _records = items;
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
      _error = err.toString();
      _loading = false;
      notifyListeners();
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
  }) async {
    final g = _grant;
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
    );
    if (privateTeacherNote != null && privateTeacherNote.trim().isNotEmpty) {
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

  Future<PrivateAttendanceNote?> loadMyPrivateNote(String recordKey) async {
    final g = _grant;
    if (g == null) return null;
    return _repository.loadPrivateNote(ownerUid: g.uid, recordKey: recordKey);
  }

  @override
  void dispose() {
    _resetState();
    super.dispose();
  }
}
