import 'package:flutter/material.dart';
import 'package:gradeflow/os/activities/activity_session.dart';
import 'package:gradeflow/os/activities/team_badge.dart';

/// Spectator-first broadcast championship scoreboard, distinct from teacher
/// scoring controls. Equal scores share ranks, including when all are on zero.
class CompetitionLeaderboard extends StatelessWidget {
  const CompetitionLeaderboard({super.key, required this.session});

  final ActivitySession session;

  @override
  Widget build(BuildContext context) {
    final ranked = session.rankedTeams;
    final maxScore = ranked.isEmpty ? 0 : session.scores[ranked.first];
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Container(
      key: const ValueKey('competition-leaderboard'),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xee163052),
            Color(0xee0d182b),
            Color(0xee152c44),
          ],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0x665ec7e6), width: 1.4),
        boxShadow: const [
          BoxShadow(
            color: Color(0x44030b16),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0x225ec7e6),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0x555ec7e6)),
              ),
              child: const Text(
                'CLASSROOM LIVE  /  COMPETITION',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xff9cdbeb),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.0,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Classroom Championship',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 34,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            maxScore == 0
                ? 'Ready for the first points'
                : 'Live rankings · ${ranked.length} teams',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xffc1d2e6), fontSize: 16),
          ),
          const SizedBox(height: 22),
          LayoutBuilder(
            builder: (context, box) {
              // Avoid an awkward orphan card when 4 teams are active.
              final columns = box.maxWidth >= 850
                  ? (ranked.length == 4 ? 2 : 3)
                  : box.maxWidth >= 520
                      ? 2
                      : 1;
              final width = (box.maxWidth - (columns - 1) * 14) / columns;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (final index in ranked)
                    SizedBox(
                      width: width,
                      child: _standing(index, maxScore, reduceMotion),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _standing(int index, int maxScore, bool reduceMotion) {
    final identity = session.teamIdentity(index);
    final score = session.scores[index];
    final rank = session.teamRank(index);
    final leading = rank == 1 && score > 0;
    final edge = leading ? const Color(0xffffd77c) : identity.color;
    final fraction = maxScore == 0 ? 0.0 : (score / maxScore).clamp(0.0, 1.0);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(const Color(0xff1b2b43), identity.color, 0.38)!,
            const Color(0xff101d30),
          ],
        ),
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: edge, width: leading ? 2.2 : 1.2),
        boxShadow: leading
            ? const [
                BoxShadow(
                  color: Color(0x33ffd77c),
                  blurRadius: 16,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              TeamBadge(identity: identity, size: 74, leading: leading),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '#$rank · ${identity.name}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (leading)
                      const Text(
                        'LEADING',
                        style: TextStyle(
                          color: Color(0xffffd77c),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.4,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Semantics(
            container: true,
            label: '${identity.name} score: $score',
            excludeSemantics: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '$score',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 48,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'PTS',
                  style: TextStyle(
                    color: Color(0xffadc4dd),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: fraction),
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
            builder: (_, val, __) => ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: val,
                minHeight: 7,
                backgroundColor: const Color(0xff34445a),
                color: edge,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
