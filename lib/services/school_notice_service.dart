import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/repositories/school_notice_repository.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/firebase_service.dart';

/// Account-scoped School Notices controller for Slice B1.
///
/// Clears all state immediately on sign-out or account switch using a generation
/// token guard so stale async responses from a previous account are discarded.
class SchoolNoticeService extends ChangeNotifier {
  SchoolNoticeService({SchoolNoticeRepository? repository})
      : _injectedRepository = repository;

  final SchoolNoticeRepository? _injectedRepository;

  String? _activeUid;
  int _generation = 0;
  bool _loading = false;
  bool _publishing = false;
  bool _confirming = false;
  String? _error;
  NoticeAccessGrant? _grant;
  List<SchoolNotice> _notices = const [];
  final Map<String, NoticeReceipt> _receiptsByNoticeId = {};
  final Map<String, NoticeAckTally> _talliesByNoticeId = {};
  String? _selectedNoticeId;

  bool get isLoading => _loading;
  bool get isPublishing => _publishing;
  bool get isConfirming => _confirming;
  String? get error => _error;
  NoticeAccessGrant? get accessGrant => _grant;
  bool get isProvisioned => _grant != null;
  bool get isPublisher => _grant?.isPublisher ?? false;
  List<SchoolNotice> get notices => _notices;
  String? get selectedNoticeId => _selectedNoticeId;

  SchoolNotice? get selectedNotice {
    final id = _selectedNoticeId;
    if (id == null) return null;
    for (final n in _notices) {
      if (n.noticeId == id) return n;
    }
    return null;
  }

  NoticeReceipt? receiptFor(String noticeId) => _receiptsByNoticeId[noticeId];
  NoticeAckTally? tallyFor(String noticeId) => _talliesByNoticeId[noticeId];

  bool isUnread(SchoolNotice notice) {
    final receipt = _receiptsByNoticeId[notice.noticeId];
    return receipt == null || !receipt.isReadFor(notice.version);
  }

  bool needsConfirmation(SchoolNotice notice) {
    if (!notice.isActive || !notice.requiresAck) return false;
    final receipt = _receiptsByNoticeId[notice.noticeId];
    return receipt == null || !receipt.isConfirmedFor(notice.version);
  }

  bool isConfirmedForCurrentVersion(SchoolNotice notice) {
    final receipt = _receiptsByNoticeId[notice.noticeId];
    return receipt != null && receipt.isConfirmedFor(notice.version);
  }

  List<SchoolNotice> get noticesNeedingConfirmation =>
      _notices.where(needsConfirmation).toList(growable: false);

  List<SchoolNotice> get unreadOnlyNotices => _notices
      .where((n) => isUnread(n) && !needsConfirmation(n))
      .toList(growable: false);

  /// Deduplicated attention count: a notice that is both unread and requires
  /// confirmation is counted once.
  int get totalAttentionCount =>
      noticesNeedingConfirmation.length + unreadOnlyNotices.length;

  SchoolNoticeRepository? _resolveRepository() {
    if (_injectedRepository != null) return _injectedRepository;
    if (!FirebaseService.isAvailable) return null;
    return FirestoreSchoolNoticeRepository();
  }

  void syncAuth(AuthService auth) {
    final nextUid = auth.isAuthenticated ? auth.currentUser?.userId : null;
    if (nextUid == _activeUid) return;

    _generation += 1;
    _activeUid = nextUid;
    _clearState();

    if (nextUid == null) {
      notifyListeners();
      return;
    }

    notifyListeners();
    Future.microtask(load);
  }

  Future<void> bindForUid(String? uid) async {
    _generation += 1;
    _activeUid = uid;
    _clearState();
    if (uid == null) {
      notifyListeners();
      return;
    }
    notifyListeners();
    await load();
  }

  void _clearState() {
    _loading = false;
    _publishing = false;
    _confirming = false;
    _error = null;
    _grant = null;
    _notices = const [];
    _receiptsByNoticeId.clear();
    _talliesByNoticeId.clear();
    _selectedNoticeId = null;
  }

