import 'package:flutter/material.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';

/// A projector-safe view of the existing timetable, not a second scheduler.
class PresenterLessonCard extends StatelessWidget {
  const PresenterLessonCard({
    super.key,
    required this.now,
    required this.sequence,
    required this.scheduledClass,
    required this.nextClass,
    required this.previousLessonEnd,
    required this.selectedClass,
    required this.classes,
    required this.onSelectClass,
  });

  final DateTime now;
  final HomeTeachingSequence sequence;
  final Class? scheduledClass;
  final Class? nextClass;
  final DateTime? previousLessonEnd;
  final Class? selectedClass;
  final List<Class> classes;
  final ValueChanged<String> onSelectClass;

  static const _muted = Color(0xFFC6DFE8);
  static const _teal = Color(0xFF99F6E4);

  static String _time(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static int _minutes(Duration d) =>
      (d.inMilliseconds / Duration.millisecondsPerMinute).ceil();

  static double _fraction(DateTime start, DateTime end, DateTime at) {
    final total = end.difference(start).inMilliseconds;
    if (total <= 0) return 0;
    return (at.difference(start).inMilliseconds / total)
        .clamp(0.0, 1.0).toDouble();
  }

  String _title(HomeTeachingMoment moment, Class? matched) =>
      matched?.className ?? moment.title;

  String _meta(HomeTeachingMoment moment, Class? matched) => [
        if (matched != null && matched.subject.trim().isNotEmpty &&
            matched.subject.trim().toLowerCase() !=
                matched.className.trim().toLowerCase())
          matched.subject,
        if (moment.periodCount > 1) '${moment.periodCount} periods',
      ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final candidate = sequence.current;
    final current = candidate != null &&
            !now.isBefore(candidate.startAt) &&
            now.isBefore(candidate.endAt)
        ? candidate
        : null;
    final upcoming = sequence.next;
    final next = upcoming != null && upcoming.startAt.isAfter(now)
        ? upcoming
        : null;
    final nextToday = next != null && _sameDay(next.startAt, now);
    final previous = previousLessonEnd;
    final gapProgress = previous != null &&
            next != null &&
            nextToday &&
            _sameDay(previous, now) &&
            !previous.isAfter(now)
        ? _fraction(previous, next.startAt, now)
        : null;
    final between = current == null && gapProgress != null;
    final remaining = current != null
        ? _minutes(current.endAt.difference(now))
        : next != null && nextToday
            ? _minutes(next.startAt.difference(now))
            : null;
    final progress = current == null
        ? null
        : _fraction(current.startAt, current.endAt, now);
    final ringProgress = progress != null
        ? 1.0 - progress
        : gapProgress != null
            ? 1.0 - gapProgress
            : null;

    final Color accent;
    final String status;
    if (current != null) {
      final ending = current.endAt.difference(now) <= const Duration(minutes: 5);
      accent = ending ? const Color(0xFFFCD34D) : const Color(0xFF6EE7B7);
      status = ending ? 'FINISHING SOON' : 'TEACHING NOW';
    } else if (between) {
      accent = const Color(0xFFD8B4FE);
      status = 'BETWEEN LESSONS';
    } else {
      accent = const Color(0xFF93C5FD);
      status = nextToday ? 'NEXT LESSON AHEAD' : 'PRESENTER READY';
    }

    final selected = selectedClass;
    final title = current != null
        ? _title(current, scheduledClass)
        : selected?.className ?? 'Classroom ready';
    final meta = current != null
        ? _meta(current, scheduledClass)
        : selected?.subject ?? '';
    final localizations = MaterialLocalizations.of(context);
    final nextLabel = next == null
        ? 'UP NEXT'
        : 'UP NEXT · ${nextToday ? '' : '${localizations.formatShortDate(next.startAt)} · '}${_time(next.startAt)}';

    BoxDecoration inset({double opacity = 0.075}) => BoxDecoration(
          color: Colors.white.withValues(alpha: opacity),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        );

    return Container(
      key: const ValueKey('presenter-lesson-card'),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F2537), Color(0xFF164E63)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(color: Color(0x280F2537), blurRadius: 28, offset: Offset(0, 12)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(localizations.formatFullDate(now).toUpperCase(),
                        style: const TextStyle(fontSize: 11, letterSpacing: 0.7,
                            fontWeight: FontWeight.w800, color: _teal)),
                    const SizedBox(height: 5),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(_time(now), style: const TextStyle(
                          fontSize: 60, height: 1, fontWeight: FontWeight.w900,
                          letterSpacing: -2, color: Colors.white,
                          fontFeatures: [FontFeature.tabularFigures()])),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: accent.withValues(alpha: 0.4)),
                      ),
                      child: Text(status, style: TextStyle(
                          fontSize: 10, fontWeight: FontWeight.w800,
                          letterSpacing: 0.4, color: accent)),
                    ),
                  ],
                ),
              ),
              if (remaining != null) ...[
                const SizedBox(width: 10),
                Semantics(
                  label: '$remaining minutes until lesson ${current != null ? 'ends' : 'starts'}',
                  child: SizedBox(
                    width: 84, height: 84,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        DecoratedBox(decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.15), width: 5),
                        )),
                        if (ringProgress != null)
                          CircularProgressIndicator(value: ringProgress,
                              color: accent, strokeWidth: 5, strokeCap: StrokeCap.round),
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(9),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FittedBox(fit: BoxFit.scaleDown,
                                  child: Text('$remaining',
                                    key: const ValueKey('presenter-lesson-minutes'),
                                    style: const TextStyle(fontSize: 25, height: 1,
                                      color: Colors.white, fontWeight: FontWeight.w800))),
                                Text(current != null ? 'MIN LEFT' : 'MIN TO START',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: _muted, fontSize: 8,
                                    fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 15),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: inset(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10, runSpacing: 4,
                  children: [
                    Text(current != null ? 'CURRENT LESSON' : 'SELECTED CLASS',
                        style: const TextStyle(fontSize: 10, letterSpacing: 0.7,
                            color: _teal, fontWeight: FontWeight.w800)),
                    if (current != null)
                      Text('Ends ${_time(current.endAt)}', style: TextStyle(
                          fontSize: 11, color: accent, fontWeight: FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: 5),
                Text(title, style: const TextStyle(fontSize: 27, height: 1.1,
                    fontWeight: FontWeight.w900, color: Colors.white)),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(meta, style: const TextStyle(fontSize: 13, color: _muted)),
                ],
                if (current != null && progress != null) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      key: const ValueKey('presenter-lesson-progress'),
                      value: progress, minHeight: 6, color: accent,
                      backgroundColor: Colors.white.withValues(alpha: 0.15),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_time(current.startAt),
                          style: const TextStyle(fontSize: 10, color: _muted)),
                      Text(_time(current.endAt),
                          style: const TextStyle(fontSize: 10, color: _muted)),
                    ],
                  ),
                ] else ...[
                  const SizedBox(height: 5),
                  const Text('No scheduled lesson in progress.',
                      style: TextStyle(fontSize: 12, color: _muted)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 9),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: inset(opacity: 0.05),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(nextLabel, style: const TextStyle(fontSize: 10,
                    letterSpacing: 0.5, fontWeight: FontWeight.w800, color: _teal)),
                const SizedBox(height: 3),
                Text(next == null ? 'No upcoming lesson' : [
                  _title(next, nextClass),
                  if (_meta(next, nextClass).isNotEmpty) _meta(next, nextClass),
                ].join(' · '), style: const TextStyle(fontSize: 13,
                    fontWeight: FontWeight.w700, color: Colors.white)),
              ],
            ),
          ),
          if (current != null && selected != null &&
              scheduledClass?.classId != selected.classId) ...[
            const SizedBox(height: 8),
            Text('Tools selected: ${selected.className}',
                style: const TextStyle(color: _muted, fontSize: 11)),
          ],
          if (classes.length > 1) ...[
            const SizedBox(height: 11),
            Wrap(
              spacing: 7, runSpacing: 7,
              children: [
                for (final c in classes)
                  Semantics(
                    selected: c.classId == selected?.classId,
                    button: true,
                    child: Material(
                      color: c.classId == selected?.classId
                          ? Colors.white : Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: () => onSelectClass(c.classId),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 34, maxWidth: 165),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
                          ),
                          child: Text(c.className, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                                color: c.classId == selected?.classId
                                    ? const Color(0xFF0F2537) : Colors.white)),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
