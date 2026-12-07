import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../models/student.dart';
import '../services/behaviour_policy_preferences.dart';
import '../services/classroom_lesson_context.dart';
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
    this.scheduledLesson,
    this.periodLabel,
    this.pendingRolloverCycleLabel,
    this.pendingRolloverIsAmbiguous = false,
    this.onOpenGradebook,
  });

  final ParticipationPeriodRecorder transaction;
  final List<Student> students;
  final String? initialStudentId;
  final ScheduledLessonBinding? scheduledLesson;
  final String? periodLabel;
  final String? pendingRolloverCycleLabel;
  final bool pendingRolloverIsAmbiguous;
  final VoidCallback? onOpenGradebook;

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
  BehaviourPolicyConfig _policyConfig = BehaviourPolicyConfig.defaults();
  String? _policyLoadedOwnerId;

  bool get _rolloverBlocked =>
      widget.pendingRolloverCycleLabel != null &&
      widget.pendingRolloverCycleLabel!.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _initial = _loadInitialSnapshot();
  }

  Future<ParticipationPeriodSnapshot> _loadInitialSnapshot() async {
    var snap = await widget.transaction.store.load();
    if (_policyLoadedOwnerId != snap.ownerId) {
      _policyLoadedOwnerId = snap.ownerId;
      BehaviourPolicyPreferences(ownerId: snap.ownerId).load().then(
        (loaded) {
          if (mounted) {
            setState(() => _policyConfig = loaded);
          }
        },
        onError: (_) {},
      );
    }
    if (!mounted) return snap;

    final scheduled = widget.scheduledLesson;
    if (scheduled != null) {
      final matching = snap.lessons
          .where((l) => l.scope.occurrenceId == scheduled.occurrenceId)
          .firstOrNull;
      if (matching != null) {
        _select(matching);
        return snap;
      }
      if (!snap.sealed && !_rolloverBlocked && widget.students.isNotEmpty) {
        final scope = (
          ownerId: snap.ownerId,
          classId: snap.classId,
          periodId: snap.periodId,
          occurrenceId: scheduled.occurrenceId,
          startsAt: scheduled.startsAtUtc,
        );
        try {
          snap = await widget.transaction.record(
            scope: scope,
            roster: widget.students.map((s) => s.studentId),
            newAssessmentId: 'participation:${scope.occurrenceId}',
            at: scope.startsAt,
            expectedRevision: snap.revision,
          );
          _confirmed = snap;
          final ledger = snap.lessons.singleWhere((row) => row.scope == scope);
          _select(ledger);
        } catch (_) {
          _error =
              'Could not auto-start scheduled lesson. Tap Start lesson to retry.';
        }
        return snap;
      }
    }

    if (snap.lessons.isNotEmpty) {
      final ordered = [...snap.lessons]..sort((a, b) {
          final time = a.scope.startsAt.compareTo(b.scope.startsAt);
          return time != 0
              ? time
              : a.scope.occurrenceId.compareTo(b.scope.occurrenceId);
        });
      _select(ordered.last);
    }
    return snap;
  }

  Future<void> _customizePolicy(String ownerId) async {
    final labelCtrls = <BehaviourReason, TextEditingController>{
      for (final reason in BehaviourReason.values)
        reason: TextEditingController(text: _policyConfig.labelFor(reason)),
    };
    final pointCtrls = <BehaviourReason, TextEditingController>{
      for (final reason in BehaviourReason.values)
        reason: TextEditingController(
          text: '${_policyConfig.policy.points[reason] ?? 10}',
        ),
    };
    String? validationError;

    final nextConfig = await showDialog<BehaviourPolicyConfig>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: const Text('Customize behaviour buttons'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Changes apply only to new deductions. Existing lesson history keeps its original points.',
                  ),
                  const SizedBox(height: 12),
                  for (final reason in BehaviourReason.values) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              key: ValueKey('policy-label-${reason.name}'),
                              controller: labelCtrls[reason],
                              decoration: InputDecoration(
                                labelText: reason.label,
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 88,
                            child: TextField(
                              key: ValueKey('policy-points-${reason.name}'),
                              controller: pointCtrls[reason],
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Pts',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (validationError != null)
                    Text(
                      validationError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final reset =
                    await BehaviourPolicyPreferences(ownerId: ownerId).reset();
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop(reset);
                }
              },
              child: const Text('Reset defaults'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('policy-save-btn'),
              onPressed: () {
                final overrides = <BehaviourReason, int>{};
                final customLabels = <BehaviourReason, String>{};
                for (final reason in BehaviourReason.values) {
                  final pts = int.tryParse(pointCtrls[reason]!.text.trim());
                  if (pts == null || pts < 1 || pts > 100) {
                    setModalState(
                      () => validationError =
                          'Points for ${reason.label} must be between 1 and 100.',
                    );
                    return;
                  }
                  overrides[reason] = pts;
                  final label = labelCtrls[reason]!.text.trim();
                  if (label.isNotEmpty && label != reason.label) {
                    customLabels[reason] = label;
                  }
                }
                Navigator.of(dialogContext).pop(
                  BehaviourPolicyConfig(
                    policy: BehaviourPolicy(overrides: overrides),
                    customLabels: customLabels,
                  ),
                );
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    for (final c in labelCtrls.values) {
      c.dispose();
    }
    for (final c in pointCtrls.values) {
      c.dispose();
    }

    if (nextConfig == null || !mounted) return;
    await BehaviourPolicyPreferences(ownerId: ownerId).save(nextConfig);
    if (mounted) {
      setState(() => _policyConfig = nextConfig);
    }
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
    if (_saving || _unconfirmed || _rolloverBlocked) return;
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
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Private participation',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            if (widget.periodLabel != null ||
                                widget.scheduledLesson != null)
                              Text(
                                [
                                  if (widget.periodLabel != null &&
                                      widget.periodLabel!.trim().isNotEmpty)
                                    widget.periodLabel!.trim(),
                                  if (widget.scheduledLesson != null)
                                    'Scheduled ${widget.scheduledLesson!.timeLabel}',
                                ].join(' · '),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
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
                      if (_rolloverBlocked)
                        Container(
                          key: const ValueKey('participation-rollover-guard'),
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .tertiaryContainer
                                .withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.pendingRolloverIsAmbiguous
                                    ? 'Review active period before recording new lessons'
                                    : 'Confirm rollover before recording new lessons',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                widget.pendingRolloverIsAmbiguous
                                    ? '${widget.periodLabel ?? 'The active period'} cannot be safely matched to ${widget.pendingRolloverCycleLabel}. Review or archive it in Gradebook so previous marks stay separate.'
                                    : '${widget.periodLabel ?? 'The active period'} has ended. Archive it and start ${widget.pendingRolloverCycleLabel} in Gradebook so previous marks stay separate.',
                              ),
                              if (widget.onOpenGradebook != null) ...[
                                const SizedBox(height: 8),
                                FilledButton(
                                  onPressed: () {
                                    Navigator.pop(context);
                                    widget.onOpenGradebook!();
                                  },
                                  child: const Text('Open Gradebook'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton(
                            onPressed: _saving ||
                                    _unconfirmed ||
                                    snapshot.sealed ||
                                    _rolloverBlocked ||
                                    widget.students.isEmpty ||
                                    _error != null
                                ? null
                                : () => _start(snapshot),
                            child: const Text('Start lesson'),
                          ),
                          if (!snapshot.sealed && !_rolloverBlocked)
                            OutlinedButton.icon(
                              key: const ValueKey('customize-behaviour-policy-btn'),
                              onPressed: _saving
                                  ? null
                                  : () => _customizePolicy(snapshot.ownerId),
                              icon: const Icon(Icons.tune_rounded, size: 16),
                              label: const Text('Customize buttons'),
                            ),
                        ],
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
                        if (snapshot.sealed || _rolloverBlocked)
                          Text(snapshot.sealed
                              ? 'This grading period is read only.'
                              : 'Confirm rollover to ${widget.pendingRolloverCycleLabel} in Gradebook before recording participation.')
                        else
                          Expanded(
                            child: ParticipationTeacherPanel(
                              key: ValueKey(
                                  (selected!.scope, student.studentId)),
                              teacherPrivate: true,
                              ledger: _ledger!,
                              studentId: student.studentId,
                              studentLabel: student.englishFullName,
                              policy: _policyConfig.policy,
                              customLabels: _policyConfig.customLabels,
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
