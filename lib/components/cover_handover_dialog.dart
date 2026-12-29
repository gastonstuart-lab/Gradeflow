import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:gradeflow/components/admin/cover_handover_workspace.dart';
import 'package:gradeflow/components/pdf_web_viewer.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/components/workspace_shell.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/cover_handover.dart';
import 'package:gradeflow/models/seating_layout.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/platform/browser_file_actions.dart';
import 'package:gradeflow/services/cover_handover_service.dart';
import 'package:gradeflow/services/export_service.dart';
import 'package:gradeflow/theme.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

class CoverHandoverDialogResult {
  final CoverHandover? handover;
  final bool removed;

  const CoverHandoverDialogResult.saved(CoverHandover this.handover)
      : removed = false;

  const CoverHandoverDialogResult.deleted()
      : handover = null,
        removed = true;
}

Future<CoverHandoverDialogResult?> showCoverHandoverDialog(
  BuildContext context, {
  required Class classItem,
  required DateTime lessonDate,
  required List<TimeSlotClass> lessonBlock,
  required List<Student> students,
  required SeatingLayout? layout,
  CoverHandover? existing,
  ExportService? exportService,
  String? teacherName,
  Future<CoverRequestRecord?> Function(CoverHandover draft)? onSyncBeforePdf,
}) {
  return showDialog<CoverHandoverDialogResult>(
    context: context,
    builder: (dialogContext) => _CoverHandoverDialog(
      classItem: classItem,
      lessonDate: lessonDate,
      lessonBlock: lessonBlock,
      students: students,
      layout: layout,
      existing: existing,
      exportService: exportService ?? ExportService(),
      teacherName: teacherName,
      onSyncBeforePdf: onSyncBeforePdf,
    ),
  );
}

class _CoverHandoverDialog extends StatefulWidget {
  const _CoverHandoverDialog({
    required this.classItem,
    required this.lessonDate,
    required this.lessonBlock,
    required this.students,
    required this.layout,
    required this.existing,
    required this.exportService,
    this.teacherName,
    this.onSyncBeforePdf,
  });

  final Class classItem;
  final DateTime lessonDate;
  final List<TimeSlotClass> lessonBlock;
  final List<Student> students;
  final SeatingLayout? layout;
  final CoverHandover? existing;
  final ExportService exportService;
  final String? teacherName;
  final Future<CoverRequestRecord?> Function(CoverHandover draft)?
      onSyncBeforePdf;

  @override
  State<_CoverHandoverDialog> createState() => _CoverHandoverDialogState();
}

class _CoverHandoverDialogState extends State<_CoverHandoverDialog> {
  late List<CoverPeriodSlot> _slots;
  late CoverStatus _status;
  late final TextEditingController _teacherCtrl;
  late final TextEditingController _topicCtrl;
  late final TextEditingController _planCtrl;
  late final TextEditingController _materialsCtrl;
  late final TextEditingController _feedbackCtrl;
  bool _busyPdf = false;
  String? _errorText;
  String? _infoText;

  @override
  void initState() {
    super.initState();
    _slots = CoverHandoverService.buildPeriodSlots(
      widget.lessonBlock,
      existing: widget.existing,
    );
    _status = widget.existing?.status ?? CoverStatus.outstanding;
    _teacherCtrl =
        TextEditingController(text: widget.existing?.coverTeacher ?? '');
    _topicCtrl = TextEditingController(text: widget.existing?.topic ?? '');
    _planCtrl = TextEditingController(text: widget.existing?.lessonPlan ?? '');
    _materialsCtrl =
        TextEditingController(text: widget.existing?.materials ?? '');
    _feedbackCtrl =
        TextEditingController(text: widget.existing?.feedback ?? '');
  }

  @override
  void dispose() {
    _teacherCtrl.dispose();
    _topicCtrl.dispose();
    _planCtrl.dispose();
    _materialsCtrl.dispose();
    _feedbackCtrl.dispose();
    super.dispose();
  }

  List<CoverPeriodSlot> get _selectedSlots =>
      _slots.where((slot) => slot.selected).toList();

  String get _dateIso => coverDateIso(widget.lessonDate);

  String get _formattedDate =>
      DateFormat('EEE, MMM d, y').format(widget.lessonDate);

  CoverHandover _buildDraft() {
    final slotKey = widget.existing?.lessonSlotKey.trim().isNotEmpty == true
        ? widget.existing!.lessonSlotKey
        : CoverHandoverService.lessonSlotKeyForBlock(widget.lessonBlock);
    return CoverHandover(
      dateIso: _dateIso,
      classId: widget.classItem.classId,
      lessonSlotKey: slotKey,
      className: widget.classItem.className,
      subject: widget.classItem.subject,
      periods: _slots,
      status: _status,
      coverTeacher: _teacherCtrl.text.trim(),
      topic: _topicCtrl.text.trim(),
      lessonPlan: _planCtrl.text.trim(),
      materials: _materialsCtrl.text.trim(),
      feedback: _feedbackCtrl.text.trim(),
      updatedAt: DateTime.now(),
    );
  }

