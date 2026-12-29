import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';

/// InstructOS V2 Administration — Surface 2: Office Inbox.
///
/// Matches `InstructOS_V2_02_Office_Inbox.png` inside the unified V2 Admin
/// shell, backed directly by the existing `AttendanceFollowUpService`.
/// Unsupported request types (e.g. Cover requests) are visibly labeled as not
/// yet enabled — never fake working controls.
class AdminOfficeInboxView extends StatefulWidget {
  const AdminOfficeInboxView({
    super.key,
    required this.zh,
    this.nowOverride,
  });

  final bool zh;
  final DateTime? nowOverride;

  @override
  State<AdminOfficeInboxView> createState() => _AdminOfficeInboxViewState();
}

class _AdminOfficeInboxViewState extends State<AdminOfficeInboxView> {
  final TextEditingController _replyCtrl = TextEditingController();
  String _statusFilter = 'all'; // 'all' | 'open' | 'handled'
  bool _mobileShowDetail = false;

  DateTime get _now => widget.nowOverride ?? DateTime.now();

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  String _t(String en, String zh) => widget.zh ? zh : en;

  String _statusLabel(LessonAttendanceStatus status) {
    return switch (status) {
      LessonAttendanceStatus.present => _t('Present', '出席'),
      LessonAttendanceStatus.late => _t('Late', '遲到'),
      LessonAttendanceStatus.absent => _t('Absent', '缺席'),
    };
  }

