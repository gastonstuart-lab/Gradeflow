import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App-wide persisted bilingual locale controller (English / Traditional Chinese).
///
/// Stored under `'instructos_locale_v1'` so language preference persists across
/// reloads and stays unified across Admin V2, Cover, Attendance, and Teacher OS.
class LocaleController extends ChangeNotifier {
  static const String prefsKey = 'instructos_locale_v1';

  LocaleController({bool initialZh = false}) : _isZh = initialZh;

  bool _isZh;
  bool _loaded = false;

  bool get isZh => _isZh;
  bool get isLoaded => _loaded;
  String get localeCode => _isZh ? 'zh_TW' : 'en';

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw == 'zh_TW' || raw == 'zh') {
        _isZh = true;
      } else if (raw == 'en') {
        _isZh = false;
      }
      _loaded = true;
      notifyListeners();
    } catch (_) {
      _loaded = true;
    }
  }

  Future<void> setZh(bool value) async {
    if (_isZh == value && _loaded) return;
    _isZh = value;
    _loaded = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, localeCode);
    } catch (_) {
      // Non-fatal in isolated widget tests without storage backing.
    }
  }

  Future<void> toggle() => setZh(!_isZh);
}
