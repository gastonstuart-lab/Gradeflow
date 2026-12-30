import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/repositories/cover_request_repository.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/firebase_service.dart';

/// Shared one-lesson Cover Request service connecting Teacher Planner /
/// Communication -> Office Inbox -> Academic Affairs cover fallback.
class CoverRequestService extends ChangeNotifier {
  CoverRequestService({
    CoverRequestRepository? repository,
    bool? useCloudBackend,
  })  : _repository = repository ?? FirestoreCoverRequestRepository(),
        _useCloudBackendOverride = useCloudBackend;

  final CoverRequestRepository _repository;
  final bool? _useCloudBackendOverride;

  String? _boundUid;
  int _generation = 0;
  bool _loading = false;
  String? _error;

  NoticeAccessGrant? _grant;
  List<CoverRequestRecord> _requests = const [];
  List<StaffDirectoryCandidate> _staffCandidates = const [];
  String? _selectedRequestKey;
  StreamSubscription<List<CoverRequestRecord>>? _requestsSub;

  bool get _cloudEnabled =>
      _useCloudBackendOverride ?? FirebaseService.isAvailable;

  bool get isLoading => _loading;
  String? get error => _error;
  NoticeAccessGrant? get grant => _grant;
  bool get hasAccess => _grant != null;
  bool get canAccessOfficeView =>
      _grant != null && grantHasOfficeAccess(_grant!);
  List<CoverRequestRecord> get requests => _requests;
  List<StaffDirectoryCandidate> get staffCandidates => _staffCandidates;
  String? get selectedRequestKey => _selectedRequestKey;

  List<CoverRequestRecord> get activeRequests =>
      _requests.where((r) => r.isActive).toList(growable: false);

  int get unassignedCount =>
      activeRequests.where((r) => r.status == CoverRequestStatus.unassigned).length;

  int get assignedCount =>
      activeRequests.where((r) => r.status == CoverRequestStatus.assigned).length;

  int get confirmedCount =>
      activeRequests.where((r) => r.status == CoverRequestStatus.confirmed).length;

  CoverRequestRecord? get selectedRequest {
    final key = _selectedRequestKey;
    if (key == null) return activeRequests.isNotEmpty ? activeRequests.first : null;
    for (final r in _requests) {
      if (r.requestKey == key) return r;
    }
    return activeRequests.isNotEmpty ? activeRequests.first : null;
  }

  /// Checks whether [candidateUid] already has an active cover assignment
  /// in the same `(dateIso, period)` to prevent double bookings.
  bool hasSlotConflict({
    required String candidateUid,
    required String dateIso,
    required String period,
    String? excludeRequestKey,
  }) {
    final cleanUid = candidateUid.trim();
    if (cleanUid.isEmpty) return false;
    for (final r in activeRequests) {
      if (excludeRequestKey != null && r.requestKey == excludeRequestKey) {
        continue;
      }
      if (r.dateIso == dateIso &&
          r.period == period &&
          r.hasAssignedCover &&
          r.assignedCoverUid == cleanUid) {
        return true;
      }
    }
    return false;
  }

  /// Total detected double-booking conflicts across active cover requests.
  int get conflictCount {
    final seen = <String>{};
    var conflicts = 0;
    for (final r in activeRequests) {
      if (!r.hasAssignedCover) continue;
      final slot = '${r.assignedCoverUid}__${r.dateIso}__${r.period}';
      if (!seen.add(slot)) conflicts++;
    }
    return conflicts;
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
    unawaited(_requestsSub?.cancel());
    _requestsSub = null;
    _loading = false;
    _error = null;
    _grant = null;
    _requests = const [];
    _staffCandidates = const [];
    _selectedRequestKey = null;
  }

