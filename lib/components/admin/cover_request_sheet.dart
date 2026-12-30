import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/components/admin/cover_handover_workspace.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/models/school_timetable_models.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/cover_request_service.dart';
import 'package:gradeflow/services/school_timetable_service.dart';
import 'package:gradeflow/services/seating_service.dart';
import 'package:gradeflow/services/student_service.dart';

/// Shared modal sheet allowing a provisioned teacher to:
/// 1. Request one-lesson cover (arranging a colleague by default, or leaving
///    unassigned for Academic Affairs fallback on the exact same record).
/// 2. Track live cover assignment status & confirm lessons assigned to them.
Future<void> showCoverRequestSheet(
  BuildContext context, {
  bool zh = false,
}) async {
  final coverSvc = Provider.of<CoverRequestService?>(context, listen: false);
  final classSvc = Provider.of<ClassService?>(context, listen: false);
  final attSvc = Provider.of<AttendanceFollowUpService?>(context, listen: false);
  final seatingSvc = Provider.of<SeatingService?>(context, listen: false);
  final studentSvc = Provider.of<StudentService?>(context, listen: false);
  final timetableSvc =
      Provider.of<SchoolTimetableService?>(context, listen: false);
  if (coverSvc == null || !coverSvc.hasAccess) return;

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<CoverRequestService>.value(value: coverSvc),
          if (classSvc != null)
            ChangeNotifierProvider<ClassService>.value(value: classSvc),
          if (attSvc != null)
            ChangeNotifierProvider<AttendanceFollowUpService>.value(
              value: attSvc,
            ),
          if (seatingSvc != null)
            ChangeNotifierProvider<SeatingService>.value(value: seatingSvc),
          if (studentSvc != null)
            ChangeNotifierProvider<StudentService>.value(value: studentSvc),
          if (timetableSvc != null)
            ChangeNotifierProvider<SchoolTimetableService>.value(
              value: timetableSvc,
            ),
        ],
        child: _CoverRequestDialog(zh: zh),
      );
    },
  );
}

class _CoverRequestDialog extends StatefulWidget {
  const _CoverRequestDialog({required this.zh});

  final bool zh;

  @override
  State<_CoverRequestDialog> createState() => _CoverRequestDialogState();
}

