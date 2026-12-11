import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// Browser security requires a click/tap for entering fullscreen.
/// Do not call automatically after an async login redirect.
bool get browserFullscreenAvailable =>
    web.document.fullscreenEnabled;

bool get browserFullscreenActive => web.document.fullscreenElement != null;

Future<bool> toggleBrowserFullscreen() => setBrowserFullscreen(!browserFullscreenActive);

/// Idempotent: exiting an immersive activity must not toggle fullscreen on.
Future<bool> setBrowserFullscreen(bool enabled) async {
  try {
    if (browserFullscreenActive == enabled) return true;
    if (!enabled) {
      await web.document.exitFullscreen().toDart;
      return !browserFullscreenActive;
    }
    final element = web.document.documentElement;
    if (element == null) return false;
    await element.requestFullscreen().toDart;
    return browserFullscreenActive;
  } catch (_) {
    return false;
  }
}
