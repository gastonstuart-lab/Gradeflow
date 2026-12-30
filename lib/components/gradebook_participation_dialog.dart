import 'package:flutter/material.dart';

import '../models/grading_period.dart';
import '../repositories/grading_period_repository.dart';
import '../services/participation_period_codec.dart';
import '../services/participation_period_transaction.dart';

class GradebookParticipationDialog extends StatefulWidget {
  const GradebookParticipationDialog({
    super.key,
    required this.repository,
    required this.classId,
  });

  final GradingPeriodRepository repository;
  final String classId;

  @override
  State<GradebookParticipationDialog> createState() =>
      _GradebookParticipationDialogState();
}

class _GradebookParticipationDialogState
    extends State<GradebookParticipationDialog> {
  late final _saved = _load();

  Future<(GradingPeriod, ParticipationPeriodSnapshot)?> _load() async {
    final book = await widget.repository.load(widget.classId);
    if (book == null) return null;
    if (book.ownerId != widget.repository.ownerId ||
        book.classId != widget.classId) {
      throw StateError('Wrong participation gradebook.');
    }
    final period = book.active;
    final dataset = period.dataset;
    final history = dataset.participationJson;
    if (history == null) return null;
    final snapshot = ParticipationPeriodCodec.decode(
      history,
      categories: dataset.categories,
      assessments: dataset.assessments,
      scores: dataset.scores,
      revision: book.revision,
      sealed: period.isSealed,
    );
    if (snapshot.ownerId != book.ownerId ||
        snapshot.classId != book.classId ||
        snapshot.periodId != period.periodId) {
      throw StateError('Wrong saved participation scope.');
    }
    return (period, snapshot);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _saved,
      builder: (context, result) => AlertDialog(
        title: const Text('Saved participation marks'),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: switch (result.connectionState) {
            ConnectionState.done when result.hasError =>
              const Text('Could not load saved marks. Close and try again.'),
            ConnectionState.done when result.data == null =>
              const Text('No saved lessons in the active grading period.'),
            ConnectionState.done => _marks(context, result.data!),
            _ => const LinearProgressIndicator(),
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close saved marks'),
          ),
        ],
      ),
    );
  }

  Widget _marks(BuildContext context,
      (GradingPeriod, ParticipationPeriodSnapshot) saved) {
    final (period, snapshot) = saved;
    final lessons = [...snapshot.bindings]..sort((a, b) {
        final byTime = a.scope.startsAt.compareTo(b.scope.startsAt);
        return byTime != 0
            ? byTime
            : a.scope.occurrenceId.compareTo(b.scope.occurrenceId);
      });
    final localizations = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(period.label, style: Theme.of(context).textTheme.titleMedium),
        const Text('Record or undo changes from the classroom seat. '
            'Saved classroom participation lessons feed directly into the active period Participation category.'),
        for (final (index, lesson) in lessons.indexed) ...[
          const Divider(),
          Text('Lesson ${index + 1} · '
              '${localizations.formatShortDate(lesson.scope.startsAt.toLocal())} '
              '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(lesson.scope.startsAt.toLocal()))}'),
          for (final student in period.dataset.students)
            if (lesson.lastScores[student.studentId] case final int score)
              Semantics(
                container: true,
                excludeSemantics: true,
                identifier:
                    'saved-participation-mark-${index + 1}-${student.studentId}',
                label: '${student.englishFullName}: $score / 100',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(student.englishFullName),
                  trailing: Text('$score / 100'),
                ),
              ),
        ],
      ],
    );
  }
}
