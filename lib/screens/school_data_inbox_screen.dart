import 'package:gradeflow/components/timetable_import_dialog.dart';
import 'dart:async';
import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/academic_calendar_dialog.dart';
import 'package:gradeflow/components/communication/canonical_pdf_modal.dart';
import 'package:gradeflow/components/communication/publish_staff_document_dialog.dart';
import 'package:gradeflow/components/drive_file_picker_dialog.dart';
import 'package:gradeflow/components/workspace_shell.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/class_schedule_item.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/platform/web_file_drop.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_schedule_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/dashboard_preferences_service.dart';
import 'package:gradeflow/services/file_import_service.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:gradeflow/services/knowledge_hub_handoff.dart';
import 'package:gradeflow/services/google_auth_service.dart';
import 'package:gradeflow/services/google_drive_service.dart';
import 'package:gradeflow/services/staff_space_service.dart';
import 'package:gradeflow/theme.dart';
import 'package:gradeflow/widgets/teacher_appearance_overlay.dart';

enum _InboxSource {
  computer,
  drive,
}

enum _InboxDestination {
  classSchedule,
  schoolCalendar,
}

class SchoolDataInboxScreen extends StatefulWidget {
  const SchoolDataInboxScreen({super.key});

  @override
  State<SchoolDataInboxScreen> createState() => _SchoolDataInboxScreenState();
}

class _SchoolDataInboxScreenState extends State<SchoolDataInboxScreen> {
  static const String _legacyRemindersPrefsKey = 'dashboard_reminders';
  static const String _remindersMigrationFlagKey =
      'dashboard_reminders_migrated_v1';

  final DashboardPreferencesService _dashboardPreferencesService =
      const DashboardPreferencesService();
  final ClassScheduleService _classScheduleService = ClassScheduleService();
  bool _busy = false;
  bool _isDraggingFile = false;
  _InboxPreviewSnapshot? _lastPreview;
  _InboxSource _source = _InboxSource.computer;
  void Function()? _disposeFileDrop;

  @override
  void initState() {
    super.initState();
    _disposeFileDrop = registerBrowserFileDrop(
      onDragStateChanged: (dragging) {
        if (mounted && _isDraggingFile != dragging) {
          setState(() => _isDraggingFile = dragging);
        }
      },
      onFileDropped: (dropped) {
        if (!mounted || _busy) return;
        unawaited(_handleDroppedFile(dropped));
      },
    );
  }

  @override
  void dispose() {
    _disposeFileDrop?.call();
    super.dispose();
  }

