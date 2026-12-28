import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';

/// Communication Centre Slice D / Admin Phase 1 — V2 Attendance Office Inbox &
/// Restricted Teacher Attendance Follow-Ups.
///
/// - When [allowTeacherFollowUps] is `false` (default), strictly enforces
///   Attendance Office / Admin role (preserving direct Office View access control).
/// - When [allowTeacherFollowUps] is `true`, teachers see ONLY their own
///   reported late/absent follow-ups while Office/Admin roles see the school queue.
/// - Completely hidden in Teach Mode (zero student names, IDs, statuses, or
///   semantic labels exposed).
/// - "Mark as handled" records a strictly neutral factual status and never
///   asserts parent contact or external official-register updates.
/// - Supports English / Traditional Chinese (`EN / 繁中`) on desktop and mobile.
class AttendanceOfficeWorkspace extends StatefulWidget {
  const AttendanceOfficeWorkspace({
    super.key,
    this.allowTeacherFollowUps = false,
    this.onBackToInbox,
    this.initialTraditionalChinese = false,
  });

  final bool allowTeacherFollowUps;
  final VoidCallback? onBackToInbox;
  final bool initialTraditionalChinese;

  @override
  State<AttendanceOfficeWorkspace> createState() =>
      _AttendanceOfficeWorkspaceState();
}

class _AttendanceOfficeWorkspaceState extends State<AttendanceOfficeWorkspace> {
  final TextEditingController _replyCtrl = TextEditingController();
  String _filter = 'all'; // 'all' | 'open' | 'handled'
  bool _mobileShowDetail = false;
  late bool _zh;

