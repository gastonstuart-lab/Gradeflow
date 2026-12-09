import 'package:flutter/material.dart';
import 'package:gradeflow/components/communication/lesson_attendance_sheet.dart';
import 'package:gradeflow/models/seating_layout.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/repositories/data_repository.dart';
import 'package:gradeflow/repositories/period_gradebook_adapter.dart';
import 'package:gradeflow/services/academic_calendar_service.dart';
import 'package:gradeflow/services/seating_service.dart';
import 'package:gradeflow/screens/native_gradebook_screen.dart';
import 'package:gradeflow/services/gradebook_workspace.dart';
import 'package:gradeflow/repositories/repository_factory.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/models/grade_item.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/grading_period.dart';
import 'package:gradeflow/repositories/grading_period_repository.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/emulator_classroom_participation.dart';
import 'package:gradeflow/services/grading_period_ui_controller.dart';
import 'package:gradeflow/screens/period_gradebook_workspace.dart';
import 'package:gradeflow/components/gradebook_participation_dialog.dart';
import 'package:gradeflow/platform/browser_file_actions.dart';
import 'package:provider/provider.dart';

/// Contextual controls for the canonical saved seat, inside the room drawer.
class ClassroomSeatPanel extends StatefulWidget {
  const ClassroomSeatPanel(
      {super.key,
      required this.classId,
      required this.seat,
      required this.table,
      required this.students,
      required this.service,
      required this.arranging,
      this.scoreCategory,
      this.periodLabel,
      this.scheduledTimeLabel,
      this.pendingRolloverCycleLabel,
      this.pendingRolloverIsAmbiguous = false,
      this.onPeriodUpdated});
  final String classId;
  final SeatingSeat seat;
  final SeatingTable table;
  final List<Student> students;
  final SeatingService service;
  final bool arranging;
  final String? scoreCategory;
  final String? periodLabel;
  final String? scheduledTimeLabel;
  final String? pendingRolloverCycleLabel;
  final bool pendingRolloverIsAmbiguous;
  final VoidCallback? onPeriodUpdated;
  @override
  State<ClassroomSeatPanel> createState() => _ClassroomSeatPanelState();
}

