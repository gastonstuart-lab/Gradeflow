import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/models/class.dart' as school;
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/firebase_service.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:gradeflow/services/timetable_import_plan.dart';

typedef TimetableWorkbookPicker
    = Future<({String filename, Uint8List bytes})?> Function();

class _ImportAccountChanged {
  const _ImportAccountChanged();
}

Future<({String filename, Uint8List bytes})?> _defaultPickWorkbook() async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['xlsx', 'csv', 'docx'],
    withData: true,
  );
  final file = picked?.files.single;
  if (file == null) return null;
  final bytes = file.bytes;
  if (bytes == null) {
    throw const FormatException('Could not read the selected file.');
  }
  return (filename: file.name, bytes: bytes);
}

Future<({bool cancelled, String? sheetName})> _selectSheetIfNeeded(
  BuildContext context, {
  required String filename,
  required Uint8List bytes,
  required String userId,
}) async {
  final sheets = HomeWeeklyTimetableService.timetableSheetNames(filename, bytes);
  if (sheets.length <= 1) {
    return (cancelled: false, sheetName: sheets.firstOrNull);
  }
  final chosen = await showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: const Text('Choose your timetable tab'),
      children: [
        for (final sheet in sheets)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, sheet),
            child: Text(sheet),
          ),
      ],
    ),
  );
  if (chosen == null || !context.mounted) {
    return (cancelled: true, sheetName: null);
  }
  if (context.read<AuthService>().currentUser?.userId != userId) {
    throw StateError('Account changed. Import cancelled without saving.');
  }
  return (cancelled: false, sheetName: chosen);
}

/// Shared confirmation for Home, Planner and Data Inbox. Inspection and cancel
/// perform no writes. Only existing classes owned by this teacher are offered.
Future<HomeWeeklyTimetable?> confirmTimetableImport(
  BuildContext context, {
  required String filename,
  required Uint8List bytes,
  HomeWeeklyTimetableService timetableService =
      const HomeWeeklyTimetableService(),
  TimetableWorkbookPicker? onReplaceWorkbook,
}) async {
  final userId = context.read<AuthService>().currentUser?.userId;
  if (userId == null) throw StateError('Sign in before importing a timetable.');
  final selection = await _selectSheetIfNeeded(
    context,
    filename: filename,
    bytes: bytes,
    userId: userId,
  );
  if (selection.cancelled || !context.mounted) return null;

  final inspected = HomeWeeklyTimetableService.inspectDraftBytes(
    filename: filename,
    bytes: bytes,
    sheetName: selection.sheetName,
  );
  final classes = context
      .read<ClassService>()
      .activeClasses
      .where((c) => c.teacherId == userId)
      .toList();

  final result = await showDialog<Object?>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _TimetableReviewDialog(
      userId: userId,
      initialFilename: filename,
      initialBytes: bytes,
      initialSheetName: selection.sheetName,
      initialDraft: inspected.draft,
      ownedClasses: classes,
      timetableService: timetableService,
      onReplaceWorkbook: onReplaceWorkbook ?? _defaultPickWorkbook,
    ),
  );

  if (result is _ImportAccountChanged) {
    throw StateError('Account changed. Import cancelled without saving.');
  }
  if (result is HomeWeeklyTimetable) {
    return result;
  }
  return null;
}

class _EntryControllers {
  final TextEditingController start;
  final TextEditingController end;

  _EntryControllers(String startText, String endText)
      : start = TextEditingController(text: startText),
        end = TextEditingController(text: endText);

  void dispose() {
    start.dispose();
    end.dispose();
  }
}

class _TimetableReviewDialog extends StatefulWidget {
  final String userId;
  final String initialFilename;
  final Uint8List initialBytes;
  final String? initialSheetName;
  final TimetableImportDraft initialDraft;
  final List<school.Class> ownedClasses;
  final HomeWeeklyTimetableService timetableService;
  final TimetableWorkbookPicker onReplaceWorkbook;

