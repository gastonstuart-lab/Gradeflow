import 'package:flutter/material.dart';

/// Shared activity registry: the workspace can build navigation from this list.
const activityPalette = [
  Color(0xff147ca0), Color(0xff7655bd), Color(0xff188267),
  Color(0xffb47721), Color(0xffb04d79), Color(0xff3e66bc),
];

enum ActivityKind { hub, teams, pairs, wheel, race, draw, order, scores, mystery, chance, quiz }
enum ActivityRaceTheme { ducks, cars, space }

const activityCatalog = <(ActivityKind, IconData, String, String, String)>[
  (ActivityKind.wheel, Icons.donut_large_rounded, 'Name wheel', 'Students or your own entries', 'SELECT'),
  (ActivityKind.race, Icons.water_rounded, 'Race arena', 'Ducks, cars and space racers', 'SELECT'),
  (ActivityKind.draw, Icons.casino_outlined, 'Lucky draw', 'Instant, fair selection', 'SELECT'),
  (ActivityKind.teams, Icons.groups_rounded, 'Team builder', 'Balanced random teams', 'ORGANISE'),
  (ActivityKind.pairs, Icons.handshake_outlined, 'Partner match', 'Create pairs for discussion', 'ORGANISE'),
  (ActivityKind.order, Icons.record_voice_over_outlined, 'Speaking order', 'Generate a presentation queue', 'ORGANISE'),
  (ActivityKind.scores, Icons.emoji_events_outlined, 'Scoreboard', 'Track your teams’ points', 'PLAY'),
  (ActivityKind.mystery, Icons.card_giftcard_rounded, 'Mystery challenge', 'Reveal a hidden classroom task', 'PLAY'),
  (ActivityKind.chance, Icons.casino_rounded, 'Chance tools', 'Dice and coin flip', 'PLAY'),
  (ActivityKind.quiz, Icons.quiz_outlined, 'Quiz Arena', 'Timed questions and team points', 'PLAY'),
];

