import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:gradeflow/theme.dart' show appFontFamily;
import 'package:gradeflow/os/activities/activity_catalog.dart';

/// Pure local vector graphics, independent of lesson state or navigation.
class ActivityWheelPainter extends CustomPainter {
  const ActivityWheelPainter(this.labels, this.angle, this.rim, this.hub, this.pointerColor);
  final List<String> labels;
  final double angle;
  final Color rim, hub, pointerColor;
  @override
  void paint(Canvas canvas, Size size) {
    if (labels.isEmpty) return;
    final c = size.center(Offset.zero);
    final r = size.shortestSide * .46;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c.translate(0, 5), r + 8, Paint()..color = const Color(0x33000000));
    canvas.drawCircle(c, r + 5, Paint()..color = const Color(0xff203852));
    final sweep = math.pi * 2 / labels.length;
    for (var i = 0; i < labels.length; i++) {
      final start = angle + i * sweep;
      final color = activityPalette[i % activityPalette.length];
      canvas.drawArc(rect, start, sweep, true, Paint()..shader = RadialGradient(
        colors: [Color.lerp(color, Colors.white, .15)!, color, Color.lerp(color, Colors.black, .22)!],
        stops: const [0, .65, 1]).createShader(rect));
      canvas.drawLine(c, c + Offset(math.cos(start)*r, math.sin(start)*r),
        Paint()..color = const Color(0x66ffffff)..strokeWidth = 1.5);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(start + sweep / 2);
      final text = TextPainter(text: TextSpan(text: labels[i], style: TextStyle(
        color: Colors.white, fontFamily: appFontFamily,
        fontWeight: FontWeight.bold, fontSize: labels.length > 18 ? 10 : 15)),
        maxLines: 1, ellipsis: '…', textDirection: TextDirection.ltr)..layout(maxWidth: r * .68);
      text.paint(canvas, Offset(r * .24, -text.height / 2));
      canvas.restore();
    }
    // Multi-layer metallic bezel and glass highlight.
    canvas.drawCircle(c, r+3, Paint()..shader=const LinearGradient(
      begin:Alignment.topLeft,end:Alignment.bottomRight,
      colors:[Color(0xffffe7a2),Color(0xffb67b24),Color(0xfffff0bd),Color(0xff78501e)]
    ).createShader(rect)..style=PaintingStyle.stroke..strokeWidth=6);
    canvas.drawCircle(c, r-2, Paint()..color = rim..style = PaintingStyle.stroke..strokeWidth = 2);
    canvas.drawArc(Rect.fromCircle(center:c,radius:r-8),math.pi*1.08,math.pi*.62,false,
      Paint()..color=Colors.white.withValues(alpha:.34)..style=PaintingStyle.stroke..strokeWidth=3..strokeCap=StrokeCap.round);
    for (var i = 0; i < 40; i++) {
      final a = i * math.pi / 20;
      final point = c + Offset(math.cos(a)*(r+3), math.sin(a)*(r+3));
      canvas.drawCircle(point, 2.5, Paint()..color = i.isEven ? const Color(0xffffe291) : rim);
    }
    canvas.drawCircle(c, r * .19, Paint()..color = const Color(0xffd9b95c));
    canvas.drawCircle(c, r * .15, Paint()..shader=RadialGradient(
      center:const Alignment(-.35,-.4),colors:[Color.lerp(hub,Colors.white,.55)!,hub,Color.lerp(hub,Colors.black,.3)!]
    ).createShader(Rect.fromCircle(center:c,radius:r*.15)));
    canvas.drawCircle(c, r*.095, Paint()..shader=const RadialGradient(
      center:Alignment(-.3,-.4),colors:[Color(0xfffff7d2),Color(0xffdca63b),Color(0xff855a20)]
    ).createShader(Rect.fromCircle(center:c,radius:r*.095)));
    final pointer = Path()..moveTo(c.dx - 15, c.dy - r - 8)..lineTo(c.dx + 15, c.dy - r - 8)
      ..lineTo(c.dx, c.dy - r + 19)..close();
    canvas.drawPath(pointer, Paint()..color = pointerColor);
  }
  @override
  bool shouldRepaint(covariant ActivityWheelPainter oldDelegate) => true;
}