  Future<void> _bindUser(String uid, int gen) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final grant = await _repository.loadAccessGrant(uid);
      if (gen != _generation) return;
      _grant = grant;
      if (grant == null) {
        _loading = false;
        notifyListeners();
        return;
      }
      final staff = await _repository.loadStaffDirectory(grant.schoolKey);
      if (gen != _generation) return;
      _staffCandidates = staff;
      _requestsSub = _repository.watchRequests(grant: grant).listen(
        (items) {
          if (gen != _generation) return;
          _requests = items;
          if (_selectedRequestKey == null && activeRequests.isNotEmpty) {
            _selectedRequestKey = activeRequests.first.requestKey;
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
      _error = err.toString();
      _loading = false;
      notifyListeners();
    }
  }

  void selectRequest(String requestKey) {
    if (_selectedRequestKey == requestKey) return;
    _selectedRequestKey = requestKey;
    notifyListeners();
  }

  CoverRequestRecord? findByKey(String requestKey) {
    for (final r in _requests) {
      if (r.requestKey == requestKey) return r;
    }
    return null;
  }

  Future<CoverRequestRecord?> submitCoverRequest({
    required String classId,
    required String className,
    required String dateIso,
    required String period,
    required String reason,
    required String handoverSummary,
    String lessonTimeLabel = '',
    String roomLabel = '',
    String lessonGoal = '',
    String booksAndMaterials = '',
    String essentialNotes = '',
    List<CoverSeatEntry> seatingSnapshot = const [],
    String? initialCoverUid,
    String? initialCoverName,
  }) async {
    final g = _grant;
    if (g == null) return null;
    final key = canonicalCoverRequestKey(
      classId: classId,
      dateIso: dateIso,
      period: period,
    );
    if ((initialCoverUid ?? '').trim().isNotEmpty &&
        hasSlotConflict(
          candidateUid: initialCoverUid!,
          dateIso: dateIso,
          period: period,
          excludeRequestKey: key,
        )) {
      _error = 'Selected colleague already has an active cover assignment in $period on $dateIso.';
      notifyListeners();
      return null;
    }
    _error = null;
    try {
      final rec = await _repository.upsertCoverRequest(
        requesterGrant: g,
        classId: classId,
        className: className,
        dateIso: dateIso,
        period: period,
        reason: reason,
        handoverSummary: handoverSummary,
        lessonTimeLabel: lessonTimeLabel,
        roomLabel: roomLabel,
        lessonGoal: lessonGoal,
        booksAndMaterials: booksAndMaterials,
        essentialNotes: essentialNotes,
        seatingSnapshot: seatingSnapshot,
        initialCoverUid: initialCoverUid,
        initialCoverName: initialCoverName,
      );
      _selectedRequestKey = rec.requestKey;
      notifyListeners();
      return rec;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return null;
    }
  }

  Future<bool> assignCover({
    required String requestKey,
    required String coverUid,
    required String coverName,
  }) async {
    final g = _grant;
    if (g == null) return false;
    CoverRequestRecord? target;
    for (final r in _requests) {
      if (r.requestKey == requestKey) {
        target = r;
        break;
      }
    }
    if (target == null) return false;
    if (hasSlotConflict(
      candidateUid: coverUid,
      dateIso: target.dateIso,
      period: target.period,
      excludeRequestKey: requestKey,
    )) {
      _error = '$coverName already has a cover assignment in ${target.period} on ${target.dateIso}.';
      notifyListeners();
      return false;
    }
    _error = null;
    try {
      await _repository.assignCoverTeacher(
        actorGrant: g,
        requestKey: requestKey,
        coverUid: coverUid,
        coverName: coverName,
      );
      return true;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> confirmCover(String requestKey) async {
    final g = _grant;
    if (g == null) return false;
    try {
      await _repository.confirmCoverAssignment(
        actorGrant: g,
        requestKey: requestKey,
      );
      return true;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> declineCover(String requestKey) async {
    final g = _grant;
    if (g == null) return false;
    try {
      await _repository.declineCoverAssignment(
        actorGrant: g,
        requestKey: requestKey,
      );
      return true;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> submitHandback({
    required String requestKey,
    required String handbackNote,
  }) async {
    final g = _grant;
    if (g == null) return false;
    try {
      await _repository.submitHandbackNote(
        actorGrant: g,
        requestKey: requestKey,
        handbackNote: handbackNote,
      );
      return true;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> setOfficialAttendanceSubmitted({
    required String requestKey,
    required bool submitted,
  }) async {
    final g = _grant;
    if (g == null) return false;
    try {
      await _repository.setOfficialAttendanceSubmitted(
        actorGrant: g,
        requestKey: requestKey,
        submitted: submitted,
      );
      return true;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> assignOfficeOwner({
    required String requestKey,
    required String? ownerUid,
    required String? ownerName,
  }) async {
    final g = _grant;
    if (g == null || !canAccessOfficeView) return false;
    try {
      await _repository.assignOfficeOwner(
        actorGrant: g,
        requestKey: requestKey,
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

  Future<bool> cancelCover(String requestKey) async {
    final g = _grant;
    if (g == null) return false;
    try {
      await _repository.cancelCoverRequest(
        actorGrant: g,
        requestKey: requestKey,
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
