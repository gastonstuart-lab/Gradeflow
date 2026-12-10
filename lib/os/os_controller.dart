/// GradeFlow OS — OS Controller
///
/// [GradeFlowOSController] is the central state machine for the OS shell.
/// It tracks overlay states (idle, launcher, notification shade, assistant),
/// home page index, selected class, and teach-mode flag.
///
/// Navigation between surfaces still happens through go_router; this
/// controller manages purely the OS chrome on top of routed content.

import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:gradeflow/os/os_presenter_mode.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SURFACE ENUM
// ─────────────────────────────────────────────────────────────────────────────

enum OSSurface {
  /// Teacher's personal home workspace.
  home,

  /// Teacher-wide planning workspace.
  planner,

  /// Focused single-class workspace.
  classWorkspace,

  /// Classroom-safe projection / teaching mode.
  teach,

  /// School notices, staff messaging, shared PDFs, and attendance follow-ups.
  communication,

  /// Any other routed screen (existing app).
  other,
}

// ─────────────────────────────────────────────────────────────────────────────
// CONTROLLER
// ─────────────────────────────────────────────────────────────────────────────

class GradeFlowOSController extends ChangeNotifier {
  GradeFlowOSController({bool startDefaultIdleTimerInTests = false})
      : _startDefaultIdleTimerInTests = startDefaultIdleTimerInTests {
    unawaited(_loadIdleTimeout());
  }
  final bool _startDefaultIdleTimerInTests;
  bool _disposed = false;
  bool _idleTimeoutChanged = false;
  bool _hasExplicitIdleDelay = false;

  bool get _shouldRunIdleTimer {
    if (_disposed ||
        _idleTimeoutMinutes <= 0 ||
        _activeSurface != OSSurface.home ||
        _presenterMode ||
        _teachingActivityPaused) {
      return false;
    }
    if (_hasExplicitIdleDelay || _startDefaultIdleTimerInTests) return true;
    try {
      final bindingName = WidgetsBinding.instance.runtimeType.toString();
      return !bindingName.contains('TestWidgetsFlutterBinding');
    } catch (_) {
      return true;
    }
  }

