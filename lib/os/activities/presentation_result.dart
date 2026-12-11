import 'package:flutter/material.dart';
import 'package:gradeflow/os/activities/activity_artwork.dart';

/// Common accessible winner/reveal display for activities. Longer lesson
/// prompts retain their full text; optional decorative motion honours OS settings.
class PresentationResult extends StatelessWidget {
  const PresentationResult({super.key, required this.name, this.narrow = false, this.compact = false});
  final String name;
  final bool narrow, compact;
  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final baseSize = compact ? 30.0 : narrow ? 34.0 : 52.0;
    final fontSize = name.length > 48 ? (compact ? 19.0 : 25.0) :
      name.length > 25 ? baseSize * .75 : baseSize;
    return Semantics(container: true, label: 'Selected: $name', liveRegion: true,
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xff184963), Color(0xff174b56), Color(0xff173450)]),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xffffd86b), width: 1.5),
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(21),
          child: Stack(children: [
            if (!reduceMotion) Positioned.fill(child: IgnorePointer(child: TweenAnimationBuilder<double>(
              key: ValueKey('celebrate-$name'),
              tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 850),
              builder: (_, value, __) => CustomPaint(painter: ActivityCelebrationPainter(value)),
            ))),
            Padding(padding: EdgeInsets.all(compact ? 10 : 22), child: Center(child:
              Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.emoji_events_rounded, color: Color(0xffffd86b), size: 30),
                const Text('SELECTED', style: TextStyle(color: Color(0xffffe291),
                  fontWeight: FontWeight.w800, letterSpacing: 2)),
                Text(name, textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: fontSize, fontWeight: FontWeight.w900)),
              ]))),
          ]),
        ),
      ),
    );
  }
}