  Future<void> _handleDroppedFile(DroppedLocalFile dropped) async {
    if (_busy) return;
    setState(() {
      _source = _InboxSource.computer;
      _busy = true;
    });
    try {
      await _inspectPickedSchoolFile(
        _InboxPickedFile(name: dropped.name, bytes: dropped.bytes),
      );
    } catch (e) {
      if (mounted) {
        _showFeedback(
          'Could not inspect dropped file: $e',
          tone: WorkspaceFeedbackTone.error,
          title: 'School file inspection',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _storageUserId(AuthService auth) {
    if (!auth.isInitialized || auth.isLoading) return null;
    return auth.currentUser?.userId ?? 'local';
  }

  // File-first triage: inspect one uploaded file, then send it only to a
  // supported destination. Nothing is written until that destination confirms.
  Future<void> _chooseSourceAndRun(_InboxSource source) async {
    if (_busy) return;
    setState(() {
      _source = source;
      _busy = true;
    });
    try {
      final picked = await _pickInboxFile(null);
      if (picked == null || !mounted) return;
      await _inspectPickedSchoolFile(picked);
    } catch (e) {
      debugPrint('School Data Inbox inspection failed: $e');
      if (mounted) {
        _showFeedback(
          'Could not inspect this file: $e',
          tone: WorkspaceFeedbackTone.error,
          title: 'School file inspection',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _inspectPickedSchoolFile(_InboxPickedFile file) async {
    final filename = file.name.toLowerCase();
    final detection = FileImportService().detectFileType(
      file.bytes,
      filename: file.name,
    );
    if (mounted) {
      setState(() {
        _lastPreview = _InboxPreviewSnapshot(
          file: file,
          detectedLabel: switch (detection.type) {
            ImportFileType.roster => 'Student roster',
            ImportFileType.examResults => 'Exam / gradebook sheet',
            ImportFileType.timetable => 'Weekly timetable',
            ImportFileType.calendar => 'School calendar',
            ImportFileType.unknown => 'Unclassified document',
          },
          summary:
              '${(file.bytes.length / 1024).clamp(1, 999999).round()} KB · Ready for review',
        );
      });
    }

    // Prefer actual weekly time slots over filename-only classifications.
    // This is only a preview; the timetable is not saved here.
    if (!filename.endsWith('.ics')) {
      int? periodCount;
      try {
        periodCount = HomeWeeklyTimetableService.inspectDraftBytes(
          filename: file.name,
          bytes: file.bytes,
        ).draft.entries.length;
      } on FormatException catch (e) {
        if (detection.type == ImportFileType.timetable) {
          await _showImportProblem(title: 'Timetable needs correction', message: e.message.toString());
          return;
        }
      }
      if (periodCount != null) {
        await _confirmAndImportWeeklyTimetable(file, periodCount);
        return;
      }
    }

    final isSyllabus = RegExp(
      r'syllabus|curriculum|scheme[ _-]?of[ _-]?work|unit[ _-]?plan',
    ).hasMatch(filename);
    if (isSyllabus && detection.type == ImportFileType.unknown) {
      await _showImportProblem(
        title: 'Syllabus identified',
        message: 'This looks like a syllabus or curriculum document. '
            'An unstructured syllabus cannot yet be imported as an approved '
            'lesson sequence here. Nothing has been saved. '
            'A structured week/topic table may be imported through a '
            'Class Workspace schedule instead.',
      );
      return;
    }

    switch (detection.type) {
      case ImportFileType.roster:
        await _offerExistingClassImporter(
          file: file,
          title: 'Student roster detected',
          destination: 'Students',
          routeForClass: AppRoutes.osClassStudents,
        );
      case ImportFileType.examResults:
        await _offerExistingClassImporter(
          file: file,
          title: 'Grade or exam file detected',
          destination: 'Exams',
          routeForClass: AppRoutes.osClassExams,
        );
      case ImportFileType.calendar:
      case ImportFileType.timetable:
      case ImportFileType.unknown:
        final destination = await _chooseImportDestination();
        if (destination == null || !mounted) return;
        switch (destination) {
          case _InboxDestination.classSchedule:
            await _importClassSchedule(file);
          case _InboxDestination.schoolCalendar:
            await _importSchoolCalendar(file);
        }
    }
  }

  Future<void> _confirmAndImportWeeklyTimetable(
    _InboxPickedFile file,
    int count,
  ) async {
    final saved = await confirmTimetableImport(context, filename: file.name, bytes: file.bytes);
    if (saved == null) return;
    if (!mounted) return;
    _showFeedback(
      'Imported ${saved.classes.length} teaching periods. '
      'Open Teacher Home to see Now / Next / Following.',
      tone: WorkspaceFeedbackTone.success,
      title: 'Timetable imported',
    );
  }

  Future<void> _offerExistingClassImporter({
    required _InboxPickedFile file,
    required String title,
    required String destination,
    required String Function(String) routeForClass,
  }) async {
    final handoffKey = destination.toLowerCase().contains('student')
        ? 'roster'
        : 'exams';
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(
          'GradeFlow recognised "${file.name}" as a $destination file. '
          'Choose the target class to continue. Your file bytes are staged in '
          'memory so you do not have to upload it again until you confirm.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Open $destination'),
          ),
        ],
      ),
    );
    if (open != true || !mounted) return;
    final selected = await _chooseClass();
    if (selected == null || !mounted) return;
    KnowledgeHubHandoff.stage(
      PendingKnowledgeHubFile(
        name: file.name,
        bytes: file.bytes,
        destination: handoffKey,
      ),
    );
    context.go(routeForClass(selected.classId));
  }

  Future<_InboxDestination?> _chooseImportDestination() {
    return showDialog<_InboxDestination>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('What are you importing?'),
        content: const Text(
          'Choose the current supported import type. InstructOS will still detect the file and show a preview before saving.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(
              ctx,
              _InboxDestination.schoolCalendar,
            ),
            icon: const Icon(Icons.calendar_month_rounded),
            label: const Text('School calendar'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(
              ctx,
              _InboxDestination.classSchedule,
            ),
            icon: const Icon(Icons.event_note_rounded),
            label: const Text('Class schedule'),
          ),
        ],
      ),
    );
  }

  Future<_InboxPickedFile?> _pickInboxFile(
    _InboxDestination? destination,
  ) async {
    switch (_source) {
      case _InboxSource.computer:
        final picked = await FilePicker.platform.pickFiles(
          withData: true,
          type: FileType.custom,
          allowedExtensions: destination == null
              ? const ['csv', 'xlsx', 'docx', 'ics']
              : _allowedExtensions(destination),
        );
        final file = picked?.files.single;
        final bytes = file?.bytes;
        if (file == null || bytes == null) return null;
        return _InboxPickedFile(name: file.name, bytes: bytes);
      case _InboxSource.drive:
        if (!await _ensureDriveReady()) return null;
        final drive = context.read<GoogleDriveService>();
        final picked = await showDialog<DriveFile>(
          context: context,
          builder: (ctx) => DriveFilePickerDialog(
            driveService: drive,
            allowedExtensions: destination == null
              ? const ['csv', 'xlsx', 'docx', 'ics']
              : _allowedExtensions(destination),
            title: destination == null
                ? 'Inspect a school document'
                : _driveTitle(destination),
          ),
        );
        if (picked == null) return null;
        final bytes = await drive.downloadFileBytesFor(
          picked,
          preferredExportMimeType: GoogleDriveService.exportXlsxMimeType,
        );
        return _InboxPickedFile(name: picked.name, bytes: bytes);
    }
  }

  List<String> _allowedExtensions(_InboxDestination destination) {
    switch (destination) {
      case _InboxDestination.classSchedule:
        return const ['xlsx', 'csv', 'docx'];
      case _InboxDestination.schoolCalendar:
        return const ['xlsx', 'csv', 'ics'];
    }
  }

  String _driveTitle(_InboxDestination destination) {
    switch (destination) {
      case _InboxDestination.classSchedule:
        return 'Import class schedule from Google Drive';
      case _InboxDestination.schoolCalendar:
        return 'Import school calendar from Google Drive';
    }
  }

  Future<bool> _ensureDriveReady() async {
    final result = await context
        .read<GoogleAuthService>()
        .ensureAccessTokenDetailed(interactive: true);
    if (!mounted) return result.ok;
    if (!result.ok) {
      _showFeedback(
        result.userMessage(),
        tone: WorkspaceFeedbackTone.warning,
        title: 'Drive sign-in',
      );
      return false;
    }
    return true;
  }

  Future<void> _importClassSchedule(_InboxPickedFile file) async {
    if (!await _enforceImportType(
      bytes: file.bytes,
      filename: file.name,
      allowed: {ImportFileType.calendar, ImportFileType.timetable},
      destinationLabel: 'Class schedule',
    )) {
      return;
    }

    final classItem = await _chooseClass();
    if (classItem == null || !mounted) return;

    final items = _classScheduleService.parseFromBytes(file.bytes);
    if (items.isEmpty) {
      await _showImportProblem(
        title: 'No schedule detected',
        message:
            'Could not detect schedule rows in "${file.name}". Try a CSV, Excel, or Word table with clear date/title or week/topic columns.',
      );
      return;
    }

    final confirmed = await _confirmClassScheduleImport(
      classItem: classItem,
      file: file,
      items: items,
    );
    if (confirmed != true || !mounted) return;

    final userId = _storageUserId(context.read<AuthService>());
    if (userId == null) return;
    await _classScheduleService.save(
      classItem.classId,
      items,
      userId: userId,
    );
    _showFeedback(
      'Saved ${items.length} schedule item${items.length == 1 ? '' : 's'} for ${classItem.className}.',
      tone: WorkspaceFeedbackTone.success,
      title: 'Class schedule imported',
    );
  }

  Future<void> _importSchoolCalendar(_InboxPickedFile file) async {
    if (!await _enforceImportType(
      bytes: file.bytes,
      filename: file.name,
      allowed: {ImportFileType.calendar},
      destinationLabel: 'School calendar',
    )) {
      return;
    }

    final result = parseSchoolCalendarInboxImport(
      file.bytes,
      filename: file.name,
    );
    if (result.events.isEmpty) {
      await _showImportProblem(
        title: 'No calendar events detected',
        message:
            'Could not detect school calendar events in "${file.name}". Try a CSV, Excel, or ICS file with dates and event titles.',
      );
      return;
    }

    final confirmed = await _confirmSchoolCalendarImport(
      file: file,
      result: result,
    );
    if (confirmed != true || !mounted) return;

    final userId = _storageUserId(context.read<AuthService>());
    if (userId == null) return;
    final merged = await _appendCalendarEvents(userId: userId, events: result.events);
    _showFeedback(
      merged.added == 0
          ? 'Nothing new to import. ${merged.skipped} event${merged.skipped == 1 ? '' : 's'} already in Planner.'
          : 'Added ${merged.added} calendar event${merged.added == 1 ? '' : 's'} to Planner'
              '${merged.skipped == 0 ? '.' : ' (${merged.skipped} duplicate${merged.skipped == 1 ? '' : 's'} skipped).'}',
      tone: merged.added == 0
          ? WorkspaceFeedbackTone.info
          : WorkspaceFeedbackTone.success,
      title: merged.added == 0 ? 'Calendar already imported' : 'School calendar imported',
    );
  }

  Future<SchoolCalendarReminderMerge> _appendCalendarEvents({
    required String userId,
    required List<SchoolCalendarInboxEvent> events,
  }) async {
    final existing = await _dashboardPreferencesService.readSyncedReminders(
      userId: userId,
      legacyKey: _legacyRemindersPrefsKey,
      migrationFlagKey: _remindersMigrationFlagKey,
    );
    final merge = mergeSchoolCalendarReminders(
      existing: existing,
      events: events,
    );
    if (merge.added > 0) {
      await _dashboardPreferencesService.writeSyncedReminders(
        userId: userId,
        items: merge.items,
      );
    }
    return merge;
  }

  Future<Class?> _chooseClass() async {
    final auth = context.read<AuthService>();
    final classService = context.read<ClassService>();
    final user = auth.currentUser;
    if (user != null && classService.activeClasses.isEmpty) {
      await classService.loadClasses(user.userId);
    }
    if (!mounted) return null;
    final classes = classService.activeClasses;
    if (classes.isEmpty) {
      await _showImportProblem(
        title: 'No class available',
        message: 'Create or restore a class before importing a class schedule.',
      );
      return null;
    }
    if (classes.length == 1) return classes.first;
    return showDialog<Class>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Choose class'),
        children: [
          for (final classItem in classes)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, classItem),
              child: Text(classItem.className),
            ),
        ],
      ),
    );
  }

  Future<bool> _enforceImportType({
    required Uint8List bytes,
    required String filename,
    required Set<ImportFileType> allowed,
    required String destinationLabel,
  }) async {
    final detection =
        FileImportService().detectFileType(bytes, filename: filename);
    if (allowed.contains(detection.type) ||
        detection.type == ImportFileType.unknown) {
      return true;
    }
    await _showImportProblem(
      title: 'Wrong import destination',
      message:
          '${detection.message}\n\nThis import is for $destinationLabel.\n\n${detection.suggestion}',
    );
    return false;
  }

  Future<bool?> _confirmClassScheduleImport({
    required Class classItem,
    required _InboxPickedFile file,
    required List<ClassScheduleItem> items,
  }) {
    final dateItems = items.where((i) => i.date != null).toList();
    DateTime? start;
    DateTime? end;
    if (dateItems.isNotEmpty) {
      start =
          dateItems.map((e) => e.date!).reduce((a, b) => a.isBefore(b) ? a : b);
      end =
          dateItems.map((e) => e.date!).reduce((a, b) => a.isAfter(b) ? a : b);
    }

    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import class schedule'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Class: ${classItem.className}'),
                Text('File: ${file.name}'),
                const SizedBox(height: WorkspaceSpacing.sm),
                Text('Items found: ${items.length}'),
                if (start != null && end != null)
                  Text(
                      'Date range: ${_formatDate(start)} - ${_formatDate(end)}'),
                const SizedBox(height: WorkspaceSpacing.md),
                Text(
                  'Preview',
                  style: context.textStyles.titleSmall?.semiBold,
                ),
                const SizedBox(height: WorkspaceSpacing.xs),
                for (final item in items.take(6))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: item.details.isEmpty
                        ? null
                        : Text(
                            item.details.values.take(2).join(' - '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    leading: Text(_scheduleWhen(item)),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _confirmSchoolCalendarImport({
    required _InboxPickedFile file,
    required SchoolCalendarInboxImport result,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import school calendar'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('File: ${file.name}'),
                Text('Events found: ${result.events.length}'),
                const SizedBox(height: WorkspaceSpacing.md),
                Text(
                  'Preview',
                  style: context.textStyles.titleSmall?.semiBold,
                ),
                const SizedBox(height: WorkspaceSpacing.xs),
                for (final event in result.events.take(8))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Text(_formatDate(event.date)),
                    title: Text(
                      event.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: event.details == null
                        ? null
                        : Text(
                            event.details!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
  }

  Future<void> _showImportProblem({
    required String title,
    required String message,
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SelectableText(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showFeedback(
    String message, {
    WorkspaceFeedbackTone tone = WorkspaceFeedbackTone.info,
    String? title,
  }) {
    if (!mounted) return;
    showWorkspaceSnackBar(
      context,
      message: message,
      tone: tone,
      title: title,
    );
  }

  String _scheduleWhen(ClassScheduleItem item) {
    if (item.date != null) return _formatDate(item.date!);
    if (item.week != null) return 'W${item.week}';
    return '';
  }

  String _formatDate(DateTime value) {
    final y = value.year.toString().padLeft(4, '0');
    final m = value.month.toString().padLeft(2, '0');
    final d = value.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final userId = _storageUserId(auth);
    final dark = context.isDark;

    final showWallpaper =
        TeacherAppearanceOverlay.showsWorkspaceWallpaper(context);

    return Scaffold(
      backgroundColor: showWallpaper
          ? Colors.transparent
          : OSColors.appBackground(dark),
      body: SafeArea(
        bottom: false,
        child: userId == null
            ? const WorkspaceLoadingState(
                title: 'Restoring workspace',
                subtitle: 'Preparing the School Knowledge Hub.',
              )
            : CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 172),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate.fixed([
                        if (showWallpaper)
                          _HubGlassCard(
                            padding: const EdgeInsets.all(20),
                            child: _KnowledgeHubHeader(
                              busy: _busy,
                              onBack: () => context.go(AppRoutes.osHome),
                            ),
                          )
                        else
                          _KnowledgeHubHeader(
                            busy: _busy,
                            onBack: () => context.go(AppRoutes.osHome),
                          ),
                        const SizedBox(height: 28),
                        _KnowledgeHubContent(
                          busy: _busy,
                          isDraggingFile: _isDraggingFile,
                          preview: _lastPreview,
                          onInspectPreview: _lastPreview == null || _busy
                              ? null
                              : () => _inspectPickedSchoolFile(_lastPreview!.file),
                          onUploadFromComputer: _busy
                              ? null
                              : () => _chooseSourceAndRun(
                                    _InboxSource.computer,
                                  ),
                          onUploadFromDrive: _busy
                              ? null
                              : () => _chooseSourceAndRun(
                                    _InboxSource.drive,
                                  ),
                        ),
                        const SizedBox(height: 24),
                        const _InboxPermissionBanner(),
                      ]),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

@visibleForTesting
SchoolCalendarInboxImport parseSchoolCalendarInboxImport(
  Uint8List bytes, {
  required String filename,
}) {
  final service = FileImportService();
  final lowerName = filename.toLowerCase();
  if (lowerName.endsWith('.ics')) {
    final events = service
        .parseIcs(bytes)
        .where((event) => event.summary.trim().isNotEmpty)
        .map(
          (event) => SchoolCalendarInboxEvent(
            title: event.summary.trim(),
            date: event.start,
            details: event.location?.trim().isEmpty ?? true
                ? null
                : event.location!.trim(),
          ),
        )
        .toList();
    return SchoolCalendarInboxImport(events: events);
  }

  final rows = _rowsFromInboxBytes(bytes, filename: filename);
  if (rows.isEmpty) return const SchoolCalendarInboxImport(events: []);
  final headerRowIndex = _pickLikelyCalendarHeaderRow(rows);
  final header = rows[headerRowIndex].map(_normalizeCalendarToken).toList();
  final dateIdx = _findHeaderIndex(header, ['date', 'day']);
  final titleIdx = _findHeaderIndex(
    header,
    ['title', 'event', 'subject', 'description', 'task', 'content'],
  );
  final detailsIdx = _findHeaderIndex(
    header,
    ['details', 'detail', 'notes', 'note', 'remarks', 'memo', 'location'],
  );
  final timeIdx = _findHeaderIndex(header, ['time', 'start', 'start time']);
  final yearGuess = _inferYearFromFilename(filename) ?? DateTime.now().year;

  if (dateIdx != -1 && titleIdx != -1) {
    final events = <SchoolCalendarInboxEvent>[];
    for (var i = headerRowIndex + 1; i < rows.length; i++) {
      final row = rows[i];
      String cell(int index) =>
          index != -1 && index < row.length ? row[index].trim() : '';
      final dateValue = cell(dateIdx);
      final title = cell(titleIdx);
      if (dateValue.isEmpty || title.isEmpty) continue;
      var date = _parseDateFlexible(dateValue);
      if (date == null) continue;
      final time = _parseTimeFlexible(cell(timeIdx));
      if (time != null) {
        date =
            DateTime(date.year, date.month, date.day, time.hour, time.minute);
      }
      final details = cell(detailsIdx);
      events.add(
        SchoolCalendarInboxEvent(
          title: title,
          date: date,
          details: details.isEmpty ? null : details,
        ),
      );
    }
    if (events.isNotEmpty || !filename.toLowerCase().endsWith('.csv')) {
      return SchoolCalendarInboxImport(events: events);
    }
    return SchoolCalendarInboxImport(
      events: _parseSimpleCsvCalendar(bytes),
    );
  }

  final monthIdx = _findMonthColumn(rows, headerRowIndex, header);
  final eventIdx = _findEventColumn(rows, headerRowIndex, header);
  if (monthIdx == -1 || eventIdx == -1) {
    return const SchoolCalendarInboxImport(events: []);
  }

  var lastMonthToken = '';
  final events = <SchoolCalendarInboxEvent>[];
  for (var i = headerRowIndex + 1; i < rows.length; i++) {
    final row = rows[i];
    String cell(int index) =>
        index != -1 && index < row.length ? row[index].trim() : '';
    final monthToken = cell(monthIdx);
    if (monthToken.isNotEmpty) lastMonthToken = monthToken;
    final eventCell = cell(eventIdx);
    if (eventCell.isEmpty) continue;
    final monthNumber = _monthFromToken(lastMonthToken);
    final pieces = eventCell
        .split(RegExp(r'\r?\n'))
        .expand((line) => line.split(RegExp(r'\s{2,}')))
        .map((piece) => piece.trim())
        .where((piece) => piece.isNotEmpty);
    for (final piece in pieces) {
      final parsed = _parseDateEventPiece(
        piece,
        year: yearGuess,
        month: monthNumber,
      );
      if (parsed != null) events.add(parsed);
    }
  }
  return SchoolCalendarInboxImport(events: events);
}

List<SchoolCalendarInboxEvent> _parseSimpleCsvCalendar(Uint8List bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  final lines = const LineSplitter()
      .convert(text)
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList(growable: false);
  if (lines.length < 2) return const [];
  final header = lines.first
      .split(',')
      .map(_normalizeCalendarToken)
      .toList(growable: false);
  final dateIdx = _findHeaderIndex(header, ['date', 'day']);
  final titleIdx = _findHeaderIndex(header, ['title', 'event']);
  final detailsIdx = _findHeaderIndex(header, ['details', 'notes', 'location']);
  if (dateIdx == -1 || titleIdx == -1) return const [];
  final events = <SchoolCalendarInboxEvent>[];
  for (final line in lines.skip(1)) {
    final cells = line.split(',').map((cell) => cell.trim()).toList();
    if (dateIdx >= cells.length || titleIdx >= cells.length) continue;
    final date = _parseDateFlexible(cells[dateIdx]);
    final title = cells[titleIdx];
    if (date == null || title.isEmpty) continue;
    final details =
        detailsIdx != -1 && detailsIdx < cells.length ? cells[detailsIdx] : '';
    events.add(
      SchoolCalendarInboxEvent(
        title: title,
        date: date,
        details: details.isEmpty ? null : details,
      ),
    );
  }
  return events;
}

List<List<String>> _rowsFromInboxBytes(
  Uint8List bytes, {
  required String filename,
}) {
  if (filename.toLowerCase().endsWith('.csv')) {
    final text = utf8.decode(bytes, allowMalformed: true);
    return const CsvToListConverter()
        .convert(text)
        .map(
          (row) => row
              .map((cell) => cell?.toString().trim() ?? '')
              .toList(growable: false),
        )
        .toList(growable: false);
  }
  return FileImportService().rowsFromAnyBytes(bytes);
}

/// Preview-safe merge: importing the same school calendar again must not
/// duplicate reminders or reset the completion state of existing entries.
/// Class-specific reminders are never used to suppress school-wide events.
@visibleForTesting
SchoolCalendarReminderMerge mergeSchoolCalendarReminders({
  required List<dynamic> existing,
  required List<SchoolCalendarInboxEvent> events,
}) {
  String? identity(String title, DateTime date) {
    final normalized = title.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    if (normalized.isEmpty) return null;
    return '${date.millisecondsSinceEpoch}:$normalized';
  }

  final known = <String>{};
  final combined = <Object?>[...existing];
  for (final item in existing) {
    if (item is! Map) continue;
    final classIds = item['classIds'];
    if (classIds is List && classIds.isNotEmpty) continue;
    final title = item['text'];
    final timestamp = item['timestamp'];
    if (title is! String || timestamp is! String) continue;
    final date = DateTime.tryParse(timestamp);
    if (date == null) continue;
    final key = identity(title, date);
    if (key != null) known.add(key);
  }

  var added = 0;
  var skipped = 0;
  for (final event in events) {
    final key = identity(event.title, event.date);
    if (key == null || !known.add(key)) {
      skipped++;
      continue;
    }
    combined.add(<String, Object?>{
      'text': event.title.trim(),
      'timestamp': event.date.toIso8601String(),
      'done': false,
      'classIds': const <String>[],
    });
    added++;
  }
  return SchoolCalendarReminderMerge(
    items: combined,
    added: added,
    skipped: skipped,
  );
}

class SchoolCalendarReminderMerge {
  const SchoolCalendarReminderMerge({
    required this.items,
    required this.added,
    required this.skipped,
  });

  final List<Object?> items;
  final int added;
  final int skipped;
}

class SchoolCalendarInboxImport {
  const SchoolCalendarInboxImport({required this.events});

  final List<SchoolCalendarInboxEvent> events;
}

class SchoolCalendarInboxEvent {
  const SchoolCalendarInboxEvent({
    required this.title,
    required this.date,
    this.details,
  });

  final String title;
  final DateTime date;
  final String? details;
}

class _InboxPickedFile {
  const _InboxPickedFile({
    required this.name,
    required this.bytes,
  });

  final String name;
  final Uint8List bytes;
}

class _KnowledgeHubHeader extends StatelessWidget {
  const _KnowledgeHubHeader({
    required this.busy,
    required this.onBack,
  });

  final bool busy;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 640;
        final titleStyle = (compact
                ? context.textStyles.headlineLarge
                : context.textStyles.displaySmall)
            ?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: 0,
          height: 1.08,
        );
        final title = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                'School Knowledge Hub',
                style: titleStyle,
              ),
            ),
            const SizedBox(width: WorkspaceSpacing.sm),
            Icon(
              Icons.auto_awesome_rounded,
              color: Theme.of(context).colorScheme.primary,
              size: compact ? 24 : 28,
            ),
          ],
        );
        final subtitle = Text(
          'Upload and connect school data to power smarter insights, planning, and support.',
          style: (compact
                  ? context.textStyles.bodyLarge
                  : context.textStyles.titleMedium)
              ?.copyWith(
            color: OSColors.textSecondary(dark),
            height: 1.35,
            fontWeight: FontWeight.w500,
          ),
        );
        final leading = IconButton(
          tooltip: 'Back home',
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back_rounded),
          style: WorkspaceButtonStyles.icon(context),
        );
        final status = busy
            ? const SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator.adaptive(),
              )
            : const _ImportReviewPill();

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  leading,
                  const Spacer(),
                  status,
                ],
              ),
              const SizedBox(height: WorkspaceSpacing.md),
              title,
              const SizedBox(height: WorkspaceSpacing.md),
              subtitle,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            leading,
            const SizedBox(width: WorkspaceSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  const SizedBox(height: WorkspaceSpacing.xs),
                  subtitle,
                ],
              ),
            ),
            const SizedBox(width: WorkspaceSpacing.md),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: status,
            ),
          ],
        );
      },
    );
  }
}

