import 'package:flutter/material.dart';
import 'package:gradeflow/os/activities/activity_session.dart';
import 'package:gradeflow/os/activities/team_badge.dart';

/// A spectator-first scoreboard, distinct from the teacher's scoring controls.
/// Equal scores receive equal ranks, including when every team is on zero.
class CompetitionLeaderboard extends StatelessWidget {
  const CompetitionLeaderboard({super.key,required this.session});
  final ActivitySession session;
  @override Widget build(BuildContext context){
    final ranked=session.rankedTeams;
    final maxScore=ranked.isEmpty?0:session.scores[ranked.first];
    return Container(
      key:const ValueKey('competition-leaderboard'),
      padding:const EdgeInsets.all(20),
      decoration:BoxDecoration(
        gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
          colors:[Color(0xff172f50),Color(0xff101c31),Color(0xff1a3044)]),
        borderRadius:BorderRadius.circular(26),
        border:Border.all(color:const Color(0xff4b6788)),
      ),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('CLASSROOM LIVE  /  COMPETITION',textAlign:TextAlign.center,
          style:TextStyle(color:Color(0xff9cdbeb),fontSize:12,fontWeight:FontWeight.w800,letterSpacing:2)),
        const SizedBox(height:9),
        const Text('Classroom Championship',textAlign:TextAlign.center,
          style:TextStyle(color:Colors.white,fontSize:34,fontWeight:FontWeight.w900)),
        const SizedBox(height:8),
        Text(maxScore==0?'Ready for the first points':'Live rankings · ${ranked.length} teams',
          textAlign:TextAlign.center,style:const TextStyle(color:Color(0xffc1d2e6),fontSize:16)),
        const SizedBox(height:22),
        LayoutBuilder(builder:(context,box){
          final columns=box.maxWidth>=850?3:box.maxWidth>=520?2:1;
          final width=(box.maxWidth-(columns-1)*14)/columns;
          return Wrap(spacing:14,runSpacing:14,children:[
            for(final index in ranked)SizedBox(width:width,
              child:_standing(index,maxScore)),
          ]);
        }),
      ]),
    );
  }

  Widget _standing(int index,int maxScore){
    final identity=session.teamIdentity(index);
    final score=session.scores[index],rank=session.teamRank(index);
    final leading=rank==1&&score>0;
    final edge=leading?const Color(0xffffd77c):identity.color;
    return Container(
      decoration:BoxDecoration(
        gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[
          Color.lerp(const Color(0xff1b2b43),identity.color,.42)!,
          const Color(0xff132135),
        ]),
        borderRadius:BorderRadius.circular(21),
        border:Border.all(color:edge,width:leading?2:1),
      ),
      padding:const EdgeInsets.all(16),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
          TeamBadge(identity:identity,size:76,leading:leading),
          const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('#$rank · ${identity.name}',style:const TextStyle(color:Colors.white,
              fontSize:22,fontWeight:FontWeight.w800)),
            if(leading)const Text('LEADING',style:TextStyle(color:Color(0xffffd77c),
              fontSize:11,fontWeight:FontWeight.w800,letterSpacing:1.2)),
          ])),
        ]),
        const SizedBox(height:12),
        Semantics(container:true,label:'${identity.name} score: $score',excludeSemantics:true,
          child:Row(crossAxisAlignment:CrossAxisAlignment.baseline,textBaseline:TextBaseline.alphabetic,children:[
            Text('$score',style:const TextStyle(color:Colors.white,fontSize:48,fontWeight:FontWeight.w900)),
            const SizedBox(width:8),
            const Text('PTS',style:TextStyle(color:Color(0xffadc4dd),fontSize:13,fontWeight:FontWeight.w800)),
          ])),
        const SizedBox(height:9),
        ClipRRect(borderRadius:BorderRadius.circular(5),child:LinearProgressIndicator(
          value:maxScore==0?0:score/maxScore,minHeight:7,
          backgroundColor:const Color(0xff34445a),color:edge)),
      ]),
    );
  }
}
