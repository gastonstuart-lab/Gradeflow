import 'dart:math' as math;

/// Pure visual race trajectory. Selection is made by the existing unbiased
/// picker before animation; animation never changes the selected entrant.
/// A bounded sinusoidal pace allows overtaking while remaining monotonic.
double racePosition(double progress, double seed, bool winner) {
  final t = progress.clamp(0.0, 1.0).toDouble();
  final phase = seed * 2 * math.pi;
  final wave = math.sin(math.pi * t) *
      (.065 * math.sin(2 * math.pi * t + phase) +
       .018 * math.sin(4 * math.pi * t - phase));
  final end = winner ? 1.0 : .91 + .075 * seed.clamp(0.0,1.0);
  return ((t + wave) * end).clamp(0.0, end).toDouble();
}