class _InboxPreviewSnapshot {
  const _InboxPreviewSnapshot({
    required this.file,
    required this.detectedLabel,
    required this.summary,
  });

  final _InboxPickedFile file;
  final String detectedLabel;
  final String summary;
}

class _KnowledgeHubContent extends StatelessWidget {
  const _KnowledgeHubContent({
    required this.busy,
    required this.isDraggingFile,
    required this.preview,
    required this.onInspectPreview,
    required this.onUploadFromComputer,
    required this.onUploadFromDrive,
  });

  final bool busy;
  final bool isDraggingFile;
  final _InboxPreviewSnapshot? preview;
  final VoidCallback? onInspectPreview;
  final VoidCallback? onUploadFromComputer;
  final VoidCallback? onUploadFromDrive;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 980;
        final main = _AddSchoolDataCard(
          busy: busy,
          isDraggingFile: isDraggingFile,
          onUploadFromComputer: onUploadFromComputer,
          onUploadFromDrive: onUploadFromDrive,
        );
        final side = Column(
          children: [
            _InboxPreviewCard(
              preview: preview,
              onInspect: onInspectPreview,
            ),
            const SizedBox(height: WorkspaceSpacing.lg),
            const _SchoolSharedFolderCard(),
          ],
        );

        if (!desktop) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              main,
              const SizedBox(height: WorkspaceSpacing.lg),
              side,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 7, child: main),
            const SizedBox(width: 22),
            Expanded(flex: 5, child: side),
          ],
        );
      },
    );
  }
}