class _ClassroomSeatPanelState extends State<ClassroomSeatPanel> {
  late final TextEditingController _note =
      TextEditingController(text: widget.seat.note);
  late bool _reminder = widget.seat.reminder;
  String _query = '';
  bool _assigning = false;
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seat = widget.seat;
    final student =
        widget.students.where((s) => s.studentId == seat.studentId).firstOrNull;
    final structural = widget.table.type != SeatingTableType.singleDesk &&
        widget.table.type != SeatingTableType.teacherDesk;
    return Padding(
        padding: const EdgeInsets.all(20),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(student?.englishFullName ?? 'Empty seat',
              style: Theme.of(context).textTheme.titleLarge),
          if (student != null) Text(student.chineseName),
          Text(widget.table.label,
              style: Theme.of(context).textTheme.bodySmall),
          if (widget.periodLabel != null || widget.scheduledTimeLabel != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                [
                  if (widget.periodLabel != null) widget.periodLabel!,
                  if (widget.scheduledTimeLabel != null)
                    'Teaching ${widget.scheduledTimeLabel!}',
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          const SizedBox(height: 16),
          if (student != null) ...[
            ClassroomGradeEntry(
              key: ValueKey(
                  'quick-grade:${widget.classId}:${student.studentId}'),
              classId: widget.classId,
              studentId: student.studentId,
              initialCategory: widget.scoreCategory,
              enablePeriodQuickGrade: true,
              periodLabel: widget.periodLabel,
              pendingRolloverCycleLabel: widget.pendingRolloverCycleLabel,
              pendingRolloverIsAmbiguous: widget.pendingRolloverIsAmbiguous,
              onPeriodUpdated: widget.onPeriodUpdated,
              openLegacy: () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => Dialog(
                      child: SizedBox(
                          width: 1100,
                          height: MediaQuery.sizeOf(context).height * .85,
                          child: NativeGradebookScreen(
                              classId: widget.classId,
                              studentId: student.studentId,
                              initialCategory: widget.scoreCategory)))),
            ),
          ],
          const SizedBox(height: 12),
          if (student != null) ...[
            ClassroomSeatAttendanceCard(
              key: ValueKey(
                'seat-attendance-section:${widget.classId}:${student.studentId}',
              ),
              classId: widget.classId,
              student: student,
            ),
            const SizedBox(height: 12),
          ],
          Text('Check-in status',
              style: Theme.of(context).textTheme.titleSmall),
          Wrap(spacing: 6, children: [
            for (final entry in {
              SeatStatusColor.green: 'Steady',
              SeatStatusColor.yellow: 'Check in',
              SeatStatusColor.red: 'Attention',
              SeatStatusColor.blue: 'Support',
              SeatStatusColor.none: 'Clear status'
            }.entries)
              ChoiceChip(
                  label: Text(entry.value),
                  selected: seat.statusColor == entry.key,
                  onSelected: (_) => widget.service
                      .setSeatStatus(widget.classId, seat.seatId, entry.key)),
          ]),
          const SizedBox(height: 16),
          TextField(
              controller: _note,
              maxLines: 3,
              decoration: const InputDecoration(
                  labelText: 'Seat note', border: OutlineInputBorder())),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Reminder'),
              value: _reminder,
              onChanged: (value) => setState(() => _reminder = value)),
          OutlinedButton(
              onPressed: () async {
                await widget.service.updateSeatNote(widget.classId, seat.seatId,
                    note: _note.text, reminder: _reminder);
                if (context.mounted)
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Note saved')));
              },
              child: const Text('Save note')),
          if (widget.arranging) ...[
            const Divider(height: 32),
            Text('SEATING', style: Theme.of(context).textTheme.labelLarge),
            OutlinedButton.icon(
                icon: const Icon(Icons.swap_horiz),
                onPressed: () => setState(() => _assigning = !_assigning),
                label: Text(student == null
                    ? 'Assign student'
                    : 'Swap or replace student')),
            if (_assigning) ...[
              const Text('Choosing a seated student swaps their placement.'),
              TextField(
                  decoration: const InputDecoration(labelText: 'Search roster'),
                  onChanged: (value) =>
                      setState(() => _query = value.toLowerCase())),
              for (final candidate in widget.students.where((s) =>
                  '${s.englishFullName} ${s.chineseName} ${s.seatNo}'
                      .toLowerCase()
                      .contains(_query)))
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(candidate.englishFullName),
                    subtitle: Text(candidate.chineseName),
                    onTap: () async {
                      await widget.service.assignStudentToSeat(
                          widget.classId, seat.seatId, candidate.studentId);
                      if (mounted) setState(() => _assigning = false);
                    }),
            ],
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Lock seat for shuffle'),
                value: seat.locked,
                onChanged: (value) => widget.service
                    .setSeatLocked(widget.classId, seat.seatId, value)),
            if (student != null)
              TextButton(
                  onPressed: () =>
                      widget.service.clearSeat(widget.classId, seat.seatId),
                  child: const Text('Clear seat')),
            if (structural)
              TextButton(
                  onPressed: () =>
                      widget.service.duplicateSeat(widget.classId, seat.seatId),
                  child: const Text('Duplicate seat')),
            if (structural)
              TextButton(
                  onPressed: widget.table.seatCount > 1
                      ? () =>
                          widget.service.removeSeat(widget.classId, seat.seatId)
                      : null,
                  child: const Text('Remove seat')),
          ],
        ]));
  }
}


typedef ClassroomPeriodEntry = (GradingPeriodUiController, Class);

/// Resolve an existing active period without adopting or rolling over records.
Future<ClassroomPeriodEntry?> loadClassroomPeriodEntry(
    GradingPeriodRepository repository, Class record) async {
  if (repository.ownerId != record.teacherId || record.isArchived) {
    throw StateError('Classroom or account changed.');
  }
  final existing = await repository.load(record.classId);
  if (existing == null) return null;
  if (existing.ownerId != record.teacherId ||
      existing.classId != record.classId) {
    throw StateError('Classroom or account changed.');
  }
  if (existing.active.policyVersion != GradingPeriod.nativeCalculationVersion) {
    return null;
  }
  final session = GradingPeriodUiController(repository, record.classId);
  await session.initialize();
  if (session.book == null ||
      session.locked ||
      session.book!.active.policyVersion !=
          GradingPeriod.nativeCalculationVersion) {
    session.dispose();
    throw StateError('Reload the active grading period before editing.');
  }
  session.select(session.book!.activePeriodId);
  return (session, record);
}