  String _neutralHandledText(AttendanceFollowUpRecord rec) {
    if (!widget.zh) return rec.neutralStatusSummary;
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
    final p = AdminV2Palette.of(context);
    final service = context.watch<AttendanceFollowUpService>();

    final allFollowUps = service.followUpRecords;
    final openList = allFollowUps
        .where((r) => r.followUpStatus == OfficeFollowUpStatus.open)
        .toList();
    final handledList = allFollowUps
        .where((r) => r.followUpStatus == OfficeFollowUpStatus.handled)
        .toList();
    final filtered = switch (_statusFilter) {
      'open' => openList,
      'handled' => handledList,
      _ => allFollowUps,
    };

    AttendanceFollowUpRecord? selected = service.selectedRecord;
    if (selected == null ||
        !filtered.any((r) => r.recordKey == selected!.recordKey)) {
      selected = filtered.isNotEmpty ? filtered.first : null;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminV2PageHeader(
            breadcrumb: _t(
              'ADMINISTRATION / OFFICE INBOX',
              '校務行政 / 行政收件匣',
            ),
            title: _t('Office Inbox', '行政收件匣'),
            subtitle: _t(
              'One shared list for attendance follow-ups and resolutions · Teacher reports are not the official register.',
              '集中處理教師點名追蹤、回覆與結案紀錄・此紀錄非正式官方點名冊。',
            ),
            dateLabel: formatAdminDateBadge(_now, zh: widget.zh),
            subDateLabel: _t(
              'Connected to live attendance queue',
              '已連線至點名追蹤佇列',
            ),
          ),
          const SizedBox(height: 14),

          // 4-card real KPI strip (zero fake metrics)
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 700;
              final cards = [
                AdminV2KpiCard(
                  title: _t('Awaiting review', '待審閱'),
                  value: '${service.newFollowUpCount}',
                  subtitle: _t('New teacher reports', '新送達回報'),
                  badgeBg: p.amberBg,
                  badgeColor: p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('In progress', '處理中'),
                  value: '${service.repliedInProgressCount}',
                  subtitle: _t('Replied open threads', '已回覆未結案'),
                  badgeBg: p.blueBg,
                  badgeColor: p.blue,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Open total', '未結案總計'),
                  value: '${service.openFollowUpCount}',
                  subtitle: _t('Requires office handling', '待行政標記處理'),
                  badgeBg: p.amberBg,
                  badgeColor: p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Handled', '已處理'),
                  value: '${service.handledFollowUpCount}',
                  subtitle: _t('Audit history retained', '保留客觀處理紀錄'),
                  badgeBg: p.greenBg,
                  badgeColor: p.green,
                  compact: narrow,
                ),
              ];
              if (narrow) {
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: cards[0]),
                        const SizedBox(width: 8),
                        Expanded(child: cards[1]),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: cards[2]),
                        const SizedBox(width: 8),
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
          const SizedBox(height: 14),

          // Unified V2 Inbox Container (Filter bar + 2-pane split)
          Expanded(
            child: AdminV2Card(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Filter bar matching V2_02
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: p.border)),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AdminV2Pill(
                          label: _t('Academic Affairs', '教務處'),
                          icon: Icons.account_balance_outlined,
                          background: p.tealSoft,
                          foreground: p.tealInk,
                          borderColor: p.teal.withValues(alpha: 0.25),
                        ),
                        AdminV2Pill(
                          label: _t(
                            'Attendance (${allFollowUps.length})',
                            '點名追蹤（${allFollowUps.length}）',
                          ),
                          background: p.teal,
                          foreground: Colors.white,
                        ),
                        AdminV2Pill(
                          label: _t(
                            'Cover requests · Not enabled',
                            '代課申請・尚未啟用',
                          ),
                          background: p.surfaceMuted,
                          foreground: p.inkMuted,
                          borderColor: p.border,
                        ),
                        const SizedBox(width: 4),
                        _filterChip(
                          p,
                          label: _t(
                            'All (${allFollowUps.length})',
                            '全部（${allFollowUps.length}）',
                          ),
                          active: _statusFilter == 'all',
                          onTap: () => setState(() => _statusFilter = 'all'),
                        ),
                        _filterChip(
                          p,
                          label: _t(
                            'Open (${openList.length})',
                            '待處理（${openList.length}）',
                          ),
                          active: _statusFilter == 'open',
                          onTap: () => setState(() => _statusFilter = 'open'),
                        ),
                        _filterChip(
                          p,
                          label: _t(
                            'Handled (${handledList.length})',
                            '已處理（${handledList.length}）',
                          ),
                          active: _statusFilter == 'handled',
                          onTap: () =>
                              setState(() => _statusFilter = 'handled'),
                        ),
                      ],
                    ),
                  ),

                  // 2-pane desktop / mobile drill-in body
                  Expanded(
                    child: allFollowUps.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _t(
                                  'No late or absent lesson records require office review.',
                                  '目前沒有待審閱的遲到或缺席課堂紀錄。',
                                ),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: p.inkSecondary,
                                ),
                              ),
                            ),
                          )
                        : LayoutBuilder(
                            builder: (context, constraints) {
                              final wide = constraints.maxWidth >= 700;
                              final queuePane = _buildQueueList(
                                p,
                                service,
                                filtered: filtered,
                                selected: selected,
                                wide: wide,
                              );
                              final detailPane = selected == null
                                  ? Center(
                                      child: Text(
                                        _t(
                                          'Select a request to inspect.',
                                          '請點選一筆紀錄以檢視詳情。',
                                        ),
                                        style: TextStyle(color: p.inkMuted),
                                      ),
                                    )
                                  : _buildDetailPane(
                                      p,
                                      service,
                                      selected,
                                      showBack: !wide,
                                    );

                              if (wide) {
                                return Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    SizedBox(
                                      width: constraints.maxWidth >= 1020
                                          ? 360
                                          : 300,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          border: Border(
                                            right: BorderSide(color: p.border),
                                          ),
                                        ),
                                        child: queuePane,
                                      ),
                                    ),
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
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQueueList(
    AdminV2Palette p,
    AttendanceFollowUpService service, {
    required List<AttendanceFollowUpRecord> filtered,
    required AttendanceFollowUpRecord? selected,
    required bool wide,
  }) {
    if (filtered.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            _t('No follow-ups match this filter.', '此篩選條件下沒有符合的項目。'),
            style: TextStyle(color: p.inkMuted),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              Text(
                _t('REQUESTS', '待辦項目'),
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: p.inkMuted,
                ),
              ),
              const Spacer(),
              Text(
                _t('STATUS', '狀態'),
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: p.inkMuted,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
            itemCount: filtered.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final rec = filtered[index];
              final isSel = selected?.recordKey == rec.recordKey;
              final isHandled =
                  rec.followUpStatus == OfficeFollowUpStatus.handled;
              final replied = service.hasReply(rec.recordKey);

              return InkWell(
                key: ValueKey('office-record-${rec.recordKey}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  service.selectRecord(rec.recordKey);
                  if (!wide) setState(() => _mobileShowDetail = true);
                },
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isSel ? p.tealSoft : p.cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSel ? p.teal : p.border,
                      width: isSel ? 1.4 : 1,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ATT-${rec.studentCode}',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: p.teal,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${_statusLabel(rec.status)} · ${rec.studentDisplayName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: p.ink,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${rec.reportedByName} · ${rec.className} · ${rec.period}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      AdminV2Pill(
                        label: isHandled
                            ? _t('Handled', '已處理')
                            : (replied
                                ? _t('Office review', '已回覆')
                                : _t('Open', '待處理')),
                        background: isHandled
                            ? p.greenBg
                            : (replied ? p.blueBg : p.amberBg),
                        foreground: isHandled
                            ? p.greenInk
                            : (replied ? p.blueInk : p.amberInk),
                        fontSize: 10.5,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDetailPane(
    AdminV2Palette p,
    AttendanceFollowUpService service,
    AttendanceFollowUpRecord rec, {
    required bool showBack,
  }) {
    final isHandled = rec.followUpStatus == OfficeFollowUpStatus.handled;
    final messages = service.selectedRecordKey == rec.recordKey
        ? service.selectedMessages
        : const <AttendanceFollowUpMessage>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showBack)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('office-mobile-back-btn'),
                onPressed: () => setState(() => _mobileShowDetail = false),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: Text(_t('Back to requests', '返回清單')),
              ),
            ),
          ),
        Expanded(
          child: ListView(
            key: const ValueKey('office-detail-list'),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            children: [
              Text(
                'ATT-${rec.studentCode} / ${_t('ATTENDANCE FOLLOW-UP', '點名追蹤紀錄')}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: p.teal,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${rec.studentDisplayName} · ${rec.className}',
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: p.ink,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  AdminV2Pill(
                    label: '${_statusLabel(rec.status)} · ${rec.period}',
                    background: p.amberBg,
                    foreground: p.amberInk,
                  ),
                  AdminV2Pill(
                    label: isHandled
                        ? _t('Handled', '已處理')
                        : _t('Open for review', '待行政處理'),
                    background: isHandled ? p.greenBg : p.blueBg,
                    foreground: isHandled ? p.greenInk : p.blueInk,
                  ),
                  AdminV2Pill(
                    label: _t(
                      'Restricted · Teacher & Office',
                      '受限存取・教師與行政',
                    ),
                    icon: Icons.lock_outline_rounded,
                    background: p.dangerBg,
                    foreground: p.dangerInk,
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Structured details (matching V2_02 right pane)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  children: [
                    _kvRow(
                      p,
                      _t('Reported by', '回報教師'),
                      rec.reportedByName,
                    ),
                    const SizedBox(height: 7),
                    _kvRow(
                      p,
                      _t('Lesson', '課堂時段'),
                      '${rec.dateIso} · ${rec.period} · rev ${rec.revision}',
                    ),
                    const SizedBox(height: 7),
                    _kvRow(
                      p,
                      _t('Private teacher notes', '教師私人備註'),
                      _t(
                        'Strictly isolated on teacher account',
                        '僅存於教師私人帳號，行政不可見',
                      ),
                      valueColor: p.inkMuted,
                    ),
                    const SizedBox(height: 7),
                    _kvRow(
                      p,
                      _t('Official register', '官方點名冊'),
                      _t(
                        'Teacher report only · not official register',
                        '僅為教師回報・非正式官方點名冊',
                      ),
                      valueColor: p.inkMuted,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Respond & resolve box
              Text(
                _t('Respond & resolve', '回覆與結案處理'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _t(
                  'Keep the reporting teacher and office on the same shared record.',
                  '讓回報教師與行政人員同步檢視同一筆共享紀錄。',
                ),
                style: TextStyle(fontSize: 12, color: p.inkMuted),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CallbackShortcuts(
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
                        onSubmitted: (_) => _sendReply(service, rec.recordKey),
                        style: TextStyle(fontSize: 13.5, color: p.ink),
                        decoration: InputDecoration(
                          hintText: _t(
                            'Reply to ${rec.reportedByName} (factual office update)...',
                            '回覆 ${rec.reportedByName}（客觀行政進度）...',
                          ),
                          hintStyle:
                              TextStyle(color: p.inkMuted, fontSize: 12.5),
                          filled: true,
                          fillColor: p.cardBg,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.borderStrong),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.teal, width: 1.5),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          key: const ValueKey('office-reply-send-btn'),
                          onPressed: () => _sendReply(service, rec.recordKey),
                          style: FilledButton.styleFrom(
                            backgroundColor: p.teal,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(
                            _t('Send office reply', '送出行政回覆'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (isHandled)
                          AdminV2Pill(
                            label: _t('Handled', '已處理'),
                            icon: Icons.check_rounded,
                            background: p.greenBg,
                            foreground: p.greenInk,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          )
                        else
                          OutlinedButton.icon(
                            key: ValueKey('office-handle-btn-${rec.recordKey}'),
                            onPressed: () => service.markHandled(rec.recordKey),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: p.tealSoft,
                              foregroundColor: p.tealInk,
                              side: BorderSide(color: p.teal),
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
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Activity timeline matching V2_02
              Text(
                _t('Activity', '處理歷程'),
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 8),
              _activityDotRow(
                p,
                time: formatCommTimestamp(rec.updatedAt),
                text: _t(
                  '${rec.reportedByName} reported ${_statusLabel(rec.status)} (${rec.dateIso} · ${rec.period}).',
                  '${rec.reportedByName} 回報${_statusLabel(rec.status)}（${rec.dateIso}・${rec.period}）。',
                ),
                accent: p.teal,
              ),
              for (final msg in messages)
                _activityDotRow(
                  p,
                  time: formatCommTimestamp(msg.createdAt),
                  text: '${msg.senderName} (${msg.senderRoleLabel}): ${msg.body}',
                  accent: p.blue,
                ),
              if (isHandled)
                _activityDotRow(
                  p,
                  time: formatCommTimestamp(rec.handledAt ?? rec.updatedAt),
                  text: _neutralHandledText(rec),
                  accent: p.green,
                )
              else
                _activityDotRow(
                  p,
                  time: _t('Now', '目前'),
                  text: _t(
                    'Awaiting office handling confirmation.',
                    '等待行政人員確認處理狀態。',
                  ),
                  accent: p.inkMuted,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filterChip(
    AdminV2Palette p, {
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: active ? p.tealSoft : p.surfaceMuted,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? p.teal : p.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? p.tealInk : p.inkSecondary,
          ),
        ),
      ),
    );
  }

  Widget _kvRow(
    AdminV2Palette p,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 145,
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: p.inkMuted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: valueColor ?? p.ink,
            ),
          ),
        ),
      ],
    );
  }

  Widget _activityDotRow(
    AdminV2Palette p, {
    required String time,
    required String text,
    required Color accent,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 5),
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 84,
            child: Text(
              time,
              style: TextStyle(fontSize: 11.5, color: p.inkMuted),
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12.5, color: p.ink, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
