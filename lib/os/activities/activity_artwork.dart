import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:gradeflow/theme.dart' show appFontFamily;
import 'package:gradeflow/os/activities/activity_catalog.dart';

/// Asset path for each Race Arena theme's scenic 1280x720 backdrop.
String activityRaceBackdropAsset(ActivityRaceTheme theme) =>
    'assets/images/activities/race_bg_${theme.name}.jpg';

/// Tactile 3D miniature cover art for an activity tile, with a local
/// procedural CustomPainter fallback when assets are unavailable.
class ActivityCoverArt extends StatelessWidget {
  const ActivityCoverArt({super.key, required this.activity});

  final ActivityKind activity;

  static String assetPathFor(ActivityKind activity) =>
      'assets/images/activities/cover_${activity.name}.jpg';

  @override
  Widget build(BuildContext context) {
    final fullBleed = activity == ActivityKind.race;
    final fallback = CustomPaint(
      painter: ActivityArtwork(activity),
    );
    final image = Image.asset(
      assetPathFor(activity),
      fit: fullBleed ? BoxFit.cover : BoxFit.contain,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return fallback;
      },
      errorBuilder: (_, __, ___) => fallback,
    );
    if (fullBleed) return image;
    return ColoredBox(
      color: const Color(0xff101d32),
      child: Center(child: image),
    );
  }
}

/// Option C Prize Wheel: studio stand, warm golden halo, brushed-gold LED bezel,
/// brass divider pegs, right-side-up outer-aligned labels, glossy SPIN hub,
/// and a physically deflecting crimson pointer flapper.
class ActivityWheelPainter extends CustomPainter {
  const ActivityWheelPainter(
    this.labels,
    this.angle,
    this.rim,
    this.hub,
    this.pointerColor, {
    this.spinning = false,
  });

  final List<String> labels;
  final double angle;
  final Color rim;
  final Color hub;
  final Color pointerColor;
  final bool spinning;

