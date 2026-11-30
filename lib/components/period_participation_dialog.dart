import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../models/student.dart';
import '../services/lesson_participation_ledger.dart';
import '../services/participation_period_transaction.dart';
import 'participation_teacher_panel.dart';

/// Private lesson controls for the isolated grading-period preview.
class PeriodParticipationDialog extends StatefulWidget {
  const PeriodParticipationDialog({
    super.key,
    required this.transaction,
    required this.students,
    this.initialStudentId,
  });

  final ParticipationPeriodTransaction transaction;
  final List<Student> students;
  final String? initialStudentId;

  @override
  State<PeriodParticipationDialog> createState() =>
      _PeriodParticipationDialogState();
}

class _PeriodParticipationDialogState extends State<PeriodParticipationDialog> {
  late final Future<ParticipationPeriodSnapshot> _initial;
  ParticipationPeriodSnapshot? _confirmed;
  ValueNotifier<LessonParticipationLedger>? _ledger;
  String? _studentId;
  bool _saving = false;
  bool _unconfirmed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initial = widget.transaction.store.load();
  }

  @override
  void dispose() {
    _ledger?.dispose();
    super.dispose();
  }

  void _select(LessonParticipationLedger ledger) {
    final selected = _ledger;
    if (selected == null) {
      _ledger = ValueNotifier(ledger);
    } else {
      selected.value = ledger;
    }
    final preferred = _studentId ?? widget.initialStudentId;
    if (preferred != null &&
        ledger.studentIds.contains(preferred) &&
        widget.students.any((student) => student.studentId == preferred)) {
      _studentId = preferred;
      return;
    }
    _studentId = widget.students
        .where((student) => ledger.studentIds.contains(student.studentId))
        .firstOrNull
        ?.studentId;
  }

  Future<void> _record(
    ParticipationPeriodSnapshot before,
    LessonScope scope,
    Iterable<String> roster, {
    ParticipationEvent? event,
  }) async {
    if (_saving) throw StateError('A participation save is already pending');
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.transaction.record(
        scope: scope,
        roster: roster,
        newAssessmentId: 'participation:${scope.occurrenceId}',
        at: event?.at ?? scope.startsAt,
        expectedRevision: before.revision,
        event: event,
      );
      if (!mounted) return;
      final ledger = saved.lessons.singleWhere((row) => row.scope == scope);
      setState(() {
        _confirmed = saved;
        _unconfirmed = false;
        if (_ledger?.value.scope == scope) {
          _ledger!.value = ledger;
        } else {
          _select(ledger);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _unconfirmed = true);
      rethrow;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _start(ParticipationPeriodSnapshot before) async {
    if (_saving || _unconfirmed) return;
    final scope = (
      ownerId: before.ownerId,
      classId: before.classId,
      periodId: before.periodId,
      occurrenceId: const Uuid().v4(),
      startsAt: DateTime.now().toUtc(),
    );
    try {
      await _record(before, scope, widget.students.map((s) => s.studentId));
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Lesson save unconfirmed. Close and reopen to check saved lessons.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Dialog(
        child: SizedBox(
          width: 560,
          height: MediaQuery.sizeOf(context).height * .8,
          child: FutureBuilder<ParticipationPeriodSnapshot>(
            future: _initial,
            builder: (context, result) {
              final snapshot = _confirmed ?? result.data;
              final selected = _ledger?.value;
              final lessons = [...?snapshot?.lessons]..sort((a, b) {
                  final time = a.scope.startsAt.compareTo(b.scope.startsAt);
                  return time != 0
                      ? time
                      : a.scope.occurrenceId.compareTo(b.scope.occurrenceId);
                });
              final students = selected == null
                  ? <Student>[]
                  : widget.students
                      .where((s) => selected.studentIds.contains(s.studentId))
                      .toList();
              final student =
                  students.where((s) => s.studentId == _studentId).firstOrNull;
              final binding = selected == null
                  ? null
                  : snapshot?.bindings
                      .where((binding) => binding.scope == selected.scope)
                      .firstOrNull;
              final score = binding == null || student == null
                  ? null
                  : snapshot?.scores
                      .where((score) =>
                          score.gradeItemId == binding.assessmentId &&
                          score.studentId == student.studentId)
                      .firstOrNull
                      ?.score;
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      const Expanded(child: Text('Private participation')),
                      IconButton(
                        tooltip: 'Close participation',
                        onPressed:
                            _saving ? null : () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ]),
                    if (snapshot == null)
                      Text(result.hasError
                          ? 'Could not open the participation gradebook.'
                          : 'Loading saved lessons…'),
                    if (snapshot != null) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton(
                          onPressed: _saving ||
                                  _unconfirmed ||
                                  snapshot.sealed ||
                                  widget.students.isEmpty ||
                                  _error != null
                              ? null
                              : () => _start(snapshot),
                          child: const Text('Start lesson'),
                        ),
                      ),
                      if (lessons.isNotEmpty)
                        Semantics(
                          container: true,
                          identifier: 'participation-lesson-selector',
                          label: 'Saved participation lessons',
                          child: DropdownButton<LessonScope>(
                            key: const ValueKey('saved-participation-lessons'),
                            isExpanded: true,
                            value: selected?.scope,
                            hint: const Text('Reopen lesson'),
                            items: [
                              for (final (index, lesson) in lessons.indexed)
                                DropdownMenuItem(
                                  value: lesson.scope,
                                  child: Text(
                                    'Lesson ${index + 1} · ${_lessonTime(context, lesson.scope.startsAt)}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: _saving || _unconfirmed
                                ? null
                                : (scope) {
                                    if (scope == null) return;
                                    setState(() => _select(snapshot.lessons
                                        .singleWhere(
                                            (row) => row.scope == scope)));
                                  },
                          ),
                        ),
                      if (_error != null) Text(_error!),
                      if (student != null) ...[
                        if (score != null)
                          Semantics(
                            container: true,
                            liveRegion: true,
                            child: Text(
                                'Saved gradebook mark: ${score.toStringAsFixed(0)} / 100'),
                          ),
                        DropdownButton<String>(
                          isExpanded: true,
                          value: student.studentId,
                          items: [
                            for (final s in students)
                              DropdownMenuItem(
                                value: s.studentId,
                                child: Text(s.englishFullName,
                                    overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: _saving || _unconfirmed
                              ? null
                              : (id) => setState(() => _studentId = id),
                        ),
                        if (snapshot.sealed)
                          const Text('This grading period is read only.')
                        else
                          Expanded(
                            child: ParticipationTeacherPanel(
                              key: ValueKey(
                                  (selected!.scope, student.studentId)),
                              teacherPrivate: true,
                              ledger: _ledger!,
                              studentId: student.studentId,
                              studentLabel: student.englishFullName,
                              policy: BehaviourPolicy(),
                              newOperationId: () => const Uuid().v4(),
                              clock: () => DateTime.now().toUtc(),
                              onSubmit: (event) => _record(
                                _confirmed ?? snapshot,
                                selected.scope,
                                selected.studentIds,
                                event: event,
                              ),
                            ),
                          ),
                      ],
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

String _lessonTime(BuildContext context, DateTime value) {
  final local = value.toLocal();
  final labels = MaterialLocalizations.of(context);
  return '${labels.formatShortDate(local)} · ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}
