import 'dart:math' as math;
import 'package:gradeflow/os/activities/activity_audio_stub.dart'
    if (dart.library.js_interop) 'package:gradeflow/os/activities/activity_audio_web.dart';

/// One gesture-driven sound engine for classroom presentations. Frame cues are
/// deduplicated and rate-limited; muting always silences future cues.
class PresentationAudio {
  PresentationAudio({ActivityAudio? output}) : _output = output ?? ActivityAudio();
  final ActivityAudio _output;
  bool _enabled = false;
  int _lastCount = -1, _lastTick = -1;
  double _lastTickTime = -1;
  bool get available => _output.available;

  void setVolume(double volume) => _output.setVolume(volume);

  void setEnabled(bool enabled) {
    _enabled = enabled;
    _output.setEnabled(enabled);
  }

  void begin({required bool enabled, required double volume}) {
    _lastCount = _lastTick = -1;
    _lastTickTime = -1;
    setVolume(volume);
    if (enabled || _enabled) setEnabled(enabled);
  }

  void countdownFrame(int remaining) {
    if (!_enabled || remaining == _lastCount) return;
    _lastCount = remaining;
    if (remaining > 0) {
      _output.countdown();
    } else {
      _output.go();
    }
  }

  void wheelFrame({required double angle, required int entrants, required double elapsed}) {
    if (!_enabled || entrants < 1) return;
    final tick = (angle / (2 * math.pi / entrants)).floor();
    if (tick != _lastTick && elapsed - _lastTickTime > .075) {
      _lastTick = tick;
      _lastTickTime = elapsed;
      _output.tick();
    }
  }

  void preview() { if (_enabled) _output.go(); }

  /// Explicit user gesture: restore the lesson's sound preference even if
  /// the previous tool disposed its browser audio context.
  void previewFromGesture({required bool enabled, required double volume}) {
    setVolume(volume);
    if (_enabled != enabled) setEnabled(enabled);
    preview();
  }
  void finish() { if (_enabled) _output.finish(); }
  void dispose() { _enabled = false; _output.dispose(); }
}