  Future<void> _loadIdleTimeout() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (_disposed || _idleTimeoutChanged) return;
      final saved = p.getInt('screensaver.delay');
      _hasExplicitIdleDelay = saved != null;
      _idleTimeoutMinutes = (saved ?? 3).clamp(0, 30).toInt();
      _resetIdleTimer();
    } catch (_) { /* Automatic screensaver remains at default. */ }
  }

  Future<void> _saveIdleTimeout() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('screensaver.delay', _idleTimeoutMinutes);
    } catch (_) { /* Current session retains the setting. */ }
  }

  final PageStorageBucket pageStorageBucket = PageStorageBucket();

  // ── OS surface ────────────────────────────────────────────────────────────

  OSSurface _activeSurface = OSSurface.home;
  String? _activeClassId;

  // Last deliberately selected class is navigation context, not an active
  // class on the Home route. It is held only in this signed-in app session;
  // Home must still validate it against the current teacher's class list.
  String? _lastSelectedClassId;
  String? _selectionUserId;
  final PresenterModeStore _presenterStore = const PresenterModeStore();
  bool _presenterMode = false;
  bool _presenterHydrated = false;
  String? _presenterReturnRoute;
  int _presenterGeneration = 0;

  /// True while the initial per-account presenter-mode preference lookup is
  /// still in flight after authentication, so route frames suppress private UI.
  bool get isPresenterHydrating =>
      (_selectionUserId ?? '').trim().isNotEmpty && !_presenterHydrated;

  Future<void> ensurePresenterHydrated(String? userId) async {
    final cleanUid = (userId ?? '').trim();
    if (cleanUid.isEmpty) return;
    if (_selectionUserId == cleanUid && _presenterHydrated) return;
    bindSelectionToUser(cleanUid);
    await _hydratePresenterMode(cleanUid, _presenterGeneration);
  }

  /// Selection history must never survive a change of authenticated account.
  /// The first binding establishes the current owner; subsequent account
  /// changes and sign-out invalidate any class navigation context.
  void bindSelectionToUser(String? userId) {
    if (_selectionUserId == userId) return;
    _selectionUserId = userId;
    _lastSelectedClassId = null;
    _activeClassId = null;
    _navigatorOpen = false;
    _navigatorPinned = false;
    _presenterMode = false;
    _presenterReturnRoute = null;
    final cleanUid = (userId ?? '').trim();
    _presenterHydrated = cleanUid.isEmpty;
    final gen = ++_presenterGeneration;
    if (cleanUid.isNotEmpty) {
      unawaited(_hydratePresenterMode(userId!, gen));
    }
    notifyListeners();
  }

  Future<void> _hydratePresenterMode(String userId, int gen) async {
    final restored = await _presenterStore.loadForUser(userId);
    if (_disposed || gen != _presenterGeneration || _selectionUserId != userId) {
      return;
    }
    _presenterHydrated = true;
    if (!restored.active) {
      notifyListeners();
      return;
    }
    _presenterMode = true;
    _presenterReturnRoute = restored.returnRoute;
    _navigatorPinned = false;
    _idleActive = false;
    _idleTimer?.cancel();
    _closeAllOverlays();
    notifyListeners();
  }

  OSSurface get activeSurface => _activeSurface;
  String? get activeClassId => _activeClassId;
  String? get lastSelectedClassId => _lastSelectedClassId;
  bool get presenterMode => _presenterMode;
  String? get presenterReturnRoute => _presenterReturnRoute;

  void rememberSelectedClass(String classId) {
    if (classId.isEmpty || _lastSelectedClassId == classId) return;
    _lastSelectedClassId = classId;
    notifyListeners();
  }

  void setSurface(OSSurface surface, {String? classId}) {
    final nextClassId = surface == OSSurface.teach && classId == null
        ? (_activeClassId ?? _lastSelectedClassId)
        : classId;
    if (classId != null && classId.isNotEmpty) {
      // A routed Classroom/Class/Gradebook class becomes the default context
      // next time the teacher returns Home.
      _lastSelectedClassId = classId;
    }
    if (_activeSurface == surface && _activeClassId == nextClassId) return;
    _activeSurface = surface;
    _activeClassId = nextClassId;
    _idleActive = false;
    _resetIdleTimer();
    _closeAllOverlays();
    notifyListeners();
  }

  List<OSSurface> get swipeSurfaceSequence {
    if (_presenterMode) {
      return const [OSSurface.teach];
    }
    if ((_activeClassId ?? '').isNotEmpty) {
      return const [
        OSSurface.home,
        OSSurface.planner,
        OSSurface.classWorkspace,
        OSSurface.teach,
      ];
    }
    return const [
      OSSurface.home,
      OSSurface.planner,
      OSSurface.teach,
    ];
  }

  OSSurface? adjacentSurface(int step) {
    if (step == 0) return null;
    final sequence = swipeSurfaceSequence;
    final index = sequence.indexOf(_activeSurface);
    if (index < 0) return null;
    final targetIndex = index + step;
    if (targetIndex < 0 || targetIndex >= sequence.length) {
      return null;
    }
    return sequence[targetIndex];
  }

  // ── Home page index (PageView within HomeSurface) ─────────────────────────

  int _homePageIndex = 0;
  int get homePageIndex => _homePageIndex;

  void setHomePageIndex(int index) {
    if (_homePageIndex == index) return;
    _homePageIndex = index;
    notifyListeners();
  }

  // ── Quick Navigator ───────────────────────────────────────────────────────

  bool _navigatorOpen = false;
  bool _navigatorPinned = false;

  bool get navigatorOpen => _navigatorOpen;
  bool get navigatorPinned => _navigatorPinned;

  void openNavigator() {
    _navigatorOpen = true;
    _launcherOpen = false;
    _shadeOpen = false;
    _assistantOpen = false;
    notifyListeners();
  }

  void closeNavigator() {
    if (!_navigatorOpen) return;
    _navigatorOpen = false;
    notifyListeners();
  }

  void toggleNavigator() {
    if (_navigatorOpen) {
      closeNavigator();
    } else {
      openNavigator();
    }
  }

  void setNavigatorPinned(bool pinned) {
    final effectivePinned = !isInTeachMode && pinned;
    if (_navigatorPinned == effectivePinned &&
        (!effectivePinned ||
            (!_navigatorOpen &&
                !_launcherOpen &&
                !_shadeOpen &&
                !_assistantOpen))) {
      return;
    }
    _navigatorPinned = effectivePinned;
    if (effectivePinned) {
      _closeAllOverlays();
    }
    notifyListeners();
  }

  // ── Launcher ──────────────────────────────────────────────────────────────

  bool _launcherOpen = false;
  bool get launcherOpen => _launcherOpen;

  void openLauncher() {
    if (isInTeachMode) return;
    _launcherOpen = true;
    _navigatorOpen = false;
    _shadeOpen = false;
    _assistantOpen = false;
    notifyListeners();
  }

  void closeLauncher() {
    if (!_launcherOpen) return;
    _launcherOpen = false;
    notifyListeners();
  }

  void toggleLauncher() {
    if (_launcherOpen) {
      closeLauncher();
    } else {
      openLauncher();
    }
  }

  // ── Notification Shade ────────────────────────────────────────────────────

  bool _shadeOpen = false;
  bool get shadeOpen => _shadeOpen;

  void openShade() {
    if (isInTeachMode) return;
    _shadeOpen = true;
    _navigatorOpen = false;
    _launcherOpen = false;
    _assistantOpen = false;
    notifyListeners();
  }

  void closeShade() {
    if (!_shadeOpen) return;
    _shadeOpen = false;
    notifyListeners();
  }

  void toggleShade() {
    if (_shadeOpen) {
      closeShade();
    } else {
      openShade();
    }
  }

  // ── AI Assistant ──────────────────────────────────────────────────────────

  bool _assistantOpen = false;
  bool get assistantOpen => _assistantOpen;

  void openAssistant() {
    if (isInTeachMode) return;
    _assistantOpen = true;
    _navigatorOpen = false;
    _launcherOpen = false;
    _shadeOpen = false;
    notifyListeners();
  }

  void closeAssistant() {
    if (!_assistantOpen) return;
    _assistantOpen = false;
    notifyListeners();
  }

  void toggleAssistant() {
    if (_assistantOpen) {
      closeAssistant();
    } else {
      openAssistant();
    }
  }

  // ── Idle / Lock Screen ────────────────────────────────────────────────────

  bool _idleActive = false;
  bool _teachingActivityPaused = false;
  bool get idleActive => _idleActive;
  bool get teachingActivityPaused => _teachingActivityPaused;

  Timer? _idleTimer;

  /// Idle timeout in minutes (0 = never auto-idle). Defaults to 3 minutes
  /// when no saved preference exists.
  int _idleTimeoutMinutes = 3;
  int get idleTimeoutMinutes => _idleTimeoutMinutes;

  void setTeachingActivityPaused(bool paused) {
    if (_teachingActivityPaused == paused) return;
    _teachingActivityPaused = paused;
    if (paused) {
      _idleTimer?.cancel();
      if (_idleActive) {
        _idleActive = false;
        notifyListeners();
      }
    } else {
      _resetIdleTimer();
    }
  }

  void setIdleTimeout(int minutes) {
    _idleTimeoutChanged = true;
    _hasExplicitIdleDelay = true;
    _idleTimeoutMinutes = minutes.clamp(0, 30).toInt();
    _resetIdleTimer();
    unawaited(_saveIdleTimeout());
  }

  void syncScreensaverFromAppearance({
    required bool enabled,
    required int delayMinutes,
  }) {
    final target = enabled ? delayMinutes.clamp(0, 30).toInt() : 0;
    if (_idleTimeoutMinutes == target && _idleTimeoutChanged) return;
    _idleTimeoutChanged = true;
    _idleTimeoutMinutes = target;
    _resetIdleTimer();
  }

  void triggerIdle() {
    if (_activeSurface != OSSurface.home ||
        _presenterMode ||
        _teachingActivityPaused) {
      return;
    }
    _idleActive = true;
    _idleTimer?.cancel();
    notifyListeners();
  }

  void dismissIdle() {
    if (!_idleActive) return;
    _idleActive = false;
    _resetIdleTimer();
    notifyListeners();
  }

  /// Call this whenever the user interacts with the OS.
  void registerActivity() {
    if (_idleActive) return; // already idle — wait for explicit dismiss
    _resetIdleTimer();
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    if (!_shouldRunIdleTimer) {
      return;
    }
    _idleTimer = Timer(Duration(minutes: _idleTimeoutMinutes), () {
      if (!_idleActive) triggerIdle();
    });
  }

  // ── Teach & Presenter mode ────────────────────────────────────────────────

  bool get isInTeachMode => _presenterMode || _activeSurface == OSSurface.teach;

  void enterPresenterMode({String? returnRoute, String? classId}) {
    final wasActive = _presenterMode;
    _presenterGeneration++;
    if (!wasActive) {
      _presenterReturnRoute =
          PresenterModePolicy.sanitizeReturnLocation(returnRoute);
    }
    if (classId != null && classId.isNotEmpty) {
      _activeClassId = classId;
      _lastSelectedClassId = classId;
    }
    _presenterMode = true;
    _navigatorPinned = false;
    _idleActive = false;
    _idleTimer?.cancel();
    _closeAllOverlays();
    unawaited(_presenterStore.saveForUser(
      _selectionUserId,
      active: true,
      returnRoute: _presenterReturnRoute,
    ));
    notifyListeners();
  }

  String exitPresenterMode() {
    _presenterGeneration++;
    final restoreRoute =
        PresenterModePolicy.sanitizeReturnLocation(_presenterReturnRoute);
    _presenterMode = false;
    _presenterReturnRoute = null;
    _closeAllOverlays();
    _resetIdleTimer();
    unawaited(_presenterStore.saveForUser(
      _selectionUserId,
      active: false,
    ));
    notifyListeners();
    return restoreRoute;
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  void _closeAllOverlays() {
    _navigatorOpen = false;
    _launcherOpen = false;
    _shadeOpen = false;
    _assistantOpen = false;
  }

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void dispose() {
    _disposed = true;
    _idleTimer?.cancel();
    super.dispose();
  }
}
