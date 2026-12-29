import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/components/time_slot_timetable.dart';
import 'package:gradeflow/models/cover_handover.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/cover_handover_service.dart';
import 'package:gradeflow/services/home_weekly_timetable_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';

/// InstructOS V2 Administration — Surface 3: Academic Affairs / School Today.
///
/// Matches `InstructOS_V2_03_Academic_Affairs.png` using real connected
/// services (`AttendanceFollowUpService`, `SchoolNoticeService`, account-scoped
/// `HomeWeeklyTimetableService`, and `CoverHandoverService`).
///
/// Honest capability boundary:
/// - Zero fake school-wide KPI metrics (`47/48`, `12/16`, etc.).
/// - Teachers arrange cover by default; authorised office fallback uses the
///   same shared record when school-wide cover permissions are enabled.
/// - Where school-wide timetable/cover feeds are not yet provisioned, shows a
///   clear, honest not-enabled state with no fake assignment buttons.
class AdminAcademicAffairsView extends StatefulWidget {
  const AdminAcademicAffairsView({
    super.key,
    required this.zh,
    required this.onOpenInbox,
    this.isSchoolToday = false,
    this.coverService = const CoverHandoverService(),
    this.timetableService = const HomeWeeklyTimetableService(),
    this.nowOverride,
  });

  final bool zh;
  final VoidCallback onOpenInbox;
  final bool isSchoolToday;
  final CoverHandoverService coverService;
  final HomeWeeklyTimetableService timetableService;
  final DateTime? nowOverride;

  @override
  State<AdminAcademicAffairsView> createState() =>
      _AdminAcademicAffairsViewState();
}

class _AdminAcademicAffairsViewState extends State<AdminAcademicAffairsView> {
  String? _loadedUid;
  bool _loading = true;
  List<TimeSlotClass> _todaySlots = const [];
  List<CoverHandover> _localHandovers = const [];