/// Local vector racers: consistent graphics without network assets.
class ActivityRacerPainter extends CustomPainter {
  const ActivityRacerPainter(this.theme, this.team);
  final ActivityRaceTheme theme;
  final Color team;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 44);
    final p = Paint()..isAntiAlias = true;
    // Sculpted silhouettes, coloured enamel, rim lighting and small details.
    // No images fetched at runtime; safe at both thumbnail and stage sizes.
    final light=Color.lerp(team,Colors.white,.55)!;
    final shade=Color.lerp(team,Colors.black,.40)!;
    Paint enamel(Rect rect,List<Color> colors)=>Paint()..shader=LinearGradient(
      begin:Alignment.topLeft,end:Alignment.bottomRight,colors:colors).createShader(rect);
    void oval(Rect rect,List<Color> colors)=>canvas.drawOval(rect,enamel(rect,colors));
    void round(Rect rect,double radius,List<Color> colors)=>canvas.drawRRect(
      RRect.fromRectAndRadius(rect,Radius.circular(radius)),enamel(rect,colors));
    void outline(Path path,Color color,double width)=>canvas.drawPath(path,
      Paint()..color=color..style=PaintingStyle.stroke..strokeWidth=width..strokeJoin=StrokeJoin.round);
    oval(const Rect.fromLTWH(4,36,57,7),[const Color(0x2207192c),const Color(0x9907192c),const Color(0x2207192c)]);
    switch (theme) {
      case ActivityRaceTheme.ducks:
        final body=Path()..moveTo(9,20)..quadraticBezierTo(4,17,3,13)
          ..quadraticBezierTo(1,30,11,35)..cubicTo(23,42,49,37,50,26)
          ..quadraticBezierTo(36,14,9,20)..close();
        canvas.drawPath(body,enamel(const Rect.fromLTWH(1,12,50,29),
          const [Color(0xfffff6b0),Color(0xffffd448),Color(0xffde8514)]));
        outline(body,const Color(0xffbe741a),.7);
        final head=const Rect.fromLTWH(28,3,25,25);
        oval(head,const [Color(0xfffff9b9),Color(0xffffdd53),Color(0xffeba61f)]);
        oval(const Rect.fromLTWH(46,13,17,9),const [Color(0xffffc35d),Color(0xffed791c),Color(0xffbe4f13)]);
        canvas.drawPath(Path()..moveTo(47,17)..quadraticBezierTo(54,19,62,17),
          Paint()..color=const Color(0xffa9501a)..strokeWidth=.8..style=PaintingStyle.stroke);
        oval(const Rect.fromLTWH(42,9,5,7),const [Color(0xff172437),Color(0xff09101c)]);
        canvas.drawCircle(const Offset(45,10.4),1.3,p..color=Colors.white);
        oval(const Rect.fromLTWH(37,17,7,4),const [Color(0x88ffac73),Color(0x22ff9d55)]);
        final wing=Path()..moveTo(13,23)..cubicTo(17,17,31,20,36,23)
          ..cubicTo(32,33,21,36,13,28)..close();
        canvas.drawPath(wing,enamel(const Rect.fromLTWH(13,19,23,17),
          const [Color(0xffffeb88),Color(0xfff9bc29),Color(0xffd78514)]));
        for(var i=0;i<3;i++){
          canvas.drawPath(Path()..moveTo(17.0+i*3,26)..quadraticBezierTo(21.0+i*3,30,27.0+i*2,27),
            Paint()..color=const Color(0x66bd781c)..strokeWidth=.7..style=PaintingStyle.stroke);
        }
        round(const Rect.fromLTWH(30,1,22,8),4,[light,team,shade]);
        oval(const Rect.fromLTWH(25,7,31,4),[light,team,shade]);
        round(const Rect.fromLTWH(37,2,6,4),1,const [Color(0xfffff6c7),Color(0xffe6a947)]);
        // Racing scarf, with a coloured tail and a bright buckle.
        final scarf=Path()..moveTo(29,23)..quadraticBezierTo(38,27,48,23)
          ..lineTo(47,28)..quadraticBezierTo(37,31,29,27)..close();
        canvas.drawPath(scarf,enamel(const Rect.fromLTWH(26,21,23,10),[light,team,shade]));
        canvas.drawPath(Path()..moveTo(31,26)..lineTo(20,19)..lineTo(24,30)..close(),
          enamel(const Rect.fromLTWH(20,19,13,12),[light,team,shade]));
        break;
      case ActivityRaceTheme.cars:
        for(final x in [16.0,49.0]){
          oval(Rect.fromCircle(center:Offset(x,33),radius:8),
            const [Color(0xff536171),Color(0xff111b29),Color(0xff050a11)]);
          oval(Rect.fromCircle(center:Offset(x,33),radius:4.3),
            const [Color(0xffe2eef6),Color(0xff718599),Color(0xffbacdd8)]);
          canvas.drawCircle(Offset(x,33),1.4,p..color=const Color(0xff263747));
        }
        final chassis=Path()..moveTo(4,29)..lineTo(6,21)..quadraticBezierTo(12,17,22,16)
          ..lineTo(30,8)..quadraticBezierTo(41,6,46,13)..lineTo(52,18)
          ..quadraticBezierTo(62,18,62,26)..lineTo(59,33)..lineTo(5,33)..close();
        canvas.drawPath(chassis,enamel(const Rect.fromLTWH(3,6,60,28),[light,team,shade]));
        outline(chassis,shade,1);
        final glass=Path()..moveTo(23,17)..lineTo(31,10)..quadraticBezierTo(40,8,44,14)
          ..lineTo(48,17)..close();
        canvas.drawPath(glass,enamel(const Rect.fromLTWH(23,8,25,10),
          const [Color(0xffd5f6ff),Color(0xff60a7d3),Color(0xff234d76)]));
        canvas.drawLine(const Offset(36,10),const Offset(36,17),Paint()..color=shade..strokeWidth=1);
        round(const Rect.fromLTWH(7,21,51,3),1,[Colors.white.withValues(alpha:.85),light]);
        round(const Rect.fromLTWH(53,21,8,5),2,const [Color(0xfffff5c9),Color(0xfff8c456)]);
        round(const Rect.fromLTWH(3,24,6,5),2,const [Color(0xffffb0a2),Color(0xffb8273c)]);
        round(const Rect.fromLTWH(28,24,12,6),2,const [Color(0xffeaf6ff),Color(0xffb1d2df)]);
        canvas.drawLine(const Offset(30,28),const Offset(38,28),Paint()..color=shade..strokeWidth=1);
        for(final x in [16.0,49.0]){
          oval(Rect.fromCircle(center:Offset(x,33),radius:6.6),
            const [Color(0xff3c4c5d),Color(0xff111923),Color(0xff050a11)]);
          oval(Rect.fromCircle(center:Offset(x,33),radius:3.8),
            const [Color(0xffe0edf6),Color(0xff748b9c),Color(0xffcfdfeb)]);
        }
        break;
      case ActivityRaceTheme.space:
        final flame=Path()..moveTo(14,15)..cubicTo(8,15,5,20,0,22)
          ..cubicTo(7,24,8,29,14,29)..close();
        canvas.drawPath(flame,enamel(const Rect.fromLTWH(0,15,14,14),
          const [Color(0x00ff831e),Color(0xffff8538),Color(0xfffff5b3)]));
        final hull=Path()..moveTo(12,12)..cubicTo(26,4,48,7,62,22)
          ..cubicTo(48,37,26,40,12,32)..close();
        canvas.drawPath(hull,enamel(const Rect.fromLTWH(10,6,52,32),
          const [Color(0xfff6fcff),Color(0xffbacddd),Color(0xff617b99)]));
        outline(hull,const Color(0xff49647e),.8);
        for(final sign in [-1,1]){
          final fin=Path()..moveTo(14,22.0+sign*8)..lineTo(7,22.0+sign*20)
            ..lineTo(29,22.0+sign*12)..lineTo(32,22.0+sign*7)..close();
          canvas.drawPath(fin,enamel(const Rect.fromLTWH(6,1,27,42),[light,team,shade]));
        }
        final nose=Path()..moveTo(50,13)..quadraticBezierTo(57,16,62,22)
          ..quadraticBezierTo(57,28,50,31)..quadraticBezierTo(54,22,50,13)..close();
        canvas.drawPath(nose,enamel(const Rect.fromLTWH(49,12,14,20),[light,team,shade]));
        oval(const Rect.fromLTWH(30,12,18,18),[shade,light,team]);
        oval(const Rect.fromLTWH(33,15,12,12),const [Color(0xffc0faff),Color(0xff3d9bcd),Color(0xff184b83)]);
        oval(const Rect.fromLTWH(35,16,5,3),const [Color(0xfff6ffff),Color(0x3375dcff)]);
        round(const Rect.fromLTWH(11,16,6,12),2,const [Color(0xff5d7188),Color(0xff25354a)]);
        break;
    }
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant ActivityRacerPainter oldDelegate) => oldDelegate.theme != theme || oldDelegate.team != team;
}
class ActivityTrackPainter extends CustomPainter {
  const ActivityTrackPainter(this.theme,this.progress,this.lane);
  final ActivityRaceTheme theme;
  final double progress;
  final int lane;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0x55c2ecff)..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;
    final shift = (progress * 180 + lane * 13) % 45;
    for (double x = -45 - shift; x < size.width; x += 45) {
      if (theme == ActivityRaceTheme.ducks) {
        final y = size.height * .68;
        canvas.drawPath(Path()..moveTo(x,y)..quadraticBezierTo(x+10,y-5,x+20,y)
          ..quadraticBezierTo(x+30,y+5,x+40,y),p);
      } else if (theme == ActivityRaceTheme.cars) {
        canvas.drawLine(Offset(x,size.height*.5),Offset(x+18,size.height*.5),p);
      } else {
        canvas.drawCircle(Offset(x+12,size.height*(.2+(lane%3)*.24)),1.5,p);
      }
    }
  }
  @override
  bool shouldRepaint(covariant ActivityTrackPainter oldDelegate) =>
    oldDelegate.theme != theme || oldDelegate.progress != progress || oldDelegate.lane != lane;
}
class ActivityFinishPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const unit = 10.0;
    final p = Paint();
    for (var y = 0; y * unit < size.height; y++) {
      for (var x = 0; x < 2; x++) {
        canvas.drawRect(Rect.fromLTWH(x*unit,y*unit,unit,unit),
          p..color = (x+y).isEven ? Colors.white : const Color(0xff172335));
      }
    }
  }
  @override
  bool shouldRepaint(covariant ActivityFinishPainter oldDelegate) => false;
}

