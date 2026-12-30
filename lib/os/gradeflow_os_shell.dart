/// GradeFlow OS - Shell
///
/// [GradeFlowOSShell] wraps OS surfaces and legacy routed pages with the
/// shared dock and overlay chrome.

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/os/os_dock.dart';
import 'package:gradeflow/os/os_launcher.dart';
import 'package:gradeflow/os/os_notification_shade.dart';
import 'package:gradeflow/os/os_assistant.dart';
import 'package:gradeflow/os/os_idle_screen.dart';
import 'package:gradeflow/os/os_quick_navigator.dart';
import 'package:gradeflow/os/os_quick_navigator_state.dart';
import 'package:gradeflow/os/os_presenter_mode.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/locale_controller.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/widgets/teacher_appearance_overlay.dart';

class GradeFlowOSShell extends StatefulWidget {
  const GradeFlowOSShell({
    super.key,
    required this.child,
    this.teachMode = false,
  });

  final Widget child;

  /// When true, the dock is hidden and teach-mode chrome is applied.
  final bool teachMode;

  @override
  State<GradeFlowOSShell> createState() => _GradeFlowOSShellState();
}

class _GradeFlowOSShellState extends State<GradeFlowOSShell> {
  final ValueNotifier<Offset?> _ambientPointer = ValueNotifier<Offset?>(null);
  final QuickNavigatorPreferencesStore _navigatorStore =
      const QuickNavigatorPreferencesStore();
  QuickNavigatorPreferences _navigatorPrefs =
      QuickNavigatorPreferences.defaults();
  String? _loadedNavigatorUid;
  bool _navigatorPrefsLoaded = false;
  bool _openedByHover = false;
  Timer? _hoverCollapseTimer;
  int _prefsGeneration = 0;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = Provider.of<AuthService?>(context);
    final userId = auth?.currentUser?.userId;
    if (!_navigatorPrefsLoaded || _loadedNavigatorUid != userId) {
      _loadNavigatorPrefsFor(userId);
    }
  }

  void _loadNavigatorPrefsFor(String? userId) {
    final gen = ++_prefsGeneration;
    _loadedNavigatorUid = userId;
    _navigatorPrefsLoaded = true;
    _openedByHover = false;
    _hoverCollapseTimer?.cancel();
    if ((userId ?? '').trim().isEmpty) {
      final defaults = QuickNavigatorPreferences.defaults();
      _navigatorPrefs = defaults;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || gen != _prefsGeneration) return;
        context.read<GradeFlowOSController>().setNavigatorPinned(defaults.pinned);
      });
      return;
    }
    unawaited(() async {
      final loaded = await _navigatorStore.loadForUser(userId);
      if (!mounted || gen != _prefsGeneration) return;
      setState(() => _navigatorPrefs = loaded);
      context.read<GradeFlowOSController>().setNavigatorPinned(loaded.pinned);
    }());
  }

  void _updateNavigatorPrefs(QuickNavigatorPreferences next) {
    final sanitized = next.sanitized();
    setState(() => _navigatorPrefs = sanitized);
    context.read<GradeFlowOSController>().setNavigatorPinned(sanitized.pinned);
    unawaited(_navigatorStore.saveForUser(_loadedNavigatorUid, sanitized));
  }

  void _handleHoverOpen() {
    _hoverCollapseTimer?.cancel();
    final controller = context.read<GradeFlowOSController>();
    if (!controller.navigatorOpen && !controller.navigatorPinned) {
      _openedByHover = true;
      controller.openNavigator();
    }
  }

  void _handleTapOpen() {
    _hoverCollapseTimer?.cancel();
    _openedByHover = false;
    context.read<GradeFlowOSController>().openNavigator();
  }

  void _handlePointerEnterRail() {
    _hoverCollapseTimer?.cancel();
  }

  void _handlePointerExitRail() {
    if (!_openedByHover) return;
    _hoverCollapseTimer?.cancel();
    _hoverCollapseTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted || !_openedByHover) return;
      final controller = context.read<GradeFlowOSController>();
      if (controller.navigatorOpen && !controller.navigatorPinned) {
        _openedByHover = false;
        controller.closeNavigator();
      }
    });
  }

  void _togglePresenterMode() {
    _hoverCollapseTimer?.cancel();
    _openedByHover = false;
    final controller = context.read<GradeFlowOSController>();
    final router = GoRouter.maybeOf(context);
    if (controller.presenterMode) {
      final restoreRoute = controller.exitPresenterMode();
      if (router != null && mounted) {
        router.go(restoreRoute);
      }
      return;
    }

    final currentUri =
        router?.routeInformationProvider.value.uri ?? Uri(path: AppRoutes.osHome);
    final classId = PresenterModePolicy.classIdForPath(currentUri.path) ??
        controller.activeClassId ??
        controller.lastSelectedClassId;
    controller.enterPresenterMode(
      returnRoute: currentUri.toString(),
      classId: classId,
    );
    final target = PresenterModePolicy.entryDestinationFor(currentUri: currentUri);
    if (router != null && mounted && target != currentUri.toString()) {
      router.go(target);
    }
  }

  bool _onKey(KeyEvent event) {
    if (!mounted) return false;
    final controller = context.read<GradeFlowOSController>();
    if (controller.idleActive) {
      if (event is KeyDownEvent) controller.dismissIdle();
      return true;
    }
    controller.registerActivity();
    if (event is! KeyDownEvent) return false;

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (controller.navigatorOpen) {
        _hoverCollapseTimer?.cancel();
        _openedByHover = false;
        controller.closeNavigator();
        return true;
      }
      if (controller.launcherOpen) {
        controller.closeLauncher();
        return true;
      }
      if (controller.shadeOpen) {
        controller.closeShade();
        return true;
      }
      if (controller.assistantOpen) {
        controller.closeAssistant();
        return true;
      }
    }

    if (HardwareKeyboard.instance.isAltPressed &&
        event.logicalKey == LogicalKeyboardKey.keyN) {
      _hoverCollapseTimer?.cancel();
      _openedByHover = false;
      controller.toggleNavigator();
      return true;
    }

    if (HardwareKeyboard.instance.isAltPressed &&
        event.logicalKey == LogicalKeyboardKey.keyP) {
      _togglePresenterMode();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _hoverCollapseTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _ambientPointer.dispose();
    super.dispose();
  }
  static const double _swipeCommitDistance = 78;
  static const double _swipeCommitVelocity = 640;

  double _dragDx = 0;
  bool _dragging = false;

  bool _canSwipeNavigate(GradeFlowOSController controller) {
    return !controller.navigatorOpen &&
        !controller.launcherOpen &&
        !controller.shadeOpen &&
        !controller.assistantOpen &&
        !controller.idleActive;
  }

  bool _enableSwipeNavigation() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
        return true;
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      case TargetPlatform.fuchsia:
        return false;
    }
  }

  void _onHorizontalDragStart(GradeFlowOSController controller) {
    if (!_canSwipeNavigate(controller)) return;
    setState(() {
      _dragging = true;
      _dragDx = 0;
    });
  }

  void _onHorizontalDragUpdate(
    DragUpdateDetails details,
    GradeFlowOSController controller,
    double width,
  ) {
    if (!_dragging || !_canSwipeNavigate(controller)) return;
    final maxTravel = width * 0.36;
    setState(() {
      _dragDx = (_dragDx + details.delta.dx).clamp(-maxTravel, maxTravel);
    });
  }

  void _onHorizontalDragEnd(
    BuildContext context,
    DragEndDetails details,
    GradeFlowOSController controller,
  ) {
    if (!_dragging) return;
    final velocity = details.primaryVelocity ?? 0;
    final shouldCommit = _dragDx.abs() >= _swipeCommitDistance ||
        velocity.abs() >= _swipeCommitVelocity;
    final step = _dragDx < 0 ? 1 : -1;
    final target = shouldCommit ? controller.adjacentSurface(step) : null;

    setState(() {
      _dragging = false;
      _dragDx = 0;
    });

    if (target == null) return;
    final route = _routeForSurface(controller, target);
    if (route != null && context.mounted) {
      context.go(route);
    }
  }

  String? _routeForSurface(
    GradeFlowOSController controller,
    OSSurface surface,
  ) {
    switch (surface) {
      case OSSurface.home:
        return AppRoutes.osHome;
      case OSSurface.planner:
        return AppRoutes.osPlanner;
      case OSSurface.classWorkspace:
        final classId = controller.activeClassId;
        if ((classId ?? '').isEmpty) return null;
        return '${AppRoutes.osClass}/$classId';
      case OSSurface.teach:
        return AppRoutes.osTeach;
      case OSSurface.communication:
        return AppRoutes.communication;
      case OSSurface.other:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<GradeFlowOSController>();
    final mq = MediaQuery.of(context);
    final isPhone = mq.size.shortestSide < 600;
    final presenterMode = controller.presenterMode;
    final effectiveTeachMode = widget.teachMode || presenterMode;

    // Keep the approved floating Home dock on roomy screens. On phones
    // and short windows (including classroom projector/zoomed layouts),
    // reserve the dock's footprint outside the scroll viewport so it cannot
    // obscure text or intercept Home actions.
    final homeBehindFloatingDock = !effectiveTeachMode &&
        controller.activeSurface == OSSurface.home &&
        !isPhone &&
        mq.size.height >= 760;
    final dockBottomMargin = isPhone
        ? OSSpacing.phoneDockBottomMargin
        : OSSpacing.dockBottomMargin;
    final dockReserve = effectiveTeachMode
        ? 0.0
        : (isPhone ? OSSpacing.phoneDockHeight : OSSpacing.dockHeight) + dockBottomMargin;

    // The account/settings menu lives only in the approved Home header.
    // Other screens preserve their own controls and full working area; users
    // return Home via the dock to change personalisation or sign out.

    final canPin = !effectiveTeachMode &&
        !isPhone &&
        mq.size.width >= kQuickNavigatorPinBreakpoint;
    final effectivePinned = canPin && controller.navigatorPinned;

    final adjustedMQ = mq.copyWith(
      padding: mq.padding.copyWith(
        bottom: mq.padding.bottom,
      ),
    );
    final dragProgress =
        (_dragDx.abs() / (mq.size.width * 0.8)).clamp(0.0, 1.0);
    final surfaceOpacity = 1.0 - (dragProgress * 0.18);
    final swipeNavigationEnabled = _enableSwipeNavigation();

    final shellStack = Stack(
      children: [
        // The painter is a background layer, painted BEFORE all routed UI.
        // It cannot tint or cover grading cells, buttons, cards, text or menus.
        Positioned.fill(
          child: TeacherAppearanceOverlay(
            pointer: _ambientPointer,
            teachMode: effectiveTeachMode,
            presenterMode: presenterMode,
            attenuation: effectiveTeachMode
                ? 0.18
                : switch (controller.activeSurface) {
                    OSSurface.home => 1.0,
                    OSSurface.planner => 1.0,
                    OSSurface.classWorkspace => 0.55,
                    OSSurface.teach => 0.18,
                    OSSurface.communication => 0.65,
                    OSSurface.other => 0.70,
                  },
          ),
        ),
        Positioned.fill(
          left: effectivePinned ? kQuickNavigatorWidth : 0,
          top: 0,
          bottom: homeBehindFloatingDock ? 0 : dockReserve,
          child: Transform.translate(
            offset: Offset(_dragDx, 0),
            child: AnimatedOpacity(
              duration: _dragging ? Duration.zero : OSMotion.fast,
              opacity: surfaceOpacity,
              child: MediaQuery(
                data: adjustedMQ,
                child: PageStorage(
                  bucket: controller.pageStorageBucket,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
        if (!effectiveTeachMode)
          Positioned(
            left: effectivePinned ? kQuickNavigatorWidth : 0,
            right: 0,
            bottom: 0,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: mq.padding.bottom + dockBottomMargin,
                left: isPhone ? 12 : 24,
                right: isPhone ? 12 : 24,
              ),
              child: Center(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: () {},
                  child: OSDock(teachMode: effectiveTeachMode),
                ),
              ),
            ),
          ),
        if (effectivePinned)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: kQuickNavigatorWidth,
            child: OSQuickNavigatorRail(
              teachMode: effectiveTeachMode,
              presenterMode: presenterMode,
              canPin: canPin,
              pinned: true,
              preferences: _navigatorPrefs,
              onTogglePin: () => _updateNavigatorPrefs(
                _navigatorPrefs.setPinned(false),
              ),
              onClose: controller.closeNavigator,
              onPreferencesChanged: _updateNavigatorPrefs,
              onTogglePresenterMode: _togglePresenterMode,
            ),
          ),
        if (!effectivePinned && !controller.navigatorOpen)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: SafeArea(
              right: false,
              child: Align(
                alignment: Alignment.centerLeft,
                child: OSQuickNavigatorEdgeHandle(
                  onTapOpen: _handleTapOpen,
                  onHoverOpen: _handleHoverOpen,
                ),
              ),
            ),
          ),
        if (!effectivePinned && controller.navigatorOpen)
          Positioned.fill(
            child: GestureDetector(
              key: const ValueKey('quick-nav-scrim'),
              onTap: () {
                _hoverCollapseTimer?.cancel();
                _openedByHover = false;
                controller.closeNavigator();
              },
              onHorizontalDragEnd: (details) {
                if ((details.primaryVelocity ?? 0) < -320) {
                  _hoverCollapseTimer?.cancel();
                  _openedByHover = false;
                  controller.closeNavigator();
                }
              },
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: OSMotion.fast,
                color: Colors.black.withValues(alpha: 0.32),
              ),
            ),
          ),
        if (!effectivePinned)
          IgnorePointer(
            ignoring: !controller.navigatorOpen,
            child: AnimatedSlide(
              duration: OSMotion.overlayIn,
              curve: OSMotion.ease,
              offset: controller.navigatorOpen
                  ? Offset.zero
                  : const Offset(-1.05, 0.0),
              child: AnimatedOpacity(
                duration: OSMotion.fast,
                opacity: controller.navigatorOpen ? 1.0 : 0.0,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OSQuickNavigatorRail(
                    teachMode: effectiveTeachMode,
                    presenterMode: presenterMode,
                    canPin: canPin,
                    pinned: false,
                    preferences: _navigatorPrefs,
                    onTogglePin: () {
                      _hoverCollapseTimer?.cancel();
                      _openedByHover = false;
                      _updateNavigatorPrefs(
                        _navigatorPrefs.setPinned(true),
                      );
                    },
                    onClose: () {
                      _hoverCollapseTimer?.cancel();
                      _openedByHover = false;
                      controller.closeNavigator();
                    },
                    onPreferencesChanged: _updateNavigatorPrefs,
                    onTogglePresenterMode: _togglePresenterMode,
                    onPointerEnter: _handlePointerEnterRail,
                    onPointerExit: _handlePointerExitRail,
                  ),
                ),
              ),
            ),
          ),
        if (!effectiveTeachMode && controller.shadeOpen)
          Positioned.fill(
            child: GestureDetector(
              onTap: controller.closeShade,
              onVerticalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity < -320) controller.closeShade();
              },
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: OSMotion.fast,
                color: Colors.black.withValues(alpha: 0.32),
              ),
            ),
          ),
        if (!effectiveTeachMode)
          IgnorePointer(
            ignoring: !controller.shadeOpen,
            child: AnimatedSlide(
              duration: OSMotion.overlayIn,
              curve: OSMotion.ease,
              offset:
                  controller.shadeOpen ? Offset.zero : const Offset(0.0, -1.0),
              child: AnimatedOpacity(
                duration: OSMotion.fast,
                opacity: controller.shadeOpen ? 1.0 : 0.0,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isPhone ? double.infinity : 480,
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: OSNotificationShade(
                        onDismiss: controller.closeShade,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (!effectiveTeachMode && controller.launcherOpen)
          Positioned.fill(
            child: GestureDetector(
              onTap: controller.closeLauncher,
              onVerticalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity > 340) controller.closeLauncher();
              },
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: OSMotion.fast,
                color: Colors.black.withValues(alpha: 0.50),
              ),
            ),
          ),
        if (!effectiveTeachMode && controller.launcherOpen)
          Positioned.fill(
            child: OSLauncher(
              onClose: controller.closeLauncher,
              preferences: _navigatorPrefs,
              onPreferencesChanged: _updateNavigatorPrefs,
            ),
          ),
        if (!effectiveTeachMode && controller.assistantOpen)
          Positioned.fill(
            child: GestureDetector(
              onTap: controller.closeAssistant,
              onVerticalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity > 320) controller.closeAssistant();
              },
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: OSMotion.fast,
                color: Colors.black.withValues(alpha: 0.32),
              ),
            ),
          ),
        if (!effectiveTeachMode)
          IgnorePointer(
            ignoring: !controller.assistantOpen,
            child: AnimatedSlide(
              duration: OSMotion.overlayIn,
              curve: OSMotion.ease,
              offset:
                  controller.assistantOpen ? Offset.zero : const Offset(0.0, 1.0),
              child: AnimatedOpacity(
                duration: OSMotion.fast,
                opacity: controller.assistantOpen ? 1.0 : 0.0,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isPhone ? double.infinity : 560,
                    ),
                    child: SafeArea(
                      top: false,
                      child: Material(
                        type: MaterialType.transparency,
                        child: OSAssistantPanel(
                          onClose: controller.closeAssistant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (!effectiveTeachMode &&
            Provider.of<AttendanceFollowUpService?>(context)
                    ?.canAccessOfficeView ==
                true)
          Positioned(
            bottom: mq.padding.bottom + (isPhone ? 68 : 18),
            left: 16,
            child: Material(
              color: Colors.transparent,
              child: FilledButton.icon(
                key: const ValueKey('os-shell-back-to-office-btn'),
                onPressed: () => context.go(AppRoutes.admin),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0D6E6E),
                  foregroundColor: Colors.white,
                  elevation: 3,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: Text(
                  (Provider.of<LocaleController?>(context)?.isZh ?? false)
                      ? '返回行政'
                      : 'Back to Office',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        if (controller.idleActive && !effectiveTeachMode &&
            controller.activeSurface == OSSurface.home)
          Positioned.fill(child: OSIdleScreen(onDismiss: controller.dismissIdle)),
      ],
    );

    // Other routed surfaces stop above the dock; Home paints through to the
    // bottom. This fallback still protects the unused part of other routes.
    return ColoredBox(
      color: effectiveTeachMode
          ? OSColors.teachBg
          : OSColors.appBackground(Theme.of(context).brightness == Brightness.dark),
      child: Listener(
      onPointerHover: (event) {
        _ambientPointer.value = event.localPosition;
        controller.registerActivity();
      },
      onPointerMove: (event) {
        _ambientPointer.value = event.localPosition;
        controller.registerActivity();
      },
      onPointerDown: (event) {
        _ambientPointer.value = event.localPosition;
        controller.registerActivity();
      },
      child: swipeNavigationEnabled
          ? GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => _onHorizontalDragStart(controller),
              onHorizontalDragUpdate: (details) =>
                  _onHorizontalDragUpdate(details, controller, mq.size.width),
              onHorizontalDragEnd: (details) =>
                  _onHorizontalDragEnd(context, details, controller),
              child: shellStack,
            )
          : shellStack,
      ),
    );
  }
}