/// Keep original quick entry for original periods. After rollover, use the
/// existing period editor instead of offering writes to the old gradebook.
class ClassroomGradeEntry extends StatefulWidget {
  const ClassroomGradeEntry(
      {super.key,
      required this.classId,
      required this.studentId,
      required this.openLegacy,
      this.initialCategory,
      this.loadPeriod,
      this.enablePeriodQuickGrade = false,
      this.periodLabel,
      this.pendingRolloverCycleLabel,
      this.pendingRolloverIsAmbiguous = false,
      this.onPeriodUpdated});
  final String classId;
  final String studentId;
  final String? initialCategory;
  final VoidCallback openLegacy;
  final Future<ClassroomPeriodEntry?> Function()? loadPeriod;
  final bool enablePeriodQuickGrade;
  final String? periodLabel;
  final String? pendingRolloverCycleLabel;
  final bool pendingRolloverIsAmbiguous;
  final VoidCallback? onPeriodUpdated;
  @override
  State<ClassroomGradeEntry> createState() => _ClassroomGradeEntryState();
}

class _ClassroomGradeEntryState extends State<ClassroomGradeEntry> {
  ClassroomPeriodEntry? entry;
  AuthService? auth;
  bool loading = true;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<ClassroomPeriodEntry?> _resolve() async {
    if (auth != null &&
        entry != null &&
        auth!.currentUser?.userId != entry!.$2.teacherId) {
      throw StateError('Classroom or account changed.');
    }
    if (widget.loadPeriod != null) return widget.loadPeriod!();
    if (!EmulatorClassroomParticipation.periodsAvailable) return null;
    auth = context.read<AuthService>();
    final owner = auth!.currentUser?.userId;
    final record = context.read<ClassService>().getClassById(widget.classId);
    if (owner == null || record == null || record.teacherId != owner) {
      throw StateError('Classroom or account changed.');
    }
    final repository =
        EmulatorClassroomParticipation.periodRepositoryFor(owner);
    var resolved = await loadClassroomPeriodEntry(repository, record);
    if (resolved == null &&
        widget.enablePeriodQuickGrade &&
        !record.isArchived &&
        repository.isCloud) {
      final existing = await repository.load(widget.classId);
      if (existing == null) {
        final calendar =
            await const AcademicCalendarService().loadForUser(owner);
        await repository.ensurePeriod(
          widget.classId,
          label: calendar.resolveForDate(DateTime.now()).label,
        );
        resolved = await loadClassroomPeriodEntry(repository, record);
      }
    }
    return resolved;
  }

  Future<void> _load() async {
    try {
      final loaded = await _resolve();
      if (!mounted) {
        loaded?.$1.dispose();
        return;
      }
      if (loaded == null && entry != null) {
        throw StateError('The active grading period could not be confirmed.');
      }
      entry?.$1.dispose();
      setState(() {
        entry = loaded;
        loading = false;
        failed = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          failed = true;
        });
    }
  }