class ActivityCelebrationPainter extends CustomPainter {
  const ActivityCelebrationPainter(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(17);
    final p = Paint();
    for (var i = 0; i < 72; i++) {
      final x = random.nextDouble() * size.width;
      final y = (random.nextDouble() * size.height * .7 + progress * size.height * .5) % size.height;
      if (x > size.width * .30 && x < size.width * .70) continue;
      p.color = activityPalette[i % activityPalette.length].withValues(alpha: .7);
      canvas.save();
      canvas.translate(x,y);
      canvas.rotate(random.nextDouble() * 6 + progress * 2);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-3,-2,7,4), const Radius.circular(1)),p);
      canvas.restore();
    }
  }
  @override
  bool shouldRepaint(covariant ActivityCelebrationPainter oldDelegate) => oldDelegate.progress != progress;
}

/// Compact illustrated game covers, drawn locally to preserve offline previews.
class ActivityDiceFacePainter extends CustomPainter {
  const ActivityDiceFacePainter(this.value);
  final int value;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    final face = Rect.fromLTWH(size.width*.12,size.height*.08,size.width*.76,size.height*.76);
    final shadow = RRect.fromRectAndRadius(face.shift(Offset(0,size.height*.08)),const Radius.circular(18));
    canvas.drawRRect(shadow,p..color=const Color(0xffa6b9c8));
    canvas.drawRRect(RRect.fromRectAndRadius(face,const Radius.circular(18)),
      p..shader=const LinearGradient(colors:[Colors.white,Color(0xffd9e8f4)],
        begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(face));
    p.shader=null;
    final c=face.center; final dx=face.width*.26; final dy=face.height*.26;
    final points=<Offset>[
      if(value.isOdd)c,
      if(value>=2)...[c+Offset(-dx,-dy),c+Offset(dx,dy)],
      if(value>=4)...[c+Offset(dx,-dy),c+Offset(-dx,dy)],
      if(value==6)...[c+Offset(-dx,0),c+Offset(dx,0)],
    ];
    for(final dot in points) {
      canvas.drawCircle(dot,face.width*.075,p..color=const Color(0xff23446b));
    }
  }
  @override
  bool shouldRepaint(covariant ActivityDiceFacePainter oldDelegate)=>oldDelegate.value!=value;
}

