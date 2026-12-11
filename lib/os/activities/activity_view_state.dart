import 'package:gradeflow/os/activities/activity_catalog.dart';

/// Resumable lesson-local presentation state. No controller, ticker, audio
/// resource, persistence, or pending winner is retained across tool changes.
class ActivityViewState {
  const ActivityViewState({
    this.activity = ActivityKind.hub,
    this.raceTheme = ActivityRaceTheme.ducks,
    this.arenaView = true,
    this.byCount = false,
    this.size = 4,
    this.seconds = 10,
    this.teamRace = false,
    this.revealed = const {},
    this.die,
    this.coin,
    this.winner,
    this.entrants = const [],
    this.raceOffsets = const [],
    this.rotation = 0,
  });
  final ActivityKind activity;
  final ActivityRaceTheme raceTheme;
  final bool arenaView, byCount, teamRace;
  final int size, seconds;
  final Set<int> revealed;
  final int? die;
  final String? coin, winner;
  final List<String> entrants;
  final List<double> raceOffsets;
  final double rotation;
}
