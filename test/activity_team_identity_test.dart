import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/os/activities/activity_session.dart';
import 'package:gradeflow/os/activities/team_identity.dart';
void main(){
  test('team identity retains scores; ranking ties and regeneration are safe',(){
    final s=ActivitySession(List.generate(6,(i)=>Student(
      studentId:'team-$i',chineseName:'測試',englishFirstName:'Demo$i',
      englishLastName:'',classId:'fictional',createdAt:DateTime(2026),updatedAt:DateTime(2026))));
    s.makeTeams(3,byCount:true);
    s.score(0,4);s.score(1,8);s.score(2,8);
    expect(s.updateTeamIdentity(1,const TeamIdentity(name:'Rockets',colorIndex:2,mascot:TeamMascot.rocket)),isTrue);
    expect(s.teamName(1),'Rockets');
    expect(s.scores,[4,8,8]);
    expect(s.rankedTeams,[1,2,0]);
    expect([s.teamRank(0),s.teamRank(1),s.teamRank(2)],[3,1,1]);
    expect(s.updateTeamIdentity(0,const TeamIdentity(name:'rockets',colorIndex:0,mascot:TeamMascot.star)),isFalse);
    s.makeTeams(2,byCount:true);
    expect(s.teamName(1),'Team 2');
    expect(s.scores,[0,0]);
    s.dispose();
  });
}