  @override
  void paint(Canvas canvas, Size size) {
    if (labels.isEmpty) return;
    final c = size.center(Offset.zero);
    final r = size.shortestSide * 0.43;
    final rect = Rect.fromCircle(center: c, radius: r);
    final p = Paint()..isAntiAlias = true;

    // Warm golden ambient aura glow behind the wheel.
    canvas.drawCircle(
      c,
      r + 16,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0x28ffdc72),
            const Color(0x00ffdc72),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r + 16)),
    );

    // Grounded studio stand base peeking under the bottom bezel.
    final standW = r * 0.86;
    final standTop = c.dy + r * 0.80;
    final standBot = math.min(size.height - 2.0, c.dy + r + 20.0);
    if (standBot > standTop + 4) {
      final neck = Path()
        ..moveTo(c.dx - standW * 0.32, standTop)
        ..lineTo(c.dx + standW * 0.32, standTop)
        ..lineTo(c.dx + standW * 0.46, standBot - 6)
        ..lineTo(c.dx - standW * 0.46, standBot - 6)
        ..close();
      canvas.drawPath(neck, p..color = const Color(0xff102036));
      final baseRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(c.dx, standBot - 3),
          width: standW,
          height: 8,
        ),
        const Radius.circular(4),
      );
      canvas.drawRRect(
        baseRect,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xffb87b22), Color(0xffffe599), Color(0xff7d5119)],
          ).createShader(baseRect.outerRect),
      );
    }

    // Soft drop shadow.
    canvas.drawCircle(
      c.translate(0, 7),
      r + 10,
      Paint()
        ..color = const Color(0x55040d19)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );

    // Outer housing behind bezel.
    canvas.drawCircle(c, r + 9, p..color = const Color(0xff132238));

    // Coloured slices with multi-stop radial gradients and right-side-up labels.
    final sweep = math.pi * 2 / labels.length;
    for (var i = 0; i < labels.length; i++) {
      final start = angle + i * sweep;
      final baseColor = activityPalette[i % activityPalette.length];
      canvas.drawArc(
        rect,
        start,
        sweep,
        true,
        Paint()
          ..isAntiAlias = true
          ..shader = RadialGradient(
            colors: [
              Color.lerp(baseColor, Colors.white, 0.20)!,
              baseColor,
              Color.lerp(baseColor, Colors.black, 0.28)!,
            ],
            stops: const [0.0, 0.60, 1.0],
          ).createShader(rect),
      );
      canvas.drawLine(
        c,
        c + Offset(math.cos(start) * r, math.sin(start) * r),
        Paint()
          ..color = const Color(0x88ffffff)
          ..strokeWidth = 1.6,
      );

      // Place labels across the outer 64% of each slice, flipped on the left
      // hemisphere so every student name reads right-side up.
      final mid = start + sweep / 2;
      final flip = math.cos(mid) < 0;
      final fontSize = labels.length > 18
          ? 11.5
          : labels.length > 12
              ? 14.5
              : 17.5;
      final text = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(
            color: Colors.white,
            fontFamily: appFontFamily,
            fontWeight: FontWeight.w800,
            fontSize: fontSize,
            shadows: const [
              Shadow(
                color: Color(0xb306101d),
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: r * 0.56);

      canvas.save();
      canvas.translate(c.dx, c.dy);
      if (flip) {
        canvas.rotate(mid + math.pi);
        text.paint(canvas, Offset(-r * 0.89, -text.height / 2));
      } else {
        canvas.rotate(mid);
        text.paint(
          canvas,
          Offset(r * 0.89 - text.width, -text.height / 2),
        );
      }
      text.dispose();
      canvas.restore();
    }

    // Brushed-gold metallic outer bezel.
    final bezelRect = Rect.fromCircle(center: c, radius: r + 4);
    canvas.drawCircle(
      c,
      r + 4,
      Paint()
        ..isAntiAlias = true
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xffffecb3),
            Color(0xffb87b22),
            Color(0xfffff5cd),
            Color(0xff7d5119),
            Color(0xffe6b655),
          ],
        ).createShader(bezelRect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9,
    );
    canvas.drawCircle(
      c,
      r - 1,
      Paint()
        ..color = rim.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // Physical brass divider pegs at every slice boundary.
    for (var i = 0; i < labels.length; i++) {
      final pegAngle = angle + i * sweep;
      final pegPos = c + Offset(math.cos(pegAngle) * (r - 2), math.sin(pegAngle) * (r - 2));
      canvas.drawCircle(pegPos, 3.3, Paint()..color = const Color(0xff52360e));
      canvas.drawCircle(pegPos, 2.3, Paint()..color = const Color(0xffffe9a6));
    }

    // Subtle glass specular arc.
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r - 8),
      math.pi * 1.06,
      math.pi * 0.58,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.26)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );

    // 24 warm glowing LED bezel bulbs with chase shimmer while spinning.
    const bulbCount = 24;
    final chaseOffset = (angle * 4).floor();
    for (var i = 0; i < bulbCount; i++) {
      final a = i * math.pi * 2 / bulbCount;
      final point = c + Offset(math.cos(a) * (r + 4), math.sin(a) * (r + 4));
      final lit = !spinning || ((i + chaseOffset) % 2 == 0);
      if (lit) {
        canvas.drawCircle(
          point,
          5.0,
          Paint()
            ..color = const Color(0x66ffe89e)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
      }
      canvas.drawCircle(
        point,
        2.5,
        Paint()..color = lit ? const Color(0xfffff7d6) : const Color(0xff8c6323),
      );
    }

    // Inner gold ring & glossy navy-and-gold SPIN hub medallion.
    canvas.drawCircle(c, r * 0.20, Paint()..color = const Color(0xffe0b24b));
    canvas.drawCircle(
      c,
      r * 0.17,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.4),
          colors: [Color(0xff2b4f78), Color(0xff102238), Color(0xff081322)],
        ).createShader(Rect.fromCircle(center: c, radius: r * 0.17)),
    );
    canvas.drawCircle(
      c,
      r * 0.17,
      Paint()
        ..color = const Color(0xffffe291)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    if (r * 0.17 > 18) {
      final spinLabel = TextPainter(
        text: TextSpan(
          text: 'SPIN',
          style: TextStyle(
            color: const Color(0xfffff2c6),
            fontFamily: appFontFamily,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
            fontSize: (r * 0.085).clamp(9.0, 16.0),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      spinLabel.paint(
        canvas,
        c - Offset(spinLabel.width / 2, spinLabel.height / 2),
      );
      spinLabel.dispose();
    }

    // Sculpted crimson-and-gold top pointer flapper that tilts on divider ticks.
    double flapperTilt = 0.0;
    if (spinning && sweep > 0) {
      final normalized = ((-math.pi / 2 - angle) % sweep) / sweep;
      if (normalized < 0.28) {
        flapperTilt = -0.36 * (1.0 - normalized / 0.28);
      } else if (normalized > 0.88) {
        flapperTilt = -0.18 * ((normalized - 0.88) / 0.12);
      }
    }

    final anchor = Offset(c.dx, c.dy - r - 12);
    canvas.save();
    canvas.translate(anchor.dx, anchor.dy);
    canvas.rotate(flapperTilt);

    final pointer = Path()
      ..moveTo(-14, 0)
      ..lineTo(14, 0)
      ..quadraticBezierTo(12, 11, 0, 30)
      ..quadraticBezierTo(-12, 11, -14, 0)
      ..close();
    canvas.drawPath(
      pointer.shift(const Offset(0, 2.5)),
      Paint()..color = const Color(0x55000000),
    );
    canvas.drawPath(
      pointer,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xfff05264), Color(0xffb82339)],
        ).createShader(const Rect.fromLTWH(-14, 0, 28, 30)),
    );
    canvas.drawPath(
      pointer,
      Paint()
        ..color = const Color(0xffffe599)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    canvas.drawCircle(
      const Offset(0, 6),
      4.2,
      Paint()..color = const Color(0xffffe599),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant ActivityWheelPainter oldDelegate) => true;
}

/// Local vector racers with crisp silhouettes, coloured enamel, rim lighting,
/// and small details—safe at both thumbnail and 4K projector sizes.
class ActivityRacerPainter extends CustomPainter {
  const ActivityRacerPainter(this.theme, this.team);

  final ActivityRaceTheme theme;
  final Color team;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 44);
    final p = Paint()..isAntiAlias = true;
    final light = Color.lerp(team, Colors.white, 0.55)!;
    final shade = Color.lerp(team, Colors.black, 0.40)!;

    Paint enamel(Rect rect, List<Color> colors) => Paint()
      ..isAntiAlias = true
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ).createShader(rect);

    void oval(Rect rect, List<Color> colors) =>
        canvas.drawOval(rect, enamel(rect, colors));

    void round(Rect rect, double radius, List<Color> colors) => canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(radius)),
          enamel(rect, colors),
        );

    void outline(Path path, Color color, double width) => canvas.drawPath(
          path,
          Paint()
            ..isAntiAlias = true
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..strokeJoin = StrokeJoin.round,
        );

    oval(
      const Rect.fromLTWH(4, 36, 57, 7),
      const [Color(0x2207192c), Color(0x9907192c), Color(0x2207192c)],
    );

    switch (theme) {
      case ActivityRaceTheme.ducks:
        final body = Path()
          ..moveTo(9, 20)
          ..quadraticBezierTo(4, 17, 3, 13)
          ..quadraticBezierTo(1, 30, 11, 35)
          ..cubicTo(23, 42, 49, 37, 50, 26)
          ..quadraticBezierTo(36, 14, 9, 20)
          ..close();
        canvas.drawPath(
          body,
          enamel(
            const Rect.fromLTWH(1, 12, 50, 29),
            const [Color(0xfffff6b0), Color(0xffffd448), Color(0xffde8514)],
          ),
        );
        outline(body, const Color(0xffbe741a), 0.7);
        oval(
          const Rect.fromLTWH(28, 3, 25, 25),
          const [Color(0xfffff9b9), Color(0xffffdd53), Color(0xffeba61f)],
        );
        oval(
          const Rect.fromLTWH(46, 13, 17, 9),
          const [Color(0xffffc35d), Color(0xffed791c), Color(0xffbe4f13)],
        );
        canvas.drawPath(
          Path()
            ..moveTo(47, 17)
            ..quadraticBezierTo(54, 19, 62, 17),
          Paint()
            ..color = const Color(0xffa9501a)
            ..strokeWidth = 0.8
            ..style = PaintingStyle.stroke,
        );
        oval(
          const Rect.fromLTWH(42, 9, 5, 7),
          const [Color(0xff172437), Color(0xff09101c)],
        );
        canvas.drawCircle(const Offset(45, 10.4), 1.3, p..color = Colors.white);
        oval(
          const Rect.fromLTWH(37, 17, 7, 4),
          const [Color(0x88ffac73), Color(0x22ff9d55)],
        );
        final wing = Path()
          ..moveTo(13, 23)
          ..cubicTo(17, 17, 31, 20, 36, 23)
          ..cubicTo(32, 33, 21, 36, 13, 28)
          ..close();
        canvas.drawPath(
          wing,
          enamel(
            const Rect.fromLTWH(13, 19, 23, 17),
            const [Color(0xffffeb88), Color(0xfff9bc29), Color(0xffd78514)],
          ),
        );
        for (var i = 0; i < 3; i++) {
          canvas.drawPath(
            Path()
              ..moveTo(17.0 + i * 3, 26)
              ..quadraticBezierTo(21.0 + i * 3, 30, 27.0 + i * 2, 27),
            Paint()
              ..color = const Color(0x66bd781c)
              ..strokeWidth = 0.7
              ..style = PaintingStyle.stroke,
          );
        }
        round(const Rect.fromLTWH(30, 1, 22, 8), 4, [light, team, shade]);
        oval(const Rect.fromLTWH(25, 7, 31, 4), [light, team, shade]);
        round(
          const Rect.fromLTWH(37, 2, 6, 4),
          1,
          const [Color(0xfffff6c7), Color(0xffe6a947)],
        );
        final scarf = Path()
          ..moveTo(29, 23)
          ..quadraticBezierTo(38, 27, 48, 23)
          ..lineTo(47, 28)
          ..quadraticBezierTo(37, 31, 29, 27)
          ..close();
        canvas.drawPath(
          scarf,
          enamel(const Rect.fromLTWH(26, 21, 23, 10), [light, team, shade]),
        );
        canvas.drawPath(
          Path()
            ..moveTo(31, 26)
            ..lineTo(20, 19)
            ..lineTo(24, 30)
            ..close(),
          enamel(const Rect.fromLTWH(20, 19, 13, 12), [light, team, shade]),
        );
        break;

      case ActivityRaceTheme.cars:
        for (final x in [16.0, 49.0]) {
          oval(
            Rect.fromCircle(center: Offset(x, 33), radius: 8),
            const [Color(0xff536171), Color(0xff111b29), Color(0xff050a11)],
          );
          oval(
            Rect.fromCircle(center: Offset(x, 33), radius: 4.3),
            const [Color(0xffe2eef6), Color(0xff718599), Color(0xffbacdd8)],
          );
          canvas.drawCircle(
            Offset(x, 33),
            1.4,
            p..color = const Color(0xff263747),
          );
        }
        final chassis = Path()
          ..moveTo(4, 29)
          ..lineTo(6, 21)
          ..quadraticBezierTo(12, 17, 22, 16)
          ..lineTo(30, 8)
          ..quadraticBezierTo(41, 6, 46, 13)
          ..lineTo(52, 18)
          ..quadraticBezierTo(62, 18, 62, 26)
          ..lineTo(59, 33)
          ..lineTo(5, 33)
          ..close();
        canvas.drawPath(
          chassis,
          enamel(const Rect.fromLTWH(3, 6, 60, 28), [light, team, shade]),
        );
        outline(chassis, shade, 1);
        final glass = Path()
          ..moveTo(23, 17)
          ..lineTo(31, 10)
          ..quadraticBezierTo(40, 8, 44, 14)
          ..lineTo(48, 17)
          ..close();
        canvas.drawPath(
          glass,
          enamel(
            const Rect.fromLTWH(23, 8, 25, 10),
            const [Color(0xffd5f6ff), Color(0xff60a7d3), Color(0xff234d76)],
          ),
        );
        canvas.drawLine(
          const Offset(36, 10),
          const Offset(36, 17),
          Paint()
            ..color = shade
            ..strokeWidth = 1,
        );
        round(
          const Rect.fromLTWH(7, 21, 51, 3),
          1,
          [Colors.white.withValues(alpha: 0.85), light],
        );
        round(
          const Rect.fromLTWH(53, 21, 8, 5),
          2,
          const [Color(0xfffff5c9), Color(0xfff8c456)],
        );
        round(
          const Rect.fromLTWH(3, 24, 6, 5),
          2,
          const [Color(0xffffb0a2), Color(0xffb8273c)],
        );
        round(
          const Rect.fromLTWH(28, 24, 12, 6),
          2,
          const [Color(0xffeaf6ff), Color(0xffb1d2df)],
        );
        canvas.drawLine(
          const Offset(30, 28),
          const Offset(38, 28),
          Paint()
            ..color = shade
            ..strokeWidth = 1,
        );
        for (final x in [16.0, 49.0]) {
          oval(
            Rect.fromCircle(center: Offset(x, 33), radius: 6.6),
            const [Color(0xff3c4c5d), Color(0xff111923), Color(0xff050a11)],
          );
          oval(
            Rect.fromCircle(center: Offset(x, 33), radius: 3.8),
            const [Color(0xffe0edf6), Color(0xff748b9c), Color(0xffcfdfeb)],
          );
        }
        break;

      case ActivityRaceTheme.space:
        final flame = Path()
          ..moveTo(14, 15)
          ..cubicTo(8, 15, 5, 20, 0, 22)
          ..cubicTo(7, 24, 8, 29, 14, 29)
          ..close();
        canvas.drawPath(
          flame,
          enamel(
            const Rect.fromLTWH(0, 15, 14, 14),
            const [Color(0x00ff831e), Color(0xffff8538), Color(0xfffff5b3)],
          ),
        );
        final hull = Path()
          ..moveTo(12, 12)
          ..cubicTo(26, 4, 48, 7, 62, 22)
          ..cubicTo(48, 37, 26, 40, 12, 32)
          ..close();
        canvas.drawPath(
          hull,
          enamel(
            const Rect.fromLTWH(10, 6, 52, 32),
            const [Color(0xfff6fcff), Color(0xffbacddd), Color(0xff617b99)],
          ),
        );
        outline(hull, const Color(0xff49647e), 0.8);
        for (final sign in [-1, 1]) {
          final fin = Path()
            ..moveTo(14, 22.0 + sign * 8)
            ..lineTo(7, 22.0 + sign * 20)
            ..lineTo(29, 22.0 + sign * 12)
            ..lineTo(32, 22.0 + sign * 7)
            ..close();
          canvas.drawPath(
            fin,
            enamel(const Rect.fromLTWH(6, 1, 27, 42), [light, team, shade]),
          );
        }
        final nose = Path()
          ..moveTo(50, 13)
          ..quadraticBezierTo(57, 16, 62, 22)
          ..quadraticBezierTo(57, 28, 50, 31)
          ..quadraticBezierTo(54, 22, 50, 13)
          ..close();
        canvas.drawPath(
          nose,
          enamel(const Rect.fromLTWH(49, 12, 14, 20), [light, team, shade]),
        );
        oval(const Rect.fromLTWH(30, 12, 18, 18), [shade, light, team]);
        oval(
          const Rect.fromLTWH(33, 15, 12, 12),
          const [Color(0xffc0faff), Color(0xff3d9bcd), Color(0xff184b83)],
        );
        oval(
          const Rect.fromLTWH(35, 16, 5, 3),
          const [Color(0xfff6ffff), Color(0x3375dcff)],
        );
        round(
          const Rect.fromLTWH(11, 16, 6, 12),
          2,
          const [Color(0xff5d7188), Color(0xff25354a)],
        );
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant ActivityRacerPainter oldDelegate) =>
      oldDelegate.theme != theme || oldDelegate.team != team;
}

