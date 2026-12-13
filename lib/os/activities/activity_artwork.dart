import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:gradeflow/theme.dart' show appFontFamily;
import 'package:gradeflow/os/activities/activity_catalog.dart';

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
    final image = Image.asset(
      assetPathFor(activity),
      fit: fullBleed ? BoxFit.cover : BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => CustomPaint(
        painter: ActivityArtwork(activity),
      ),
    );
    if (fullBleed) return image;
    return ColoredBox(
      color: const Color(0xff101d32),
      child: Center(child: image),
    );
  }
}

/// Option C Prize Wheel: brushed-gold LED bezel, glowing chase bulbs,
/// radial labels with subtle shadow, glossy SPIN medallion, and deflecting pointer.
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
    final r = size.shortestSide * 0.45;
    final rect = Rect.fromCircle(center: c, radius: r);
    final p = Paint()..isAntiAlias = true;

    // Soft ambient shadow under the wheel.
    canvas.drawCircle(
      c.translate(0, 7),
      r + 12,
      Paint()
        ..color = const Color(0x4D040D19)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );

    // Outer dark housing behind the metallic bezel.
    canvas.drawCircle(c, r + 9, p..color = const Color(0xff132238));

    // Coloured slices with multi-stop radial gradients and crisp dividers.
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
              Color.lerp(baseColor, Colors.white, 0.18)!,
              baseColor,
              Color.lerp(baseColor, Colors.black, 0.26)!,
            ],
            stops: const [0.0, 0.62, 1.0],
          ).createShader(rect),
      );
      canvas.drawLine(
        c,
        c + Offset(math.cos(start) * r, math.sin(start) * r),
        Paint()
          ..color = const Color(0x88ffffff)
          ..strokeWidth = 1.6,
      );

      // Radial label with subtle shadow for high legibility on projectors.
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(start + sweep / 2);
      final fontSize = labels.length > 18
          ? 10.0
          : labels.length > 12
              ? 12.5
              : 15.0;
      final labelStyle = TextStyle(
        color: Colors.white,
        fontFamily: appFontFamily,
        fontWeight: FontWeight.w800,
        fontSize: fontSize,
        shadows: const [
          Shadow(color: Color(0x9906101d), blurRadius: 4, offset: Offset(0, 1)),
        ],
      );
      final text = TextPainter(
        text: TextSpan(text: labels[i], style: labelStyle),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: r * 0.62);
      text.paint(canvas, Offset(r * 0.27, -text.height / 2));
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

    // Subtle glass specular arc on upper-left quadrant.
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r - 8),
      math.pi * 1.06,
      math.pi * 0.58,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.30)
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
          4.8,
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
        ..strokeWidth = 2.0,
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

    // Sculpted crimson-and-gold top pointer flapper that physically tilts on divider ticks.
    double flapperTilt = 0.0;
    if (spinning && sweep > 0) {
      final normalized = ((-math.pi / 2 - angle) % sweep) / sweep;
      if (normalized < 0.28) {
        flapperTilt = -0.34 * (1.0 - normalized / 0.28);
      } else if (normalized > 0.88) {
        flapperTilt = -0.16 * ((normalized - 0.88) / 0.12);
      }
    }

    final anchor = Offset(c.dx, c.dy - r - 11);
    canvas.save();
    canvas.translate(anchor.dx, anchor.dy);
    canvas.rotate(flapperTilt);

    final pointer = Path()
      ..moveTo(-14, 0)
      ..lineTo(14, 0)
      ..quadraticBezierTo(12, 11, 0, 29)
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
        ).createShader(const Rect.fromLTWH(-14, 0, 28, 29)),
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
      // Keep the center 48% strictly clear for crisp winner readability.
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
        // Diamond sparkle
        final star = Path()
          ..moveTo(0, -4.5)
          ..lineTo(3.5, 0)
          ..lineTo(0, 4.5)
          ..lineTo(-3.5, 0)
          ..close();
        canvas.drawPath(star, p);
      } else {
        // Confetti ribbon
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

class ActivityDiceFacePainter extends CustomPainter {
  const ActivityDiceFacePainter(this.value);

  final int value;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..isAntiAlias = true;
    final face = Rect.fromLTWH(
      size.width * 0.12,
      size.height * 0.08,
      size.width * 0.76,
      size.height * 0.76,
    );
    final shadow = RRect.fromRectAndRadius(
      face.shift(Offset(0, size.height * 0.08)),
      const Radius.circular(20),
    );
    canvas.drawRRect(shadow, p..color = const Color(0xff8e222e));
    canvas.drawRRect(
      RRect.fromRectAndRadius(face, const Radius.circular(20)),
      p
        ..shader = const LinearGradient(
          colors: [Color(0xffff6371), Color(0xffcc2e3d), Color(0xff9b1f2b)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(face),
    );
    p.shader = null;
    canvas.drawRRect(
      RRect.fromRectAndRadius(face.deflate(1.5), const Radius.circular(19)),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.25)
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
        dot.translate(0, 1),
        face.width * 0.08,
        p..color = const Color(0x44000000),
      );
      canvas.drawCircle(
        dot,
        face.width * 0.075,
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
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.10, -0.55),
          radius: 1.15,
          colors: [
            Colors.white.withValues(alpha: 0.18),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.22),
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(rect),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx, c.dy + r * 0.88),
        width: r * 3.8,
        height: r * 0.28,
      ),
      p..color = const Color(0x33091422),
    );

    if (activity == ActivityKind.wheel) {
      canvas.drawCircle(c.translate(0, 2), r + 3, p..color = const Color(0xff16263f));
      for (var i = 0; i < 8; i++) {
        final color = activityPalette[i % activityPalette.length];
        final circle = Rect.fromCircle(center: c, radius: r);
        canvas.drawArc(
          circle,
          i * math.pi / 4,
          math.pi / 4,
          true,
          p
            ..shader = RadialGradient(
              colors: [
                Color.lerp(color, Colors.white, 0.3)!,
                color,
                Color.lerp(color, Colors.black, 0.22)!,
              ],
            ).createShader(circle),
        );
        p.shader = null;
      }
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
    } else if (activity == ActivityKind.teams || activity == ActivityKind.pairs) {
      final count = activity == ActivityKind.pairs ? 2 : 3;
      for (var i = 0; i < count; i++) {
        final x = c.dx + (i - (count - 1) / 2) * r * 1.08;
        final color = const [
          Color(0xff9de7d5),
          Color(0xffffe291),
          Color(0xffa4c7ff),
        ][i];
        final body = Rect.fromCenter(
          center: Offset(x, c.dy + r * 0.32),
          width: r * 0.91,
          height: r * 0.93,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(body, Radius.circular(r * 0.34)),
          p..color = color,
        );
        canvas.drawCircle(Offset(x, c.dy - r * 0.48), r * 0.37, p);
      }
    } else if (activity == ActivityKind.scores) {
      final cup = Rect.fromCenter(
        center: c.translate(0, -r * 0.19),
        width: r * 1.05,
        height: r * 0.95,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(cup, Radius.circular(r * 0.28)),
        p..color = const Color(0xffffdf84),
      );
      canvas.drawRect(
        Rect.fromCenter(
          center: c.translate(0, r * 0.42),
          width: r * 0.25,
          height: r * 0.45,
        ),
        p..color = const Color(0xffdba646),
      );
    } else if (activity == ActivityKind.order) {
      for (var i = 0; i < 3; i++) {
        final y = c.dy + (i - 1) * r * 0.52;
        canvas.drawCircle(
          Offset(c.dx - r * 0.8, y),
          r * 0.17,
          p..color = const Color(0xffffdf84),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(c.dx - r * 0.47, y - r * 0.12, r * (1.5 - i * 0.22), r * 0.24),
            const Radius.circular(4),
          ),
          p..color = const Color(0xffd9e7fb),
        );
      }
    } else if (activity == ActivityKind.mystery) {
      final box = Rect.fromCenter(
        center: c.translate(0, r * 0.12),
        width: r * 1.6,
        height: r * 1.26,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(6)),
        p..color = const Color(0xffd996cc),
      );
      canvas.drawRect(
        Rect.fromCenter(center: box.center, width: r * 0.29, height: box.height),
        p..color = const Color(0xffffdf84),
      );
    } else if (activity == ActivityKind.quiz) {
      for (var i = 0; i < 4; i++) {
        final x = c.dx + (i % 2 == 0 ? -1 : 1) * r * 0.62;
        final y = c.dy + (i < 2 ? -1 : 1) * r * 0.47;
        final card = Rect.fromCenter(
          center: Offset(x, y),
          width: r * 1.12,
          height: r * 0.78,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(card, const Radius.circular(4)),
          p..color = activityPalette[i],
        );
      }
    } else if (activity == ActivityKind.draw) {
      for (var i = 0; i < 3; i++) {
        canvas.save();
        canvas.translate(c.dx + (i - 1) * r * 0.53, c.dy);
        canvas.rotate((i - 1) * 0.18);
        final ticket = Rect.fromCenter(
          center: Offset.zero,
          width: r * 0.98,
          height: r * 1.42,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(ticket, const Radius.circular(5)),
          p
            ..color = const [
              Color(0xffd5b8ff),
              Color(0xffffdf84),
              Color(0xff9de7d5),
            ][i],
        );
        canvas.restore();
      }
    } else {
      canvas.save();
      canvas.translate(c.dx - r * 1.13, c.dy - r * 0.8);
      canvas.rotate(-0.13);
      ActivityDiceFacePainter(5).paint(canvas, Size(r * 1.62, r * 1.62));
      canvas.restore();
      canvas.drawCircle(
        c.translate(r * 0.65, -2),
        r * 0.63,
        p..color = const Color(0xffffdf84),
      );
    }
  }

  @override
  bool shouldRepaint(covariant ActivityArtwork oldDelegate) =>
      oldDelegate.activity != activity;
}

