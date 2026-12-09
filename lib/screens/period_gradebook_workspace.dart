import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../components/academic_calendar_dialog.dart';
import '../models/academic_calendar.dart';
import '../models/class.dart';
import '../models/grading_period.dart';
import '../repositories/period_gradebook_adapter.dart';
import '../services/academic_calendar_service.dart';
import '../services/auth_service.dart';
import '../services/grading_period_ui_controller.dart';
import '../services/historical_grade_export_adapter.dart';
import '../widgets/teacher_appearance_overlay.dart';
import 'native_gradebook_screen.dart';

class PeriodGradebookWorkspace extends StatefulWidget {
  final GradingPeriodUiController session;
  final Class classRecord;
  final AuthService? authService;
  final VoidCallback? onParticipation;
  final VoidCallback? onClose;
  final Future<void> Function(Uint8List bytes, String name) export;
  final AcademicCalendarConfig? initialCalendar;
  final String? studentId;
  final String? initialCategory;
  final String? backTooltip;
  final void Function(Future<bool> Function() guard)? onRegisterLeaveGuard;
  final void Function(Future<bool> Function() guard)? onUnregisterLeaveGuard;

  const PeriodGradebookWorkspace({
    super.key,
    required this.session,
    required this.classRecord,
    required this.export,
    this.authService,
    this.onParticipation,
    this.onClose,
    this.initialCalendar,
    this.studentId,
    this.initialCategory,
    this.backTooltip,
    this.onRegisterLeaveGuard,
    this.onUnregisterLeaveGuard,
  });