class _AddSchoolDataCard extends StatelessWidget {
  const _AddSchoolDataCard({
    required this.busy,
    required this.isDraggingFile,
    required this.onUploadFromComputer,
    required this.onUploadFromDrive,
  });

  final bool busy;
  final bool isDraggingFile;
  final VoidCallback? onUploadFromComputer;
  final VoidCallback? onUploadFromDrive;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    return _HubGlassCard(
      borderColor: accent.withValues(alpha: dark ? 0.44 : 0.30),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 560;
              final header = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _HubIconBadge(
                    icon: Icons.cloud_upload_outlined,
                    accent: accent,
                    large: true,
                  ),
                  const SizedBox(width: WorkspaceSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Add school data',
                          style: context.textStyles.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0,
                          ),
                        ),
                        const SizedBox(height: WorkspaceSpacing.xs),
                        Text(
                          'Choose a source to get started. InstructOS will detect what it likely is, show a preview, and you confirm before anything is imported.',
                          style: context.textStyles.bodyMedium?.copyWith(
                            color: OSColors.textSecondary(dark),
                            height: 1.42,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
              final reassurance = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    size: 18,
                    color: OSColors.textSecondary(dark),
                  ),
                  const SizedBox(width: WorkspaceSpacing.xs),
                  Flexible(
                    child: Text(
                      'Nothing is saved until you review and confirm.',
                      style: context.textStyles.bodySmall?.copyWith(
                        color: OSColors.textSecondary(dark),
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              );
              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    header,
                    const SizedBox(height: WorkspaceSpacing.md),
                    reassurance,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: header),
                  const SizedBox(width: WorkspaceSpacing.lg),
                  SizedBox(width: 156, child: reassurance),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                key: const ValueKey('kh-dest-timetable'),
                avatar: const Icon(Icons.schedule_rounded, size: 16),
                label: const Text('Weekly teaching schedule - Home & Planner'),
                onPressed: busy ? null : onUploadFromComputer,
              ),
              ActionChip(
                key: const ValueKey('kh-dest-events'),
                avatar: const Icon(Icons.event_note_rounded, size: 16),
                label: const Text('Term dates & events - Planner'),
                onPressed: busy ? null : onUploadFromComputer,
              ),
              ActionChip(
                key: const ValueKey('kh-dest-pupils'),
                avatar: const Icon(Icons.people_outline_rounded, size: 16),
                label: const Text('Class list file - Students'),
                onPressed: busy ? null : onUploadFromComputer,
              ),
              ActionChip(
                key: const ValueKey('kh-dest-marks'),
                avatar: const Icon(Icons.grading_rounded, size: 16),
                label: const Text('Assessment sheet - Gradebook'),
                onPressed: busy ? null : onUploadFromComputer,
              ),
            ],
          ),
          const SizedBox(height: 22),
          _SourceCardsGrid(
            busy: busy,
            isDraggingFile: isDraggingFile,
            onUploadFromComputer: onUploadFromComputer,
            onUploadFromDrive: onUploadFromDrive,
          ),
          const SizedBox(height: 28),
          Divider(
            height: 1,
            color: Theme.of(context).colorScheme.outline.withValues(
                  alpha: dark ? 0.22 : 0.18,
                ),
          ),
          const SizedBox(height: WorkspaceSpacing.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: accent,
              ),
              const SizedBox(width: WorkspaceSpacing.sm),
              Expanded(
                child: Text(
                  "We'll detect what it is, show a preview, and you confirm what to import.",
                  style: context.textStyles.bodyMedium?.copyWith(
                    color: OSColors.textSecondary(dark),
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(width: WorkspaceSpacing.sm),
              OutlinedButton.icon(
                key: const ValueKey('knowledge-hub-calendar-btn'),
                onPressed: () {
                  final uid = context.read<AuthService>().currentUser?.userId;
                  if (uid == null) return;
                  showAcademicCalendarDialog(context, userId: uid);
                },
                icon: const Icon(Icons.date_range_outlined, size: 16),
                label: const Text('Grading cycle dates'),
                style: WorkspaceButtonStyles.outlined(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SourceCardsGrid extends StatelessWidget {
  const _SourceCardsGrid({
    required this.busy,
    required this.isDraggingFile,
    required this.onUploadFromComputer,
    required this.onUploadFromDrive,
  });

  final bool busy;
  final bool isDraggingFile;
  final VoidCallback? onUploadFromComputer;
  final VoidCallback? onUploadFromDrive;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 720 ? 3 : (width >= 460 ? 2 : 1);
        final cards = [
          _SourceOptionCard(
            icon: Icons.desktop_windows_rounded,
            title: 'Upload from computer',
            subtitle: 'Upload CSV, Excel, Word, or ICS files up to 250 MB.',
            buttonLabel: 'Choose file',
            accent: Theme.of(context).colorScheme.primary,
            emphasized: true,
            onPressed: onUploadFromComputer,
            busy: busy,
          ),
          _SourceOptionCard(
            icon: Icons.change_history_rounded,
            title: 'Choose from Google Drive',
            subtitle: 'Browse and select files from your Drive.',
            buttonLabel: 'Choose from Drive',
            accent: OSColors.green,
            onPressed: onUploadFromDrive,
          ),
          _SourceOptionCard(
            icon: Icons.upload_rounded,
            title: isDraggingFile ? 'Drop file to inspect' : 'Drag & drop files',
            subtitle: isDraggingFile
                ? 'Release to detect and preview your file.'
                : 'Drag CSV, Excel, Word, or ICS files onto this page.',
            buttonLabel: 'Browse files',
            accent: OSColors.cyan,
            emphasized: isDraggingFile,
            onPressed: onUploadFromComputer,
          ),
        ];

        if (columns == 1) {
          return Column(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                cards[i],
                if (i != cards.length - 1)
                  const SizedBox(height: WorkspaceSpacing.md),
              ],
            ],
          );
        }

        return GridView.count(
          crossAxisCount: columns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: WorkspaceSpacing.md,
          mainAxisSpacing: WorkspaceSpacing.md,
          childAspectRatio: columns == 3 ? 0.78 : 1.04,
          children: cards,
        );
      },
    );
  }
}