  const _TimetableReviewDialog({
    required this.userId,
    required this.initialFilename,
    required this.initialBytes,
    required this.initialSheetName,
    required this.initialDraft,
    required this.ownedClasses,
    required this.timetableService,
    required this.onReplaceWorkbook,
  });

  @override
  State<_TimetableReviewDialog> createState() => _TimetableReviewDialogState();
}

class _TimetableReviewDialogState extends State<_TimetableReviewDialog> {
  late String _filename;
  late Uint8List _bytes;
  late String? _sheetName;
  late TimetableImportDraft _draft;
  final Map<String, String> _choices = {};
  final Map<String, _EntryControllers> _controllers = {};
  final Set<String> _expandedEntryIds = {};
  bool _saving = false;
  String? _saveError;
  String? _replaceError;

  @override
  void initState() {
    super.initState();
    _filename = widget.initialFilename;
    _bytes = widget.initialBytes;
    _sheetName = widget.initialSheetName;
    _draft = widget.initialDraft;
    _syncControllersAndMatches();
  }

  @override
  void dispose() {
    for (final pair in _controllers.values) {
      pair.dispose();
    }
    super.dispose();
  }

  void _syncControllersAndMatches({bool preserveExistingChoices = false}) {
    for (final pair in _controllers.values) {
      pair.dispose();
    }
    _controllers.clear();
    _expandedEntryIds.clear();

    final priorChoices = Map<String, String>.from(_choices);
    _choices.clear();

    for (final entry in _draft.entries) {
      _controllers[entry.entryId] =
          _EntryControllers(entry.startText, entry.endText);
      final key = TimetableImportPlan.draftMatchKey(entry);
      if (preserveExistingChoices && priorChoices.containsKey(key)) {
        _choices[key] = priorChoices[key]!;
      } else if (!_choices.containsKey(key)) {
        final matches = TimetableImportPlan.candidatesFor(
          title: entry.title,
          classId: entry.classId,
          classes: widget.ownedClasses,
        );
        if (matches.length == 1) {
          _choices[key] = matches.single.classId;
        }
      }
    }
  }

  Map<String, String> get _labels => {
        for (final entry in _draft.entries)
          TimetableImportPlan.draftMatchKey(entry): entry.title,
      };

  void _editEntryTime(String entryId) {
    final pair = _controllers[entryId];
    if (pair == null) return;
    setState(() {
      _expandedEntryIds.add(entryId);
      _saveError = null;
      _draft = _draft.withEditedTime(
        entryId,
        startText: pair.start.text,
        endText: pair.end.text,
      );
    });
  }

  void _applyTimeToPeriodGroup(TimetableDraftLesson source) {
    final groupId = source.periodGroupId;
    if (groupId == null) return;
    setState(() {
      _saveError = null;
      _draft = _draft.withEditedPeriodGroup(
        groupId,
        startText: source.startText,
        endText: source.endText,
      );
      for (final entry in _draft.entries) {
        if (entry.periodGroupId == groupId) {
          final pair = _controllers[entry.entryId];
          if (pair != null) {
            pair.start.text = entry.startText;
            pair.end.text = entry.endText;
          }
        }
      }
    });
  }

  Future<void> _replaceWorkbook() async {
    if (_saving) return;
    setState(() => _replaceError = null);
    try {
      final replacement = await widget.onReplaceWorkbook();
      if (replacement == null || !mounted) return;
      if (context.read<AuthService>().currentUser?.userId != widget.userId) {
        Navigator.pop(context, const _ImportAccountChanged());
        return;
      }
      final selection = await _selectSheetIfNeeded(
        context,
        filename: replacement.filename,
        bytes: replacement.bytes,
        userId: widget.userId,
      );
      if (selection.cancelled || !mounted) return;
      final inspected = HomeWeeklyTimetableService.inspectDraftBytes(
        filename: replacement.filename,
        bytes: replacement.bytes,
        sheetName: selection.sheetName,
      );
      setState(() {
        _filename = replacement.filename;
        _bytes = replacement.bytes;
        _sheetName = selection.sheetName;
        _draft = inspected.draft;
        _saveError = null;
        _replaceError = null;
        _syncControllersAndMatches(preserveExistingChoices: true);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _replaceError =
            'Could not load replacement workbook: ${_readableError(e)}';
      });
    }
  }

