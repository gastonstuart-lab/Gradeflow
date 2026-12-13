import 'package:flutter/material.dart';
import 'package:gradeflow/os/activities/team_identity.dart';

/// Dimensional team crest; keeps the symbol and colour recognisable on a projector.
class TeamBadge extends StatelessWidget {
  const TeamBadge({super.key,required this.identity,this.size=44,this.leading=false});
  final TeamIdentity identity;
  final double size;
  final bool leading;
  @override Widget build(BuildContext context)=>Semantics(
    image:true,label:'${identity.name} crest',
    child:SizedBox.square(dimension:size,child:CustomPaint(
      painter:_CrestPainter(identity.color,leading),
      child:Center(child:Icon(leading?Icons.emoji_events_rounded:identity.icon,
        color:const Color(0xfffff5dc),size:size*.45)),
    )));
}

class _CrestPainter extends CustomPainter {
  const _CrestPainter(this.color,this.leading);
  final Color color;
  final bool leading;
  @override void paint(Canvas canvas,Size size){
    canvas.save();canvas.scale(size.width/64,size.height/64);
    final shape=Path()..moveTo(32,3)..quadraticBezierTo(43,9,57,11)
      ..lineTo(54,36)..quadraticBezierTo(50,51,32,61)
      ..quadraticBezierTo(14,51,10,36)..lineTo(7,11)
      ..quadraticBezierTo(21,9,32,3)..close();
    const rect=Rect.fromLTWH(0,0,64,64);
    final gold=leading?const Color(0xffffdc72):Color.lerp(color,Colors.white,.6)!;
    canvas.drawPath(shape.shift(const Offset(0,2)),Paint()..color=const Color(0x55030e1e));
    canvas.drawPath(shape,Paint()..shader=LinearGradient(
      colors:[gold,const Color(0xff52677e),gold],
      begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(rect));
    canvas.save();canvas.translate(32,32);canvas.scale(.87,.87);canvas.translate(-32,-32);
    canvas.drawPath(shape,Paint()..shader=LinearGradient(
      colors:[Color.lerp(color,Colors.white,.3)!,color,Color.lerp(color,Colors.black,.55)!],
      begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(rect));
    canvas.drawPath(Path()..moveTo(12,12)..lineTo(32,6)..lineTo(52,12)
      ..lineTo(32,19)..close(),Paint()..color=const Color(0x25ffffff));
    canvas.drawPath(Path()..moveTo(13,18)..lineTo(16,35)..quadraticBezierTo(19,45,27,51),
      Paint()..style=PaintingStyle.stroke..strokeWidth=1.5..color=const Color(0x55ffffff));
    canvas.restore();canvas.restore();
  }
  @override bool shouldRepaint(covariant _CrestPainter oldDelegate)=>
    oldDelegate.color!=color||oldDelegate.leading!=leading;
}