  Future<void> load({String? preferredNoticeId}) async {
    final uid = _activeUid;
    final gen = _generation;
    if (uid == null) return;

    final repo = _resolveRepository();
    if (repo == null) {
      _error = 'School Notices requires an authenticated Firebase session.';
      notifyListeners();
      return;
    }

    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final grant = await repo.loadAccessGrant(uid: uid);
      if (gen != _generation) return;

      if (grant == null) {
        _grant = null;
        _notices = const [];
        _receiptsByNoticeId.clear();
        _talliesByNoticeId.clear();
        _selectedNoticeId = null;
        _loading = false;
        _error =
            'School Notices access has not been provisioned for this account.';
        notifyListeners();
        return;
      }

      final notices = await repo.loadNotices(grant: grant);
      if (gen != _generation) return;

      final receipts = await repo.loadMyReceipts(
        grant: grant,
        noticeIds: notices.map((n) => n.noticeId).toList(growable: false),
      );
      if (gen != _generation) return;

      _grant = grant;
      _notices = notices;
      _receiptsByNoticeId
        ..clear()
        ..addAll(receipts);

      if (preferredNoticeId != null &&
          notices.any((n) => n.noticeId == preferredNoticeId)) {
        _selectedNoticeId = preferredNoticeId;
      } else if (_selectedNoticeId == null ||
          !notices.any((n) => n.noticeId == _selectedNoticeId)) {
        _selectedNoticeId = notices.isNotEmpty ? notices.first.noticeId : null;
      }

      _loading = false;
      notifyListeners();

      // Load publisher-only tallies strictly for audiences this user can publish to.
      if (grant.isPublisher) {
        for (final n in notices) {
          if (n.requiresAck && grant.canPublishTo(n.audienceId)) {
            try {
              final tally =
                  await repo.loadPublisherTally(grant: grant, notice: n);
              if (gen != _generation) return;
              _talliesByNoticeId[n.noticeId] = tally;
            } catch (_) {
              // Ignore tally read failure for unauthorized audiences
            }
          }
        }
        notifyListeners();
      }
    } catch (e) {
      if (gen != _generation) return;
      _loading = false;
      _error = e.toString();
      notifyListeners();
    }
  }

  /// Selects a notice and immediately records a durable Read receipt for the
  /// current notice version (confirmation remains a separate explicit action).
  Future<void> selectAndMarkRead(String noticeId) async {
    final grant = _grant;
    final repo = _resolveRepository();
    final gen = _generation;
    final notice = _notices.cast<SchoolNotice?>().firstWhere(
          (n) => n?.noticeId == noticeId,
          orElse: () => null,
        );
    if (notice == null) return;

    _selectedNoticeId = notice.noticeId;
    notifyListeners();

    if (grant == null || repo == null) return;
    final existing = _receiptsByNoticeId[notice.noticeId];
    if (existing != null && existing.isReadFor(notice.version)) return;

    try {
      final updated = await repo.markNoticeRead(
        grant: grant,
        notice: notice,
        existingReceipt: existing,
      );
      if (gen != _generation) return;
      _receiptsByNoticeId[notice.noticeId] = updated;
      notifyListeners();
    } catch (e) {
      if (gen != _generation) return;
      _error = e.toString();
      notifyListeners();
    }
  }

  /// Explicitly confirms the current version of a notice (idempotent per version).
  Future<bool> confirmNotice(String noticeId) async {
    if (_confirming) return false;
    final grant = _grant;
    final repo = _resolveRepository();
    final gen = _generation;
    final notice = _notices.cast<SchoolNotice?>().firstWhere(
          (n) => n?.noticeId == noticeId,
          orElse: () => null,
        );
    if (grant == null || repo == null || notice == null) return false;
    if (!notice.isActive || !notice.requiresAck) return false;
    if (isConfirmedForCurrentVersion(notice)) return true;

    _confirming = true;
    notifyListeners();

    try {
      final updated = await repo.confirmNoticeVersion(
        grant: grant,
        notice: notice,
        existingReceipt: _receiptsByNoticeId[notice.noticeId],
      );
      if (gen != _generation) return false;
      _receiptsByNoticeId[notice.noticeId] = updated;
      _confirming = false;
      notifyListeners();
      return true;
    } catch (e) {
      if (gen != _generation) return false;
      _confirming = false;
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// Publishes a notice once using a deterministic [draft.clientNoticeId].
  Future<SchoolNotice?> publishNotice(NoticePublishDraft draft) async {
    if (_publishing) return null;
    final grant = _grant;
    final repo = _resolveRepository();
    final gen = _generation;
    if (grant == null || repo == null) return null;

    _publishing = true;
    _error = null;
    notifyListeners();

    try {
      final created = await repo.publishNotice(grant: grant, draft: draft);
      if (gen != _generation) return null;
      _publishing = false;
      await load(preferredNoticeId: created.noticeId);
      return created;
    } catch (e) {
      if (gen != _generation) return null;
      _publishing = false;
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Issues a substantive version increment (e.g., v1 -> v2) that preserves
  /// prior receipts and requests fresh confirmation when enabled.
  Future<SchoolNotice?> issueCorrection({
    required SchoolNotice existing,
    required String updatedTitle,
    required String updatedBody,
    required String changeSummary,
    bool requestFreshAck = true,
  }) async {
    if (_publishing) return null;
    final grant = _grant;
    final repo = _resolveRepository();
    final gen = _generation;
    if (grant == null || repo == null) return null;

    _publishing = true;
    _error = null;
    notifyListeners();

    try {
      final updated = await repo.issueSubstantiveCorrection(
        grant: grant,
        existing: existing,
        updatedTitle: updatedTitle,
        updatedBody: updatedBody,
        changeSummary: changeSummary,
        requestFreshAck: requestFreshAck,
      );
      if (gen != _generation) return null;
      _publishing = false;
      await load(preferredNoticeId: updated.noticeId);
      return updated;
    } catch (e) {
      if (gen != _generation) return null;
      _publishing = false;
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }
}
