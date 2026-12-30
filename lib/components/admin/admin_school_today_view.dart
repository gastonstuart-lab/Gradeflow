import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/models/school_timetable_models.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/surfaces/equipment_surface.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/cover_request_service.dart';
import 'package:gradeflow/services/equipment_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';
import 'package:gradeflow/services/school_timetable_service.dart';

/// InstructOS V2 Administration — School Today Overview.
///
/// Matches the approved `InstructOS_Admin_Dashboard.png` concept using 100%
/// real connected data (zero fake metrics or invented school-wide numbers).
class AdminSchoolTodayView extends StatelessWidget {
  const AdminSchoolTodayView({
    super.key,
    required this.zh,
    required this.onOpenInbox,
    required this.onOpenInboxRecord,
    required this.onOpenAcademicAffairs,
    required this.onOpenCoverRequest,
    required this.onOpenSettings,
    this.onOpenEquipment,
    this.nowOverride,
  });

  final bool zh;
  final VoidCallback onOpenInbox;
  final ValueChanged<String> onOpenInboxRecord;
  final VoidCallback onOpenAcademicAffairs;
  final ValueChanged<String> onOpenCoverRequest;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenEquipment;
  final DateTime? nowOverride;

  String _t(String en, String tc) => zh ? tc : en;

  String _formatDateIso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _greeting(DateTime now) {
    final h = now.hour;
    if (zh) {
      if (h < 12) return '早安，行政辦公室。';
      if (h < 18) return '午安，行政辦公室。';
      return '晚安，行政辦公室。';
    }
    if (h < 12) return 'Good morning, School Office.';
    if (h < 18) return 'Good afternoon, School Office.';
    return 'Good evening, School Office.';
  }

  int _minutesOfDay(DateTime d) => d.hour * 60 + d.minute;