class ActivityTrackPainter extends CustomPainter {
  const ActivityTrackPainter(this.theme, this.progress, this.lane);

  final ActivityRaceTheme theme;
  final double progress;
  final int lane;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x55c2ecff)
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;
    final shift = (progress * 180 + lane * 13) % 45;
    for (double x = -45 - shift; x < size.width; x += 45) {
      if (theme == ActivityRaceTheme.ducks) {
        final y = size.height * 0.68;
        canvas.drawPath(
          Path()
            ..moveTo(x, y)
            ..quadraticBezierTo(x + 10, y - 5, x + 20, y)
            ..quadraticBezierTo(x + 30, y + 5, x + 40, y),
          p,
        );
      } else if (theme == ActivityRaceTheme.cars) {
        canvas.drawLine(
          Offset(x, size.height * 0.5),
          Offset(x + 18, size.height * 0.5),
          p,
        );
      } else {
        canvas.drawCircle(
          Offset(x + 12, size.height * (0.2 + (lane % 3) * 0.24)),
          1.5,
          p,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant ActivityTrackPainter oldDelegate) =>
      oldDelegate.theme != theme ||
      oldDelegate.progress != progress ||
      oldDelegate.lane != lane;
}

class ActivityFinishPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const unit = 10.0;
    final p = Paint();
    for (var y = 0; y * unit < size.height; y++) {
      for (var x = 0; x < 2; x++) {
        canvas.drawRect(
          Rect.fromLTWH(x * unit, y * unit, unit, unit),
          p..color = (x + y).isEven ? Colors.white : const Color(0xff172335),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant ActivityFinishPainter oldDelegate) => false;
}

/// Outer-margin celebration confetti & sparkles so center winner text remains crisp.
class ActivityCelebrationPainter extends CustomPainter {
  const ActivityCelebrationPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(17);
    final p = Paint()..isAntiAlias = true;
    for (var i = 0; i < 84; i++) {
      final rawX = random.nextDouble();
      if (rawX > 0.26 && rawX < 0.74) continue;
      final x = rawX * size.width;
      final y = (random.nextDouble() * size.height * 0.78 +
              progress * size.height * 0.45) %
          size.height;
      final color = i % 3 == 0
          ? const Color(0xffffdf7e)
          : activityPalette[i % activityPalette.length];
      p.color = color.withValues(alpha: 0.78);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(random.nextDouble() * 6 + progress * 2.4);
      if (i % 4 == 0) {
        final star = Path()
          ..moveTo(0, -4.5)
          ..lineTo(3.5, 0)
          ..lineTo(0, 4.5)
          ..lineTo(-3.5, 0)
          ..close();
        canvas.drawPath(star, p);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(-4, -2, 8, 4),
            const Radius.circular(1.2),
          ),
          p,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant ActivityCelebrationPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// 3D crimson-enamel bevelled die with corner specular highlight & recessed ivory pips.
class ActivityDiceFacePainter extends CustomPainter {
  const ActivityDiceFacePainter(this.value);

  final int value;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..isAntiAlias = true;
    final face = Rect.fromLTWH(
      size.width * 0.11,
      size.height * 0.08,
      size.width * 0.78,
      size.height * 0.78,
    );
    // Ambient shadow
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        face.shift(Offset(0, size.height * 0.10)),
        const Radius.circular(24),
      ),
      Paint()
        ..color = const Color(0x55040b16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    // 3D bottom lip
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        face.shift(Offset(0, size.height * 0.07)),
        const Radius.circular(22),
      ),
      p..color = const Color(0xff7d1924),
    );
    // Main crimson enamel face
    canvas.drawRRect(
      RRect.fromRectAndRadius(face, const Radius.circular(22)),
      p
        ..shader = const LinearGradient(
          colors: [Color(0xffff7582), Color(0xffd62e3e), Color(0xff9b1b28)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(face),
    );
    p.shader = null;
    // Corner specular highlight
    canvas.drawOval(
      Rect.fromLTWH(
        face.left + face.width * 0.09,
        face.top + face.height * 0.07,
        face.width * 0.42,
        face.height * 0.18,
      ),
      p..color = Colors.white.withValues(alpha: 0.16),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(face.deflate(1.5), const Radius.circular(20)),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    final c = face.center;
    final dx = face.width * 0.26;
    final dy = face.height * 0.26;
    final points = <Offset>[
      if (value.isOdd) c,
      if (value >= 2) ...[c + Offset(-dx, -dy), c + Offset(dx, dy)],
      if (value >= 4) ...[c + Offset(dx, -dy), c + Offset(-dx, dy)],
      if (value == 6) ...[c + Offset(-dx, 0), c + Offset(dx, 0)],
    ];
    for (final dot in points) {
      canvas.drawCircle(
        dot.translate(0, 1.4),
        face.width * 0.085,
        p..color = const Color(0x55000000),
      );
      canvas.drawCircle(
        dot,
        face.width * 0.078,
        p..color = const Color(0xfffff9ef),
      );
    }
  }

  @override
  bool shouldRepaint(covariant ActivityDiceFacePainter oldDelegate) =>
      oldDelegate.value != value;
}

/// Procedural fallback artwork when bundled diorama covers are unavailable.
class ActivityArtwork extends CustomPainter {
  const ActivityArtwork(this.activity);

  final ActivityKind activity;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..isAntiAlias = true;
    final colors = switch (activity) {
      ActivityKind.wheel => const [Color(0xff28365f), Color(0xff704ab1)],
      ActivityKind.race => const [Color(0xff16466b), Color(0xff1496ac)],
      ActivityKind.draw => const [Color(0xff59336f), Color(0xffae5288)],
      ActivityKind.teams => const [Color(0xff125c62), Color(0xff249b80)],
      ActivityKind.pairs => const [Color(0xff205b67), Color(0xff2c8d9a)],
      ActivityKind.order => const [Color(0xff34477f), Color(0xff5c85bb)],
      ActivityKind.scores => const [Color(0xff674522), Color(0xffa87837)],
      ActivityKind.mystery => const [Color(0xff44337b), Color(0xff8a54af)],
      ActivityKind.quiz => const [Color(0xff233f80), Color(0xff307c9f)],
      _ => const [Color(0xff2e4c73), Color(0xff5089a6)],
    };
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      p
        ..shader = LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(rect),
    );
    p.shader = null;
    final c = size.center(Offset.zero);
    final r = math.min(size.height * 0.43, size.width * 0.27);
    if (activity == ActivityKind.wheel) {
      canvas.drawCircle(
        c,
        r,
        p
          ..color = const Color(0xffffe291)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
      p.style = PaintingStyle.fill;
      canvas.drawCircle(c, r * 0.22, p..color = const Color(0xffffe291));
    } else if (activity == ActivityKind.race) {
      for (var i = 0; i < 3; i++) {
        canvas.save();
        final w = r * 1.95;
        final h = r * 1.35;
        canvas.translate(
          size.width * (0.18 + i * 0.24) - w * 0.5,
          size.height * (0.18 + i * 0.19),
        );
        ActivityRacerPainter(ActivityRaceTheme.ducks, activityPalette[i])
            .paint(canvas, Size(w, h));
        canvas.restore();
      }
    } else {
      canvas.drawCircle(c, r * 0.45, p..color = const Color(0x44ffffff));
    }
  }

  @override
  bool shouldRepaint(covariant ActivityArtwork oldDelegate) =>
      oldDelegate.activity != activity;
}

/// Option A Scenic Racecourse: paints the rich 1280x720 scenic backdrop (with
/// procedural fallback), animated sparkles/streams, vector star leader badge,
/// foaming wakes/trails, and frosted student name pills.
class ActivityCoursePainter extends CustomPainter {
  const ActivityCoursePainter(
    this.theme,
    this.labels,
    this.positions,
    this.progress,
    this.leader,
    this.running, {
    this.backdrop,
  });

  final ActivityRaceTheme theme;
  final List<String> labels;
  final List<double> positions;
  final double progress;
  final int leader;
  final bool running;
  final ui.Image? backdrop;

  @override
  void paint(Canvas canvas, Size size) {
    if (labels.isEmpty || size.width < 100 || size.height < 40) return;
    final p = Paint()..isAntiAlias = true;
    final rect = Offset.zero & size;
    final edge = math.min(64.0, math.max(24.0, size.height * 0.11));

    if (backdrop != null) {
      paintImage(
        canvas: canvas,
        rect: rect,
        image: backdrop!,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
      _paintLiveMotionOverlay(canvas, size, edge, p);
    } else {
      _paintFallbackBackdrop(canvas, size, rect, edge, p);
    }

    final row = (size.height - edge * 2) / labels.length;
    final spriteHeight = math.min(70.0, row * 0.92);
    final spriteWidth = spriteHeight * 64 / 44;
    final tagWidth = math.min(168.0, math.max(76.0, size.width * 0.13));
    final start = tagWidth + 16;
    final finish = size.width - 38;
    final travel = math.max(0.0, finish - start - spriteWidth);

    // Subtle distance guide dashes.
    for (final fraction in const [0.25, 0.5, 0.75]) {
      final x = start + travel * fraction;
      for (double y = edge + 4; y < size.height - edge - 4; y += 20) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, math.min(y + 7, size.height - edge - 4)),
          p
            ..color = Colors.white.withValues(alpha: 0.18)
            ..strokeWidth = 1.4,
        );
      }
    }

    // Start line.
    canvas.drawLine(
      Offset(start, edge),
      Offset(start, size.height - edge),
      p
        ..color = Colors.white.withValues(alpha: 0.55)
        ..strokeWidth = 2,
    );

    // Checkered finish banner & posts.
    const check = 9.0;
    for (var y = 0; y * check < size.height; y++) {
      for (var x = 0; x < 2; x++) {
        canvas.drawRect(
          Rect.fromLTWH(finish + x * check, y * check, check, check),
          p..color = (x + y).isEven ? Colors.white : const Color(0xff142235),
        );
      }
    }
    if (theme == ActivityRaceTheme.ducks) {
      for (final postY in [edge - 6, size.height - edge - 4]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(finish - 4, postY, 10, 12),
            const Radius.circular(3),
          ),
          p..color = const Color(0xff7d5432),
        );
      }
    }

    // Entrants, trails, and frosted high-contrast name pills.
    for (var i = 0; i < labels.length; i++) {
      final y = edge + row * (i + 0.5);
      final x = start + positions[i] * travel;
      final color = activityPalette[i % activityPalette.length];
      final isLeader = i == leader;

      if (progress > 0) {
        _paintTrail(canvas, x, y, color, i, p);
      }

      final bob =
          running && progress > 0 ? math.sin(progress * 60 + i) * 1.4 : 0.0;
      canvas.save();
      canvas.translate(x, y - spriteHeight / 2 + bob);
      if (isLeader) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(spriteWidth * 0.5, spriteHeight * 0.5),
            width: spriteWidth + 12,
            height: spriteHeight + 6,
          ),
          p
            ..color = const Color(0x66ffe073)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
        p.maskFilter = null;
      }
      ActivityRacerPainter(theme, color).paint(
        canvas,
        Size(spriteWidth, spriteHeight),
      );
      canvas.restore();

      // Frosted name pill with vector golden star for leader (zero missing glyph tofu).
      final font = math.min(18.0, math.max(9.5, row * 0.45));
      final starReserve = isLeader ? font * 1.05 : 0.0;
      final text = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(
            color: Colors.white,
            fontFamily: appFontFamily,
            fontSize: font,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: tagWidth - 16 - starReserve);

      final pillW = math.min(tagWidth, text.width + 16 + starReserve);
      final pillH = text.height + 7;
      final tag = Rect.fromLTWH(
        math.max(4.0, x - pillW - 7),
        y - pillH / 2,
        pillW,
        pillH,
      );
      final pill = RRect.fromRectAndRadius(tag, const Radius.circular(9));
      canvas.drawRRect(
        pill,
        p..color = isLeader ? const Color(0xee16334f) : const Color(0xdd0e2036),
      );
      canvas.drawRRect(
        pill,
        p
          ..color = isLeader
              ? const Color(0xffffdc72)
              : color.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isLeader ? 1.8 : 1.1,
      );
      p.style = PaintingStyle.fill;
      if (isLeader) {
        _drawStar(
          canvas,
          Offset(tag.left + 8 + font * 0.35, y),
          font * 0.38,
          const Color(0xffffdc72),
        );
      }
      text.paint(
        canvas,
        Offset(tag.left + 8 + starReserve, y - text.height / 2),
      );
      text.dispose();
    }
  }

  void _drawStar(Canvas canvas, Offset center, double radius, Color color) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? radius : radius * 0.45;
      final a = -math.pi / 2 + i * math.pi / 5;
      final pt = center + Offset(math.cos(a) * r, math.sin(a) * r);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _paintLiveMotionOverlay(
    Canvas canvas,
    Size size,
    double edge,
    Paint p,
  ) {
    final random = math.Random(28);
    for (var i = 0; i < 40; i++) {
      final speed = theme == ActivityRaceTheme.cars ? 0.35 : 0.22;
      final x = (random.nextDouble() * size.width - progress * size.width * speed) %
          size.width;
      final y = edge + random.nextDouble() * (size.height - 2 * edge);
      if (theme == ActivityRaceTheme.ducks) {
        p.color = Colors.white.withValues(alpha: 0.14);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: 22, height: 2.2),
          p,
        );
      } else if (theme == ActivityRaceTheme.cars) {
        p
          ..color = Colors.white.withValues(alpha: 0.12)
          ..strokeWidth = 1.4;
        canvas.drawLine(Offset(x, y), Offset(x + 22, y), p);
      } else {
        p.color = Colors.white.withValues(alpha: 0.45);
        canvas.drawCircle(Offset(x, y), 1.3, p);
      }
    }
  }

  void _paintFallbackBackdrop(
    Canvas canvas,
    Size size,
    Rect rect,
    double edge,
    Paint p,
  ) {
    final palette = switch (theme) {
      ActivityRaceTheme.ducks => const [
          Color(0xff0b6b82),
          Color(0xff17a6ba),
          Color(0xff0e6f88),
        ],
      ActivityRaceTheme.cars => const [
          Color(0xff232b36),
          Color(0xff384352),
          Color(0xff1d242e),
        ],
      ActivityRaceTheme.space => const [
          Color(0xff0f1535),
          Color(0xff262860),
          Color(0xff101432),
        ],
    };
    canvas.drawRect(
      rect,
      p
        ..shader = LinearGradient(
          colors: palette,
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(rect),
    );
    p.shader = null;
    if (theme == ActivityRaceTheme.ducks) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, edge * 0.72),
        p..color = const Color(0xff3b7e39),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, size.height - edge * 0.72, size.width, edge * 0.72),
        p..color = const Color(0xff3b7e39),
      );
    }
    _paintLiveMotionOverlay(canvas, size, edge, p);
  }

  void _paintTrail(
    Canvas canvas,
    double x,
    double y,
    Color teamColor,
    int index,
    Paint p,
  ) {
    if (theme == ActivityRaceTheme.ducks) {
      for (var j = 0; j < 3; j++) {
        final wake = Path()
          ..moveTo(x - 3 - j * 14, y)
          ..quadraticBezierTo(
            x - 15 - j * 14,
            y - 7 - j * 2,
            x - 28 - j * 14,
            y + 2,
          );
        canvas.drawPath(
          wake,
          p
            ..color = Colors.white.withValues(alpha: 0.34 - j * 0.08)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      }
      p.style = PaintingStyle.fill;
      canvas.drawCircle(
        Offset(x - 10, y - 5),
        2.2,
        p..color = Colors.white.withValues(alpha: 0.55),
      );
      canvas.drawCircle(
        Offset(x - 16, y + 4),
        1.8,
        p..color = Colors.white.withValues(alpha: 0.45),
      );
    } else if (theme == ActivityRaceTheme.cars) {
      for (var j = 0; j < 2; j++) {
        canvas.drawLine(
          Offset(x - 4, y - 4 + j * 8),
          Offset(x - 38 - j * 12, y - 4 + j * 8),
          p
            ..color = teamColor.withValues(alpha: 0.50)
            ..strokeWidth = 2.4,
        );
      }
    } else {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x - 12, y), width: 32, height: 10),
        p..color = const Color(0x88ffae42),
      );
      canvas.drawCircle(
        Offset(x - 28 - (index % 3) * 5, y + (index.isEven ? -3 : 3)),
        2.1,
        p..color = const Color(0xfffff2a6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant ActivityCoursePainter oldDelegate) => true;
}
