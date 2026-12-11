import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gradeflow/services/browser_fullscreen_stub.dart'
    if (dart.library.js_interop) 'package:gradeflow/services/browser_fullscreen_web.dart' as browser;

/// Shared stage lifecycle. The app-wide overlay works even when the browser
/// declines fullscreen. A stage only releases browser fullscreen it acquired.
class PresentationStageController {
  PresentationStageController({
    bool Function()? fullscreenAvailable,
    bool Function()? fullscreenActive,
    Future<bool> Function(bool)? setFullscreen,
  }) : _available = fullscreenAvailable ?? (() => browser.browserFullscreenAvailable),
       _active = fullscreenActive ?? (() => browser.browserFullscreenActive),
       _set = setFullscreen ?? browser.setBrowserFullscreen;
  final bool Function() _available, _active;
  final Future<bool> Function(bool) _set;
  final portal = OverlayPortalController();
  bool _visible = false, _disposed = false, _owned = false, _requesting = false;
  bool get visible => _visible;
  bool get fullscreenAvailable => _available();

  void enter() {
    if (_visible || _disposed) return;
    _visible = true;
    portal.show();
    if (_available() && !_active()) _request(true);
  }

  void leave() {
    if (!_visible || _disposed) return;
    _visible = false;
    portal.hide();
    _release();
  }

  void toggleFullscreen() {
    if (!_visible || _disposed || !_available() || _requesting) return;
    _request(!_active());
  }

  void _request(bool enable) {
    if (_requesting) return;
    _requesting = true;
    // Begin the browser operation synchronously in the original user gesture.
    unawaited(_finishRequest(enable));
  }

  Future<void> _finishRequest(bool enable) async {
    bool ok = false;
    try { ok = await _set(enable); } catch (_) { /* Overlay still works. */ }
    _requesting = false;
    if (ok) _owned = enable;
    if (!_visible || _disposed) _release();
  }

  void _release() {
    if (!_owned || _requesting) return;
    _owned = false;
    // Keep cleanup best-effort and idempotent. Never toggle on during cleanup.
    unawaited(_set(false).then<void>((_) {}).catchError((Object _) {}));
  }

  void dispose() {
    _disposed = true;
    _visible = false;
    _release();
  }
}

/// A common projector-safe root overlay with a consistent Escape shortcut,
/// focus, safe-area bounds and an opaque presentation canvas.
class PresentationStage extends StatelessWidget {
  const PresentationStage({super.key, required this.controller,
    required this.background, required this.onExit, required this.stageBuilder,
    required this.child});
  final PresentationStageController controller;
  final Color background;
  final VoidCallback onExit;
  final WidgetBuilder stageBuilder;
  final Widget child;
  @override
  Widget build(BuildContext context) => OverlayPortal(
    overlayLocation: OverlayChildLocation.rootOverlay,
    controller: controller.portal,
    overlayChildBuilder: (context) => BlockSemantics(
      child: Material(color: background, child: SafeArea(
        child: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): onExit},
          child: Focus(autofocus: true, child: stageBuilder(context)),
        ),
      )),
    ),
    child: child,
  );
}