  String _safeFileSlug(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
    return cleaned.isEmpty ? 'class' : cleaned;
  }

  void _toggleSlot(int index, bool selected) {
    setState(() {
      _errorText = null;
      _slots = [
        for (var i = 0; i < _slots.length; i++)
          if (i == index) _slots[i].copyWith(selected: selected) else _slots[i],
      ];
    });
  }

  Future<void> _exportHandoverPdf({required bool preview}) async {
    if (_selectedSlots.isEmpty) {
      setState(() {
        _errorText = 'Confirm at least one period for cover first.';
      });
      return;
    }
    setState(() {
      _busyPdf = true;
      _errorText = null;
      _infoText = null;
    });
    try {
      final draft = _buildDraft();
      CoverRequestRecord? syncedRecord;
      if (widget.onSyncBeforePdf != null) {
        syncedRecord = await widget.onSyncBeforePdf!(draft);
      }
      final seatingSnap = buildCoverSeatingSnapshot(
        layout: widget.layout,
        students: widget.students,
      );
      final reqKey = canonicalCoverRequestKey(
        classId: widget.classItem.classId,
        dateIso: _dateIso,
        period: draft.formattedPeriodSummary,
      );
      final unifiedRecord = syncedRecord ??
          CoverRequestRecord(
            requestKey: reqKey,
            schoolKey: 'planner',
            classId: widget.classItem.classId,
            className: widget.classItem.className,
            dateIso: _dateIso,
            period: draft.formattedPeriodSummary,
            requestedByUid: 'teacher',
            requestedByName: (widget.teacherName ?? '').trim().isNotEmpty
                ? widget.teacherName!.trim()
                : 'Class Teacher',
            reason: draft.status == CoverStatus.agreed
                ? 'Teacher-arranged cover'
                : 'Cover requested',
            handoverSummary: draft.topic.trim().isNotEmpty
                ? draft.topic.trim()
                : draft.lessonPlan.trim(),
            lessonGoal: [
              if (draft.topic.trim().isNotEmpty) draft.topic.trim(),
              if (draft.lessonPlan.trim().isNotEmpty) draft.lessonPlan.trim(),
            ].join('\n'),
            booksAndMaterials: draft.materials.trim(),
            essentialNotes: draft.feedback.trim(),
            seatingSnapshot: seatingSnap,
            assignedCoverUid:
                draft.coverTeacher.trim().isNotEmpty ? 'colleague' : null,
            assignedCoverName: draft.coverTeacher.trim().isNotEmpty
                ? draft.coverTeacher.trim()
                : null,
            status: draft.coverTeacher.trim().isNotEmpty
                ? CoverRequestStatus.assigned
                : CoverRequestStatus.unassigned,
            revision: 1,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
      final bytes = await generateCoverHandoverA4Pdf(unifiedRecord);
      if (!mounted) return;
      final filename =
          '${_safeFileSlug(widget.classItem.className)}_${_dateIso}_cover_handover.pdf';
      if (preview) {
        await _openPreviewOrPrint(bytes, filename, 'A4 Cover Handover Preview');
      } else {
        await _printBytes(bytes, filename);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorText = 'Could not generate A4 handover PDF: $e');
    } finally {
      if (mounted) setState(() => _busyPdf = false);
    }
  }

  Future<void> _exportClassroomPacket() async {
    final layout = widget.layout;
    if (layout == null) {
      setState(() {
        _infoText =
            'Arrange seats in Classroom first to build the 2-page Classroom packet. The 1-page A4 handover still works now.';
      });
      return;
    }
    setState(() {
      _busyPdf = true;
      _errorText = null;
      _infoText = null;
    });
    try {
      final bytes = await widget.exportService.generateSubstitutePacketPdf(
        classItem: widget.classItem,
        students: widget.students,
        layout: layout,
      );
      if (!mounted) return;
      final filename =
          '${_safeFileSlug(widget.classItem.className)}_${_dateIso}_classroom_packet.pdf';
      await _openPreviewOrPrint(bytes, filename, 'Classroom Substitute Packet');
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorText = 'Could not build Classroom packet: $e');
    } finally {
      if (mounted) setState(() => _busyPdf = false);
    }
  }

