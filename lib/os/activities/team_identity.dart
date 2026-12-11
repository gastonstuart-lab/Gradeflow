import 'package:flutter/material.dart';
import 'package:gradeflow/os/activities/activity_catalog.dart';

enum TeamMascot { shield, rocket, star, bolt, dragon, trophy }

/// Presentation identity belongs to a team generation, not a student or grade.
class TeamIdentity {
  const TeamIdentity({required this.name,required this.colorIndex,required this.mascot});
  final String name;
  final int colorIndex;
  final TeamMascot mascot;
  Color get color=>activityPalette[colorIndex % activityPalette.length];
  IconData get icon=>switch(mascot){
    TeamMascot.shield=>Icons.shield_rounded,
    TeamMascot.rocket=>Icons.rocket_launch_rounded,
    TeamMascot.star=>Icons.star_rounded,
    TeamMascot.bolt=>Icons.bolt_rounded,
    TeamMascot.dragon=>Icons.local_fire_department_rounded,
    TeamMascot.trophy=>Icons.emoji_events_rounded,
  };
  factory TeamIdentity.initial(int index)=>TeamIdentity(name:'Team ${index+1}',
    colorIndex:index % activityPalette.length,mascot:TeamMascot.shield);
}
