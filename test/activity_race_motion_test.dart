import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/os/activities/race_motion.dart';

void main() {
  test('all racers start together, move forward and only selected winner finishes', () {
    for (var lane = 0; lane < 30; lane++) {
      final seed = lane / 29;
      for (final winner in [true,false]) {
        expect(racePosition(0, seed, winner), 0);
        var last = 0.0;
        for (var frame = 1; frame <= 100; frame++) {
          final position = racePosition(frame/100, seed, winner);
          expect(position, greaterThanOrEqualTo(last));
          expect(position, lessThanOrEqualTo(1));
          last = position;
        }
        expect(last, winner ? 1.0 : lessThan(1));
      }
    }
  });
  test('pace curves allow overtaking before finish', () {
    final first = racePosition(.2, .0, true) - racePosition(.2, .5, false);
    final second = racePosition(.7, .0, true) - racePosition(.7, .5, false);
    expect(first, greaterThan(0));
    expect(second, lessThan(0));
  });
}