  Future<void> _confirmAndSave() async {
    if (_saving) return;
    if (!mounted) return;
    if (context.read<AuthService>().currentUser?.userId != widget.userId) {
      Navigator.pop(context, const _ImportAccountChanged());
      return;
    }
    if (!_draft.isValid || _choices.length != _labels.length) return;

    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final plan = _draft.toPlan();
      final saved = await widget.timetableService.importForTeacher(
        userId: widget.userId,
        filename: _filename,
        bytes: _bytes,
        sheetName: _sheetName,
        classMatches: Map<String, String>.from(_choices),
        availableClasses: context.read<ClassService>().activeClasses,
        validatedLessons: plan.lessons,
      );
      if (!mounted) return;
      Navigator.pop(context, saved);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError =
            'Could not save timetable (${_readableError(e)}). Your previous saved timetable is unchanged. Review and retry.';
      });
    }
  }

  String _readableError(Object error) {
    if (error is FormatException) return error.message;
    if (error is StateError) return error.message;
    return error.toString();
  }

  String _periodDisplay(String? periodLabel) {
    if (periodLabel == null || periodLabel.trim().isEmpty) return '';
    return RegExp(r'^\d+$').hasMatch(periodLabel)
        ? 'Period $periodLabel'
        : periodLabel;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final labels = _labels;
    final affectedIds = _draft.affectedEntryIds;
    final canConfirm =
        !_saving && _draft.isValid && _choices.length == labels.length;

    return AlertDialog(
      title: Text('Review ${_draft.entries.length} timetable periods'),
      content: SizedBox(
        width: 760,
        height: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                FirebaseService.isAvailable
                    ? 'Confirm every class match and verify lesson times before saving. Existing versions remain available.'
                    : 'Saved on this device for your account. Cross-device sync is unavailable. '
                        'Confirm every class match. Existing versions remain available.',
              ),
              const SizedBox(height: 6),
              Text(
                _sheetName == null
                    ? 'Workbook: $_filename'
                    : 'Workbook: $_filename · Tab: $_sheetName',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              if (_draft.issues.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('timetable-validation-banner'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colorScheme.error.withValues(alpha: 0.65),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${affectedIds.length} lesson${affectedIds.length == 1 ? '' : 's'} have invalid or conflicting times',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: colorScheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Correct the highlighted start and end times below (24-hour HH:mm) or replace the workbook. '
                        'Your original workbook and saved timetable are unchanged until you confirm.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ] else if (_draft.hasEdits) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('timetable-corrected-banner'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colorScheme.primary.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    'All lesson times are valid. Review the corrected timetable below and confirm to save. '
                    'Your original workbook file remains unchanged.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
              if (_replaceError != null) ...[
                const SizedBox(height: 10),
                Container(
                  key: const ValueKey('timetable-replace-error'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colorScheme.error),
                  ),
                  child: Text(
                    _replaceError!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: colorScheme.error),
                  ),
                ),
              ],
              if (_saveError != null) ...[
                const SizedBox(height: 10),
                Container(
                  key: const ValueKey('timetable-save-error'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colorScheme.error),
                  ),
                  child: Text(
                    _saveError!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: colorScheme.error),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              for (final label in labels.keys)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: DropdownButtonFormField<String>(
                    initialValue: _choices[label],
                    isExpanded: true,
                    decoration:
                        InputDecoration(labelText: 'Match ${labels[label]}'),
                    items: [
                      for (final c in widget.ownedClasses)
                        DropdownMenuItem(
                          value: c.classId,
                          child: Text(
                              '${c.className} · ${c.subject} · ${c.classId}'),
                        )
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() {
                              _saveError = null;
                              if (value != null) _choices[label] = value;
                            }),
                  ),
                ),
              if (widget.ownedClasses.isEmpty)
                const Text(
                  'No owned classes are loaded. Load or create your classes before importing.',
                ),
              const Divider(),
              for (final entry in _draft.entries)
                _buildEntryRow(context, entry),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : _replaceWorkbook,
          child: const Text('Replace workbook'),
        ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: canConfirm ? _confirmAndSave : null,
          child: Text(
            _saving
                ? 'Saving...'
                : (FirebaseService.isAvailable
                    ? 'Confirm and save'
                    : 'Confirm and save locally'),
          ),
        ),
      ],
    );
  }

  Widget _buildEntryRow(BuildContext context, TimetableDraftLesson entry) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final entryIssues = _draft.issuesFor(entry.entryId);
    final hasIssue = entryIssues.isNotEmpty;
    final showEditor =
        hasIssue || _expandedEntryIds.contains(entry.entryId);
    final controllers = _controllers[entry.entryId]!;
    final periodLabel = _periodDisplay(entry.periodLabel);
    final siblingsInGroup = entry.periodGroupId == null
        ? const <TimetableDraftLesson>[]
        : _draft.entries
            .where((other) => other.periodGroupId == entry.periodGroupId)
            .toList();
    final canApplyToPeriodGroup = siblingsInGroup.length > 1 &&
        entry.hasValidRange &&
        siblingsInGroup.any((other) =>
            other.startText.trim() != entry.startText.trim() ||
            other.endText.trim() != entry.endText.trim());

    final titleLine =
        '${TimetableImportPlan.weekdays[entry.dayOfWeek]} '
        '${entry.displayRange} · ${entry.title}'
        '${entry.room == null ? '' : ' · Room ${entry.room}'}';

    return Container(
      margin: hasIssue ? const EdgeInsets.symmetric(vertical: 4) : EdgeInsets.zero,
      decoration: hasIssue
          ? BoxDecoration(
              color: colorScheme.errorContainer.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: colorScheme.error.withValues(alpha: 0.7),
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            dense: true,
            title: Text(
              titleLine,
              style: hasIssue
                  ? TextStyle(
                      color: colorScheme.error,
                      fontWeight: FontWeight.w600,
                    )
                  : null,
            ),
            subtitle: hasIssue
                ? Text(
                    [
                      if (periodLabel.isNotEmpty) periodLabel,
                      if (entry.originalTime.isNotEmpty)
                        'Original: ${entry.originalTime}',
                    ].join(' · '),
                  )
                : null,
            trailing: hasIssue
                ? Icon(Icons.error_outline, color: colorScheme.error, size: 18)
                : TextButton(
                    key: ValueKey('timetable-edit-${entry.entryId}'),
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                              if (_expandedEntryIds.contains(entry.entryId)) {
                                _expandedEntryIds.remove(entry.entryId);
                              } else {
                                _expandedEntryIds.add(entry.entryId);
                              }
                            }),
                    child: Text(showEditor ? 'Done' : 'Edit time'),
                  ),
          ),
          if (showEditor)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final issue in entryIssues)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        issue.message,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: ValueKey('timetable-start-${entry.entryId}'),
                          controller: controllers.start,
                          enabled: !_saving,
                          decoration: const InputDecoration(
                            labelText: 'Start (HH:mm)',
                            isDense: true,
                            hintText: '08:10',
                          ),
                          onChanged: (_) => _editEntryTime(entry.entryId),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          key: ValueKey('timetable-end-${entry.entryId}'),
                          controller: controllers.end,
                          enabled: !_saving,
                          decoration: const InputDecoration(
                            labelText: 'End (HH:mm)',
                            isDense: true,
                            hintText: '09:00',
                          ),
                          onChanged: (_) => _editEntryTime(entry.entryId),
                        ),
                      ),
                      if (canApplyToPeriodGroup) ...[
                        const SizedBox(width: 12),
                        TextButton(
                          key: ValueKey(
                              'timetable-apply-group-${entry.entryId}'),
                          onPressed: _saving
                              ? null
                              : () => _applyTimeToPeriodGroup(entry),
                          child: Text(
                            periodLabel.isEmpty
                                ? 'Apply to row'
                                : 'Apply to all $periodLabel',
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
