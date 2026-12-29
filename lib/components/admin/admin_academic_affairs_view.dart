import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/components/admin/cover_handover_workspace.dart';
import 'package:gradeflow/components/admin/cover_request_sheet.dart';
import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/cover_request_service.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';

/// InstructOS V2 Administration — Surface 3: Academic Affairs / School Today.
///
/// Connects real `CoverRequestService` (shared one-lesson cover requests +
/// `staffDirectory` candidate picker + double-booking prevention), real
/// `AttendanceFollowUpService`, and real `SchoolNoticeService`.
///
/// Owner policy:
/// - Teachers arrange cover by default; authorised Academic Affairs staff can
///   assign or reassign cover on the exact same shared record when needed.
/// - One-lesson only: recurring weekly timetables remain untouched.
/// - School-wide recurring timetable import remains honestly marked Phase 2.
class AdminAcademicAffairsView extends StatefulWidget {
  const AdminAcademicAffairsView({
    super.key,
    required this.zh,
    required this.onOpenInbox,
    this.isSchoolToday = false,
    this.timetableService = const HomeWeeklyTimetableService(),
    this.nowOverride,
  });

  final bool zh;
  final VoidCallback onOpenInbox;
  final bool isSchoolToday;
  final HomeWeeklyTimetableService timetableService;
  final DateTime? nowOverride;

  @override
  State<AdminAcademicAffairsView> createState() =>
      _AdminAcademicAffairsViewState();
}

class _AdminAcademicAffairsViewState extends State<AdminAcademicAffairsView> {
  String? _loadedUid;
  List<TimeSlotClass> _todaySlots = const [];
  String? _pickedCandidateUid;
  bool _assigning = false;

