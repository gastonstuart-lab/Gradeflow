import 'package:flutter/material.dart';
import 'package:gradeflow/os/activities/activity_artwork.dart';

/// Option C spotlight reveal card with frosted glass border, warm gold rim,
/// responsive ultra-legible winner name, and outer-margin celebration confetti.
class PresentationResult extends StatelessWidget {
  const PresentationResult({
    super.key,
    required this.name,
    this.narrow = false,
    this.compact = false,
  });

  final String name;
  final bool narrow;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final baseSize = compact ? 30.0 : narrow ? 34.0 : 50.0;
    final fontSize = name.length > 48
        ? (compact ? 19.0 : 25.0)
        : name.length > 25
            ? baseSize * 0.75
            : baseSize;

    return Semantics(
      container: true,
      label: 'Selected: $name',
      liveRegion: true,
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xee1a3b5c),
              Color(0xee12263f),
              Color(0xee16334a),
            ],
          ),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xffffd86b), width: 1.6),
          boxShadow: const [
            BoxShadow(
              color: Color(0x55040d19),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22.5),
          child: Stack(
            children: [
              // Subtle overhead studio spotlight glow.
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, -0.65),
                        radius: 1.05,
                        colors: [
                          const Color(0x33ffe291),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (!reduceMotion)
                Positioned.fill(
                  child: IgnorePointer(
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey('celebrate-$name'),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 850),
                      builder: (_, value, __) => CustomPaint(
                        painter: ActivityCelebrationPainter(value),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.all(compact ? 12 : 24),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: compact ? 44 : 56,
                        height: compact ? 44 : 56,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0x28ffd86b),
                          border: Border.all(
                            color: const Color(0x88ffd86b),
                            width: 1.2,
                          ),
                        ),
                        child: Icon(
                          Icons.emoji_events_rounded,
                          color: const Color(0xffffd86b),
                          size: compact ? 24 : 30,
                        ),
                      ),
                      SizedBox(height: compact ? 6 : 10),
                      const Text(
                        'SELECTED',
                        style: TextStyle(
                          color: Color(0xffffe291),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2.2,
                        ),
                      ),
                      SizedBox(height: compact ? 4 : 6),
                      Text(
                        name,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: fontSize,
                          fontWeight: FontWeight.w900,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