  @override
  void initState() {
    super.initState();
    _zh = widget.initialTraditionalChinese;
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  String _t(String en, String zh) => _zh ? zh : en;

  String _statusLabel(LessonAttendanceStatus status) {
    return switch (status) {
      LessonAttendanceStatus.present => _t('Present', '出席'),
      LessonAttendanceStatus.late => _t('Late', '遲到'),
      LessonAttendanceStatus.absent => _t('Absent', '缺席'),
    };
  }

  String _neutralHandledText(AttendanceFollowUpRecord rec) {
    if (!_zh) return rec.neutralStatusSummary;
    final who = (rec.handledByName ?? '行政人員').trim();
    return '由 $who 標記為已處理・狀態已記錄';
  }

  Future<void> _sendReply(AttendanceFollowUpService service, String key) async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty) return;
    _replyCtrl.clear();
    await service.sendFollowUpReply(text, recordKey: key);
  }

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    final osCtrl = Provider.of<GradeFlowOSController?>(context);
    if (osCtrl?.activeSurface == OSSurface.teach) {
      return CommRestrictedStateCard(
        key: const ValueKey('office-teach-mode-redacted'),
        icon: Icons.visibility_off_outlined,
        title: _t(
          'Attendance follow-up records are hidden in Teach Mode',
          '教學模式中已隱藏點名追蹤紀錄',
        ),
        subtitle: _t(
          'Student attendance statuses and office follow-up threads are completely redacted while presenting.',
          '簡報或課堂投影期間，所有學生出缺席狀態與行政追蹤對話均已完全遮蔽。',
        ),
      );
    }

    final service = context.watch<AttendanceFollowUpService>();
    if (service.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final isOffice = service.canAccessOfficeView;
    final canView =
        isOffice || (widget.allowTeacherFollowUps && service.hasAccess);
    if (!canView) {
      return CommRestrictedStateCard(
        key: const ValueKey('office-access-denied'),
        icon: Icons.lock_outline_rounded,
        title: _t('Office View restricted', '行政檢視權限受限'),
        subtitle: _t(
          'Office View is restricted to authorized Attendance Office and Admin staff.',
          '行政收件匣僅限經授權的學務／教務行政人員與系統管理員存取。',
        ),
      );
    }

    final allFollowUps = service.followUpRecords;
    final openList = allFollowUps
        .where((r) => r.followUpStatus == OfficeFollowUpStatus.open)
        .toList();
    final handledList = allFollowUps
        .where((r) => r.followUpStatus == OfficeFollowUpStatus.handled)
        .toList();
    final filtered = switch (_filter) {
      'open' => openList,
      'handled' => handledList,
      _ => allFollowUps,
    };

    AttendanceFollowUpRecord? selected = service.selectedRecord;
    if (selected == null ||
        !filtered.any((r) => r.recordKey == selected!.recordKey)) {
      selected = filtered.isNotEmpty ? filtered.first : null;
    }

    final canvasBg = p.dark ? p.canvas : const Color(0xFFEAF5F2);
    final cardBorder = p.dark ? p.line : const Color(0xFFD2E5E0);

    return Container(
      decoration: BoxDecoration(
        color: canvasBg,
        borderRadius: BorderRadius.circular(18),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // V2 Administration / Office Inbox Header
          _buildV2Header(
            context,
            p,
            service,
            isOffice: isOffice,
            cardBorder: cardBorder,
          ),
          const SizedBox(height: 8),
          // Real-data-only 3-card KPI Summary Row (zero fake metrics)
          _buildKpiStrip(p, service, cardBorder: cardBorder),
          const SizedBox(height: 8),
          // 2-pane Queue + Detail Workspace
          Expanded(
            child: allFollowUps.isEmpty
                ? CommExpandedPanel(
                    borderColor: cardBorder,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _t(
                                  'No late or absent lesson records require review.',
                                  '目前沒有待審閱的遲到或缺席課堂紀錄。',
                                ),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: p.text,
                                ),
                              ),
                              if (!isOffice) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _t(
                                    'To record lesson attendance, open a class from Classes and choose Attendance (or select a student seat in Classroom).',
                                    '如需登記課堂點名，請從「班級」開啟班級並選擇點名（或在教室座位表點選學生）。',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: p.textMuted,
                                    height: 1.4,
                                  ),
                                ),
                                if (GoRouter.maybeOf(context) != null) ...[
                                  const SizedBox(height: 14),
                                  OutlinedButton.icon(
                                    key: const ValueKey(
                                      'att-empty-open-classes',
                                    ),
                                    onPressed: () =>
                                        context.go(AppRoutes.osClasses),
                                    icon: const Icon(
                                      Icons.class_outlined,
                                      size: 17,
                                    ),
                                    label: Text(_t('Open Classes', '前往班級')),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 740;
                      final queuePane = _buildQueuePane(
                        p,
                        service,
                        allCount: allFollowUps.length,
                        openCount: openList.length,
                        handledCount: handledList.length,
                        filtered: filtered,
                        selected: selected,
                        wide: wide,
                        cardBorder: cardBorder,
                      );
                      final detailPane = selected == null
                          ? CommExpandedPanel(
                              borderColor: cardBorder,
                              child: Center(
                                child: Text(
                                  _t(
                                    'Select an attendance follow-up to inspect.',
                                    '請點選一筆點名追蹤紀錄以檢視詳情。',
                                  ),
                                  style: TextStyle(color: p.textMuted),
                                ),
                              ),
                            )
                          : _buildDetailPane(
                              context,
                              p,
                              service,
                              selected,
                              isOffice: isOffice,
                              showBack: !wide,
                              cardBorder: cardBorder,
                            );

                      if (wide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: constraints.maxWidth >= 1180 ? 344 : 304,
                              child: queuePane,
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: detailPane),
                          ],
                        );
                      }
                      return _mobileShowDetail ? detailPane : queuePane;
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildV2Header(
    BuildContext context,
    CommPalette p,
    AttendanceFollowUpService service, {
    required bool isOffice,
    required Color cardBorder,
  }) {
    final name = service.grant?.displayName ?? _t('Staff', '教職員');
    final headerBg = p.dark ? p.surface : Colors.white;
    final accentTeal = p.dark ? p.teal : const Color(0xFF0F6D66);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: headerBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cardBorder),
        boxShadow: [
          BoxShadow(
            color: p.shadowColor,
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 680;
          final copy = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: accentTeal,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      isOffice
                          ? _t(
                              'ADMINISTRATION / OFFICE INBOX · $name',
                              '校務行政 / 行政收件匣・$name',
                            )
                          : _t(
                              'TEACHER WORKSPACE / ATTENDANCE FOLLOW-UPS · $name',
                              '教師工作區 / 點名追蹤紀錄・$name',
                            ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: accentTeal,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                isOffice
                    ? _t('Office Inbox', '行政收件匣')
                    : _t('Attendance Follow-Ups', '點名追蹤紀錄'),
                style: TextStyle(
                  fontSize: narrow ? 17 : 19,
                  fontWeight: FontWeight.w800,
                  color: p.text,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isOffice
                    ? _t(
                        'Teacher attendance reports, replies, and factual handling · Not the official register.',
                        '集中處理教師點名回報、回覆與狀態記錄・此紀錄非正式官方點名冊。',
                      )
                    : _t(
                        'Only you and authorized Attendance Office staff see these follow-ups; private notes stay on your account.',
                        '僅您與授權行政人員可見此追蹤紀錄；教師私人備註僅保留於您的帳號。',
                      ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: p.textSecondary,
                  height: 1.32,
                ),
              ),
            ],
          );

          final controls = Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (isOffice)
                CommPill(
                  label: _t('Academic Affairs', '教務處'),
                  icon: Icons.account_balance_outlined,
                  background: p.tealSoft,
                  foreground: p.tealOnSoft,
                  borderColor: accentTeal.withValues(alpha: 0.22),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                ),
              // EN / 繁中 toggle
              OutlinedButton(
                key: const ValueKey('office-locale-toggle'),
                onPressed: () => setState(() => _zh = !_zh),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  backgroundColor: p.surfaceMuted,
                  foregroundColor: p.text,
                  side: BorderSide(color: cardBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: Text(
                  _zh ? 'EN / 繁中' : 'EN / ZH',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (widget.onBackToInbox != null)
                OutlinedButton(
                  key: const ValueKey('office-back-to-inbox-btn'),
                  onPressed: widget.onBackToInbox,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    backgroundColor: p.tealSoft,
                    foregroundColor: p.tealOnSoft,
                    side: BorderSide(
                      color: accentTeal.withValues(alpha: 0.28),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  child: Text(
                    isOffice
                        ? _t('Teacher Inbox', '教師收件匣')
                        : _t('View Teacher Inbox →', '返回教師收件匣 →'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          );

          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                copy,
                const SizedBox(height: 8),
                controls,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: copy),
              const SizedBox(width: 12),
              controls,
            ],
          );
        },
      ),
    );
  }

  Widget _buildKpiStrip(
    CommPalette p,
    AttendanceFollowUpService service, {
    required Color cardBorder,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 600;
        final cards = [
          _KpiCard(
            value: '${service.newFollowUpCount}',
            label: _t('Awaiting review', '待審閱'),
            sublabel: _t('Open reports', '未處理回報'),
            color: p.warn,
            badgeBg: p.warnBg,
            borderColor: cardBorder,
            compact: compact,
          ),
          _KpiCard(
            value: '${service.repliedInProgressCount}',
            label: _t('In progress', '處理中'),
            sublabel: _t('Replied threads', '已有回覆'),
            color: p.indigo,
            badgeBg: p.indigoBg,
            borderColor: cardBorder,
            compact: compact,
          ),
          _KpiCard(
            value: '${service.handledFollowUpCount}',
            label: _t('Handled', '已處理'),
            sublabel: _t('Status recorded', '狀態已記錄'),
            color: p.success,
            badgeBg: p.successBg,
            borderColor: cardBorder,
            compact: compact,
          ),
        ];

        return Row(
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) SizedBox(width: compact ? 8 : 10),
              Expanded(child: cards[i]),
            ],
          ],
        );
      },
    );
  }

  Widget _buildQueuePane(
    CommPalette p,
    AttendanceFollowUpService service, {
    required int allCount,
    required int openCount,
    required int handledCount,
    required List<AttendanceFollowUpRecord> filtered,
    required AttendanceFollowUpRecord? selected,
    required bool wide,
    required Color cardBorder,
  }) {
    return CommExpandedPanel(
      borderColor: cardBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _t(
                      'Attendance reports ($allCount)',
                      '點名回報清單（$allCount）',
                    ),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                CommFilterPill(
                  label: _t('All ($allCount)', '全部（$allCount）'),
                  selected: _filter == 'all',
                  onTap: () => setState(() => _filter = 'all'),
                ),
                CommFilterPill(
                  label: _t('Open ($openCount)', '待處理（$openCount）'),
                  selected: _filter == 'open',
                  onTap: () => setState(() => _filter = 'open'),
                ),
                CommFilterPill(
                  label: _t('Handled ($handledCount)', '已處理（$handledCount）'),
                  selected: _filter == 'handled',
                  onTap: () => setState(() => _filter = 'handled'),
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        _t(
                          'No follow-ups match this filter.',
                          '目前篩選條件下沒有符合的紀錄。',
                        ),
                        style: TextStyle(color: p.textMuted),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 9),
                    itemBuilder: (context, index) {
                      final rec = filtered[index];
                      final isSel = selected?.recordKey == rec.recordKey;
                      final isHandled =
                          rec.followUpStatus == OfficeFollowUpStatus.handled;
                      final replied = service.hasReply(rec.recordKey);
                      return CommSelectableCard(
                        key: ValueKey('office-record-${rec.recordKey}'),
                        selected: isSel,
                        leftAccentColor: isHandled
                            ? p.teal
                            : (replied ? p.indigo : p.warn),
                        onTap: () {
                          service.selectRecord(rec.recordKey);
                          if (!wide) {
                            setState(() => _mobileShowDetail = true);
                          }
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    rec.studentDisplayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                CommPill(
                                  label: isHandled
                                      ? _t('HANDLED', '已處理')
                                      : (replied
                                          ? _t('REPLIED', '已回覆')
                                          : _t('NEW', '新回報')),
                                  background: isHandled
                                      ? p.successBg
                                      : (replied ? p.indigoBg : p.warnBg),
                                  foreground: isHandled
                                      ? p.successText
                                      : (replied ? p.indigoText : p.warnText),
                                  fontSize: 10.5,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${rec.className} · ${rec.reportedByName}',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textMuted,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${_statusLabel(rec.status)} (${rec.dateIso} · ${rec.period})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailPane(
    BuildContext context,
    CommPalette p,
    AttendanceFollowUpService service,
    AttendanceFollowUpRecord rec, {
    required bool isOffice,
    required bool showBack,
    required Color cardBorder,
  }) {
    final isHandled = rec.followUpStatus == OfficeFollowUpStatus.handled;
    final myUid = service.grant?.uid ?? '';
    final messages = service.selectedRecordKey == rec.recordKey
        ? service.selectedMessages
        : const <AttendanceFollowUpMessage>[];
    final statusLabel = _statusLabel(rec.status);

    return CommExpandedPanel(
      borderColor: cardBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showBack)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.line)),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('office-mobile-back-btn'),
                  onPressed: () => setState(() => _mobileShowDetail = false),
                  icon: const Icon(Icons.arrow_back_rounded, size: 16),
                  label: Text(_t('Back to follow-ups', '返回清單')),
                ),
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              children: [
                // Top badges row
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        CommPill(
                          label: 'ATT-${rec.studentCode}',
                          background: p.indigoBg,
                          foreground: p.indigoText,
                        ),
                        CommPill(
                          label: isHandled
                              ? _t('STATUS: HANDLED', '狀態：已處理')
                              : _t('STATUS: OPEN', '狀態：待處理'),
                          background: isHandled ? p.successBg : p.warnBg,
                          foreground: isHandled ? p.successText : p.warnText,
                        ),
                      ],
                    ),
                    CommPill(
                      label: _t(
                        'Restricted · Teacher ↔ Attendance Office',
                        '受限存取・僅教師與行政',
                      ),
                      icon: Icons.visibility_outlined,
                      background: p.dangerBg,
                      foreground: p.dangerText,
                      borderColor: p.danger.withValues(alpha: 0.25),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '${rec.studentDisplayName} · ${rec.className}',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                    letterSpacing: -0.25,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _t(
                    'Recorded in Class Attendance: $statusLabel (${rec.dateIso} · ${rec.period}) · Reported by ${rec.reportedByName}',
                    '課堂點名紀錄：$statusLabel（${rec.dateIso}・${rec.period}）・回報教師：${rec.reportedByName}',
                  ),
                  style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                ),
                const SizedBox(height: 14),
                // Structured Metadata Box
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.surfaceMuted,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: cardBorder),
                  ),
                  child: Column(
                    children: [
                      _metaRow(
                        p,
                        _t('Linked Student ID', '學生編號'),
                        rec.studentCode,
                      ),
                      const SizedBox(height: 8),
                      _metaRow(
                        p,
                        _t('Attendance Record Timestamp', '紀錄更新時間'),
                        '${formatCommTimestamp(rec.updatedAt)} · rev ${rec.revision}',
                      ),
                      const SizedBox(height: 8),
                      _metaRow(
                        p,
                        _t('Visibility', '可見範圍'),
                        _t(
                          'Only ${rec.reportedByName} & Attendance Office',
                          '僅 ${rec.reportedByName} 與授權行政人員',
                        ),
                        valueColor: p.teal,
                      ),
                      const SizedBox(height: 8),
                      _metaRow(
                        p,
                        _t('Private Teacher Notes', '教師私人備註'),
                        _t(
                          'Strictly isolated on teacher account',
                          '僅存於教師私人帳號，行政無法檢視',
                        ),
                        valueColor: p.textMuted,
                      ),
                      const SizedBox(height: 8),
                      _metaRow(
                        p,
                        _t('Official Register Status', '官方點名冊狀態'),
                        _t(
                          'Teacher report only · not official register',
                          '僅為教師回報紀錄・非官方點名冊',
                        ),
                        valueColor: p.textMuted,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Follow-up activity / conversation thread
                for (final msg in messages) ...[
                  _buildReplyBubble(
                    p,
                    senderName: msg.senderName,
                    roleLabel: msg.senderRoleLabel,
                    timestamp: formatCommTimestamp(msg.createdAt),
                    body: msg.body,
                    isMe: msg.senderUid == myUid,
                  ),
                  const SizedBox(height: 10),
                ],

                // Neutral factual status entry when handled (never asserts parent contact or official register update)
                if (isHandled) ...[
                  _buildReplyBubble(
                    p,
                    senderName: rec.handledByName ??
                        _t('Attendance Office', '行政人員'),
                    roleLabel: _t('Attendance Office', '行政人員'),
                    timestamp:
                        formatCommTimestamp(rec.handledAt ?? rec.updatedAt),
                    body: _neutralHandledText(rec),
                    isMe: isOffice,
                    neutralStatus: true,
                  ),
                  const SizedBox(height: 10),
                ] else if (messages.isEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: p.surfaceMuted,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: cardBorder),
                    ),
                    child: Text(
                      _t(
                        'Operational attendance record synced automatically from Class Attendance. Reply below to coordinate with ${isOffice ? rec.reportedByName : 'Attendance Office'}.',
                        '此紀錄已由課堂點名自動同步。請於下方回覆以與${isOffice ? rec.reportedByName : '行政人員'}聯繫。',
                      ),
                      style: TextStyle(
                        fontSize: 13,
                        color: p.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Bottom Reply Composer + Neutral Mark as Handled bar
          Container(
            margin: const EdgeInsets.fromLTRB(14, 4, 14, 14),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: p.surfaceMuted,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 14,
                            color: p.warn,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              isOffice
                                  ? _t(
                                      'Replying directly to ${rec.reportedByName} (restricted)',
                                      '直接回覆 ${rec.reportedByName}（受限對話）',
                                    )
                                  : _t(
                                      'Replying directly to Attendance Office (restricted)',
                                      '直接回覆行政人員（受限對話）',
                                    ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isHandled)
                      CommPill(
                        label: _t('Handled', '已處理'),
                        icon: Icons.check_rounded,
                        background: p.successBg,
                        foreground: p.successText,
                      )
                    else if (isOffice)
                      OutlinedButton.icon(
                        key: ValueKey('office-handle-btn-${rec.recordKey}'),
                        onPressed: () => service.markHandled(rec.recordKey),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(44, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          side: BorderSide(color: p.teal),
                          foregroundColor: p.tealOnSoft,
                          backgroundColor: p.tealSoft,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(
                          Icons.check_circle_outline_rounded,
                          size: 16,
                        ),
                        label: Text(
                          _t('Mark as handled', '標記為已處理'),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: CallbackShortcuts(
                        bindings: {
                          const SingleActivator(
                            LogicalKeyboardKey.enter,
                            control: true,
                          ): () => _sendReply(service, rec.recordKey),
                        },
                        child: TextField(
                          key: const ValueKey('office-reply-input'),
                          controller: _replyCtrl,
                          minLines: 1,
                          maxLines: 3,
                          onSubmitted: (_) =>
                              _sendReply(service, rec.recordKey),
                          style: TextStyle(fontSize: 13.5, color: p.text),
                          decoration: InputDecoration(
                            hintText: isOffice
                                ? _t(
                                    'Reply to ${rec.reportedByName} (factual office update)...',
                                    '回覆 ${rec.reportedByName}（客觀處理進度）...',
                                  )
                                : _t(
                                    'Add a factual follow-up note for Attendance Office...',
                                    '新增給行政人員的補充說明...',
                                  ),
                            hintStyle:
                                TextStyle(color: p.textMuted, fontSize: 13),
                            filled: true,
                            fillColor: p.surface,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide: BorderSide(color: p.lineStrong),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide:
                                  BorderSide(color: p.teal, width: 1.5),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      key: const ValueKey('office-reply-send-btn'),
                      onPressed: () => _sendReply(service, rec.recordKey),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(44, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        backgroundColor: p.primaryButtonBg,
                        foregroundColor: p.primaryButtonFg,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      child: Text(
                        isOffice
                            ? _t('Send office reply', '送出行政回覆')
                            : _t('Send to Office', '送出給行政'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaRow(
    CommPalette p,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 12.5, color: p.textMuted),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: valueColor ?? p.text,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildReplyBubble(
    CommPalette p, {
    required String senderName,
    required String roleLabel,
    required String timestamp,
    required String body,
    required bool isMe,
    bool neutralStatus = false,
  }) {
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 560),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: neutralStatus
            ? p.successBg.withValues(alpha: p.dark ? 0.55 : 0.72)
            : (isMe
                ? p.tealSoft.withValues(alpha: p.dark ? 0.55 : 0.75)
                : p.surfaceMuted),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: neutralStatus
              ? p.success.withValues(alpha: 0.35)
              : (isMe ? p.teal.withValues(alpha: 0.32) : p.line),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            children: [
              Text(
                senderName,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: p.text,
                ),
              ),
              Text(
                '$roleLabel · $timestamp',
                style: TextStyle(fontSize: 11.5, color: p.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            body,
            style: TextStyle(fontSize: 13.5, color: p.text, height: 1.45),
          ),
        ],
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: [
        if (!isMe) ...[
          CommInitialsAvatar(name: senderName),
          const SizedBox(width: 10),
        ],
        Flexible(child: bubble),
        if (isMe) ...[
          const SizedBox(width: 10),
          CommInitialsAvatar(name: senderName, highlighted: true),
        ],
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.value,
    required this.label,
    required this.sublabel,
    required this.color,
    required this.badgeBg,
    required this.borderColor,
    required this.compact,
  });

  final String value;
  final String label;
  final String sublabel;
  final Color color;
  final Color badgeBg;
  final Color borderColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    if (compact) {
      return CommSurfacePanel(
        radius: 12,
        borderColor: borderColor,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: color,
                    height: 1.05,
                  ),
                ),
                const Spacer(),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: p.text,
              ),
            ),
          ],
        ),
      );
    }
    return CommSurfacePanel(
      radius: 12,
      borderColor: borderColor,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
                Text(
                  sublabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: p.textMuted,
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
