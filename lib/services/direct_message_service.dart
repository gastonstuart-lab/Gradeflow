import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/direct_message_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/repositories/direct_message_repository.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/firebase_service.dart';

/// Provisioned 1:1 colleague messaging service (Communication Centre Slice B2).
///
/// - Strictly scoped to server-provisioned school members (`communicationAccess/{uid}`).
/// - Immediately clears all state on sign-out or account switch.
/// - Uses deterministic `clientMessageId` for idempotent retry without duplicates.
class DirectMessageService extends ChangeNotifier {
  DirectMessageService({
    DirectMessageRepository? repository,
    bool? useCloudBackend,
  })  : _repository = repository ?? FirestoreDirectMessageRepository(),
        _useCloudBackendOverride = useCloudBackend;

  final DirectMessageRepository _repository;
  final bool? _useCloudBackendOverride;

  String? _boundUid;
  int _generation = 0;
  int _messageGeneration = 0;
  bool _loading = false;
  String? _error;

  NoticeAccessGrant? _grant;
  List<StaffDirectoryMember> _directory = const [];
  List<DirectMessageThread> _threads = const [];
  String? _selectedThreadId;
  List<DirectMessageItem> _selectedMessages = const [];
  final Map<String, DirectThreadReadState?> _readStates = {};
  final List<PendingDirectMessage> _pendingOutbox = [];
  int _clientMsgSeq = 0;

  StreamSubscription<List<DirectMessageThread>>? _threadsSub;
  StreamSubscription<List<DirectMessageItem>>? _messagesSub;
  final Map<String, StreamSubscription<DirectThreadReadState?>> _readSubs = {};

  bool get _cloudEnabled =>
      _useCloudBackendOverride ?? FirebaseService.isAvailable;

  bool get isLoading => _loading;
  String? get error => _error;
  NoticeAccessGrant? get grant => _grant;
  bool get hasAccess => _grant != null;
  List<StaffDirectoryMember> get directory => _directory;
  List<DirectMessageThread> get threads => _threads;
  String? get selectedThreadId => _selectedThreadId;
  List<DirectMessageItem> get selectedMessages => _selectedMessages;
  List<PendingDirectMessage> get pendingOutbox =>
      List.unmodifiable(_pendingOutbox);

  DirectMessageThread? get selectedThread {
    final id = _selectedThreadId;
    if (id == null) return null;
    for (final t in _threads) {
      if (t.threadId == id) return t;
    }
    return null;
  }

  List<StaffDirectoryMember> get availableColleagues {
    final uid = _grant?.uid;
    if (uid == null) return const [];
    return _directory.where((m) => m.uid != uid && m.active).toList();
  }

  bool isThreadUnread(String threadId) {
    final myUid = _grant?.uid;
    if (myUid == null) return false;
    DirectMessageThread? thread;
    for (final t in _threads) {
      if (t.threadId == threadId) {
        thread = t;
        break;
      }
    }
    if (thread == null) return false;
    if (thread.lastSenderUid.isEmpty || thread.lastSenderUid == myUid) {
      return false;
    }
    final readState = _readStates[threadId];
    if (readState == null) return true;
    return thread.lastMessageAt.isAfter(readState.lastReadAt);
  }

