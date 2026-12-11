import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// Short original synth cues, generated locally. No media files, microphone,
/// external audio service, music streaming or automatic playback on load.
class ActivityAudio {
  web.AudioContext? _context;
  web.GainNode? _master;
  bool _enabled = false;
  double _volume = .5;
  void setVolume(double value) {
    _volume = value.clamp(0.0, 1.0).toDouble();
    if (_master != null) _master!.gain.value = _enabled ? .4 * _volume : 0;
  }
  bool get available => true;

  void setEnabled(bool enabled) {
    _enabled = enabled;
    try {
      if (!enabled) {
        if (_master != null) _master!.gain.value = 0;
        return;
      }
      // Invoked directly by the teacher's sound button (browser user gesture).
      final audio = _context ??= web.AudioContext();
      final master = _master ??= audio.createGain();
      master.disconnect();
      master.connect(audio.destination);
      master.gain.value = .4 * _volume;
      if (audio.state != 'running') {
        unawaited(audio.resume().toDart.then<void>((_) {}).catchError((Object _) {}));
      }
      _tone(660, .09);
    } catch (_) {
      _enabled = false;
    }
  }

  void _tone(double hz, double duration, {double delay = 0, String wave = 'sine'}) {
    final audio = _context;
    final master = _master;
    if (!_enabled || audio == null || master == null) return;
    try {
      final start = audio.currentTime + delay;
      final oscillator = audio.createOscillator();
      final envelope = audio.createGain();
      oscillator.type = wave;
      oscillator.frequency.value = hz;
      envelope.gain.setValueAtTime(.001, start);
      envelope.gain.linearRampToValueAtTime(.30, start + .012);
      envelope.gain.exponentialRampToValueAtTime(.001, start + duration);
      oscillator.connect(envelope);
      envelope.connect(master);
      oscillator.start(start);
      oscillator.stop(start + duration + .02);
    } catch (_) {
      // Sound must never interrupt selection, grading or the stage.
    }
  }

  void countdown() => _tone(440, .12);
  void go() => _tone(880, .24);
  void tick() => _tone(1100, .045, wave: 'triangle');
  void finish() {
    _tone(523.25, .14);
    _tone(659.25, .14, delay: .12);
    _tone(783.99, .18, delay: .24);
    _tone(1046.5, .36, delay: .37);
  }
  void dispose() {
    _enabled = false;
    final audio = _context;
    if (audio != null) {
      try {
        if (_master != null) _master!.gain.value = 0;
        unawaited(audio.close().toDart.then<void>((_) {}).catchError((Object _) {}));
      } catch (_) {}
    }
    _context = null;
    _master = null;
  }
}
