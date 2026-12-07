import 'package:flutter/material.dart';
import 'package:gradeflow/models/academic_calendar.dart';
import 'package:gradeflow/services/academic_calendar_service.dart';
import 'package:intl/intl.dart';

/// Show an editable dialog for configuring the 4 academic grading period dates.
Future<AcademicCalendarConfig?> showAcademicCalendarDialog(
  BuildContext context, {
  required String userId,
  AcademicCalendarConfig? initial,
  AcademicCalendarService service = const AcademicCalendarService(),
}) async {
  final loaded = initial ?? await service.loadForUser(userId);
  if (!context.mounted) return null;
  return showDialog<AcademicCalendarConfig>(
    context: context,
    builder: (dialogContext) => _AcademicCalendarDialog(
      userId: userId,
      initial: loaded,
      service: service,
    ),
  );
}

class _AcademicCalendarDialog extends StatefulWidget {
  const _AcademicCalendarDialog({
    required this.userId,
    required this.initial,
    required this.service,
  });

  final String userId;
  final AcademicCalendarConfig initial;
  final AcademicCalendarService service;

  @override
  State<_AcademicCalendarDialog> createState() =>
      _AcademicCalendarDialogState();
}

class _AcademicCalendarDialogState extends State<_AcademicCalendarDialog> {
  late final TextEditingController _yearCtrl;
  late List<AcademicCycleRange> _cycles;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _yearCtrl = TextEditingController(text: widget.initial.yearLabel);
    _cycles = List<AcademicCycleRange>.from(widget.initial.cycles);
  }

  @override
  void dispose() {
    _yearCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate(int index, {required bool isStart}) async {
    final current = _cycles[index];
    final initialDate = isStart ? current.startDate : current.endDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(initialDate.year - 2, 1, 1),
      lastDate: DateTime(initialDate.year + 3, 12, 31),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _error = null;
      _cycles[index] = isStart
          ? current.copyWith(startDate: picked)
          : current.copyWith(endDate: picked);
    });
  }

  Future<void> _save() async {
    final year = _yearCtrl.text.trim();
    if (year.isEmpty) {
      setState(() => _error = 'Enter an academic year label (e.g. 2026–2027).');
      return;
    }
    for (final c in _cycles) {
      if (c.normalizedEnd.isBefore(c.normalizedStart)) {
        setState(() => _error =
            '${c.label}: end date must be on or after the start date.');
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.service.saveForUser(
        widget.userId,
        AcademicCalendarConfig(
          yearLabel: year,
          cycles: _cycles,
          updatedAt: DateTime.now().toUtc(),
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save academic calendar: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('MMM d, y');
    final activeForToday = AcademicCalendarConfig(
      yearLabel: _yearCtrl.text.trim().isEmpty
          ? widget.initial.yearLabel
          : _yearCtrl.text.trim(),
      cycles: _cycles,
      updatedAt: DateTime.now(),
    ).resolveForDate(DateTime.now());
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: const Text('Academic year & 4 grading periods'),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Configure the dates for all four grading cycles (Semester 1 Midterm/Final and Semester 2 Midterm/Final). Classroom, Planner, and Gradebook use these cycles automatically without altering historical records.',
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('academic-year-field'),
                controller: _yearCtrl,
                decoration: const InputDecoration(
                  labelText: 'Academic year',
                  hintText: '2026–2027',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < _cycles.length; i++) ...[
                Builder(builder: (context) {
                  final cycle = _cycles[i];
                  final isCurrent = cycle.id == activeForToday.id;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: isCurrent
                          ? scheme.primaryContainer.withValues(alpha: 0.35)
                          : scheme.surfaceContainerHighest.withValues(alpha: 0.35),
                      border: Border.all(
                        color: isCurrent
                            ? scheme.primary.withValues(alpha: 0.5)
                            : scheme.outlineVariant,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${cycle.label} (Block ${cycle.id.blockIndex}/4)',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ),
                            if (isCurrent)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: const Text('Current date window'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              key: ValueKey('cycle-start-${cycle.id.name}'),
                              onPressed: _saving
                                  ? null
                                  : () => _pickDate(i, isStart: true),
                              icon: const Icon(Icons.event_outlined, size: 18),
                              label: Text('Start: ${df.format(cycle.startDate)}'),
                            ),
                            OutlinedButton.icon(
                              key: ValueKey('cycle-end-${cycle.id.name}'),
                              onPressed: _saving
                                  ? null
                                  : () => _pickDate(i, isStart: false),
                              icon: const Icon(Icons.event_available_outlined,
                                  size: 18),
                              label: Text('End: ${df.format(cycle.endDate)}'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: scheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving
              ? null
              : () => setState(() {
                    final fresh =
                        AcademicCalendarConfig.defaultsFor(DateTime.now());
                    _yearCtrl.text = fresh.yearLabel;
                    _cycles = List<AcademicCycleRange>.from(fresh.cycles);
                    _error = null;
                  }),
          child: const Text('Reset defaults'),
        ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('academic-calendar-save-btn'),
          onPressed: _saving ? null : _save,
          child: const Text('Save calendar'),
        ),
      ],
    );
  }
}
