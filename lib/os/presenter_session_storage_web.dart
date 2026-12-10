import 'package:web/web.dart' as web;

// sessionStorage survives reload of this tab but is not a permanent account
// preference shared with fresh app windows.
String? readPresenterSession(String key) => web.window.sessionStorage.getItem(key);

void writePresenterSession(String key, String? value) {
  if (value == null) {
    web.window.sessionStorage.removeItem(key);
  } else {
    web.window.sessionStorage.setItem(key, value);
  }
}