  int? _parseHhMm(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return h * 60 + m;
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    final now = nowOverride ?? DateTime.now();
    final todayIso = _formatDateIso(now);
    final dayIdx = now.weekday - 1;
    final nowMin = _minutesOfDay(now);

    final attSvc = context.watch<AttendanceFollowUpService>();
    final coverSvc = Provider.of<CoverRequestService?>(context);
    final ttSvc = Provider.of<SchoolTimetableService?>(context);
    final noticeSvc = Provider.of<SchoolNoticeService?>(context);
    final equipSvc = EquipmentSurface.routeAvailable
        ? Provider.of<EquipmentService?>(context)
        : null;
    final overdueEquipmentCount = (equipSvc != null && equipSvc.isLoaded)
        ? equipSvc.bookings
            .where((b) => b.status == EquipmentBookingStatus.overdue)
            .length
        : 0;
    final flaggedEquipmentCount = (equipSvc != null && equipSvc.isLoaded)
        ? equipSvc.quarantinedOrBrokenItems.length
        : 0;
    final hasRouter = GoRouter.maybeOf(context) != null;

    final published = ttSvc?.published;
    final activeCovers =
        coverSvc?.activeRequests ?? const <CoverRequestRecord>[];
    final todayCovers =
        activeCovers.where((c) => c.dateIso == todayIso).toList();
    final openCoversToday = todayCovers.where((c) => c.isUnassigned).toList();
    final allUnassignedCovers =
        activeCovers.where((c) => c.isUnassigned).toList();
    final openAttendance = attSvc.followUpRecords
        .where((r) => r.followUpStatus == OfficeFollowUpStatus.open)
        .toList();
    final recentAttendance = attSvc.followUpRecords.take(5).toList();
    final notices = noticeSvc?.notices ?? const [];

    // Real lessons count when master timetable is published for today.
    var totalScheduledToday = 0;
    if (published != null && dayIdx >= 0 && dayIdx <= 4) {
      totalScheduledToday = published.lessons
          .where((l) => l.dayOfWeek == dayIdx)
          .length;
    }
    final coveredToday = totalScheduledToday > 0
        ? (totalScheduledToday - openCoversToday.length)
            .clamp(0, totalScheduledToday)
        : 0;

    int? _periodStart(String? span) {
      if (span == null) return null;
      final parts = span.split(RegExp(r'[–\-]'));
      return parts.isNotEmpty ? _parseHhMm(parts.first.trim()) : null;
    }

    int? _periodEnd(String? span) {
      if (span == null) return null;
      final parts = span.split(RegExp(r'[–\-]'));
      return parts.length > 1 ? _parseHhMm(parts[1].trim()) : null;
    }

    // Determine current bell period label from standard period times.
    String? currentPeriodLabel;
    for (final per in kStandardPeriods) {
      final span = kStandardPeriodTimes[per];
      final start = _periodStart(span);
      final end = _periodEnd(span);
      if (start != null && end != null && nowMin >= start && nowMin <= end) {
        currentPeriodLabel = per;
        break;
      }
    }

    return SingleChildScrollView(
      key: const ValueKey('admin-school-today-view'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminV2PageHeader(
            breadcrumb: _t(
              'ADMINISTRATION / SCHOOL TODAY',
              '校務行政 / 今日校務',
            ),
            title: _greeting(now),
            subtitle: _t(
              'Everything that needs your attention today, in one place.',
              '今日待處理的校務重點與異常項目總覽。',
            ),
            dateLabel: currentPeriodLabel != null
                ? '$currentPeriodLabel ${_t('in progress', '上課中')}'
                : formatAdminDateBadge(now, zh: zh),
            subDateLabel: formatAdminDateBadge(now, zh: zh),
          ),
          const SizedBox(height: 12),

          // 4-card real KPI strip
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 700;
              final cards = [
                AdminV2KpiCard(
                  title: _t('Lessons covered', '課堂涵蓋率'),
                  value: totalScheduledToday > 0
                      ? '$coveredToday / $totalScheduledToday'
                      : '${activeCovers.length - allUnassignedCovers.length} / ${activeCovers.length}',
                  subtitle: totalScheduledToday > 0
                      ? (openCoversToday.isEmpty
                          ? _t('All scheduled lessons covered', '今日課堂皆已安排')
                          : _t(
                              '${openCoversToday.length} cover still to arrange',
                              '尚有 ${openCoversToday.length} 節待安排代課',
                            ))
                      : _t(
                          'Publish master timetable for full grid',
                          '發佈總課表後顯示全校節次',
                        ),
                  badgeBg: allUnassignedCovers.isEmpty ? p.greenBg : p.amberBg,
                  badgeColor: allUnassignedCovers.isEmpty ? p.green : p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Attendance reports', '出缺席回報'),
                  value: '${attSvc.openFollowUpCount}',
                  subtitle: _t(
                    'Awaiting office review',
                    '待行政審閱',
                  ),
                  badgeBg: attSvc.openFollowUpCount == 0 ? p.greenBg : p.amberBg,
                  badgeColor: attSvc.openFollowUpCount == 0 ? p.green : p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Cover requests', '代課申請'),
                  value: '${activeCovers.length}',
                  subtitle: _t(
                    '${allUnassignedCovers.length} unassigned · ${coverSvc?.conflictCount ?? 0} conflicts',
                    '未指派 ${allUnassignedCovers.length}・衝堂 ${coverSvc?.conflictCount ?? 0}',
                  ),
                  badgeBg: allUnassignedCovers.isEmpty ? p.greenBg : p.amberBg,
                  badgeColor: allUnassignedCovers.isEmpty ? p.green : p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('School notices', '學校公告'),
                  value: '${notices.length}',
                  subtitle: _t(
                    '${noticeSvc?.totalAttentionCount ?? 0} needing attention',
                    '待閱讀／確認 ${noticeSvc?.totalAttentionCount ?? 0} 則',
                  ),
                  badgeBg: p.tealSoft,
                  badgeColor: p.teal,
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

          // Main 2-column dashboard matching InstructOS_Admin_Dashboard.png
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 860;
              final leftCol = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildTodayTimetableStrip(
                    p,
                    todayCovers: todayCovers,
                    nowMin: nowMin,
                    currentPeriodLabel: currentPeriodLabel,
                  ),
                  const SizedBox(height: 12),
                  _buildAttendanceCard(p, recentAttendance),
                  const SizedBox(height: 12),
                  _buildNoticesCard(context, p, notices, hasRouter),
                ],
              );
              final rightCol = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildNeedsAttentionCard(
                    p,
                    unassignedCovers: allUnassignedCovers,
                    openAttendance: openAttendance,
                    overdueEquipmentCount: overdueEquipmentCount,
                    flaggedEquipmentCount: flaggedEquipmentCount,
                  ),
                  const SizedBox(height: 12),
                  _buildWithinReachCard(context, p, hasRouter),
                ],
              );
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: leftCol),
                    const SizedBox(width: 12),
                    Expanded(flex: 4, child: rightCol),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  rightCol,
                  const SizedBox(height: 12),
                  leftCol,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTodayTimetableStrip(
    AdminV2Palette p, {
    required List<CoverRequestRecord> todayCovers,
    required int nowMin,
    required String? currentPeriodLabel,
  }) {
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
                      _t("Today's timetable", '今日節次總覽'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    Text(
                      _t(
                        'Eight periods · school bell-time pattern',
                        '八節課・全校作息鐘點',
                      ),
                      style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                key: const ValueKey('school-today-open-timetable-btn'),
                onPressed: onOpenAcademicAffairs,
                icon: Icon(Icons.chevron_right_rounded, size: 17, color: p.teal),
                label: Text(
                  _t('Open timetable', '開啟課表'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.teal,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, stripConstraints) {
              final tiles = [
                for (final per in kStandardPeriods)
                  () {
                    final span = kStandardPeriodTimes[per];
                    final startLabel = span != null
                        ? span.split(RegExp(r'[–\-]')).first.trim()
                        : null;
                    final endParts = span?.split(RegExp(r'[–\-]'));
                    final end = (endParts != null && endParts.length > 1)
                        ? _parseHhMm(endParts[1].trim())
                        : null;
                    final isNow = per == currentPeriodLabel;
                    final isEnded = end != null && nowMin > end;
                    final gapCount = todayCovers
                        .where((c) => c.period == per && c.isUnassigned)
                        .length;
                    final coveredCount = todayCovers
                        .where((c) => c.period == per && c.hasAssignedCover)
                        .length;

                    final bg = gapCount > 0
                        ? p.amberBg
                        : (isNow
                            ? p.tealSoft
                            : (coveredCount > 0 ? p.greenBg : p.surfaceMuted));
                    final border = gapCount > 0
                        ? p.amber
                        : (isNow
                            ? p.teal
                            : (coveredCount > 0 ? p.green : p.border));
                    final statusText = gapCount > 0
                        ? _t('$gapCount gap', '缺 $gapCount')
                        : (coveredCount > 0
                            ? _t('Covered', '已代課')
                            : (isNow
                                ? _t('Now', '進行中')
                                : (isEnded
                                    ? _t('Ended', '已結束')
                                    : _t('Open', '待上課'))));
                    final statusColor = gapCount > 0
                        ? p.amberInk
                        : (isNow
                            ? p.tealInk
                            : (coveredCount > 0 ? p.greenInk : p.inkMuted));

                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            per,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: p.ink,
                            ),
                          ),
                          if (startLabel != null && startLabel.isNotEmpty)
                            Text(
                              startLabel,
                              maxLines: 1,
                              style: TextStyle(fontSize: 10, color: p.inkMuted),
                            ),
                          const SizedBox(height: 2),
                          Text(
                            statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: statusColor,
                            ),
                          ),
                        ],
                      ),
                    );
                  }(),
              ];
              if (stripConstraints.maxWidth >= 500) {
                return Row(
                  children: [
                    for (var i = 0; i < tiles.length; i++) ...[
                      if (i > 0) const SizedBox(width: 5),
                      Expanded(child: tiles[i]),
                    ],
                  ],
                );
              }
              return Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tile in tiles) SizedBox(width: 72, child: tile),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAttendanceCard(
    AdminV2Palette p,
    List<AttendanceFollowUpRecord> recent,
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
                      _t('Communication & attendance', '通訊與出缺席回報'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    Text(
                      _t(
                        'Teacher reports only, not the official register',
                        '僅為教師課堂回報・非正式官方點名冊',
                      ),
                      style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: onOpenInbox,
                child: Text(
                  _t('View all', '檢視全部'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.teal,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (recent.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: Text(
                _t(
                  'No attendance follow-up reports yet.',
                  '目前尚無出缺席追蹤回報。',
                ),
                style: TextStyle(fontSize: 12.5, color: p.inkMuted),
              ),
            )
          else
            for (final rec in recent) ...[
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onOpenInboxRecord(rec.recordKey),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${rec.className} · ${rec.period} · ${rec.studentDisplayName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
                            Text(
                              '${rec.reportedByName} · ${switch (rec.status) {
                                LessonAttendanceStatus.present => _t('Present', '出席'),
                                LessonAttendanceStatus.late => _t('Late', '遲到'),
                                LessonAttendanceStatus.absent => _t('Absent', '缺席'),
                              }}',
                              style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      AdminV2Pill(
                        label: rec.followUpStatus == OfficeFollowUpStatus.handled
                            ? _t('Handled', '已處理')
                            : _t('Awaiting review', '待審閱'),
                        background:
                            rec.followUpStatus == OfficeFollowUpStatus.handled
                                ? p.greenBg
                                : p.amberBg,
                        foreground:
                            rec.followUpStatus == OfficeFollowUpStatus.handled
                                ? p.greenInk
                                : p.amberInk,
                        fontSize: 10.5,
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: p.border),
            ],
        ],
      ),
    );
  }

  Widget _buildNoticesCard(
    BuildContext context,
    AdminV2Palette p,
    List<dynamic> notices,
    bool hasRouter,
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
                      _t('School notices', '學校公告'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    Text(
                      _t(
                        'Publish once, deliver to the right staff',
                        '一次發佈，精準送達相關教職員',
                      ),
                      style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: hasRouter
                    ? () => context.go('${AppRoutes.communication}?tab=notices')
                    : null,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  backgroundColor: p.tealSoft,
                  foregroundColor: p.tealInk,
                  side: BorderSide(color: p.border),
                ),
                icon: const Icon(Icons.campaign_outlined, size: 15),
                label: Text(
                  _t('Open notices', '檢視公告'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (notices.isEmpty)
            Text(
              _t('No active school notices.', '目前無生效中的學校公告。'),
              style: TextStyle(fontSize: 12.5, color: p.inkMuted),
            )
          else
            for (final n in notices.take(3)) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        (n.title as String?) ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                    ),
                    AdminV2Pill(
                      label: _t('Active', '已發佈'),
                      background: p.blueBg,
                      foreground: p.blueInk,
                      fontSize: 10.5,
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildNeedsAttentionCard(
    AdminV2Palette p, {
    required List<CoverRequestRecord> unassignedCovers,
    required List<AttendanceFollowUpRecord> openAttendance,
    int overdueEquipmentCount = 0,
    int flaggedEquipmentCount = 0,
  }) {
    final equipAlertCount = overdueEquipmentCount + flaggedEquipmentCount;
    final total = unassignedCovers.length +
        openAttendance.length +
        (equipAlertCount > 0 ? 1 : 0);
    return AdminV2Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                _t('Needs attention', '待處理事項'),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: p.ink,
                ),
              ),
              const SizedBox(width: 8),
              AdminV2Pill(
                label: '$total',
                background: total > 0 ? p.amberBg : p.greenBg,
                foreground: total > 0 ? p.amberInk : p.greenInk,
                fontSize: 11,
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            _t(
              'Resolve exceptions, not every record',
              '優先處理異常項目與缺口',
            ),
            style: TextStyle(fontSize: 11.5, color: p.inkMuted),
          ),
          const SizedBox(height: 10),
          if (total == 0)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.greenBg.withValues(alpha: p.dark ? 0.35 : 0.7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _t(
                  'All clear — no unfilled covers or open attendance follow-ups.',
                  '一切正常，目前無缺代課或待審閱點名項目。',
                ),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: p.greenInk,
                ),
              ),
            )
          else ...[
            for (final cov in unassignedCovers.take(3))
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.amberBg.withValues(alpha: p.dark ? 0.35 : 0.65),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.amber.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _t(
                              'Unfilled cover · ${cov.period}',
                              '待安排代課・${cov.period}',
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: p.ink,
                            ),
                          ),
                          Text(
                            '${cov.className} · ${cov.dateIso}',
                            style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                          ),
                        ],
                      ),
                    ),
                    FilledButton(
                      onPressed: () => onOpenCoverRequest(cov.requestKey),
                      style: FilledButton.styleFrom(
                        backgroundColor: p.teal,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: Text(
                        _t('Assign', '指派'),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
            if (equipAlertCount > 0)
              Container(
                key: const ValueKey('school-today-equipment-alert-row'),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.amberBg.withValues(alpha: p.dark ? 0.35 : 0.65),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.amber.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _t(
                              'Equipment alerts ($equipAlertCount)',
                              '設備異常提醒（$equipAlertCount）',
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: p.ink,
                            ),
                          ),
                          Text(
                            _t(
                              '$overdueEquipmentCount overdue · $flaggedEquipmentCount quarantined/maintenance',
                              '逾期 $overdueEquipmentCount・停用／維修 $flaggedEquipmentCount',
                            ),
                            style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                          ),
                        ],
                      ),
                    ),
                    if (onOpenEquipment != null)
                      OutlinedButton(
                        onPressed: onOpenEquipment,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.ink,
                          side: BorderSide(color: p.border),
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        child: Text(
                          _t('Open', '檢視'),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                  ],
                ),
              ),
            if (openAttendance.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _t(
                              '${openAttendance.length} attendance report(s)',
                              '${openAttendance.length} 筆點名回報待處理',
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: p.ink,
                            ),
                          ),
                          Text(
                            _t(
                              'Teacher reports awaiting review',
                              '教師回報等待行政審閱',
                            ),
                            style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      onPressed: onOpenInbox,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        backgroundColor: p.tealSoft,
                        foregroundColor: p.tealInk,
                        side: BorderSide(color: p.border),
                      ),
                      child: Text(
                        _t('Review', '審閱'),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildWithinReachCard(
    BuildContext context,
    AdminV2Palette p,
    bool hasRouter,
  ) {
    return AdminV2Card(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _t('Within reach', '快速入口'),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ActionChip(
                backgroundColor: p.tealSoft,
                side: BorderSide(color: p.border),
                label: Text(_t('Office Inbox', '行政收件匣')),
                onPressed: onOpenInbox,
              ),
              ActionChip(
                backgroundColor: p.tealSoft,
                side: BorderSide(color: p.border),
                label: Text(_t('Timetable & Cover', '課表與代課')),
                onPressed: onOpenAcademicAffairs,
              ),
              ActionChip(
                backgroundColor: p.tealSoft,
                side: BorderSide(color: p.border),
                label: Text(_t('School notices', '學校公告')),
                onPressed: hasRouter
                    ? () => context.go('${AppRoutes.communication}?tab=notices')
                    : null,
              ),
              ActionChip(
                backgroundColor: p.tealSoft,
                side: BorderSide(color: p.border),
                label: Text(_t('Settings & access', '設定與權限')),
                onPressed: onOpenSettings,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