  int get totalUnreadCount {
    var count = 0;
    for (final t in _threads) {
      if (isThreadUnread(t.threadId)) count++;
    }
    return count;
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

  /// Explicit loader for unit/widget tests or manual refresh.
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
    _messageGeneration++;
    unawaited(_threadsSub?.cancel());
    _threadsSub = null;
    unawaited(_messagesSub?.cancel());
    _messagesSub = null;
    for (final sub in _readSubs.values) {
      unawaited(sub.cancel());
    }
    _readSubs.clear();
    _loading = false;
    _error = null;
    _grant = null;
    _directory = const [];
    _threads = const [];
    _selectedThreadId = null;
    _selectedMessages = const [];
    _readStates.clear();
    _pendingOutbox.clear();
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
      _directory = await _repository.loadStaffDirectory(grant.schoolKey);
      if (gen != _generation) return;

      _threadsSub = _repository
          .watchThreads(schoolKey: grant.schoolKey, uid: grant.uid)
          .listen(
        (threads) {
          if (gen != _generation) return;
          _threads = threads;
          _syncReadStateSubscriptions(grant.schoolKey, grant.uid, threads, gen);
          if (_selectedThreadId == null && threads.isNotEmpty) {
            selectThread(threads.first.threadId, autoMarkRead: false);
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

  void _syncReadStateSubscriptions(
    String schoolKey,
    String uid,
    List<DirectMessageThread> threads,
    int gen,
  ) {
    final activeIds = threads.map((t) => t.threadId).toSet();
    final staleIds =
        _readSubs.keys.where((id) => !activeIds.contains(id)).toList();
    for (final id in staleIds) {
      unawaited(_readSubs.remove(id)?.cancel());
      _readStates.remove(id);
    }
    for (final thread in threads) {
      if (_readSubs.containsKey(thread.threadId)) continue;
      _readSubs[thread.threadId] = _repository
          .watchReadState(
        schoolKey: schoolKey,
        threadId: thread.threadId,
        uid: uid,
      )
          .listen((readState) {
        if (gen != _generation) return;
        _readStates[thread.threadId] = readState;
        notifyListeners();
      }, onError: (Object err) {
        if (gen != _generation) return;
        _readStates.remove(thread.threadId);
        _error = err.toString();
        notifyListeners();
      });
    }
  }

  Future<DirectMessageThread?> openOrCreateDirectThread(
    StaffDirectoryMember colleague,
  ) async {
    final g = _grant;
    final gen = _generation;
    if (g == null) return null;
    final thread = await _repository.ensureDirectThread(
      senderGrant: g,
      colleague: colleague,
    );
    if (gen != _generation) return null;
    selectThread(thread.threadId);
    return thread;
  }

  void selectThread(String threadId, {bool autoMarkRead = true}) {
    final g = _grant;
    if (g == null) return;
    if (_selectedThreadId != threadId || _messagesSub == null) {
      _selectedThreadId = threadId;
      _selectedMessages = const [];
      unawaited(_messagesSub?.cancel());
      final gen = _generation;
      final messageGen = ++_messageGeneration;
      _messagesSub = _repository
          .watchMessages(schoolKey: g.schoolKey, threadId: threadId)
          .listen((messages) {
        if (gen != _generation ||
            messageGen != _messageGeneration ||
            _selectedThreadId != threadId) return;
        _selectedMessages = messages;
        // Clear any pending outbox items that are now confirmed in server stream.
        final confirmedIds = messages.map((m) => m.clientMessageId).toSet();
        _pendingOutbox.removeWhere(
          (p) =>
              p.threadId == threadId &&
              confirmedIds.contains(p.clientMessageId),
        );
        notifyListeners();
      }, onError: (Object err) {
        if (gen != _generation ||
            messageGen != _messageGeneration ||
            _selectedThreadId != threadId) return;
        _error = err.toString();
        _selectedMessages = const [];
        unawaited(_messagesSub?.cancel());
        _messagesSub = null;
        notifyListeners();
      });
    }
    if (autoMarkRead) {
      unawaited(markThreadRead(threadId));
    }
    notifyListeners();
  }

  Future<void> markThreadRead(String threadId) async {
    final g = _grant;
    if (g == null) return;
    final lastMsgId =
        _selectedThreadId == threadId && _selectedMessages.isNotEmpty
            ? _selectedMessages.last.messageId
            : null;
    await _repository.markThreadRead(
      schoolKey: g.schoolKey,
      threadId: threadId,
      uid: g.uid,
      lastReadMessageId: lastMsgId,
    );
  }

  Future<bool> sendMessage(
    String rawBody, {
    String? threadId,
    String? clientMessageId,
  }) async {
    final g = _grant;
    final gen = _generation;
    final targetThreadId = threadId ?? _selectedThreadId;
    final body = rawBody.trim();
    if (g == null || targetThreadId == null || body.isEmpty) return false;

    final id = clientMessageId ??
        'msg_${g.uid}_${DateTime.now().microsecondsSinceEpoch}_${++_clientMsgSeq}';

    final existingIdx =
        _pendingOutbox.indexWhere((p) => p.clientMessageId == id);
    if (existingIdx == -1) {
      _pendingOutbox.add(
        PendingDirectMessage(
          clientMessageId: id,
          threadId: targetThreadId,
          body: body,
          createdAt: DateTime.now(),
          status: DirectMessageDeliveryStatus.sending,
        ),
      );
    } else {
      _pendingOutbox[existingIdx] = _pendingOutbox[existingIdx].copyWith(
        status: DirectMessageDeliveryStatus.sending,
        clearError: true,
      );
    }
    notifyListeners();

    try {
      await _repository.sendMessage(
        senderGrant: g,
        threadId: targetThreadId,
        body: body,
        clientMessageId: id,
      );
      if (gen != _generation) return false;
      _pendingOutbox.removeWhere((p) => p.clientMessageId == id);
      notifyListeners();
      return true;
    } catch (err) {
      if (gen != _generation) return false;
      final idx = _pendingOutbox.indexWhere((p) => p.clientMessageId == id);
      if (idx != -1) {
        _pendingOutbox[idx] = _pendingOutbox[idx].copyWith(
          status: DirectMessageDeliveryStatus.failed,
          errorMessage: err.toString(),
        );
      }
      notifyListeners();
      return false;
    }
  }

  Future<bool> retryPendingMessage(String clientMessageId) async {
    final idx =
        _pendingOutbox.indexWhere((p) => p.clientMessageId == clientMessageId);
    if (idx == -1) return false;
    final pending = _pendingOutbox[idx];
    return sendMessage(
      pending.body,
      threadId: pending.threadId,
      clientMessageId: pending.clientMessageId,
    );
  }

  @override
  void dispose() {
    _resetState();
    super.dispose();
  }
}