  @override
  void dispose() {
    entry?.$1.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (loading || failed) return;
    setState(() => loading = true);
    // Re-read before opening: a period may have rolled over on another device.
    await _load();
    if (!mounted || failed) return;
    if (entry == null) {
      widget.openLegacy();
      return;
    }
    final current = entry!;
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (routeContext) {
      Widget workspace() => PeriodGradebookWorkspace(
          session: current.$1,
          classRecord: current.$2,
          authService: auth,
          initialCategory: widget.initialCategory,
          onClose: () => Navigator.of(routeContext).pop(),
          onParticipation: () => showDialog<void>(
              context: routeContext,
              builder: (dialogContext) {
                Widget marks() => GradebookParticipationDialog(
                    repository: current.$1.repository, classId: widget.classId);
                return auth == null ? marks() : ListenableBuilder(
                    listenable: auth!, builder: (_, __) =>
                      auth!.currentUser?.userId == current.$2.teacherId
                        ? marks() : AlertDialog(
                          content: const Text('Classroom or account changed.'),
                          actions: [TextButton(
                            onPressed: () => Navigator.of(dialogContext).pop(),
                            child: const Text('Close'))]));
              }),
          export: (bytes, name) async {
            if (!await downloadBrowserBytes(bytes, name,
                'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')) {
              throw StateError('Download unavailable');
            }
          });
      return auth == null
          ? workspace()
          : ListenableBuilder(
              listenable: auth!,
              builder: (_, __) =>
                  auth!.currentUser?.userId == current.$2.teacherId
                      ? workspace()
                      : const Scaffold(
                          body: Center(
                              child: Text('Classroom or account changed.'))));
    }));
    if (mounted) {
      widget.onPeriodUpdated?.call();
      setState(() => loading = true);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!loading &&
            !failed &&
            widget.enablePeriodQuickGrade &&
            widget.pendingRolloverCycleLabel != null)
          Card(
            key: const ValueKey('classroom-grade-rollover-guard'),
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                      widget.pendingRolloverIsAmbiguous
                          ? 'Review grading period'
                          : 'Confirm grading rollover',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  Text(
                    widget.pendingRolloverIsAmbiguous
                        ? '${entry?.$1.book?.active.label ?? widget.periodLabel ?? 'The active grading period'} cannot be safely matched to ${widget.pendingRolloverCycleLabel}. Review or archive it in Gradebook before adding new marks.'
                        : '${entry?.$1.book?.active.label ?? widget.periodLabel ?? 'The active grading period'} has ended. Confirm rollover to ${widget.pendingRolloverCycleLabel} in Gradebook before adding new marks.',
                  ),
                ],
              ),
            ),
          )
        else if (!loading && !failed && entry == null)
          ClassroomQuickGradeEditor(
              classId: widget.classId,
              studentId: widget.studentId,
              initialCategory: widget.initialCategory)
        else if (!loading &&
            !failed &&
            entry != null &&
            widget.enablePeriodQuickGrade)
          ClassroomQuickGradeEditor(
            key: ValueKey(
                'period-quick:${entry!.$1.selectedId}:${widget.studentId}'),
            classId: widget.classId,
            studentId: widget.studentId,
            initialCategory: widget.initialCategory,
            periodLabel: entry!.$1.book!.active.label,
            repository: PeriodGradebookAdapter(entry!.$1, entry!.$2),
            onScoreSaved: widget.onPeriodUpdated,
          )
        else
          Card(
              margin: EdgeInsets.zero,
              child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Quick grade',
                            style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 8),
                        Text(loading
                            ? 'Loading assessments…'
                            : failed
                                ? 'Could not check the active grading period. Reopen the classroom before entering scores.'
                                : 'Enter scores in ${entry!.$1.book!.active.label} using the Gradebook below.'),
                      ]))),
        const SizedBox(height: 10),
        FilledButton.icon(
            icon: const Icon(Icons.edit_note),
            onPressed: loading || failed ? null : _open,
            label: Text(widget.initialCategory == null
                ? 'Add score / Gradebook'
                : '${widget.initialCategory} scores')),
      ]);
}

/// In-seat score entry using the SAME repository and grading items as the
/// full gradebook. No synthetic scores or separate browser storage.
class ClassroomQuickGradeEditor extends StatefulWidget {
  const ClassroomQuickGradeEditor({
    super.key,
    required this.classId,
    required this.studentId,
    this.initialCategory,
    this.repository,
    this.periodLabel,
    this.onScoreSaved,
  });
  final String classId;
  final String studentId;
  final String? initialCategory;
  final DataRepository? repository;
  final String? periodLabel;
  final VoidCallback? onScoreSaved;

  @override
  State<ClassroomQuickGradeEditor> createState() =>
      _ClassroomQuickGradeEditorState();
}