class ActivityArtwork extends CustomPainter {
  const ActivityArtwork(this.activity);
  final ActivityKind activity;
  @override
  void paint(Canvas canvas, Size size) {
    final p=Paint();
    final colors=switch(activity){
      ActivityKind.wheel=>const [Color(0xff28365f),Color(0xff704ab1)],
      ActivityKind.race=>const [Color(0xff16466b),Color(0xff1496ac)],
      ActivityKind.draw=>const [Color(0xff59336f),Color(0xffae5288)],
      ActivityKind.teams=>const [Color(0xff125c62),Color(0xff249b80)],
      ActivityKind.pairs=>const [Color(0xff205b67),Color(0xff2c8d9a)],
      ActivityKind.order=>const [Color(0xff34477f),Color(0xff5c85bb)],
      ActivityKind.scores=>const [Color(0xff674522),Color(0xffa87837)],
      ActivityKind.mystery=>const [Color(0xff44337b),Color(0xff8a54af)],
      ActivityKind.quiz=>const [Color(0xff233f80),Color(0xff307c9f)],
      _=>const [Color(0xff2e4c73),Color(0xff5089a6)],
    };
    final rect=Offset.zero&size;
    canvas.drawRect(rect,p..shader=LinearGradient(colors:colors,
      begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(rect));p.shader=null;
    final c=size.center(Offset.zero);
    final r=math.min(size.height*.43,size.width*.27);
    // Layered stage lighting gives each tile a consistent dimensional setting.
    canvas.drawRect(rect,Paint()..shader=RadialGradient(center:const Alignment(-.10,-.55),
      radius:1.15,colors:[Colors.white.withValues(alpha:.18),Colors.transparent,
        Colors.black.withValues(alpha:.22)],stops:const [0,.48,1]).createShader(rect));
    canvas.drawRRect(RRect.fromRectAndRadius(rect.deflate(1),const Radius.circular(10)),
      Paint()..color=Colors.white.withValues(alpha:.18)..style=PaintingStyle.stroke..strokeWidth=1);
    for(final sign in [-1,1]){
      final side=Path()..moveTo(c.dx+sign*size.width*.27,0)
        ..lineTo(c.dx+sign*size.width*.42,0)..lineTo(c.dx+sign*size.width*.23,size.height)
        ..lineTo(c.dx+sign*size.width*.12,size.height)..close();
      canvas.drawPath(side,Paint()..color=Colors.white.withValues(alpha:.035));
    }
    // Atmospheric spotlights and floor shadow provide depth, without external art.
    for(final x in [.16,.84]){
      canvas.drawPath(Path()..moveTo(size.width*x,0)..lineTo(c.dx-r*.8,size.height)
        ..lineTo(c.dx+r*.8,size.height)..close(),p..color=const Color(0x10ffffff));
    }
    canvas.drawOval(Rect.fromCenter(center:Offset(c.dx,c.dy+r*.88),width:r*3.8,height:r*.28),
      p..color=const Color(0x33091422));
    for(var i=0;i<12;i++){
      final x=size.width*(i+.5)/12;
      canvas.drawCircle(Offset(x,size.height*(.15+.65*((i*7)%12)/12)),i%3==0?2.2:1.2,
        p..color=const Color(0x44ffffff));
    }
    if(activity==ActivityKind.wheel){
      canvas.drawCircle(c.translate(0,2),r+3,p..color=const Color(0xff16263f));
      for(var i=0;i<8;i++){
        final color=activityPalette[i%activityPalette.length];
        final circle=Rect.fromCircle(center:c,radius:r);
        canvas.drawArc(circle,i*math.pi/4,math.pi/4,true,p..shader=RadialGradient(
          colors:[Color.lerp(color,Colors.white,.3)!,color,Color.lerp(color,Colors.black,.22)!]).createShader(circle));
        p.shader=null;
      }
      canvas.drawCircle(c,r,p..color=const Color(0xffffe291)..style=PaintingStyle.stroke..strokeWidth=2.5);
      p.style=PaintingStyle.fill;
      for(var i=0;i<16;i++){
        final a=i*math.pi/8;
        canvas.drawCircle(c+Offset(math.cos(a)*r,math.sin(a)*r),1.5,p..color=Colors.white);
      }
      canvas.drawCircle(c,r*.22,p..color=const Color(0xffffe291));
      canvas.drawPath(Path()..moveTo(c.dx-5,c.dy-r-3)..lineTo(c.dx+5,c.dy-r-3)
        ..lineTo(c.dx,c.dy-r+8)..close(),p..color=Colors.white);
    }else if(activity==ActivityKind.race){
      for(var i=0;i<5;i++){
        final y=size.height*(i+.5)/5;
        for(double x=0;x<size.width;x+=36){
          canvas.drawPath(Path()..moveTo(x,y)..quadraticBezierTo(x+9,y-3,x+18,y)
            ..quadraticBezierTo(x+27,y+3,x+36,y),p..color=const Color(0x55c4f7ff)
            ..style=PaintingStyle.stroke..strokeWidth=1.2);
        }
      }
      p.style=PaintingStyle.fill;
      for(var i=0;i<3;i++){
        canvas.save();
        final w=r*1.95; final h=r*1.35;
        canvas.translate(size.width*(.18+i*.24)-w*.5,size.height*(.18+i*.19));
        ActivityRacerPainter(ActivityRaceTheme.ducks,activityPalette[i]).paint(canvas,Size(w,h));canvas.restore();
      }
    }else if(activity==ActivityKind.teams||activity==ActivityKind.pairs){
      final count=activity==ActivityKind.pairs?2:3;
      for(var i=0;i<count;i++){
        final x=c.dx+(i-(count-1)/2)*r*1.08;
        final color=[const Color(0xff9de7d5),const Color(0xffffe291),const Color(0xffa4c7ff)][i];
        final body=Rect.fromCenter(center:Offset(x,c.dy+r*.32),width:r*.91,height:r*.93);
        canvas.drawRRect(RRect.fromRectAndRadius(body,Radius.circular(r*.34)),p..shader=
          LinearGradient(colors:[color,Color.lerp(color,Colors.black,.28)!],
            begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(body));p.shader=null;
        canvas.drawCircle(Offset(x,c.dy-r*.48),r*.37,p..color=color);
        canvas.drawCircle(Offset(x-r*.10,c.dy-r*.56),r*.11,p..color=const Color(0x66ffffff));
      }
      if(activity==ActivityKind.pairs){
        canvas.drawLine(Offset(c.dx-r*.22,c.dy+r*.25),Offset(c.dx+r*.22,c.dy+r*.25),
          p..color=const Color(0xffffe291)..strokeWidth=3);
      }
    }else if(activity==ActivityKind.scores){
      final cup=Rect.fromCenter(center:c.translate(0,-r*.19),width:r*1.05,height:r*.95);
      for(final sign in [-1,1]){
        canvas.drawOval(Rect.fromCenter(center:Offset(c.dx+sign*r*.6,c.dy-r*.3),
          width:r*.57,height:r*.72),p..color=const Color(0xffffdc72)..style=PaintingStyle.stroke..strokeWidth=3);
      }
      p.style=PaintingStyle.fill;
      canvas.drawRRect(RRect.fromRectAndRadius(cup,Radius.circular(r*.28)),p..shader=
        const LinearGradient(colors:[Color(0xfffff0a9),Color(0xffc88b29)]).createShader(cup));p.shader=null;
      canvas.drawRect(Rect.fromCenter(center:c.translate(0,r*.42),width:r*.25,height:r*.45),p..color=const Color(0xffdba646));
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center:c.translate(0,r*.72),width:r*.95,height:r*.28),
        const Radius.circular(4)),p..color=const Color(0xffffdc72));
    }else if(activity==ActivityKind.order){
      for(var i=0;i<3;i++){
        final y=c.dy+(i-1)*r*.52;
        canvas.drawCircle(Offset(c.dx-r*.8,y),r*.17,p..color=const Color(0xffffdf84));
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(c.dx-r*.47,y-r*.12,r*(1.5-i*.22),r*.24),
          const Radius.circular(4)),p..color=const Color(0xffd9e7fb));
      }
    }else if(activity==ActivityKind.mystery){
      final box=Rect.fromCenter(center:c.translate(0,r*.12),width:r*1.6,height:r*1.26);
      canvas.drawRRect(RRect.fromRectAndRadius(box,const Radius.circular(6)),p..color=const Color(0xffd996cc));
      final lid=Rect.fromCenter(center:c.translate(0,-r*.52),width:r*1.8,height:r*.35);
      canvas.drawRRect(RRect.fromRectAndRadius(lid,const Radius.circular(4)),p..color=const Color(0xffffdf84));
      canvas.drawRect(Rect.fromCenter(center:box.center,width:r*.29,height:box.height),p);
      for(final sign in [-1,1]){
        canvas.drawOval(Rect.fromCenter(center:Offset(c.dx+sign*r*.25,c.dy-r*.76),width:r*.57,height:r*.38),
          p..color=const Color(0xffffdf84)..style=PaintingStyle.stroke..strokeWidth=2.8);
      }
      p.style=PaintingStyle.fill;
    }else if(activity==ActivityKind.quiz){
      for(var i=0;i<4;i++){
        final x=c.dx+(i%2==0?-1:1)*r*.62;
        final y=c.dy+(i<2?-1:1)*r*.47;
        final card=Rect.fromCenter(center:Offset(x,y),width:r*1.12,height:r*.78);
        canvas.drawRRect(RRect.fromRectAndRadius(card,const Radius.circular(4)),
          p..color=activityPalette[i]);
        final label=TextPainter(text:TextSpan(text:String.fromCharCode(65+i),
          style:TextStyle(color:Colors.white,fontFamily:appFontFamily,fontSize:r*.48,fontWeight:FontWeight.w900)),
          textDirection:TextDirection.ltr)..layout();
        label.paint(canvas,card.center-Offset(label.width/2,label.height/2));
      }
    }else if(activity==ActivityKind.draw){
      for(var i=0;i<3;i++){
        canvas.save();canvas.translate(c.dx+(i-1)*r*.53,c.dy);canvas.rotate((i-1)*.18);
        final ticket=Rect.fromCenter(center:Offset.zero,width:r*.98,height:r*1.42);
        canvas.drawRRect(RRect.fromRectAndRadius(ticket,const Radius.circular(5)),p..color=const Color(0xff16263f));
        canvas.drawRRect(RRect.fromRectAndRadius(ticket.shift(const Offset(0,-2)),const Radius.circular(5)),
          p..color=[const Color(0xffd5b8ff),const Color(0xffffdf84),const Color(0xff9de7d5)][i]);
        for(var j=0;j<3;j++)canvas.drawLine(Offset(-r*.26,-r*.18+j*r*.22),Offset(r*.26,-r*.18+j*r*.22),
          p..color=const Color(0xff5b487b)..strokeWidth=1.8);
        canvas.restore();
      }
    }else{
      canvas.save();canvas.translate(c.dx-r*1.13,c.dy-r*.8);canvas.rotate(-.13);
      ActivityDiceFacePainter(5).paint(canvas,Size(r*1.62,r*1.62));canvas.restore();
      canvas.drawCircle(c.translate(r*.65,0),r*.69,p..color=const Color(0xffa9762c));
      final coin=Rect.fromCircle(center:c.translate(r*.65,-2),radius:r*.63);
      canvas.drawCircle(coin.center,r*.63,p..shader=const RadialGradient(
        colors:[Color(0xfffff3b2),Color(0xffd6a13a)]).createShader(coin));p.shader=null;
      canvas.drawCircle(coin.center,r*.43,p..color=const Color(0xffab7829)..style=PaintingStyle.stroke..strokeWidth=1.5);
      p.style=PaintingStyle.fill;
    }
  }
  @override
  bool shouldRepaint(covariant ActivityArtwork oldDelegate)=>oldDelegate.activity!=activity;
}