class _CoverRequestDialogState extends State<_CoverRequestDialog> {
  final TextEditingController _classCtrl = TextEditingController();
  final TextEditingController _roomCtrl = TextEditingController();
  final TextEditingController _reasonCtrl = TextEditingController();
  final TextEditingController _handoverCtrl = TextEditingController();
  final TextEditingController _materialsCtrl = TextEditingController();
  late String _dateIso;
  String _period = 'P7';
  String? _selectedColleagueUid;
  String? _localValidationError;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _dateIso = _formatIso(now);
    final classes =
        Provider.of<ClassService?>(context, listen: false)?.classes ?? const [];
    if (classes.isNotEmpty) {
      _classCtrl.text = classes.first.className;
    }
  }

  String _formatIso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final current = DateTime.tryParse(_dateIso) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2024),
      lastDate: DateTime(2032),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dateIso = _formatIso(picked);
      _localValidationError = null;
    });
  }

  String _statusLabel(CoverRequestStatus status) {
    return switch (status) {
      CoverRequestStatus.unassigned => _t('UNASSIGNED', '未指派'),
      CoverRequestStatus.assigned => _t('ASSIGNED', '已指派'),
      CoverRequestStatus.confirmed => _t('CONFIRMED', '已確認'),
      CoverRequestStatus.cancelled => _t('CANCELLED', '已取消'),
    };
  }

  @override
  void dispose() {
    _classCtrl.dispose();
    _roomCtrl.dispose();
    _reasonCtrl.dispose();
    _handoverCtrl.dispose();
    _materialsCtrl.dispose();
    super.dispose();
  }

  String _t(String en, String zh) => widget.zh ? zh : en;

  Future<void> _submit(CoverRequestService svc) async {
    final className = _classCtrl.text.trim();
    if (className.isEmpty) {
      setState(() {
        _localValidationError = _t(
          'Enter a class or lesson name first.',
          '請先輸入班級或課程名稱。',
        );
      });
      return;
    }
    String? coverName;
    if (_selectedColleagueUid != null) {
      for (final c in svc.staffCandidates) {
        if (c.uid == _selectedColleagueUid) {
          coverName = c.displayName;
          break;
        }
      }
      final timetableSvc =
          Provider.of<SchoolTimetableService?>(context, listen: false);
      final classIdGuess = className
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-|-$'), '');
      final hasCoverConflict = svc.hasSlotConflict(
        candidateUid: _selectedColleagueUid!,
        dateIso: _dateIso,
        period: _period,
        excludeRequestKey: canonicalCoverRequestKey(
          classId: classIdGuess.isEmpty ? 'class-cover' : classIdGuess,
          dateIso: _dateIso,
          period: _period,
        ),
      );
      if (coverName != null) {
        final avail = timetableSvc?.evaluateCandidate(
          staffDisplayName: coverName,
          dateIso: _dateIso,
          period: _period,
          subjectHint: className,
          hasCoverConflict: hasCoverConflict,
        );
        if (hasCoverConflict ||
            avail?.kind == CoverAvailabilityKind.teaching ||
            avail?.kind == CoverAvailabilityKind.coverConflict) {
          setState(() {
            _localValidationError = _t(
              '$coverName is unavailable in $_period on $_dateIso (${avail?.busyLabel ?? 'schedule conflict'}). Choose a free colleague or request Academic Affairs assignment.',
              '$coverName 於 $_dateIso $_period 無法代課（${avail?.busyLabel ?? '衝堂'}），請改選空堂同事或由教務處安排。',
            );
          });
          return;
        }
      }
    }
    setState(() {
      _submitting = true;
      _localValidationError = null;
    });
    final classId = className
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    // Attach saved classroom seating map snapshot strictly for the matched class.
    var seatingSnap = const <CoverSeatEntry>[];
    final classes =
        Provider.of<ClassService?>(context, listen: false)?.classes ?? const [];
    final seatingSvc = Provider.of<SeatingService?>(context, listen: false);
    final studentSvc = Provider.of<StudentService?>(context, listen: false);
    for (final cls in classes) {
      if (cls.className.toLowerCase() == className.toLowerCase()) {
        final layout = seatingSvc?.activeLayout(cls.classId);
        var scopedStudents = (studentSvc?.students ?? const [])
            .where((s) => s.classId == cls.classId)
            .toList(growable: false);
        if (scopedStudents.isEmpty && studentSvc != null) {
          await studentSvc.loadStudents(cls.classId);
          scopedStudents = studentSvc.students
              .where((s) => s.classId == cls.classId)
              .toList(growable: false);
        }
        if (layout != null || scopedStudents.isNotEmpty) {
          seatingSnap = buildCoverSeatingSnapshot(
            layout: layout,
            students: scopedStudents,
          );
        }
        break;
      }
    }
    final rec = await svc.submitCoverRequest(
      classId: classId.isEmpty ? 'class-cover' : classId,
      className: className,
      dateIso: _dateIso,
      period: _period,
      roomLabel: _roomCtrl.text.trim(),
      reason: _reasonCtrl.text.trim().isEmpty
          ? _t('Cover needed', '需要代課')
          : _reasonCtrl.text.trim(),
      handoverSummary: _handoverCtrl.text.trim(),
      lessonGoal: _handoverCtrl.text.trim(),
      booksAndMaterials: _materialsCtrl.text.trim(),
      seatingSnapshot: seatingSnap,
      initialCoverUid: _selectedColleagueUid,
      initialCoverName: coverName,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (rec != null) {
      _handoverCtrl.clear();
      _materialsCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    final svc = context.watch<CoverRequestService>();
    final timetableSvc = Provider.of<SchoolTimetableService?>(context);
    final myUid = svc.grant?.uid ?? '';
    final colleagues = svc.staffCandidates
        .where((c) => c.uid != myUid)
        .toList(growable: false);
    final myActive = svc.activeRequests;

    return Dialog(
      backgroundColor: p.cardBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 14, 14),
              decoration: BoxDecoration(
                color: p.surfaceMuted,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(18)),
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _t('One-lesson Cover & Handover', '單節代課申請與交接'),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _t(
                            'Arrange a colleague yourself or request Academic Affairs fallback on the same record. Recurring timetable stays unchanged.',
                            '可自行安排代課同事，或留空由教務處於同一紀錄協助指派；不影響既有週課表。',
                          ),
                          style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  if (_localValidationError != null || svc.error != null) ...[
                    Container(
                      key: const ValueKey('cover-validation-error'),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.dangerBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _localValidationError ?? svc.error!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.dangerInk,
                        ),
                      ),
                    ),
                  ],
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          key: const ValueKey('cover-class-input'),
                          controller: _classCtrl,
                          onChanged: (_) {
                            if (_localValidationError != null) {
                              setState(() => _localValidationError = null);
                            }
                          },
                          decoration: InputDecoration(
                            labelText: _t('Class / lesson', '班級與科目'),
                            hintText: _t('e.g. J2A Science', '例如：J2A 自然'),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          key: const ValueKey('cover-period-select'),
                          initialValue: _period,
                          decoration: InputDecoration(
                            labelText: _t('Period', '節次'),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            for (final slot in const [
                              'P1',
                              'P2',
                              'P3',
                              'P4',
                              'P5',
                              'P6',
                              'P7',
                              'P8',
                            ])
                              DropdownMenuItem(value: slot, child: Text(slot)),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _period = v;
                                _localValidationError = null;
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('cover-date-picker-btn'),
                          onPressed: _pickDate,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            alignment: Alignment.centerLeft,
                            side: BorderSide(color: p.border),
                          ),
                          icon: const Icon(Icons.calendar_today_outlined, size: 16),
                          label: Text('${_t('Date', '日期')}: $_dateIso'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('cover-reason-input'),
                          controller: _reasonCtrl,
                          decoration: InputDecoration(
                            labelText: _t('Reason', '事由'),
                            hintText: _t(
                              'e.g. Sudden illness or meeting',
                              '例如：臨時請假或公出',
                            ),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('cover-room-input'),
                          controller: _roomCtrl,
                          decoration: InputDecoration(
                            labelText: _t('Room (optional)', '教室（選填）'),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey('cover-handover-input'),
                    controller: _handoverCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: _t('Lesson instructions & goals', '課程目標與教學說明'),
                      hintText: _t(
                        'e.g. Complete Ch. 4 review questions; no minute-by-minute script needed',
                        '例如：完成第四章複習題（簡明目標即可）',
                      ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey('cover-materials-input'),
                    controller: _materialsCtrl,
                    decoration: InputDecoration(
                      labelText: _t('Books, pages & materials (optional)', '課本、頁數與教材（選填）'),
                      hintText: _t(
                        'e.g. Workbook pp. 42–43, worksheet on front desk',
                        '例如：習作第 42–43 頁、講桌學習單',
                      ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    key: const ValueKey('cover-colleague-select'),
                    initialValue: _selectedColleagueUid,
                    decoration: InputDecoration(
                      labelText: _t(
                        'Cover colleague (optional — leave blank for Academic Affairs)',
                        '代課同事（選填，留空則由教務處協助安排）',
                      ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(
                          _t(
                            'Request Academic Affairs cover assignment',
                            '請教務處協助安排代課',
                          ),
                        ),
                      ),
                      for (final c in colleagues)
                        () {
                          final hasConflict = svc.hasSlotConflict(
                            candidateUid: c.uid,
                            dateIso: _dateIso,
                            period: _period,
                          );
                          final avail = timetableSvc?.evaluateCandidate(
                            staffDisplayName: c.displayName,
                            dateIso: _dateIso,
                            period: _period,
                            subjectHint: _classCtrl.text,
                            hasCoverConflict: hasConflict,
                          );
                          final statusHint = switch (avail?.kind) {
                            CoverAvailabilityKind.recommendedFreeSubject =>
                              _t('Free · Subject match', '空堂・同科'),
                            CoverAvailabilityKind.free =>
                              _t('Free (${avail!.dailyLoad} lessons)', '空堂（今日${avail.dailyLoad}節）'),
                            CoverAvailabilityKind.teaching =>
                              _t('Teaching ${avail!.busyLabel}', '上課中 ${avail.busyLabel}'),
                            CoverAvailabilityKind.coverConflict =>
                              _t('Cover conflict', '已有代課'),
                            _ => c.department,
                          };
                          return DropdownMenuItem<String?>(
                            value: c.uid,
                            child: Text(
                              statusHint.isEmpty
                                  ? c.displayName
                                  : '${c.displayName} — $statusHint',
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }(),
                    ],
                    onChanged: (v) => setState(() {
                      _selectedColleagueUid = v;
                      _localValidationError = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      key: const ValueKey('cover-submit-btn'),
                      onPressed: _submitting ? null : () => _submit(svc),
                      style: FilledButton.styleFrom(
                        backgroundColor: p.teal,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                      label: Text(
                        _selectedColleagueUid == null
                            ? _t('Send cover request', '送出代課申請')
                            : _t('Record teacher-arranged cover', '登記自行安排代課'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    _t(
                      'My active cover records (${myActive.length})',
                      '我的進行中代課紀錄（${myActive.length}）',
                    ),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (myActive.isEmpty)
                    Text(
                      _t('No active cover requests.', '目前沒有進行中的代課紀錄。'),
                      style: TextStyle(fontSize: 12.5, color: p.inkMuted),
                    )
                  else
                    for (final rec in myActive)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: p.surfaceMuted,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${rec.className} · ${rec.period} (${rec.dateIso})',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: p.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    rec.hasAssignedCover
                                        ? _t(
                                            'Cover: ${rec.assignedCoverName} (${rec.status == CoverRequestStatus.confirmed ? 'Accepted' : 'Awaiting reply'})',
                                            '代課教師：${rec.assignedCoverName}（${rec.status == CoverRequestStatus.confirmed ? '已同意' : '等待回覆'}）',
                                          )
                                        : (rec.lastDeclinedByName != null &&
                                                rec.lastDeclinedByName!
                                                    .isNotEmpty
                                            ? _t(
                                                '${rec.lastDeclinedByName} declined · pick another colleague or ask Office',
                                                '${rec.lastDeclinedByName} 已婉拒・請改邀其他同事或請教務處協助',
                                              )
                                            : _t(
                                                'Unassigned · waiting for colleague or Academic Affairs',
                                                '尚未指派・等待同事回覆或教務處協助',
                                              )),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              key: ValueKey(
                                'cover-open-handover-btn-${rec.requestKey}',
                              ),
                              tooltip: _t('Open A4 handover & handback', '開啟 A4 交接單'),
                              onPressed: () => showCoverHandoverWorkspaceSheet(
                                context,
                                requestKey: rec.requestKey,
                                zh: widget.zh,
                              ),
                              icon: Icon(
                                Icons.description_outlined,
                                size: 18,
                                color: p.teal,
                              ),
                            ),
                            if (rec.assignedCoverUid == myUid &&
                                rec.status == CoverRequestStatus.assigned) ...[
                              FilledButton(
                                key: ValueKey(
                                  'cover-confirm-btn-${rec.requestKey}',
                                ),
                                onPressed: () =>
                                    svc.confirmCover(rec.requestKey),
                                style: FilledButton.styleFrom(
                                  backgroundColor: p.teal,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                ),
                                child: Text(_t('Accept', '同意')),
                              ),
                              const SizedBox(width: 4),
                              OutlinedButton(
                                key: ValueKey(
                                  'cover-decline-btn-${rec.requestKey}',
                                ),
                                onPressed: () =>
                                    svc.declineCover(rec.requestKey),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: p.dangerInk,
                                  side: BorderSide(color: p.danger),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                ),
                                child: Text(_t('Decline', '婉拒')),
                              ),
                            ] else
                              AdminV2Pill(
                                label: _statusLabel(rec.status),
                                background: rec.isUnassigned
                                    ? p.amberBg
                                    : (rec.status ==
                                            CoverRequestStatus.confirmed
                                        ? p.greenBg
                                        : p.blueBg),
                                foreground: rec.isUnassigned
                                    ? p.amberInk
                                    : (rec.status ==
                                            CoverRequestStatus.confirmed
                                        ? p.greenInk
                                        : p.blueInk),
                                fontSize: 10.5,
                              ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