  @override
  State<PeriodGradebookWorkspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<PeriodGradebookWorkspace> {
  late final PeriodGradebookAdapter adapter =
      PeriodGradebookAdapter(widget.session, widget.classRecord);
  late AcademicCalendarConfig _calendar =
      widget.initialCalendar ?? AcademicCalendarConfig.defaultsFor(DateTime.now());
  Future<bool> Function()? _viewLeaveGuard;

  @override
  void initState() {
    super.initState();
    if (widget.initialCalendar == null) {
      AcademicCalendarService()
          .loadForUser(widget.classRecord.teacherId)
          .then((loaded) {
        if (mounted) setState(() => _calendar = loaded);
      });
    }
  }

  Future<bool> _confirmSwitchOrReload({bool allowOnSessionError = false}) async {
    if (allowOnSessionError && widget.session.error != null) return true;
    final guard = _viewLeaveGuard;
    if (guard == null) return true;
    return await guard();
  }

  Future<void> _editAcademicCalendar() async {
    final updated = await showAcademicCalendarDialog(
      context,
      userId: widget.classRecord.teacherId,
      initial: _calendar,
    );
    if (updated != null && mounted) {
      setState(() => _calendar = updated);
    }
  }

  Future<void> _start() async {
    if (!await _confirmSwitchOrReload() || !mounted) return;
    final existingLabels = [
      for (final p in widget.session.book?.periods ?? const <GradingPeriod>[])
        p.label,
    ];
    final suggested = _calendar.suggestNextCycle(existingLabels);
    final confirmed = await showDialog<String>(
      context: context,
      builder: (_) => _NewGradingPeriodDialog(
        calendar: _calendar,
        initialName: suggested.label,
      ),
    );
    if (mounted && confirmed != null) await widget.session.start(confirmed);
  }

  Future<void> _exportPeriod() async {
    final session = widget.session;
    final selected = session.selected;
    try {
      if (selected.isSealed) {
        final bytes = HistoricalGradeExportAdapter().generateXlsx(
          selected,
          ownerId: session.repository.ownerId,
          classId: session.classId,
        );
        await widget.export(
          bytes,
          'historical_${session.classId}_${selected.periodId}.xlsx',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Historical Excel exported')),
          );
        }
      } else {
        final bytes = HistoricalGradeExportAdapter().generatePeriodXlsx(
          selected,
          ownerId: session.repository.ownerId,
          classId: session.classId,
        );
        await widget.export(
          bytes,
          'gradebook_${session.classId}_${selected.periodId}.xlsx',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Period Excel exported')),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Export failed. Reload and try again.'),
          ),
        );
      }
    }
  }

  Widget _periodControls() {
    final session = widget.session;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: session.selectedId,
                  key: ValueKey('period-${session.selectedId}'),
                  decoration: const InputDecoration(
                    labelText: 'Grading period',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final p in session.book!.periods)
                      DropdownMenuItem(
                        value: p.periodId,
                        child: Text(
                          '${p.label} · ${p.isSealed ? "Archived" : "Active"}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: session.busy
                      ? null
                      : (id) async {
                          if (id == null || id == session.selectedId) return;
                          if (!await _confirmSwitchOrReload() || !mounted) {
                            return;
                          }
                          session.select(id);
                        },
                ),
              ),
              if (!session.selected.isSealed)
                OutlinedButton.icon(
                  key: const ValueKey('period-new-btn'),
                  onPressed: session.locked ? null : _start,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('New grading period'),
                ),
              OutlinedButton.icon(
                key: const ValueKey('period-calendar-btn'),
                onPressed: session.busy ? null : _editAcademicCalendar,
                icon: const Icon(Icons.date_range_outlined, size: 18),
                label: Text('${_calendar.yearLabel} · Calendar'),
              ),
              if (session.pending != null)
                FilledButton.tonal(
                  onPressed: session.busy ? null : session.recover,
                  child: const Text('Recover rollover'),
                ),
              if (session.error != null || session.pending == null)
                TextButton(
                  onPressed: session.busy
                      ? null
                      : () async {
                          if (!await _confirmSwitchOrReload(
                                allowOnSessionError: true,
                              ) ||
                              !mounted) {
                            return;
                          }
                          await session.initialize();
                        },
                  child: const Text('Reload'),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Semantics(
            liveRegion: true,
            child: Text(
              session.error ?? session.message,
              style: TextStyle(
                fontSize: 12,
                color: session.error == null
                    ? null
                    : Theme.of(context).colorScheme.error,
              ),
            ),
          ),
          if (session.busy) const LinearProgressIndicator(minHeight: 2),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ambient = TeacherAppearanceOverlay.showsWorkspaceWallpaper(context);
    return AnimatedBuilder(
      animation: widget.session,
      builder: (context, _) {
        final session = widget.session;
        if (session.book == null) {
          return Scaffold(
            backgroundColor: ambient ? Colors.transparent : null,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      session.error ?? session.message,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: session.busy ? null : session.initialize,
                      child: const Text('Reload'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final selected = session.selected;
        final view = NativeGradebookView(
          key: ValueKey('${session.selectedId}-${session.viewEpoch}'),
          classId: session.classId,
          studentId: widget.studentId,
          initialCategory: widget.initialCategory,
          periodAdapter: adapter,
          selectedPeriod: selected,
          periodControls: _periodControls(),
          periodLabel:
              '${selected.label} · ${selected.isSealed ? "Archived" : "Active"}',
          periodLocked: session.locked,
          periodSealed: selected.isSealed,
          periodNativePolicy: adapter.isNativePolicy,
          classTitle: widget.classRecord.className,
          backTooltip: widget.backTooltip ?? 'Back to class workspace',
          onParticipation: widget.onParticipation == null
              ? null
              : () async {
                  if (!await _confirmSwitchOrReload() || !mounted) return;
                  widget.onParticipation!();
                },
          onExportPeriod: _exportPeriod,
          onLeave: widget.onClose ?? () {},
          onRegisterLeaveGuard: (guard) {
            _viewLeaveGuard = guard;
            widget.onRegisterLeaveGuard?.call(guard);
          },
          onUnregisterLeaveGuard: (guard) {
            if (_viewLeaveGuard == guard) _viewLeaveGuard = null;
            widget.onUnregisterLeaveGuard?.call(guard);
          },
        );

        if (widget.authService == null) {
          return view;
        }
        return ChangeNotifierProvider<AuthService>.value(
          value: widget.authService!,
          child: view,
        );
      },
    );
  }
}

class _NewGradingPeriodDialog extends StatefulWidget {
  final AcademicCalendarConfig calendar;
  final String initialName;
  const _NewGradingPeriodDialog({
    required this.calendar,
    required this.initialName,
  });

  @override
  State<_NewGradingPeriodDialog> createState() =>
      _NewGradingPeriodDialogState();
}

class _NewGradingPeriodDialogState extends State<_NewGradingPeriodDialog> {
  late final TextEditingController _nameCtrl =
      TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('MMM d');
    return AlertDialog(
      title: const Text('Start a new grading period'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'The current period will be archived read only with all grades, participation, and Excel export preserved. Your new period starts fresh with 2 quizzes and 6 each of classwork, homework and participation.',
              ),
              const SizedBox(height: 12),
              Text(
                'Academic year ${widget.calendar.yearLabel}',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final cycle in widget.calendar.cycles)
                    ChoiceChip(
                      key: ValueKey('cycle-chip-${cycle.id.name}'),
                      label: Text(
                        '${cycle.label} (${df.format(cycle.startDate)}–${df.format(cycle.endDate)})',
                      ),
                      selected: _nameCtrl.text.trim() == cycle.label,
                      onSelected: (_) => setState(() {
                        _nameCtrl.text = cycle.label;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _nameCtrl,
                autofocus: true,
                maxLength: 80,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'New period name',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('confirm-new-period-btn'),
          onPressed: () {
            final clean = _nameCtrl.text.trim();
            if (clean.isNotEmpty) Navigator.pop(context, clean);
          },
          child: const Text('Archive current & start'),
        ),
      ],
    );
  }
}