  Future<void> _openPreviewOrPrint(
    dynamic bytes,
    String filename,
    String title,
  ) async {
    if (!kIsWeb) {
      await _printBytes(bytes, filename);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.9,
        child: WorkspaceSheetScaffold(
          title: title,
          subtitle:
              'Review before printing or downloading for the cover teacher.',
          icon: Icons.picture_as_pdf_outlined,
          bodyCanExpand: true,
          maxWidth: 1120,
          headerAction: OverflowBar(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _printBytes(bytes, filename),
                icon: const Icon(Icons.print_outlined),
                label: const Text('Print'),
                style: WorkspaceButtonStyles.outlined(ctx),
              ),
              OutlinedButton.icon(
                onPressed: () => _downloadBytes(bytes, filename),
                icon: const Icon(Icons.download_outlined),
                label: const Text('Download PDF'),
                style: WorkspaceButtonStyles.outlined(ctx),
              ),
              IconButton(
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const Icon(Icons.close),
                tooltip: 'Close',
                style: WorkspaceButtonStyles.icon(ctx),
              ),
            ],
          ),
          body: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: PdfWebViewer(bytes: bytes),
          ),
        ),
      ),
    );
  }

  Future<void> _printBytes(dynamic bytes, String filename) async {
    await Printing.layoutPdf(
      name: filename,
      onLayout: (_) async => bytes,
    );
  }

  Future<void> _downloadBytes(dynamic bytes, String filename) async {
    if (kIsWeb) {
      final started =
          await downloadBrowserBytes(bytes, filename, 'application/pdf');
      if (!mounted) return;
      setState(() {
        _infoText = started
            ? 'PDF download started: $filename'
            : 'Download blocked by browser. Allow downloads and try again.';
      });
      return;
    }
    await Printing.sharePdf(bytes: bytes, filename: filename);
  }

  void _save() {
    if (_selectedSlots.isEmpty) {
      setState(() {
        _errorText = 'Select at least one period to confirm cover.';
      });
      return;
    }
    Navigator.of(context).pop(CoverHandoverDialogResult.saved(_buildDraft()));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selectedCount = _selectedSlots.length;
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 16, 8),
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.existing == null
                      ? 'Arrange cover & handover'
                      : 'Manage cover & handover',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  '${widget.classItem.className} • ${widget.classItem.subject} • $_formattedDate',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'This dated cover record and A4 handover belong only to this calendar date. Your recurring weekly timetable stays unchanged.',
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _slots.length > 1
                    ? 'Confirm dated periods ($selectedCount of ${_slots.length} selected)'
                    : 'Confirmed dated period',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < _slots.length; i++)
                    FilterChip(
                      key: ValueKey('cover-period-chip-${_slots[i].periodId}'),
                      label: Text(_slots[i].label),
                      selected: _slots[i].selected,
                      onSelected: _slots.length == 1
                          ? null
                          : (value) => _toggleSlot(i, value),
                    ),
                  if (_slots.length > 1 && selectedCount < _slots.length)
                    TextButton(
                      onPressed: () => setState(() {
                        _errorText = null;
                        _slots = [
                          for (final slot in _slots) slot.copyWith(selected: true),
                        ];
                      }),
                      child: const Text('Select both halves'),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Cover confirmation & teacher',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: CoverStatus.values
                    .map(
                      (status) => ChoiceChip(
                        key: ValueKey('cover-status-${status.name}'),
                        label: Text(status.label),
                        selected: _status == status,
                        onSelected: (_) => setState(() => _status = status),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('cover-teacher-field'),
                controller: _teacherCtrl,
                decoration: const InputDecoration(
                  labelText: 'Cover teacher',
                  hintText: 'e.g. Ms. Lin (optional until agreed)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Editable A4 handover brief',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('cover-topic-field'),
                controller: _topicCtrl,
                decoration: const InputDecoration(
                  labelText: 'Topic / aim',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('cover-plan-field'),
                controller: _planCtrl,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Lesson plan & activities',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('cover-materials-field'),
                controller: _materialsCtrl,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Materials / what should be finished',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('cover-feedback-field'),
                controller: _feedbackCtrl,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Cover feedback & follow-up',
                  hintText:
                      'Record what was covered or follow-up after the lesson',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('cover-preview-handover-btn'),
                    onPressed:
                        _busyPdf ? null : () => _exportHandoverPdf(preview: true),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Preview A4 handover'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('cover-print-handover-btn'),
                    onPressed: _busyPdf
                        ? null
                        : () => _exportHandoverPdf(preview: false),
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('Print A4 handover'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('cover-packet-btn'),
                    onPressed: _busyPdf ? null : _exportClassroomPacket,
                    icon: const Icon(Icons.grid_view_outlined),
                    label: const Text('Classroom packet (2-page)'),
                  ),
                ],
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorText!,
                  style: TextStyle(color: scheme.error),
                ),
              ],
              if (_infoText != null) ...[
                const SizedBox(height: 12),
                Text(
                  _infoText!,
                  style: TextStyle(color: scheme.primary),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (widget.existing != null)
          TextButton(
            key: const ValueKey('cover-remove-btn'),
            onPressed: () => Navigator.of(context)
                .pop(const CoverHandoverDialogResult.deleted()),
            child: const Text('Remove cover'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('cover-save-btn'),
          onPressed: _save,
          child: const Text('Save cover'),
        ),
      ],
    );
  }
}