  DateTime get _now => widget.nowOverride ?? DateTime.now();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final uid = Provider.of<AuthService?>(context)?.currentUser?.userId ??
        Provider.of<AttendanceFollowUpService?>(context)?.grant?.uid;
    if (uid != _loadedUid) {
      _loadedUid = uid;
      _loadLocalTimetable(uid);
    }
  }

  String _t(String en, String zh) => widget.zh ? zh : en;

  Future<void> _loadLocalTimetable(String? uid) async {
    if (uid == null || uid.trim().isEmpty) return;
    try {
      final schedule = await widget.timetableService.loadSelected(uid);
      final weekdayIndex = _now.weekday - 1;
      final slots = (schedule?.classes ?? const <TimeSlotClass>[])
          .where((e) => e.dayOfWeek == weekdayIndex)
          .toList()
        ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
      if (!mounted) return;
      setState(() => _todaySlots = slots);
    } catch (_) {}
  }

  Future<void> _confirmAssignment(
    CoverRequestService coverSvc,
    CoverRequestRecord req,
    List<StaffDirectoryCandidate> candidates,
  ) async {
    final chosenUid = _pickedCandidateUid;
    if (chosenUid == null) return;
    StaffDirectoryCandidate? chosen;
    for (final c in candidates) {
      if (c.uid == chosenUid) {
        chosen = c;
        break;
      }
    }
    if (chosen == null) return;
    setState(() => _assigning = true);
    await coverSvc.assignCover(
      requestKey: req.requestKey,
      coverUid: chosen.uid,
      coverName: chosen.displayName,
    );
    if (!mounted) return;
    setState(() => _assigning = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    final attSvc = context.watch<AttendanceFollowUpService>();
    final coverSvc = Provider.of<CoverRequestService?>(context);
    final noticeSvc = Provider.of<SchoolNoticeService?>(context);
    final hasRouter = GoRouter.maybeOf(context) != null;

    final activeCovers =
        coverSvc?.activeRequests ?? const <CoverRequestRecord>[];
    final selectedCover = coverSvc?.selectedRequest;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminV2PageHeader(
            breadcrumb: widget.isSchoolToday
                ? _t('ADMINISTRATION / SCHOOL TODAY', '校務行政 / 今日校務')
                : _t('ADMINISTRATION / ACADEMIC AFFAIRS', '校務行政 / 教務處'),
            title: widget.isSchoolToday
                ? _t('School Today', '今日校務')
                : _t('Academic Affairs', '教務處'),
            subtitle: _t(
              'Live cover coordination, attendance follow-ups, and timetable status.',
              '即時管理單節代課協調、點名追蹤與課表狀態。',
            ),
            dateLabel: formatAdminDateBadge(_now, zh: widget.zh),
            subDateLabel: _t(
              'Real connected data only · no mock metrics',
              '僅顯示真實連線資料・不含虛構統計',
            ),
          ),
          const SizedBox(height: 11),

          // 4-card real KPI strip
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 700;
              final cards = [
                AdminV2KpiCard(
                  title: _t('Cover requests', '代課申請'),
                  value: '${activeCovers.length}',
                  subtitle: _t(
                    '${coverSvc?.unassignedCount ?? 0} open · ${(coverSvc?.assignedCount ?? 0) + (coverSvc?.confirmedCount ?? 0)} assigned',
                    '未指派 ${coverSvc?.unassignedCount ?? 0}・已指派 ${(coverSvc?.assignedCount ?? 0) + (coverSvc?.confirmedCount ?? 0)}',
                  ),
                  badgeBg: p.amberBg,
                  badgeColor: p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Attendance open', '點名待處理'),
                  value: '${attSvc.openFollowUpCount}',
                  subtitle: _t(
                    '${attSvc.newFollowUpCount} awaiting review',
                    '待審閱 ${attSvc.newFollowUpCount} 筆',
                  ),
                  badgeBg: p.amberBg,
                  badgeColor: p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Attendance handled', '點名已處理'),
                  value: '${attSvc.handledFollowUpCount}',
                  subtitle: _t('Factual status recorded', '已記錄處理狀態'),
                  badgeBg: p.greenBg,
                  badgeColor: p.green,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Cover conflicts', '代課衝堂'),
                  value: '${coverSvc?.conflictCount ?? 0}',
                  subtitle: (coverSvc?.conflictCount ?? 0) == 0
                      ? _t('No double bookings', '無重複排課衝突')
                      : _t('Resolve slot overlap', '請處理時段衝突'),
                  badgeBg: (coverSvc?.conflictCount ?? 0) == 0
                      ? p.greenBg
                      : p.dangerBg,
                  badgeColor: (coverSvc?.conflictCount ?? 0) == 0
                      ? p.green
                      : p.danger,
                  compact: narrow,
                ),
              ];

              if (narrow) {
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: cards[0]),
                        const SizedBox(width: 10),
                        Expanded(child: cards[1]),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: cards[2]),
                        const SizedBox(width: 10),
                        Expanded(child: cards[3]),
                      ],
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: cards[i]),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 12),

          // 2-column V2_03 layout
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 820;
              final leftColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildTimetableAndCoversCard(
                    context,
                    p,
                    coverSvc,
                    activeCovers,
                    selectedCover,
                  ),
                  const SizedBox(height: 14),
                  _buildOperationsCard(
                    context,
                    p,
                    attSvc,
                    coverSvc,
                    noticeSvc,
                    hasRouter,
                  ),
                ],
              );
              final rightColumn = _buildCoverAssignmentPane(
                p,
                coverSvc,
                selectedCover,
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 60, child: leftColumn),
                    const SizedBox(width: 16),
                    Expanded(flex: 40, child: rightColumn),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  rightColumn,
                  const SizedBox(height: 14),
                  leftColumn,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTimetableAndCoversCard(
    BuildContext context,
    AdminV2Palette p,
    CoverRequestService? coverSvc,
    List<CoverRequestRecord> activeCovers,
    CoverRequestRecord? selectedCover,
  ) {
    return AdminV2Card(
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
                      _t('School timetable · today', '今日課表與代課狀態'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _t(
                        'One-lesson cover records preserve the recurring timetable.',
                        '單節代課異動不影響既有週課表。',
                      ),
                      style: TextStyle(fontSize: 12, color: p.inkMuted),
                    ),
                  ],
                ),
              ),
              if (coverSvc != null && coverSvc.hasAccess)
                OutlinedButton.icon(
                  key: const ValueKey('academic-new-cover-btn'),
                  onPressed: () => showCoverRequestSheet(context, zh: widget.zh),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: p.tealSoft,
                    foregroundColor: p.tealInk,
                    side: BorderSide(color: p.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text(
                    _t('New cover', '新增代課'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (activeCovers.isNotEmpty) ...[
            Text(
              _t(
                'Active cover lessons (${activeCovers.length}) — click to assign or reassign',
                '進行中代課節次（${activeCovers.length}）— 點選以指派或調整',
              ),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: p.inkSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cov in activeCovers)
                  InkWell(
                    key: ValueKey('academic-cover-chip-${cov.requestKey}'),
                    borderRadius: BorderRadius.circular(11),
                    onTap: () {
                      coverSvc?.selectRequest(cov.requestKey);
                      setState(() => _pickedCandidateUid = cov.assignedCoverUid);
                    },
                    child: Container(
                      width: 190,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: selectedCover?.requestKey == cov.requestKey
                            ? p.tealSoft
                            : (cov.isUnassigned ? p.amberBg : p.surfaceMuted),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: selectedCover?.requestKey == cov.requestKey
                              ? p.teal
                              : (cov.isUnassigned ? p.amber : p.border),
                          width: selectedCover?.requestKey == cov.requestKey
                              ? 1.5
                              : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                cov.period,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: cov.isUnassigned ? p.amberInk : p.teal,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                cov.isUnassigned
                                    ? _t('Gap', '缺代課')
                                    : _t('Covered', '已指派'),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: cov.isUnassigned
                                      ? p.amberInk
                                      : p.greenInk,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            cov.className,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: p.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            cov.hasAssignedCover
                                ? '${_t('Cover', '代課')}: ${cov.assignedCoverName}'
                                : '${_t('By', '申請')}: ${cov.requestedByName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (_todaySlots.isNotEmpty) ...[
            AdminV2Pill(
              label: _t(
                'Account-scoped timetable (${_todaySlots.length} periods today)',
                '個人課表（今日 ${_todaySlots.length} 節）',
              ),
              background: p.tealSoft,
              foreground: p.tealInk,
            ),
            const SizedBox(height: 8),
          ],
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: p.surfaceMuted,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: p.border),
            ),
            child: Text(
              _t(
                'School-wide recurring timetable feed not enabled in Phase 1. Live one-lesson cover requests above are synced in real time; double-booking checks run against all active cover assignments.',
                '第一階段尚未啟用全校週課表匯入。上方單節代課紀錄已即時同步，系統會自動檢查所有進行中代課紀錄以避免重複指派衝堂。',
              ),
              style: TextStyle(
                fontSize: 12,
                color: p.inkSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOperationsCard(
    BuildContext context,
    AdminV2Palette p,
    AttendanceFollowUpService attSvc,
    CoverRequestService? coverSvc,
    SchoolNoticeService? noticeSvc,
    bool hasRouter,
  ) {
    final noticeCount = noticeSvc?.notices.length ?? 0;
    return AdminV2Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _t('Academic operations', '教務運作項目'),
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 10),
          _operationRow(
            p,
            title: _t('Attendance follow-up queue', '課堂點名追蹤佇列'),
            subtitle: _t(
              '${attSvc.openFollowUpCount} open · ${attSvc.handledFollowUpCount} handled · Connected',
              '${attSvc.openFollowUpCount} 筆待處理・${attSvc.handledFollowUpCount} 筆已處理・已連線',
            ),
            badge: AdminV2Pill(
              label: _t('Open Inbox', '開啟收件匣'),
              background: p.tealSoft,
              foreground: p.tealInk,
            ),
            onTap: widget.onOpenInbox,
          ),
          Divider(height: 18, color: p.border),
          _operationRow(
            p,
            title: _t('School notices', '學校公告'),
            subtitle: _t(
              '$noticeCount active notices · Connected',
              '$noticeCount 則生效公告・已連線',
            ),
            badge: AdminV2Pill(
              label: _t('View', '檢視'),
              background: p.tealSoft,
              foreground: p.tealInk,
            ),
            onTap: hasRouter
                ? () => context.go('${AppRoutes.communication}?tab=notices')
                : null,
          ),
          Divider(height: 18, color: p.border),
          _operationRow(
            p,
            title: _t('Assessment & grade submissions', '評量與成績繳交追蹤'),
            subtitle: _t('Not enabled in Phase 1.', '第一階段尚未啟用。'),
            badge: AdminV2Pill(
              label: _t('Not enabled', '尚未啟用'),
              background: p.surfaceMuted,
              foreground: p.inkMuted,
              borderColor: p.border,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCoverAssignmentPane(
    AdminV2Palette p,
    CoverRequestService? coverSvc,
    CoverRequestRecord? selected,
  ) {
    if (coverSvc == null || selected == null) {
      return AdminV2Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _t('COVER POLICY & FALLBACK', '代課規則與行政支援'),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: p.teal,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _t('Cover coordination', '代課協調機制'),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: p.ink,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: p.surfaceMuted,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Text(
                _t(
                  'Teachers arrange cover by default. Authorised Academic Affairs staff may arrange or reassign cover on the same shared record when a teacher cannot (e.g. sudden illness), preventing double bookings while keeping the recurring timetable unchanged.',
                  '預設由任課教師自行安排代課；若遇突發狀況，授權教務行政人員可於同一筆共享紀錄上協助指派或調整代課，避免衝堂並保留原有週課表。',
                ),
                style: TextStyle(
                  fontSize: 12.5,
                  color: p.inkSecondary,
                  height: 1.45,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _t(
                'No active cover requests right now. When a teacher submits a cover request, candidate staff appear here for one-lesson assignment.',
                '目前沒有進行中的代課申請。教師送出代課申請後，此處將顯示可指派之教職員名單。',
              ),
              style: TextStyle(fontSize: 12, color: p.inkMuted, height: 1.4),
            ),
          ],
        ),
      );
    }

    final candidates = coverSvc.staffCandidates
        .where((c) => c.uid != selected.requestedByUid)
        .toList(growable: false);
    final effectivePicked = _pickedCandidateUid ?? selected.assignedCoverUid;

    return AdminV2Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${_t('COVER ASSIGNMENT', '代課指派')} / ${selected.shortCode}',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: p.teal,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            selected.className,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '${selected.period} · ${selected.dateIso}${selected.roomLabel.isNotEmpty ? ' · ${selected.roomLabel}' : ''} · ${_t('Requested by', '申請教師')} ${selected.requestedByName}',
            style: TextStyle(fontSize: 12, color: p.inkMuted),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              AdminV2Pill(
                label: _t('One lesson only', '僅此單節'),
                background: p.blueBg,
                foreground: p.blueInk,
              ),
              AdminV2Pill(
                label: selected.isUnassigned
                    ? _t('Unfilled', '待指派')
                    : _t('Assigned: ${selected.assignedCoverName}',
                        '已指派：${selected.assignedCoverName}'),
                background: selected.isUnassigned ? p.amberBg : p.greenBg,
                foreground: selected.isUnassigned ? p.amberInk : p.greenInk,
              ),
            ],
          ),
          if (coverSvc.error != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.dangerBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                coverSvc.error!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: p.dangerInk,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Text(
            _t('Cover candidates', '可指派代課教師'),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _t(
              'Double-booking check active · school timetable unlinked',
              '已檢查代課衝堂・全校週課表尚未連線（不推測空堂）',
            ),
            style: TextStyle(fontSize: 11.5, color: p.inkMuted),
          ),
          const SizedBox(height: 10),
          if (candidates.isEmpty)
            Text(
              _t('No staff directory candidates available.', '尚無可選教職員。'),
              style: TextStyle(fontSize: 12.5, color: p.inkMuted),
            )
          else
            for (final c in candidates) ...[
              Builder(
                builder: (context) {
                  final hasConflict = coverSvc.hasSlotConflict(
                    candidateUid: c.uid,
                    dateIso: selected.dateIso,
                    period: selected.period,
                    excludeRequestKey: selected.requestKey,
                  );
                  final isPicked = effectivePicked == c.uid;
                  return InkWell(
                    key: ValueKey('cover-candidate-${c.uid}'),
                    borderRadius: BorderRadius.circular(11),
                    onTap: hasConflict
                        ? null
                        : () => setState(() => _pickedCandidateUid = c.uid),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: isPicked ? p.tealSoft : p.cardBg,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: isPicked
                              ? p.teal
                              : (hasConflict ? p.danger : p.border),
                          width: isPicked ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isPicked
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 18,
                            color: hasConflict
                                ? p.inkMuted
                                : (isPicked ? p.teal : p.inkMuted),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c.displayName,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                                Text(
                                  c.department.isEmpty
                                      ? c.role
                                      : '${c.department} · ${c.role}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          AdminV2Pill(
                            label: hasConflict
                                ? _t('Conflict', '時段衝堂')
                                : (isPicked
                                    ? _t('Selected', '已選取')
                                    : _t('No cover conflict', '無代課衝堂')),
                            background: hasConflict
                                ? p.dangerBg
                                : (isPicked ? p.greenBg : p.blueBg),
                            foreground: hasConflict
                                ? p.dangerInk
                                : (isPicked ? p.greenInk : p.blueInk),
                            fontSize: 10.5,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          const SizedBox(height: 10),
          if (selected.handoverSummary.isNotEmpty) ...[
            Text(
              _t('Handover note', '交接說明'),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: p.ink,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              selected.handoverSummary,
              style: TextStyle(fontSize: 12, color: p.inkSecondary),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: const ValueKey('confirm-one-lesson-cover-btn'),
                  onPressed: _assigning || effectivePicked == null
                      ? null
                      : () => _confirmAssignment(coverSvc, selected, candidates),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.teal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: Text(
                    _t('Confirm one-lesson cover', '確認單節代課指派'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: ValueKey(
                  'academic-preview-handover-btn-${selected.requestKey}',
                ),
                onPressed: () => showCoverHandoverWorkspaceSheet(
                  context,
                  requestKey: selected.requestKey,
                  zh: widget.zh,
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: p.tealSoft,
                  foregroundColor: p.tealInk,
                  side: BorderSide(color: p.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                icon: const Icon(Icons.description_outlined, size: 16),
                label: Text(
                  _t('Preview handover', '預覽交接單'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _t(
              'Recurring timetable remains unchanged.',
              '既有週課表維持不變。',
            ),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: p.teal,
            ),
          ),
        ],
      ),
    );
  }

  Widget _operationRow(
    AdminV2Palette p, {
    required String title,
    required String subtitle,
    required Widget badge,
    VoidCallback? onTap,
  }) {
    final row = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: p.inkMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        badge,
      ],
    );
    if (onTap == null) return row;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: row,
      ),
    );
  }
}