class _ClassroomQuickGradeEditorState extends State<ClassroomQuickGradeEditor> {
  late final GradebookWorkspace book;
  final TextEditingController score = TextEditingController();
  String? itemId;
  String? status;
  bool busy = false;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    book = GradebookWorkspace(
      widget.repository ?? RepositoryFactory.instance,
      widget.classId,
    );
    _load();
  }

  Future<void> _load() async {
    try {
      await book.load();
      if (!mounted) return;
      setState(() {
        loaded = true;
        _selectItem(widget.initialCategory);
      });
    } catch (error) {
      if (mounted) setState(() => status = 'Scores unavailable: $error');
    }
  }

  void _selectItem(String? preferred) {
    final options = book.items.where((item) => item.isActive && item.name.toLowerCase() != 'category total').toList();
    final preferredCategory = book.categories
        .where((c) => GradebookWorkspace.canonical(c.name) == preferred)
        .firstOrNull?.categoryId;
    final chosen = options
            .where((item) => item.categoryId == preferredCategory)
            .firstOrNull ??
        options.firstOrNull;
    itemId = chosen?.gradeItemId;
    _syncScore();
  }

  GradeItem? get selectedItem =>
      book.items.where((item) => item.gradeItemId == itemId).firstOrNull;

  void _syncScore() {
    final item = selectedItem;
    final value = item == null
        ? null
        : book.score(widget.studentId, item.gradeItemId);
    score.text = value == null
        ? ''
        : value.toStringAsFixed(2).replaceFirst(RegExp(r'\.00$'), '');
    status = null;
  }

  @override
  void didUpdateWidget(covariant ClassroomQuickGradeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialCategory != widget.initialCategory && loaded) {
      setState(() => _selectItem(widget.initialCategory));
    }
  }

  @override
  void dispose() {
    score.dispose();
    book.dispose();
    super.dispose();
  }

  void _step(int delta) {
    final item = selectedItem;
    if (item == null || busy) return;
    final previous = double.tryParse(score.text.trim()) ?? 0;
    final next = (previous + delta).clamp(0, item.maxScore).toDouble();
    setState(() {
      score.text = next.toStringAsFixed(2).replaceFirst(RegExp(r'\.00$'), '');
      status = 'Not saved';
    });
  }

  Future<void> _save() async {
    final item = selectedItem;
    if (item == null || busy) return;
    final raw = score.text.trim();
    final value = raw.isEmpty ? null : double.tryParse(raw);
    if (raw.isNotEmpty &&
        (value == null || !value.isFinite || value < 0 || value > item.maxScore)) {
      setState(() => status = 'Enter 0–${item.maxScore}, or leave blank.');
      return;
    }
    final teacher = context.read<AuthService>().currentUser?.userId;
    if (teacher == null) {
      setState(() => status = 'Sign in before saving scores.');
      return;
    }
    setState(() {
      busy = true;
      status = 'Saving…';
    });
    try {
      await book.saveScore(widget.studentId, item, value, teacher);
      if (!mounted) return;
      widget.onScoreSaved?.call();
      setState(() {
        status = book.saveState == GradebookSaveState.historyIncomplete
            ? 'Saved; history needs review.'
            : 'Saved';
      });
    } catch (error) {
      if (mounted) setState(() => status = 'Not saved: $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _undo() async {
    if (!book.canUndo || busy) return;
    setState(() {
      busy = true;
      status = 'Undoing…';
    });
    try {
      await book.undoLastEdit();
      if (!mounted) return;
      widget.onScoreSaved?.call();
      _syncScore();
      setState(() => status = 'Undone');
    } catch (error) {
      if (mounted) setState(() => status = 'Undo failed: $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = selectedItem;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Quick grade',
                      style: Theme.of(context).textTheme.titleSmall),
                ),
                if (widget.periodLabel != null)
                  Flexible(
                    child: Text(
                      widget.periodLabel!,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (!loaded)
              Text(status ?? 'Loading assessments…')
            else if (book.items.where((i) => i.isActive && i.name.toLowerCase() != 'category total').isEmpty)
              const Text('No assessments yet. Add one in the full Gradebook.')
            else ...[
              DropdownButtonFormField<String>(
                key: ValueKey('assessment:$itemId'),
                isExpanded: true,
                initialValue: itemId,
                decoration: const InputDecoration(
                  labelText: 'Assessment',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: book.items.where((i) => i.isActive && i.name.toLowerCase() != 'category total').map((i) =>
                  DropdownMenuItem<String>(
                    value: i.gradeItemId,
                    child: Text(i.name, overflow: TextOverflow.ellipsis),
                  )).toList(),
                onChanged: busy ? null : (id) => setState(() {
                  itemId = id;
                  _syncScore();
                }),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Decrease by one',
                    onPressed: busy ? null : () => _step(-1),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Expanded(
                    child: TextField(
                      controller: score,
                      enabled: !busy,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Out of ${item?.maxScore ?? 100}',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() => status = 'Not saved'),
                      onSubmitted: (_) => _save(),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Increase by one',
                    onPressed: busy ? null : () => _step(1),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: busy ? null : _save,
                      child: const Text('Save score'),
                    ),
                  ),
                  if (book.canUndo) ...[
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Undo last score edit',
                      onPressed: busy ? null : _undo,
                      icon: const Icon(Icons.undo, size: 20),
                    ),
                  ],
                ],
              ),
              if (status != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(status!, style: Theme.of(context).textTheme.bodySmall),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