/// One continuous scenic course, with the same fair trajectories as lane view.
/// The labels and all entrants are drawn together, without independent bars.
class ActivityCoursePainter extends CustomPainter {
  const ActivityCoursePainter(this.theme,this.labels,this.positions,this.progress,this.leader,this.running);
  final ActivityRaceTheme theme;
  final List<String> labels;
  final List<double> positions;
  final double progress;
  final int leader;
  final bool running;
  @override
  void paint(Canvas canvas, Size size) {
    if (labels.isEmpty || size.width < 100 || size.height < 40) return;
    final p = Paint();
    final palette = switch (theme) {
      ActivityRaceTheme.ducks => const [Color(0xff15627e), Color(0xff0c91a0), Color(0xff125875)],
      ActivityRaceTheme.cars => const [Color(0xff313b49), Color(0xff4b5866), Color(0xff273342)],
      ActivityRaceTheme.space => const [Color(0xff171a3e), Color(0xff443b78), Color(0xff181a3c)],
    };
    final rect = Offset.zero & size;
    canvas.drawRect(rect,p..shader=LinearGradient(colors:palette,
      begin:Alignment.topLeft,end:Alignment.bottomRight).createShader(rect));
    p.shader=null;
    final edge = math.min(22.0, size.height*.06);
    final row = (size.height-edge*2)/labels.length;
    final spriteHeight = math.min(72.0,row*.92);
    final spriteWidth = spriteHeight*64/44;
    final tagWidth = math.min(150.0, math.max(65.0,size.width*.115));
    final start = tagWidth+12;
    final finish = size.width-34;
    final travel = math.max(0.0,finish-start-spriteWidth);
    // Distant scenery and moving surface details, independent of outcome.
    final random = math.Random(28);
    for (var i=0;i<110;i++) {
      final x=(random.nextDouble()*size.width-progress*size.width*.12)%size.width;
      final y=edge+random.nextDouble()*(size.height-2*edge);
      p.color=Colors.white.withValues(alpha: .09+random.nextDouble()*.13);
      if(theme==ActivityRaceTheme.ducks){
        canvas.drawOval(Rect.fromCenter(center:Offset(x,y),width:22+random.nextDouble()*42,height:2.2),p);
      }else if(theme==ActivityRaceTheme.space){
        canvas.drawCircle(Offset(x,y),.7+random.nextDouble()*1.5,p);
      }else{
        canvas.drawLine(Offset(x,y),Offset(x+16,y),p..strokeWidth=1);
      }
    }
    final bank=theme==ActivityRaceTheme.ducks?const Color(0xff2b675e):
      theme==ActivityRaceTheme.cars?const Color(0xff202935):const Color(0xff11172c);
    canvas.drawRect(Rect.fromLTWH(0,0,size.width,edge),p..color=bank);
    canvas.drawRect(Rect.fromLTWH(0,size.height-edge,size.width,edge),p);
    // Course markers, not lane divisions.
    for(final fraction in [.25,.5,.75]){
      final x=start+travel*fraction;
      for(double y=edge;y<size.height-edge;y+=17){
        canvas.drawLine(Offset(x,y),Offset(x,math.min(y+7,size.height-edge)),
          p..color=Colors.white.withValues(alpha:.20)..strokeWidth=1.5);
      }
    }
    canvas.drawLine(Offset(start,edge),Offset(start,size.height-edge),
      p..color=const Color(0x88ffffff)..strokeWidth=2);
    const check=9.0;
    for(var y=0;y*check<size.height;y++){
      for(var x=0;x<2;x++){
        canvas.drawRect(Rect.fromLTWH(finish+x*check,y*check,check,check),
          p..color=(x+y).isEven?Colors.white:const Color(0xff172335));
      }
    }
    for(var i=0;i<labels.length;i++){
      final y=edge+row*(i+.5);
      final x=start+positions[i]*travel;
      final color=activityPalette[i%activityPalette.length];
      final isLeader=i==leader;
      // Trailing wakes and coloured identity chips follow the actual racer.
      if(progress>0){
        for(var j=0;j<3;j++){
          final wake=Path()..moveTo(x-4-j*13,y)
            ..quadraticBezierTo(x-14-j*13,y-5-j*2,x-25-j*13,y+1);
          canvas.drawPath(wake,p..color=Colors.white.withValues(alpha:.18-j*.04)
            ..style=PaintingStyle.stroke..strokeWidth=2);
        }
        p.style=PaintingStyle.fill;
      }
      final bob=running&&progress>0?math.sin(progress*60+i)*1.2:0.0;
      canvas.save();
      canvas.translate(x,y-spriteHeight/2+bob);
      if(isLeader){
        canvas.drawOval(Rect.fromCenter(center:Offset(spriteWidth*.5,spriteHeight*.5),
          width:spriteWidth+6,height:spriteHeight+4),p..color=const Color(0x66ffde70));
      }
      ActivityRacerPainter(theme,color).paint(canvas,Size(spriteWidth,spriteHeight));
      canvas.restore();
      final font=math.min(18.0,math.max(9.0,row*.46));
      final text=TextPainter(text:TextSpan(text:labels[i],style:TextStyle(
        color:Colors.white,fontFamily:appFontFamily,fontSize:font,fontWeight:FontWeight.w700)),
        textDirection:TextDirection.ltr,maxLines:1,ellipsis:'…')..layout(maxWidth:tagWidth-15);
      final tag=Rect.fromLTWH(math.max(2.0,x-tagWidth-6),y-text.height/2-3,
        math.min(tagWidth,text.width+15),text.height+6);
      final pill=RRect.fromRectAndRadius(tag,const Radius.circular(7));
      canvas.drawRRect(pill,p..color=const Color(0xee10283e));
      canvas.drawRRect(pill,p..color=isLeader?const Color(0xffffdc72):color
        ..style=PaintingStyle.stroke..strokeWidth=isLeader?2:1);
      p.style=PaintingStyle.fill;
      text.paint(canvas,Offset(tag.left+7,y-text.height/2));
      text.dispose();
    }
  }
  @override
  bool shouldRepaint(covariant ActivityCoursePainter oldDelegate)=>true;
}