  DateTime get _now => widget.nowOverride ?? DateTime.now();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final uid = Provider.of<AuthService?>(context)?.currentUser?.userId ??
        Provider.of<AttendanceFollowUpService?>(context)?.grant?.uid;
    if (uid != _loadedUid) {
      _loadedUid = uid;
      _loadLocalData(uid);
    }
  }

  String _t(String en, String zh) => widget.zh ? zh : en;

  Future<void> _loadLocalData(String? uid) async {
    if (uid == null || uid.trim().isEmpty) {
      if (!mounted) return;
      setState(() {
        _todaySlots = const [];
        _localHandovers = const [];
        _loading = false;
      });
      return;
    }
    try {
      final schedule = await widget.timetableService.loadSelected(uid);
      final handovers = await widget.coverService.loadForUser(uid);
      final weekdayIndex = _now.weekday - 1;
      final slots = (schedule?.classes ?? const <TimeSlotClass>[])
          .where((e) => e.dayOfWeek == weekdayIndex)
          .toList()
        ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
      if (!mounted) return;
      setState(() {
        _todaySlots = slots;
        _localHandovers = handovers.values.toList();
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _todaySlots = const [];
        _localHandovers = const [];
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    final attSvc = context.watch<AttendanceFollowUpService>();
    final noticeSvc = Provider.of<SchoolNoticeService?>(context);
    final hasRouter = GoRouter.maybeOf(context) != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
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
              'Connected attendance operations, timetable visibility, and cover fallback policy.',
              '檢視已連線的點名追蹤、課表狀態與代課支援原則。',
            ),
            dateLabel: formatAdminDateBadge(_now, zh: widget.zh),
            subDateLabel: _t(
              'Real connected data only · no mock metrics',
              '僅顯示真實連線資料・不含虛構統計',
            ),
          ),
          const SizedBox(height: 16),

          // 4-card real/honest KPI row
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 700;
              final cards = [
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
                  title: _t('Local cover handovers', '本機代課交接'),
                  value: '${_localHandovers.length}',
                  subtitle: _t('Account-scoped only', '僅限個人帳號紀錄'),
                  badgeBg: p.blueBg,
                  badgeColor: p.blue,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('School timetable', '全校課表'),
                  value: '—',
                  subtitle: _t('Feed not enabled yet', '全校課表尚未啟用'),
                  badgeBg: p.surfaceMuted,
                  badgeColor: p.inkMuted,
                  badgeIcon: Icons.lock_outline_rounded,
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
          const SizedBox(height: 16),

          // 2-column layout matching V2_03
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 820;
              final leftColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildTimetableCard(p),
                  const SizedBox(height: 14),
                  _buildOperationsCard(context, p, attSvc, noticeSvc, hasRouter),
                ],
              );
              final rightColumn = _buildCoverFallbackCard(p);

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 62, child: leftColumn),
                    const SizedBox(width: 16),
                    Expanded(flex: 38, child: rightColumn),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  leftColumn,
                  const SizedBox(height: 14),
                  rightColumn,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTimetableCard(AdminV2Palette p) {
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
                      _t('School timetable · today', '今日課表總覽'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _t(
                        'Lesson-specific changes preserve the recurring timetable.',
                        '單節異動不影響既有週課表設定。',
                      ),
                      style: TextStyle(fontSize: 12, color: p.inkMuted),
                    ),
                  ],
                ),
              ),
              AdminV2Pill(
                label: _t('Read-only boundary', '權限邊界'),
                icon: Icons.lock_outline_rounded,
                background: p.surfaceMuted,
                foreground: p.inkMuted,
                borderColor: p.border,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_todaySlots.isNotEmpty) ...[
            AdminV2Pill(
              label: _t(
                'Account-scoped timetable (${_todaySlots.length} periods today)',
                '個人課表（今日 ${_todaySlots.length} 節）',
              ),
              background: p.tealSoft,
              foreground: p.tealInk,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final slot in _todaySlots)
                  Container(
                    width: 130,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.surfaceMuted,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${(slot.startMinutes ~/ 60).toString().padLeft(2, '0')}:${(slot.startMinutes % 60).toString().padLeft(2, '0')}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: p.teal,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          slot.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ] else
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: p.surfaceMuted,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.calendar_view_week_outlined,
                        size: 18,
                        color: p.teal,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _t(
                            'School-wide timetable feed not enabled in Phase 1',
                            '第一階段尚未啟用全校課表連線',
                          ),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: p.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _t(
                      'No school-wide timetable collection is provisioned yet. This surface will display live class and teacher period grids once shared timetable rules and imports are approved — no placeholder classes or fake conflict counts are shown.',
                      '目前尚未建置全校共享課表資料集與權限規則。待核准啟用後將顯示即時班級與教師節次表，本頁不顯示任何虛構班級或假衝突數據。',
                    ),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: p.inkSecondary,
                      height: 1.45,
                    ),
                  ),
                ],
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
          const SizedBox(height: 2),
          Text(
            _t(
              'Connected school workflows and clearly marked Phase 2 items.',
              '列出已連線校務功能與尚未啟用的後續項目。',
            ),
            style: TextStyle(fontSize: 12, color: p.inkMuted),
          ),
          const SizedBox(height: 12),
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
            subtitle: _t(
              'School-wide grading status aggregation requires separate approval.',
              '全校成績繳交彙整需另案審核權限與資料模型。',
            ),
            badge: AdminV2Pill(
              label: _t('Not enabled', '尚未啟用'),
              background: p.surfaceMuted,
              foreground: p.inkMuted,
              borderColor: p.border,
            ),
          ),
          Divider(height: 18, color: p.border),
          _operationRow(
            p,
            title: _t('Exam room allocation', '考場與監考分配'),
            subtitle: _t(
              'Not connected in Phase 1.',
              '第一階段尚未連線。',
            ),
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

  Widget _buildCoverFallbackCard(AdminV2Palette p) {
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
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              AdminV2Pill(
                label: _t('Teacher-led default', '教師優先安排'),
                background: p.tealSoft,
                foreground: p.tealInk,
              ),
              AdminV2Pill(
                label: _t('Shared record fallback', '行政同筆支援'),
                background: p.blueBg,
                foreground: p.blueInk,
              ),
            ],
          ),
          const SizedBox(height: 12),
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
                '預設由任課教師自行安排代課；若遇突發狀況（如臨時請假），授權教務行政人員可於同一筆共享紀錄上協助指派或調整代課，避免衝堂並保留原有週課表。',
              ),
              style: TextStyle(
                fontSize: 12.5,
                color: p.inkSecondary,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_localHandovers.isNotEmpty) ...[
            Text(
              _t(
                'Account-scoped cover handovers (${_localHandovers.length})',
                '個人帳號代課交接紀錄（${_localHandovers.length}）',
              ),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: p.ink,
              ),
            ),
            const SizedBox(height: 8),
            for (final h in _localHandovers.take(3))
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Text(
                  '${h.className} · ${h.dateIso}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
              ),
          ] else
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: p.amberBg.withValues(alpha: p.dark ? 0.35 : 0.65),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.amber.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t(
                      'Office cover assignment not enabled yet',
                      '行政代課指派功能尚未啟用',
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: p.amberInk,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _t(
                      'Shared school-wide cover records and candidate availability require separate Firestore rules and data-model approval. No fake candidate list or confirm action is rendered.',
                      '跨教師共享代課紀錄與可用節次查詢需另案核准資料模型與安全規則。本頁不提供虛構候選名單或假確認按鈕。',
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: p.inkSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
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