class _SourceOptionCard extends StatelessWidget {
  const _SourceOptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.accent,
    required this.onPressed,
    this.emphasized = false,
    this.busy = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final Color accent;
  final VoidCallback? onPressed;
  final bool emphasized;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final theme = Theme.of(context);
    final compact = MediaQuery.sizeOf(context).width < 520;
    final buttonStyle = emphasized
        ? FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white.withValues(alpha: 0.55),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          )
        : WorkspaceButtonStyles.outlined(context);
    final button = SizedBox(
      width: double.infinity,
      child: emphasized
          ? FilledButton(
              onPressed: onPressed,
              style: buttonStyle,
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(buttonLabel),
            )
          : OutlinedButton(
              onPressed: onPressed,
              style: buttonStyle,
              child: Text(buttonLabel),
            ),
    );

    final body = compact
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _HubIconBadge(
                icon: icon,
                accent: accent,
                filled: emphasized,
              ),
              const SizedBox(width: WorkspaceSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: context.textStyles.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0,
                        height: 1.22,
                      ),
                    ),
                    const SizedBox(height: WorkspaceSpacing.xs),
                    Text(
                      subtitle,
                      style: context.textStyles.bodySmall?.copyWith(
                        color: OSColors.textSecondary(dark),
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: WorkspaceSpacing.md),
                    button,
                  ],
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _HubIconBadge(
                icon: icon,
                accent: accent,
                large: true,
                filled: emphasized,
              ),
              const SizedBox(height: 24),
              Text(
                title,
                textAlign: TextAlign.center,
                style: context.textStyles.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0,
                  height: 1.22,
                ),
              ),
              const SizedBox(height: WorkspaceSpacing.md),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: context.textStyles.bodySmall?.copyWith(
                  color: OSColors.textSecondary(dark),
                  height: 1.42,
                ),
              ),
              const SizedBox(height: WorkspaceSpacing.md),
              button,
            ],
          );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: Color.lerp(
          theme.colorScheme.surface,
          accent,
          dark ? 0.10 : 0.06,
        )!
            .withValues(alpha: dark ? 0.52 : 0.74),
        border: Border.all(
          color: accent.withValues(alpha: dark ? 0.30 : 0.22),
        ),
      ),
      child: Padding(
        padding: compact
            ? const EdgeInsets.all(14)
            : const EdgeInsets.fromLTRB(18, 22, 18, 18),
        child: body,
      ),
    );
  }
}