/// Option A Scenic Racecourse: multi-layer parallax riverbanks, floodlit
/// Grand Prix asphalt, or cosmic Space Sprint nebula with animated trails
/// and frosted student name pills.
class ActivityCoursePainter extends CustomPainter {
  const ActivityCoursePainter(
    this.theme,
    this.labels,
    this.positions,
    this.progress,
    this.leader,
    this.running,
  );

  final ActivityRaceTheme theme;
  final List<String> labels;
  final List<double> positions;
  final double progress;
  final int leader;
  final bool running;

  @override
  void paint(Canvas canvas, Size size) {
    if (labels.isEmpty || size.width < 100 || size.height < 40) return;
    final p = Paint()..isAntiAlias = true;
    final rect = Offset.zero & size;
    final edge = math.min(28.0, math.max(16.0, size.height * 0.08));

    _paintScenicBackdrop(canvas, size, rect, edge, p);

    final row = (size.height - edge * 2) / labels.length;
    final spriteHeight = math.min(72.0, row * 0.92);
    final spriteWidth = spriteHeight * 64 / 44;
    final tagWidth = math.min(156.0, math.max(70.0, size.width * 0.12));
    final start = tagWidth + 14;
    final finish = size.width - 36;
    final travel = math.max(0.0, finish - start - spriteWidth);

    // Distance markers (subtle dashed guides across course).
    for (final fraction in const [0.25, 0.5, 0.75]) {
      final x = start + travel * fraction;
      for (double y = edge + 4; y < size.height - edge - 4; y += 18) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, math.min(y + 7, size.height - edge - 4)),
          p
            ..color = Colors.white.withValues(alpha: 0.16)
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
      for (final postY in [edge - 4, size.height - edge - 4]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(finish - 4, postY, 10, 10),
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

      final bob = running && progress > 0 ? math.sin(progress * 60 + i) * 1.4 : 0.0;
      canvas.save();
      canvas.translate(x, y - spriteHeight / 2 + bob);
      if (isLeader) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(spriteWidth * 0.5, spriteHeight * 0.5),
            width: spriteWidth + 10,
            height: spriteHeight + 6,
          ),
          p
            ..color = const Color(0x55ffe073)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
        p.maskFilter = null;
      }
      ActivityRacerPainter(theme, color).paint(
        canvas,
        Size(spriteWidth, spriteHeight),
      );
      canvas.restore();

