import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/class_service.dart';

String lessonAttendanceStatusLabel(LessonAttendanceStatus status) {
  switch (status) {
    case LessonAttendanceStatus.present:
      return 'Present';
    case LessonAttendanceStatus.late:
      return 'Late';
    case LessonAttendanceStatus.absent:
      return 'Absent';
  }
}

String todayAttendanceIso([DateTime? now]) {
  final dt = now ?? DateTime.now();
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

String studentAttendanceCode(Student student) {
  final seat = (student.seatNo ?? '').trim();
  return seat.isNotEmpty ? seat : student.studentId;
}

String studentAttendanceDisplayName(Student student) {
  final full = '${student.englishFirstName} ${student.englishLastName}'.trim();
  if (full.isNotEmpty) return full;
  if (student.chineseName.trim().isNotEmpty) return student.chineseName.trim();
  return student.studentId;
}

AttendanceFollowUpRecord? findAttendanceRecord(
  AttendanceFollowUpService service,
  String recordKey,
) {
  for (final item in service.records) {
    if (item.recordKey == recordKey) return item;
  }
  return null;
}

/// Compact operational attendance + private teacher note + Office follow-up
/// card shown inside [ClassroomSeatPanel] when attendance follow-ups are provisioned.
class ClassroomSeatAttendanceCard extends StatefulWidget {
  const ClassroomSeatAttendanceCard({
    super.key,
    required this.classId,
    required this.student,
  });

  final String classId;
  final Student student;

  @override
  State<ClassroomSeatAttendanceCard> createState() =>
      _ClassroomSeatAttendanceCardState();
}

class _ClassroomSeatAttendanceCardState
    extends State<ClassroomSeatAttendanceCard> {
  String _period = 'P1';
  late final TextEditingController _privateNoteCtrl;
  String? _loadedKey;
  bool _noteReady = false;
  bool _saving = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _privateNoteCtrl = TextEditingController();
  }

  @override
  void didUpdateWidget(covariant ClassroomSeatAttendanceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.student.studentId != widget.student.studentId ||
        oldWidget.classId != widget.classId) {
      _loadedKey = null;
      _privateNoteCtrl.clear();
      _statusMessage = null;
    }
  }

  @override
  void dispose() {
    _privateNoteCtrl.dispose();
    super.dispose();
  }

  Future<void> _hydratePrivateNote(
    AttendanceFollowUpService service,
    String key,
  ) async {
    if (_loadedKey == key) return;
    _loadedKey = key;
    _noteReady = false;
    final note = await service.loadMyPrivateNote(key);
    if (!mounted || _loadedKey != key) return;
    setState(() {
      _privateNoteCtrl.text = note?.note ?? '';
      _noteReady = true;
    });
  }

  Future<void> _record(
    AttendanceFollowUpService service,
    String className,
    LessonAttendanceStatus status,
  ) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _statusMessage = null;
    });
    try {
      final saved = await service.recordLessonAttendance(
        classId: widget.classId,
        className: className,
        dateIso: todayAttendanceIso(),
        period: _period,
        studentCode: studentAttendanceCode(widget.student),
        studentDisplayName: studentAttendanceDisplayName(widget.student),
        status: status,
        privateTeacherNote: _noteReady ? _privateNoteCtrl.text : null,
      );
      if (!mounted) return;
      final label = lessonAttendanceStatusLabel(status);
      setState(() {
        _saving = false;
        _statusMessage = saved == null
            ? 'Could not record attendance.'
            : (status == LessonAttendanceStatus.present
                ? 'Marked present ($_period)'
                : 'Synced to Office View ($label)');
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _statusMessage = 'Not saved: $err';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final attSvc = Provider.of<AttendanceFollowUpService?>(context);
    if (attSvc == null || !attSvc.hasAccess) {
      return const SizedBox.shrink();
    }

    final classItem =
        Provider.of<ClassService?>(context)?.getClassById(widget.classId);
    final className = classItem?.className ?? widget.classId;
    final dateIso = todayAttendanceIso();
    final studentCode = studentAttendanceCode(widget.student);
    final recordKey = canonicalAttendanceRecordKey(
      classId: widget.classId,
      dateIso: dateIso,
      period: _period,
      studentCode: studentCode,
    );
    unawaited(_hydratePrivateNote(attSvc, recordKey));

    final existing = findAttendanceRecord(attSvc, recordKey);
    final p = CommPalette.of(context);

    return Card(
      key: ValueKey('seat-attendance-card:${widget.student.studentId}'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Lesson attendance',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                DropdownButton<String>(
                  key: const ValueKey('seat-attendance-period'),
                  value: _period,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  items: const ['P1', 'P2', 'P3', 'P4', 'P5', 'P6', 'P7', 'P8']
                      .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                      .toList(),
                  onChanged: _saving
                      ? null
                      : (v) {
                          if (v != null && v != _period) {
                            setState(() {
                              _period = v;
                              _loadedKey = null;
                              _privateNoteCtrl.clear();
                              _statusMessage = null;
                            });
                          }
                        },
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final status in LessonAttendanceStatus.values)
                  ChoiceChip(
                    key: ValueKey(
                      'seat-att-${widget.student.studentId}-${status.name}',
                    ),
                    label: Text(lessonAttendanceStatusLabel(status)),
                    selected: existing?.status == status,
                    onSelected: _saving
                        ? null
                        : (_) => _record(attSvc, className, status),
                  ),
              ],
            ),
            if (existing != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  CommPill(
                    label:
                        existing.followUpStatus == OfficeFollowUpStatus.handled
                            ? 'Office handled'
                            : (existing.status == LessonAttendanceStatus.present
                                ? 'Present'
                                : 'Open in Office View'),
                    background:
                        existing.followUpStatus == OfficeFollowUpStatus.handled
                            ? p.successBg
                            : (existing.status == LessonAttendanceStatus.present
                                ? p.tealSoft
                                : p.warnBg),
                    foreground:
                        existing.followUpStatus == OfficeFollowUpStatus.handled
                            ? p.successText
                            : (existing.status == LessonAttendanceStatus.present
                                ? p.tealOnSoft
                                : p.warnText),
                    fontSize: 11,
                  ),
                  TextButton.icon(
                    key: ValueKey(
                      'seat-att-followup-${widget.student.studentId}',
                    ),
                    onPressed: () => showAttendanceFollowUpThreadDialog(
                      context,
                      service: attSvc,
                      record: existing,
                    ),
                    icon: const Icon(Icons.forum_outlined, size: 15),
                    label: Text(
                      attSvc.hasReply(existing.recordKey)
                          ? 'Office replies'
                          : 'Message Office',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              key:
                  ValueKey('seat-att-private-note:${widget.student.studentId}'),
              controller: _privateNoteCtrl,
              enabled: _noteReady,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Private teacher note',
                helperText: 'Saved only in your private /users account.',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 6),
            OutlinedButton(
              onPressed: _saving || !_noteReady
                  ? null
                  : () => _record(
                        attSvc,
                        className,
                        existing?.status ?? LessonAttendanceStatus.present,
                      ),
              child: Text(_saving ? 'Saving…' : 'Save private note'),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 4),
              Text(
                _statusMessage!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Opens a focused Teacher <-> Attendance Office conversation dialog for a
/// single lesson attendance follow-up record.
Future<void> showAttendanceFollowUpThreadDialog(
  BuildContext context, {
  required AttendanceFollowUpService service,
  required AttendanceFollowUpRecord record,
}) {
  service.selectRecord(record.recordKey);
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _AttendanceFollowUpThreadDialog(
      service: service,
      recordKey: record.recordKey,
    ),
  );
}

class _AttendanceFollowUpThreadDialog extends StatefulWidget {
  const _AttendanceFollowUpThreadDialog({
    required this.service,
    required this.recordKey,
  });

  final AttendanceFollowUpService service;
  final String recordKey;

  @override
  State<_AttendanceFollowUpThreadDialog> createState() =>
      _AttendanceFollowUpThreadDialogState();
}

class _AttendanceFollowUpThreadDialogState
    extends State<_AttendanceFollowUpThreadDialog> {
  final TextEditingController _replyCtrl = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final ok = await widget.service.sendFollowUpReply(
      text,
      recordKey: widget.recordKey,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) _replyCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return AnimatedBuilder(
      animation: widget.service,
      builder: (context, _) {
        final record = findAttendanceRecord(widget.service, widget.recordKey);
        final messages = widget.service.selectedRecordKey == widget.recordKey
            ? widget.service.selectedMessages
            : const <AttendanceFollowUpMessage>[];
        final myUid = widget.service.grant?.uid ?? '';

        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 580),
            child: CommExpandedPanel(
              radius: 20,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                record?.studentDisplayName ??
                                    'Attendance follow-up',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: p.text,
                                ),
                              ),
                              if (record != null)
                                Text(
                                  '${record.className} · ${record.dateIso} ${record.period} · ${lessonAttendanceStatusLabel(record.status)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(Icons.close_rounded, color: p.text),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.line),
                      ),
                      child: Text(
                        'Follow-up thread is shared strictly between the reporting teacher and Attendance Office. Your private notes stay isolated.',
                        style:
                            TextStyle(fontSize: 11.5, color: p.textSecondary),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: messages.isEmpty
                          ? Center(
                              child: Text(
                                'No follow-up messages yet.',
                                style: TextStyle(color: p.textMuted),
                              ),
                            )
                          : ListView.separated(
                              itemCount: messages.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final msg = messages[index];
                                final mine = msg.senderUid == myUid;
                                return Align(
                                  alignment: mine
                                      ? Alignment.centerRight
                                      : Alignment.centerLeft,
                                  child: Container(
                                    constraints:
                                        const BoxConstraints(maxWidth: 420),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color: mine ? p.tealSoft : p.surfaceMuted,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: p.line),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${msg.senderName} (${msg.senderRoleLabel})',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: p.textMuted,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          msg.body,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: p.text,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('sheet-att-reply-input'),
                            controller: _replyCtrl,
                            minLines: 1,
                            maxLines: 3,
                            onSubmitted: (_) => _send(),
                            decoration: const InputDecoration(
                              hintText: 'Reply to Attendance Office…',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          key: const ValueKey('sheet-att-reply-send'),
                          onPressed: _sending ? null : _send,
                          icon: const Icon(Icons.send_rounded, size: 16),
                          label: const Text('Send'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Opens the whole-class lesson attendance recording dialog directly connected
/// to [AttendanceFollowUpService] (Office View sync + private teacher notes +
/// Teacher <-> Office follow-up replies).
Future<void> showLessonAttendanceSheet(
  BuildContext context, {
  required String classId,
  required String className,
  required List<Student> students,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _LessonAttendanceSheetDialog(
      classId: classId,
      className: className,
      students: students,
    ),
  );
}

class _LessonAttendanceSheetDialog extends StatefulWidget {
  const _LessonAttendanceSheetDialog({
    required this.classId,
    required this.className,
    required this.students,
  });

  final String classId;
  final String className;
  final List<Student> students;

  @override
  State<_LessonAttendanceSheetDialog> createState() =>
      _LessonAttendanceSheetDialogState();
}

class _LessonAttendanceSheetDialogState
    extends State<_LessonAttendanceSheetDialog> {
  String _period = 'P1';
  String? _editingNoteRecordKey;
  String? _readyNoteRecordKey;
  final TextEditingController _noteCtrl = TextEditingController();
  bool _saving = false;
  String? _feedback;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _setStatus(
    AttendanceFollowUpService service,
    Student student,
    LessonAttendanceStatus status,
  ) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _feedback = null;
    });
    final dateIso = todayAttendanceIso();
    final studentCode = studentAttendanceCode(student);
    final key = canonicalAttendanceRecordKey(
      classId: widget.classId,
      dateIso: dateIso,
      period: _period,
      studentCode: studentCode,
    );
    final existingNote =
        _editingNoteRecordKey == key && _readyNoteRecordKey == key
            ? _noteCtrl.text
            : null;

    try {
      await service.recordLessonAttendance(
        classId: widget.classId,
        className: widget.className,
        dateIso: dateIso,
        period: _period,
        studentCode: studentCode,
        studentDisplayName: studentAttendanceDisplayName(student),
        status: status,
        privateTeacherNote: existingNote,
      );
      if (!mounted) return;
      final label = lessonAttendanceStatusLabel(status);
      final noteSavedSuffix =
          existingNote != null && existingNote.trim().isNotEmpty
              ? ' Private note saved.'
              : '';
      setState(() {
        _saving = false;
        _feedback = status == LessonAttendanceStatus.present
            ? '${studentAttendanceDisplayName(student)} marked Present ($_period).$noteSavedSuffix'
            : '${studentAttendanceDisplayName(student)} ($label) synced to Office View.$noteSavedSuffix';
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _feedback = 'Failed to save attendance: $err';
      });
    }
  }

  Future<void> _openNoteEditor(
    AttendanceFollowUpService service,
    String recordKey,
  ) async {
    if (_editingNoteRecordKey == recordKey) {
      setState(() => _editingNoteRecordKey = null);
      return;
    }
    _noteCtrl.clear();
    _readyNoteRecordKey = null;
    setState(() => _editingNoteRecordKey = recordKey);
    final loaded = await service.loadMyPrivateNote(recordKey);
    if (!mounted || _editingNoteRecordKey != recordKey) return;
    setState(() {
      _noteCtrl.text = loaded?.note ?? '';
      _readyNoteRecordKey = recordKey;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    final attSvc = Provider.of<AttendanceFollowUpService?>(context);
    final dateIso = todayAttendanceIso();

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 680),
        child: CommExpandedPanel(
          radius: 20,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${widget.className} — Lesson Attendance',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: p.text,
                            ),
                          ),
                          Text(
                            'Date: $dateIso · Late/Absent items automatically route to Office View.',
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    DropdownButton<String>(
                      key: const ValueKey('lesson-att-period'),
                      value: _period,
                      items: const ['P1', 'P2', 'P3', 'P4', 'P5', 'P6', 'P7', 'P8']
                          .map((per) =>
                              DropdownMenuItem(value: per, child: Text(per)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _period = v;
                            _editingNoteRecordKey = null;
                          });
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    if (attSvc != null && attSvc.hasAccess)
                      OutlinedButton.icon(
                        key: const ValueKey('lesson-att-open-office-view'),
                        onPressed: () {
                          Navigator.of(context).pop();
                          context
                              .go('${AppRoutes.communication}?tab=attendance');
                        },
                        icon: const Icon(Icons.fact_check_outlined, size: 16),
                        label: const Text('Office View'),
                      ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: p.text),
                    ),
                  ],
                ),
                if (_feedback != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: p.tealSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _feedback!,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.tealOnSoft,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Expanded(
                  child: attSvc == null || !attSvc.hasAccess
                      ? Center(
                          child: Text(
                            'Attendance follow-up service is not provisioned for this account.',
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : widget.students.isEmpty
                          ? Center(
                              child: Text(
                                'No students in this class roster yet.',
                                style: TextStyle(color: p.textMuted),
                              ),
                            )
                          : ListView.separated(
                              itemCount: widget.students.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final student = widget.students[index];
                                final code = studentAttendanceCode(student);
                                final key = canonicalAttendanceRecordKey(
                                  classId: widget.classId,
                                  dateIso: dateIso,
                                  period: _period,
                                  studentCode: code,
                                );
                                final existing =
                                    findAttendanceRecord(attSvc, key);
                                final showNoteEditor =
                                    _editingNoteRecordKey == key;

                                return Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: p.surfaceMuted,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: p.line),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  studentAttendanceDisplayName(
                                                      student),
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w700,
                                                    color: p.text,
                                                  ),
                                                ),
                                                Text(
                                                  'Code: $code${existing != null ? ' · ${existing.followUpStatus == OfficeFollowUpStatus.handled ? 'Handled' : lessonAttendanceStatusLabel(existing.status)}' : ''}',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: p.textMuted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Wrap(
                                            spacing: 6,
                                            children: [
                                              for (final st
                                                  in LessonAttendanceStatus
                                                      .values)
                                                ChoiceChip(
                                                  key: ValueKey(
                                                    'lesson-att-${student.studentId}-${st.name}',
                                                  ),
                                                  label: Text(
                                                    lessonAttendanceStatusLabel(
                                                        st),
                                                  ),
                                                  selected:
                                                      existing?.status == st,
                                                  onSelected: _saving
                                                      ? null
                                                      : (_) => _setStatus(
                                                            attSvc,
                                                            student,
                                                            st,
                                                          ),
                                                ),
                                              IconButton(
                                                tooltip: 'Private teacher note',
                                                onPressed: () =>
                                                    _openNoteEditor(
                                                  attSvc,
                                                  key,
                                                ),
                                                icon: Icon(
                                                  Icons.lock_outline_rounded,
                                                  size: 18,
                                                  color: showNoteEditor
                                                      ? p.purple
                                                      : p.textSecondary,
                                                ),
                                              ),
                                              if (existing != null)
                                                IconButton(
                                                  tooltip:
                                                      'Office follow-up thread',
                                                  onPressed: () =>
                                                      showAttendanceFollowUpThreadDialog(
                                                    context,
                                                    service: attSvc,
                                                    record: existing,
                                                  ),
                                                  icon: Icon(
                                                    Icons.forum_outlined,
                                                    size: 18,
                                                    color: p.teal,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                      if (showNoteEditor) ...[
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: TextField(
                                                controller: _noteCtrl,
                                                enabled:
                                                    _readyNoteRecordKey == key,
                                                decoration: InputDecoration(
                                                  labelText:
                                                      'Private note for $_period · saved on your account only',
                                                  isDense: true,
                                                  border:
                                                      const OutlineInputBorder(),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            FilledButton(
                                              onPressed: _saving ||
                                                      _readyNoteRecordKey != key
                                                  ? null
                                                  : () => _setStatus(
                                                        attSvc,
                                                        student,
                                                        existing?.status ??
                                                            LessonAttendanceStatus
                                                                .present,
                                                      ),
                                              child: const Text('Save'),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