class _InboxPreviewCard extends StatelessWidget {
  const _InboxPreviewCard({
    this.preview,
    this.onInspect,
  });

  final _InboxPreviewSnapshot? preview;
  final VoidCallback? onInspect;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return _HubGlassCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _HubIconBadge(
                icon: Icons.visibility_outlined,
                accent: OSColors.indigo,
                large: true,
                filled: true,
              ),
              const SizedBox(width: WorkspaceSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Preview',
                      style: context.textStyles.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: WorkspaceSpacing.xxs),
                    Text(
                      'See a quick preview before you confirm.',
                      style: context.textStyles.bodyMedium?.copyWith(
                        color: OSColors.textSecondary(dark),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: WorkspaceSpacing.lg),
          if (preview == null)
            const _PreviewEmptyState()
          else
            Container(
              key: const ValueKey('kh-live-preview'),
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.35),
                ),
                color: OSColors.surface(dark).withValues(alpha: dark ? 0.38 : 0.72),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.insert_drive_file_outlined, size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          preview!.file.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textStyles.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _SmallOutlinedPill(
                    label: preview!.detectedLabel,
                    accent: Theme.of(context).colorScheme.primary,
                    dense: true,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    preview!.summary,
                    style: context.textStyles.bodySmall?.copyWith(
                      color: OSColors.textSecondary(dark),
                    ),
                  ),
                  if (onInspect != null) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: onInspect,
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text('Review & import'),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: WorkspaceSpacing.md),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface.withValues(
                    alpha: dark ? 0.34 : 0.62,
                  ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).colorScheme.outline.withValues(
                      alpha: 0.14,
                    ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  size: 18,
                  color: OSColors.textSecondary(dark),
                ),
                const SizedBox(width: WorkspaceSpacing.sm),
                Expanded(
                  child: Text(
                    'Nothing is saved until you review and confirm.',
                    style: context.textStyles.bodySmall?.copyWith(
                      color: OSColors.textSecondary(dark),
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewEmptyState extends StatelessWidget {
  const _PreviewEmptyState();

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final line = Theme.of(context).colorScheme.outline.withValues(
          alpha: dark ? 0.16 : 0.22,
        );
    return Container(
      height: 178,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: line),
        color: OSColors.surface(dark).withValues(alpha: dark ? 0.30 : 0.54),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _PreviewGridPainter(line),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.description_outlined,
                  size: 42,
                  color: OSColors.textSecondary(dark),
                ),
                const SizedBox(height: WorkspaceSpacing.sm),
                Text(
                  'Choose a file to preview',
                  style: context.textStyles.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: WorkspaceSpacing.xs),
                Text(
                  'A preview of your data will appear here.',
                  style: context.textStyles.bodySmall?.copyWith(
                    color: OSColors.textSecondary(dark),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SchoolSharedFolderCard extends StatelessWidget {
  const _SchoolSharedFolderCard();

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final staffSpace = Provider.of<StaffSpaceService?>(context);
    final hasAccess = staffSpace?.hasAccess ?? false;
    final docs = hasAccess
        ? staffSpace!.documents
        : const <CanonicalStaffDocument>[];

    return _HubGlassCard(
      key: const ValueKey('kh-school-shared-folder'),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _HubIconBadge(
                icon: Icons.folder_shared_outlined,
                accent: OSColors.blue,
              ),
              const SizedBox(width: WorkspaceSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'School shared folder',
                      style: context.textStyles.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: WorkspaceSpacing.xs),
                    Text(
                      hasAccess
                          ? 'Authorized school PDFs synced across notices, departments, and classes.'
                          : 'Access approved shared resources like calendars, policies, worksheets, and teaching docs.',
                      style: context.textStyles.bodyMedium?.copyWith(
                        color: OSColors.textSecondary(dark),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              if (staffSpace != null && staffSpace.canPublishDocuments) ...[
                const SizedBox(width: WorkspaceSpacing.sm),
                FilledButton.icon(
                  key: const ValueKey('kh-publish-pdf-btn'),
                  onPressed: () => showPublishStaffDocumentDialog(
                    context,
                    service: staffSpace,
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 16),
                  label: const Text('Publish PDF'),
                ),
              ] else if (hasAccess) ...[
                const SizedBox(width: WorkspaceSpacing.sm),
                _SmallOutlinedPill(
                  label: '${docs.length} PDF${docs.length == 1 ? '' : 's'}',
                  accent: OSColors.green,
                  dense: true,
                ),
              ],
            ],
          ),
          const SizedBox(height: WorkspaceSpacing.md),
          if (hasAccess && docs.isNotEmpty) ...[
            for (var i = 0; i < docs.length && i < 6; i++) ...[
              Container(
                key: ValueKey('kh-shared-doc-${docs[i].docId}'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: OSColors.surface(dark).withValues(alpha: dark ? 0.34 : 0.65),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.16),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.picture_as_pdf_outlined, size: 20, color: OSColors.blue),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            docs[i].displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textStyles.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${docs[i].audienceDisplayLabel} · ${docs[i].rawFileName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textStyles.bodySmall?.copyWith(
                              color: OSColors.textSecondary(dark),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () =>
                          showCanonicalDocumentReaderModal(context, docs[i]),
                      child: const Text('Open PDF'),
                    ),
                  ],
                ),
              ),
              if (i != docs.length - 1 && i < 5) const SizedBox(height: 8),
            ],
            if (docs.length > 6) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => context.go(AppRoutes.communication),
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: Text('View all ${docs.length} documents in Communication'),
              ),
            ],
          ] else if (hasAccess) ...[
            Text(
              'No shared school documents published yet.',
              style: context.textStyles.bodyMedium?.copyWith(
                color: OSColors.textSecondary(dark),
              ),
            ),
          ] else ...[
            const Wrap(
              spacing: WorkspaceSpacing.xs,
              runSpacing: WorkspaceSpacing.xs,
              children: [
                _ResourceChip(label: 'Calendars'),
                _ResourceChip(label: 'Quizzes'),
                _ResourceChip(label: 'Worksheets'),
                _ResourceChip(label: 'Rosters'),
                _ResourceChip(label: 'Teaching docs'),
              ],
            ),
          ],
          const SizedBox(height: WorkspaceSpacing.md),
          Divider(
            height: 1,
            color: Theme.of(context).colorScheme.outline.withValues(
                  alpha: dark ? 0.20 : 0.16,
                ),
          ),
          const SizedBox(height: WorkspaceSpacing.sm),
          Row(
            children: [
              Icon(
                hasAccess ? Icons.verified_user_outlined : Icons.lock_outline_rounded,
                size: 16,
                color: hasAccess ? OSColors.green : OSColors.textMuted(dark),
              ),
              const SizedBox(width: WorkspaceSpacing.xs),
              Expanded(
                child: Text(
                  hasAccess
                      ? 'Synced with your school staff permissions.'
                      : 'Visible after school staff provisioning (/communicationAccess).',
                  style: context.textStyles.bodySmall?.copyWith(
                    color: OSColors.textMuted(dark),
                    height: 1.32,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InboxPermissionBanner extends StatelessWidget {
  const _InboxPermissionBanner();

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return _HubGlassCard(
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      child: Row(
        children: [
          Icon(
            Icons.auto_awesome_rounded,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: WorkspaceSpacing.md),
          Expanded(
            child: Text(
              'Ask InstructOS can later search approved school folders — only with permission.',
              style: context.textStyles.bodyMedium?.copyWith(
                color: OSColors.textSecondary(dark),
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: WorkspaceSpacing.md),
          OutlinedButton(
            key: const ValueKey('knowledge-hub-learn-more-btn'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: const Text('School shared folders & privacy'),
                content: const Text(
                  'Files you upload from your computer or Google Drive stay scoped to your signed-in account unless your school explicitly provisions a shared folder. School-wide search stays off until approved by your administrator.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
            style: WorkspaceButtonStyles.outlined(context),
            child: const Text('Learn more'),
          ),
        ],
      ),
    );
  }
}

class _HubGlassCard extends StatelessWidget {
  const _HubGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 22,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = context.isDark;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: theme.colorScheme.surface.withValues(
          alpha: dark ? 0.48 : 0.78,
        ),
        border: Border.all(
          color: borderColor ??
              theme.colorScheme.outline.withValues(alpha: dark ? 0.26 : 0.20),
        ),
        boxShadow: WorkspaceChrome.panelShadow(context, emphasis: 0.74),
      ),
      child: child,
    );
  }
}

class _HubIconBadge extends StatelessWidget {
  const _HubIconBadge({
    required this.icon,
    required this.accent,
    this.large = false,
    this.filled = false,
  });

  final IconData icon;
  final Color accent;
  final bool large;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final size = large ? 64.0 : 42.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(large ? 16 : 12),
        color: accent.withValues(alpha: filled ? 0.24 : 0.14),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Icon(
        icon,
        color: accent,
        size: large ? 32 : 22,
      ),
    );
  }
}

class _ImportReviewPill extends StatelessWidget {
  const _ImportReviewPill();

  @override
  Widget build(BuildContext context) {
    return _SmallOutlinedPill(
      icon: Icons.lock_outline_rounded,
      label: 'Review before import',
      accent: Theme.of(context).colorScheme.primary,
    );
  }
}

class _SmallOutlinedPill extends StatelessWidget {
  const _SmallOutlinedPill({
    required this.label,
    required this.accent,
    this.icon,
    this.dense = false,
  });

  final String label;
  final Color accent;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 10 : 14,
        vertical: dense ? 7 : 10,
      ),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(dense ? 12 : 14),
        border: Border.all(color: accent.withValues(alpha: 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 17, color: accent),
            const SizedBox(width: WorkspaceSpacing.xs),
          ],
          Text(
            label,
            style: context.textStyles.labelMedium?.copyWith(
              color: accent,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ResourceChip extends StatelessWidget {
  const _ResourceChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(
              alpha: dark ? 0.38 : 0.60,
            ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.18),
        ),
      ),
      child: Text(
        label,
        style: context.textStyles.labelMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _PreviewGridPainter extends CustomPainter {
  const _PreviewGridPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const cols = 4;
    const rows = 8;
    for (var i = 1; i < cols; i++) {
      final x = size.width * i / cols;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var i = 1; i < rows; i++) {
      final y = size.height * i / rows;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PreviewGridPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

int _pickLikelyCalendarHeaderRow(List<List<String>> rows) {
  var bestIndex = 0;
  var bestScore = -1;
  for (var i = 0; i < rows.length && i < 12; i++) {
    final normalized = rows[i].map(_normalizeCalendarToken).toList();
    var score = 0;
    for (final token in normalized) {
      if (token == 'date' ||
          token == 'day' ||
          token == 'event' ||
          token == 'title' ||
          token == 'month' ||
          token == 'week' ||
          token.contains('date event')) {
        score++;
      }
    }
    if (score > bestScore) {
      bestScore = score;
      bestIndex = i;
    }
  }
  return bestIndex;
}

String _normalizeCalendarToken(String value) {
  return value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9:]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

int _findHeaderIndex(List<String> header, List<String> keys) {
  for (var i = 0; i < header.length; i++) {
    final value = header[i];
    for (final key in keys) {
      if (value == key || value.contains(key)) return i;
    }
  }
  return -1;
}

int _findMonthColumn(
  List<List<String>> rows,
  int headerRowIndex,
  List<String> header,
) {
  final explicit = _findHeaderIndex(header, ['month']);
  if (explicit != -1) return explicit;
  var bestIndex = -1;
  var bestHits = 0;
  final sampleEnd =
      rows.length < headerRowIndex + 13 ? rows.length : headerRowIndex + 13;
  final maxCols = rows.fold<int>(
    0,
    (max, row) => row.length > max ? row.length : max,
  );
  for (var col = 0; col < maxCols; col++) {
    var hits = 0;
    for (var rowIndex = headerRowIndex + 1; rowIndex < sampleEnd; rowIndex++) {
      final row = rows[rowIndex];
      if (col >= row.length) continue;
      if (_monthFromToken(row[col]) != null) hits++;
    }
    if (hits > bestHits) {
      bestHits = hits;
      bestIndex = col;
    }
  }
  return bestHits > 0 ? bestIndex : -1;
}

int _findEventColumn(
  List<List<String>> rows,
  int headerRowIndex,
  List<String> header,
) {
  final explicit = _findHeaderIndex(
    header,
    ['date: event', 'date event', 'event', 'events'],
  );
  if (explicit != -1) return explicit;
  if (rows.length <= headerRowIndex + 1) return -1;
  final sampleEnd =
      rows.length < headerRowIndex + 9 ? rows.length : headerRowIndex + 9;
  var bestIndex = -1;
  var bestScore = 0;
  for (var col = 0; col < header.length; col++) {
    var score = 0;
    for (var rowIndex = headerRowIndex + 1; rowIndex < sampleEnd; rowIndex++) {
      final row = rows[rowIndex];
      if (col >= row.length) continue;
      final value = row[col].trim();
      if (value.isEmpty) continue;
      if (value.contains(':')) score += 2;
      if (value.contains('\n')) score += 1;
      if (RegExp(r'\d{1,2}\s*-\s*\d{1,2}').hasMatch(value)) score += 1;
    }
    if (score > bestScore) {
      bestScore = score;
      bestIndex = col;
    }
  }
  return bestScore >= 3 ? bestIndex : -1;
}

SchoolCalendarInboxEvent? _parseDateEventPiece(
  String piece, {
  required int year,
  required int? month,
}) {
  var token = '';
  var title = '';
  final colon = RegExp(r'^(.+?)\s*[:]\s*(.+)$').firstMatch(piece);
  if (colon != null) {
    token = colon.group(1)!.trim();
    title = colon.group(2)!.trim();
  } else {
    final leadDate =
        RegExp(r'^(\d{1,2}(?:\s*-\s*\d{1,2})?)\s+(.+)$').firstMatch(piece);
    if (leadDate == null) return null;
    token = leadDate.group(1)!.trim();
    title = leadDate.group(2)!.trim();
  }
  if (title.isEmpty) return null;
  final date = _parseSchoolCalendarDateToken(token, year: year, month: month);
  if (date == null) return null;
  return SchoolCalendarInboxEvent(title: title, date: date);
}

DateTime? _parseSchoolCalendarDateToken(
  String token, {
  required int year,
  required int? month,
}) {
  var value = token.trim();
  if (value.isEmpty) return null;
  value = value.split('-').first.trim();
  value = value.split('/').first.trim();
  final day = int.tryParse(value.replaceAll(RegExp(r'[^0-9]'), ''));
  if (day == null || day < 1 || day > 31 || month == null) return null;
  return DateTime(year, month, day);
}

DateTime? _parseDateFlexible(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return null;
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(value);
  if (iso != null) {
    final year = int.tryParse(iso.group(1)!);
    final month = int.tryParse(iso.group(2)!);
    final day = int.tryParse(iso.group(3)!);
    return _validDate(year: year, month: month, day: day);
  }
  final parts =
      RegExp(r'^(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2,4}))?$').firstMatch(value);
  if (parts != null) {
    final first = int.tryParse(parts.group(1)!);
    final second = int.tryParse(parts.group(2)!);
    var year = int.tryParse(parts.group(3) ?? '') ?? DateTime.now().year;
    if (year < 100) year += 2000;
    if (first == null || second == null) return null;
    if (first > 12 && second <= 12) {
      return _validDate(year: year, month: second, day: first);
    }
    if (second > 12 && first <= 12) {
      return _validDate(year: year, month: first, day: second);
    }
    if (first <= 12 && second <= 12) {
      return _validDate(year: year, month: second, day: first);
    }
  }
  return null;
}

DateTime? _validDate({
  required int? year,
  required int? month,
  required int? day,
}) {
  if (year == null || month == null || day == null) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final value = DateTime(year, month, day);
  if (value.year != year || value.month != month || value.day != day) {
    return null;
  }
  return value;
}

TimeOfDay? _parseTimeFlexible(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return null;
  final match = RegExp(r'^(\d{1,2})(?::(\d{2}))?\s*(am|pm)?$')
      .firstMatch(value.toLowerCase());
  if (match == null) return null;
  var hour = int.tryParse(match.group(1)!);
  final minute = int.tryParse(match.group(2) ?? '0');
  final meridiem = match.group(3);
  if (hour == null || minute == null || minute > 59) return null;
  if (meridiem == 'pm' && hour < 12) hour += 12;
  if (meridiem == 'am' && hour == 12) hour = 0;
  if (hour > 23) return null;
  return TimeOfDay(hour: hour, minute: minute);
}

int? _inferYearFromFilename(String filename) {
  final match = RegExp(r'(\d{4})').firstMatch(filename.trim());
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}

int? _monthFromToken(String token) {
  final normalized = token
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  const months = {
    'jan': 1,
    'january': 1,
    'feb': 2,
    'february': 2,
    'mar': 3,
    'march': 3,
    'apr': 4,
    'april': 4,
    'may': 5,
    'jun': 6,
    'june': 6,
    'jul': 7,
    'july': 7,
    'aug': 8,
    'august': 8,
    'sep': 9,
    'sept': 9,
    'september': 9,
    'oct': 10,
    'october': 10,
    'nov': 11,
    'november': 11,
    'dec': 12,
    'december': 12,
  };
  return months[normalized];
}