      // Frosted name pill with gold highlight for the current leader.
      final font = math.min(18.0, math.max(9.5, row * 0.45));
      final prefix = isLeader ? '★ ' : '';
      final text = TextPainter(
        text: TextSpan(
          text: '$prefix${labels[i]}',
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
      )..layout(maxWidth: tagWidth - 14);

      final pillW = math.min(tagWidth, text.width + 16);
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
      text.paint(canvas, Offset(tag.left + 8, y - text.height / 2));
      text.dispose();
    }
  }

  void _paintScenicBackdrop(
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

    final random = math.Random(28);
    if (theme == ActivityRaceTheme.ducks) {
      // Sunlit caustic water ribbons & ripples.
      for (var i = 0; i < 42; i++) {
        final rawX = random.nextDouble() * size.width;
        final x = (rawX - progress * size.width * 0.22) % size.width;
        final y = edge + 6 + random.nextDouble() * (size.height - 2 * edge - 12);
        final w = 24.0 + random.nextDouble() * 48.0;
        p.color = Colors.white.withValues(alpha: 0.08 + random.nextDouble() * 0.11);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: w, height: 2.6),
          p,
        );
      }

      // Mossy green riverbanks top & bottom with pebbles and lily pads.
      for (final isTop in [true, false]) {
        final bankRect = isTop
            ? Rect.fromLTWH(0, 0, size.width, edge)
            : Rect.fromLTWH(0, size.height - edge, size.width, edge);
        canvas.drawRect(
          bankRect,
          p
            ..shader = LinearGradient(
              colors: isTop
                  ? const [Color(0xff326c3b), Color(0xff4a8f49)]
                  : const [Color(0xff4a8f49), Color(0xff2a5d32)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ).createShader(bankRect),
        );
        p.shader = null;

        // Shoreline timber trim
        final shoreY = isTop ? edge : size.height - edge;
        canvas.drawLine(
          Offset(0, shoreY),
          Offset(size.width, shoreY),
          Paint()
            ..color = const Color(0xff795736)
            ..strokeWidth = 2.6,
        );
      }

      // Lily pads & blossoms tucked near top & bottom shorelines.
      for (var i = 0; i < 10; i++) {
        final lx = (size.width * (0.08 + i * 0.09) - progress * 45) % size.width;
        final ly = i.isEven ? edge + 10.0 : size.height - edge - 10.0;
        canvas.drawCircle(
          Offset(lx, ly),
          8.5,
          p..color = const Color(0xff4fa858).withValues(alpha: 0.85),
        );
        if (i % 3 == 0) {
          canvas.drawCircle(
            Offset(lx + 1, ly - 1),
            3.0,
            p..color = const Color(0xffffe6ec),
          );
        }
      }
    } else if (theme == ActivityRaceTheme.cars) {
      // Floodlit stadium overhead cones.
      for (final fx in [0.22, 0.52, 0.82]) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(size.width * fx, size.height * 0.5),
            width: size.width * 0.28,
            height: size.height * 0.72,
          ),
          p..color = Colors.white.withValues(alpha: 0.045),
        );
      }
      // Subtle scrolling asphalt speed flecks.
      for (var i = 0; i < 60; i++) {
        final x = (random.nextDouble() * size.width - progress * size.width * 0.28) %
            size.width;
        final y = edge + random.nextDouble() * (size.height - 2 * edge);
        canvas.drawLine(
          Offset(x, y),
          Offset(x + 14, y),
          p
            ..color = Colors.white.withValues(alpha: 0.07)
            ..strokeWidth = 1.2,
        );
      }
      // Emerald trackside verge + red-and-white racing curbs.
      final vergeH = edge * 0.52;
      final curbH = edge * 0.48;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, vergeH),
        p..color = const Color(0xff1e4d3a),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, size.height - vergeH, size.width, vergeH),
        p..color = const Color(0xff1e4d3a),
      );
      const segW = 26.0;
      for (double x = 0; x < size.width; x += segW) {
        final red = ((x / segW).floor()).isEven;
        p.color = red ? const Color(0xffd23c4a) : const Color(0xffeef3f8);
        canvas.drawRect(Rect.fromLTWH(x, vergeH, segW, curbH), p);
        canvas.drawRect(
          Rect.fromLTWH(x, size.height - edge, segW, curbH),
          p,
        );
      }
    } else {
      // Deep cosmic nebula glows & 3-layer parallax starfield.
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(size.width * 0.30, edge * 1.4),
          width: size.width * 0.45,
          height: size.height * 0.35,
        ),
        p..color = const Color(0xff38b2ac).withValues(alpha: 0.14),
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(size.width * 0.72, size.height - edge * 1.2),
          width: size.width * 0.50,
          height: size.height * 0.36,
        ),
        p..color = const Color(0xff805ad5).withValues(alpha: 0.16),
      );
      // Distant ringed planet near top-right corner
      final planetCenter = Offset(size.width * 0.85, edge * 1.15);
      canvas.drawCircle(
        planetCenter,
        edge * 0.62,
        p..color = const Color(0xff4da6c8).withValues(alpha: 0.38),
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: planetCenter,
          width: edge * 1.9,
          height: edge * 0.42,
        ),
        Paint()
          ..color = const Color(0xffffe291).withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      // Parallax stars
      for (var i = 0; i < 110; i++) {
        final speed = i % 3 == 0 ? 0.24 : 0.10;
        final x = (random.nextDouble() * size.width - progress * size.width * speed) %
            size.width;
        final y = 6 + random.nextDouble() * (size.height - 12);
        p.color = Colors.white.withValues(alpha: 0.22 + random.nextDouble() * 0.55);
        canvas.drawCircle(Offset(x, y), i % 5 == 0 ? 1.7 : 0.9, p);
      }
    }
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
          ..moveTo(x - 3 - j * 13, y)
          ..quadraticBezierTo(x - 14 - j * 13, y - 6 - j * 2, x - 26 - j * 13, y + 2);
        canvas.drawPath(
          wake,
          p
            ..color = Colors.white.withValues(alpha: 0.26 - j * 0.06)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
      }
      p.style = PaintingStyle.fill;
      canvas.drawCircle(
        Offset(x - 8, y - 4),
        2.0,
        p..color = Colors.white.withValues(alpha: 0.45),
      );
    } else if (theme == ActivityRaceTheme.cars) {
      for (var j = 0; j < 2; j++) {
        canvas.drawLine(
          Offset(x - 4, y - 3 + j * 6),
          Offset(x - 30 - j * 10, y - 3 + j * 6),
          p
            ..color = teamColor.withValues(alpha: 0.40)
            ..strokeWidth = 2.0,
        );
      }
    } else {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x - 10, y), width: 28, height: 8),
        p..color = const Color(0x66ffae42),
      );
      canvas.drawCircle(
        Offset(x - 26 - (index % 3) * 4, y + (index.isEven ? -3 : 3)),
        1.8,
        p..color = const Color(0xfffff2a6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant ActivityCoursePainter oldDelegate) => true;
}
