import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/components/admin/cover_handover_workspace.dart';
import 'package:gradeflow/components/admin/cover_request_sheet.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/models/equipment.dart';
import 'package:gradeflow/os/surfaces/equipment_surface.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/cover_request_service.dart';
import 'package:gradeflow/services/equipment_service.dart';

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
    this.onAssignCoverInAcademicAffairs,
    this.onOpenEquipment,
    this.nowOverride,
  });

  final bool zh;
  final ValueChanged<String>? onAssignCoverInAcademicAffairs;
  final VoidCallback? onOpenEquipment;
  final DateTime? nowOverride;

  @override
  State<AdminOfficeInboxView> createState() => _AdminOfficeInboxViewState();
}

class _AdminOfficeInboxViewState extends State<AdminOfficeInboxView> {
  final TextEditingController _replyCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _typeFilter = 'all'; // 'all' | 'attendance' | 'cover'
  String _statusFilter = 'all'; // 'all' | 'open' | 'handled'
  String? _selectedCoverKey;
  bool _mobileShowDetail = false;

  DateTime get _now => widget.nowOverride ?? DateTime.now();

  @override
  void dispose() {
    _replyCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  String _roleLabel(String? raw) {
    final clean = (raw ?? '').trim();
    if (!widget.zh) return clean.isEmpty ? 'Staff' : clean;
    if (clean == 'Academic Affairs') return '教務處';
    if (clean == 'Class Teacher') return '任課教師';
    if (clean == 'Attendance Office') return '學務／點名行政';
    return clean.isEmpty ? '行政人員' : clean;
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
    final coverSvc = Provider.of<CoverRequestService?>(context);

    final allFollowUps = service.followUpRecords;
    final allCovers = coverSvc?.activeRequests ?? const <CoverRequestRecord>[];
    final openList = allFollowUps
        .where((r) => r.followUpStatus == OfficeFollowUpStatus.open)
        .toList();
    final handledList = allFollowUps
        .where((r) => r.followUpStatus == OfficeFollowUpStatus.handled)
        .toList();
    final q = _searchQuery.trim().toLowerCase();
    final filteredAttendance = switch (_statusFilter) {
      'open' => openList,
      'handled' => handledList,
      _ => allFollowUps,
    }
        .where((r) =>
            q.isEmpty ||
            r.studentDisplayName.toLowerCase().contains(q) ||
            r.className.toLowerCase().contains(q) ||
            r.reportedByName.toLowerCase().contains(q) ||
            r.period.toLowerCase().contains(q))
        .toList();
    final filteredCovers = switch (_statusFilter) {
      'open' => allCovers.where((c) => c.isUnassigned).toList(),
      'handled' => allCovers.where((c) => !c.isUnassigned).toList(),
      _ => allCovers,
    }
        .where((c) =>
            q.isEmpty ||
            c.className.toLowerCase().contains(q) ||
            c.requestedByName.toLowerCase().contains(q) ||
            (c.assignedCoverName ?? '').toLowerCase().contains(q) ||
            c.reason.toLowerCase().contains(q) ||
            c.period.toLowerCase().contains(q))
        .toList();
    final visibleAttendance =
        _typeFilter == 'cover' ? const <AttendanceFollowUpRecord>[] : filteredAttendance;
    final visibleCovers =
        _typeFilter == 'attendance' ? const <CoverRequestRecord>[] : filteredCovers;

    CoverRequestRecord? selectedCover;
    if (_selectedCoverKey != null) {
      for (final c in visibleCovers) {
        if (c.requestKey == _selectedCoverKey) {
          selectedCover = c;
          break;
        }
      }
    }
    if (selectedCover == null && _typeFilter == 'cover' && visibleCovers.isNotEmpty) {
      selectedCover = visibleCovers.first;
    }

    AttendanceFollowUpRecord? selected =
        selectedCover != null ? null : service.selectedRecord;
    if (selectedCover == null &&
        (selected == null ||
            !visibleAttendance.any((r) => r.recordKey == selected!.recordKey))) {
      selected = visibleAttendance.isNotEmpty ? visibleAttendance.first : null;
      if (selected == null && visibleCovers.isNotEmpty) {
        selectedCover = visibleCovers.first;
      }
    }

    final totalOpen = service.openFollowUpCount + (coverSvc?.unassignedCount ?? 0);
    final totalHandled = service.handledFollowUpCount +
        (coverSvc?.assignedCount ?? 0) +
        (coverSvc?.confirmedCount ?? 0);

    final isCompactMobileDetail =
        _mobileShowDetail && MediaQuery.sizeOf(context).width < 700;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isCompactMobileDetail ? 10 : 16,
        isCompactMobileDetail ? 8 : 12,
        isCompactMobileDetail ? 10 : 16,
        12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isCompactMobileDetail) ...[
          AdminV2PageHeader(
            breadcrumb: _t(
              'ADMINISTRATION / OFFICE INBOX',
              '校務行政 / 行政收件匣',
            ),
            title: _t('Office Inbox', '行政收件匣'),
            subtitle: _t(
              'One shared list for cover, attendance follow-ups and resolutions · Teacher reports are not the official register.',
              '集中處理代課、教師點名追蹤、回覆與結案紀錄・此紀錄非正式官方點名冊。',
            ),
            dateLabel: formatAdminDateBadge(_now, zh: widget.zh),
            subDateLabel: _t(
              'Connected to live office queue',
              '已連線至即時行政佇列',
            ),
          ),
          const SizedBox(height: 10),
          Builder(builder: (context) {
            if (!EquipmentSurface.routeAvailable) {
              return const SizedBox.shrink();
            }
            final equipSvc = Provider.of<EquipmentService?>(context);
            if (equipSvc == null || !equipSvc.isLoaded) {
              return const SizedBox.shrink();
            }
            final overdue = equipSvc.bookings
                .where((b) => b.status == EquipmentBookingStatus.overdue)
                .length;
            final flagged = equipSvc.quarantinedOrBrokenItems.length;
            if (overdue == 0 && flagged == 0) {
              return const SizedBox.shrink();
            }
            return Container(
              key: const ValueKey('inbox-equipment-alert-strip'),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: p.amberBg.withValues(alpha: p.dark ? 0.35 : 0.72),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.amber.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: [
                  Icon(Icons.devices_other_rounded, size: 17, color: p.amberInk),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _t(
                        'Equipment alerts: $overdue overdue · $flagged quarantined/maintenance',
                        '設備異常提醒：逾期 $overdue・停用／維修 $flagged',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.amberInk,
                      ),
                    ),
                  ),
                  if (widget.onOpenEquipment != null)
                    TextButton(
                      onPressed: widget.onOpenEquipment,
                      child: Text(_t('Open Equipment', '前往設備管理')),
                    ),
                ],
              ),
            );
          }),

          // 4-card real KPI strip (zero fake metrics)
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 700;
              final cards = [
                AdminV2KpiCard(
                  title: _t('Unassigned / new', '未指派／待審閱'),
                  value: '$totalOpen',
                  subtitle: _t(
                    '${coverSvc?.unassignedCount ?? 0} cover · ${service.openFollowUpCount} attendance',
                    '代課 ${coverSvc?.unassignedCount ?? 0}・點名 ${service.openFollowUpCount}',
                  ),
                  badgeBg: p.amberBg,
                  badgeColor: p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('In progress', '處理中'),
                  value: '${service.repliedInProgressCount + (coverSvc?.assignedCount ?? 0)}',
                  subtitle: _t('Replied or assigned', '已回覆或已指派'),
                  badgeBg: p.blueBg,
                  badgeColor: p.blue,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Cover requests', '代課申請'),
                  value: '${allCovers.length}',
                  subtitle: _t(
                    '${coverSvc?.unassignedCount ?? 0} unassigned',
                    '尚未指派 ${coverSvc?.unassignedCount ?? 0} 筆',
                  ),
                  badgeBg: p.amberBg,
                  badgeColor: p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Resolved', '已處理／確認'),
                  value: '$totalHandled',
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
          const SizedBox(height: 10),
          ],

          // Unified V2 Inbox Container (Filter bar + 2-pane split)
          Expanded(
            child: AdminV2Card(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Filter bar matching V2_02 (hidden on mobile detail drill-in)
                  if (!isCompactMobileDetail)
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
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
                        _filterChip(
                          p,
                          label: _t(
                            'All types (${allFollowUps.length + allCovers.length})',
                            '全部類型（${allFollowUps.length + allCovers.length}）',
                          ),
                          active: _typeFilter == 'all',
                          onTap: () => setState(() => _typeFilter = 'all'),
                        ),
                        _filterChip(
                          p,
                          key: const ValueKey('inbox-type-cover'),
                          label: _t(
                            'Cover (${allCovers.length})',
                            '代課申請（${allCovers.length}）',
                          ),
                          active: _typeFilter == 'cover',
                          onTap: () => setState(() {
                            _typeFilter = 'cover';
                            if (allCovers.isNotEmpty) {
                              _selectedCoverKey = allCovers.first.requestKey;
                            }
                          }),
                        ),
                        _filterChip(
                          p,
                          key: const ValueKey('inbox-type-attendance'),
                          label: _t(
                            'Attendance (${allFollowUps.length})',
                            '點名追蹤（${allFollowUps.length}）',
                          ),
                          active: _typeFilter == 'attendance',
                          onTap: () => setState(() {
                            _typeFilter = 'attendance';
                            _selectedCoverKey = null;
                          }),
                        ),
                        const SizedBox(width: 4),
                        _filterChip(
                          p,
                          label: _t('All', '全部'),
                          active: _statusFilter == 'all',
                          onTap: () => setState(() => _statusFilter = 'all'),
                        ),
                        _filterChip(
                          p,
                          label: _t('Open', '待處理'),
                          active: _statusFilter == 'open',
                          onTap: () => setState(() => _statusFilter = 'open'),
                        ),
                        _filterChip(
                          p,
                          label: _t('Handled', '已處理'),
                          active: _statusFilter == 'handled',
                          onTap: () =>
                              setState(() => _statusFilter = 'handled'),
                        ),
                        if (coverSvc != null && coverSvc.hasAccess)
                          OutlinedButton.icon(
                            key: const ValueKey('inbox-new-cover-btn'),
                            onPressed: () =>
                                showCoverRequestSheet(context, zh: widget.zh),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(44, 30),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              backgroundColor: p.teal,
                              foregroundColor: Colors.white,
                              side: BorderSide.none,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            icon: const Icon(Icons.add_rounded, size: 15),
                            label: Text(
                              _t('New cover request', '新增代課申請'),
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        SizedBox(
                          width: 210,
                          height: 32,
                          child: TextField(
                            key: const ValueKey('inbox-search-input'),
                            controller: _searchCtrl,
                            onChanged: (v) => setState(() => _searchQuery = v),
                            style: TextStyle(fontSize: 12, color: p.ink),
                            decoration: InputDecoration(
                              isDense: true,
                              prefixIcon: Icon(
                                Icons.search_rounded,
                                size: 15,
                                color: p.inkMuted,
                              ),
                              hintText: _t('Search inbox...', '搜尋收件匣...'),
                              hintStyle: TextStyle(
                                fontSize: 11.5,
                                color: p.inkMuted,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(999),
                                borderSide: BorderSide(color: p.border),
                              ),
                              suffixIcon: q.isNotEmpty
                                  ? IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        setState(() => _searchQuery = '');
                                      },
                                      icon: Icon(
                                        Icons.close_rounded,
                                        size: 14,
                                        color: p.inkMuted,
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 2-pane desktop / mobile drill-in body
                  Expanded(
                    child: (allFollowUps.isEmpty && allCovers.isEmpty)
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _t(
                                  'No cover requests or attendance follow-ups require office review.',
                                  '目前沒有待審閱的代課申請或點名追蹤紀錄。',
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
                                filteredCovers: visibleCovers,
                                filteredAttendance: visibleAttendance,
                                selectedCover: selectedCover,
                                selected: selected,
                                wide: wide,
                              );
                              final detailPane = selectedCover != null
                                  ? _buildCoverDetailPane(
                                      p,
                                      coverSvc,
                                      selectedCover,
                                      showBack: !wide,
                                    )
                                  : (selected == null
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
                                        ));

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
    required List<CoverRequestRecord> filteredCovers,
    required List<AttendanceFollowUpRecord> filteredAttendance,
    required CoverRequestRecord? selectedCover,
    required AttendanceFollowUpRecord? selected,
    required bool wide,
  }) {
    final totalCount = filteredCovers.length + filteredAttendance.length;
    if (totalCount == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            _t('No requests match this filter.', '此篩選條件下沒有符合的項目。'),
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
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
            children: [
              for (final cov in filteredCovers) ...[
                _buildCoverQueueTile(
                  p,
                  cov,
                  isSel: selectedCover?.requestKey == cov.requestKey,
                  onTap: () {
                    setState(() {
                      _selectedCoverKey = cov.requestKey;
                      if (!wide) _mobileShowDetail = true;
                    });
                  },
                ),
                const SizedBox(height: 6),
              ],
              for (final rec in filteredAttendance) ...[
                _buildAttendanceQueueTile(
                  p,
                  service,
                  rec,
                  isSel: selectedCover == null &&
                      selected?.recordKey == rec.recordKey,
                  onTap: () {
                    setState(() {
                      _selectedCoverKey = null;
                      if (!wide) _mobileShowDetail = true;
                    });
                    service.selectRecord(rec.recordKey);
                  },
                ),
                const SizedBox(height: 6),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCoverQueueTile(
    AdminV2Palette p,
    CoverRequestRecord cov, {
    required bool isSel,
    required VoidCallback onTap,
  }) {
    final isConfirmed = cov.status == CoverRequestStatus.confirmed;
    final isAssigned = cov.status == CoverRequestStatus.assigned;
    return InkWell(
      key: ValueKey('inbox-cover-${cov.requestKey}'),
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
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
                    cov.shortCode,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: p.teal,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_t('Cover needed', '代課申請')} · ${cov.className}',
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
                    '${cov.requestedByName} · ${cov.period} · ${cov.dateIso}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AdminV2Pill(
              label: isConfirmed
                  ? _t('Confirmed', '已確認')
                  : (isAssigned ? _t('Assigned', '已指派') : _t('Unassigned', '未指派')),
              background: isConfirmed
                  ? p.greenBg
                  : (isAssigned ? p.blueBg : p.amberBg),
              foreground: isConfirmed
                  ? p.greenInk
                  : (isAssigned ? p.blueInk : p.amberInk),
              fontSize: 10.5,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAttendanceQueueTile(
    AdminV2Palette p,
    AttendanceFollowUpService service,
    AttendanceFollowUpRecord rec, {
    required bool isSel,
    required VoidCallback onTap,
  }) {
    final isHandled = rec.followUpStatus == OfficeFollowUpStatus.handled;
    final replied = service.hasReply(rec.recordKey);
    return InkWell(
      key: ValueKey('office-record-${rec.recordKey}'),
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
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
                    style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AdminV2Pill(
              label: isHandled
                  ? _t('Handled', '已處理')
                  : (replied ? _t('Office review', '已回覆') : _t('Open', '待處理')),
              background:
                  isHandled ? p.greenBg : (replied ? p.blueBg : p.amberBg),
              foreground:
                  isHandled ? p.greenInk : (replied ? p.blueInk : p.amberInk),
              fontSize: 10.5,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCoverDetailPane(
    AdminV2Palette p,
    CoverRequestService? coverSvc,
    CoverRequestRecord cov, {
    required bool showBack,
  }) {
    final isConfirmed = cov.status == CoverRequestStatus.confirmed;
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
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            children: [
              Text(
                '${cov.shortCode} / ${_t('COVER REQUEST', '代課申請')}',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: p.teal,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${cov.className} · ${cov.period}',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  AdminV2Pill(
                    label: _t('One lesson only', '僅此單節'),
                    background: p.blueBg,
                    foreground: p.blueInk,
                  ),
                  AdminV2Pill(
                    label: isConfirmed
                        ? _t('Confirmed', '已確認')
                        : (cov.hasAssignedCover
                            ? _t('Assigned', '已指派')
                            : _t('Unassigned', '未指派')),
                    background: isConfirmed
                        ? p.greenBg
                        : (cov.hasAssignedCover ? p.blueBg : p.amberBg),
                    foreground: isConfirmed
                        ? p.greenInk
                        : (cov.hasAssignedCover ? p.blueInk : p.amberInk),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  children: [
                    _kvRow(p, _t('Requested by', '申請教師'), cov.requestedByName),
                    const SizedBox(height: 7),
                    _kvRow(
                      p,
                      _t('Lesson', '課堂時段'),
                      '${cov.dateIso} · ${cov.period}${cov.roomLabel.isNotEmpty ? ' · ${cov.roomLabel}' : ''}',
                    ),
                    const SizedBox(height: 7),
                    _kvRow(p, _t('Reason', '事由'), cov.reason),
                    const SizedBox(height: 7),
                    _kvRow(
                      p,
                      _t('Handover', '交接說明'),
                      cov.handoverSummary.isEmpty
                          ? _t('No handover notes added', '未填寫交接說明')
                          : cov.handoverSummary,
                      valueColor: p.teal,
                    ),
                    if (cov.hasAssignedCover) ...[
                      const SizedBox(height: 7),
                      _kvRow(
                        p,
                        _t('Assigned cover', '代課教師'),
                        '${cov.assignedCoverName} (${_roleLabel(cov.assignedByRoleLabel)})',
                        valueColor: p.greenInk,
                      ),
                    ],
                    const SizedBox(height: 7),
                    _kvRow(
                      p,
                      _t('Office owner', '負責行政人員'),
                      (cov.officeOwnerName ?? '').isNotEmpty
                          ? cov.officeOwnerName!
                          : _t('Unassigned', '未指派'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _t('Assign & resolve', '指派與結案'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _t(
                  'Keep the teacher and office on the exact same shared record. Recurring timetable remains unchanged.',
                  '教師與行政共用同一筆代課紀錄，絕不更動既有週課表。',
                ),
                style: TextStyle(fontSize: 12, color: p.inkMuted),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: ValueKey('inbox-find-cover-btn-${cov.requestKey}'),
                    onPressed: widget.onAssignCoverInAcademicAffairs != null
                        ? () =>
                            widget.onAssignCoverInAcademicAffairs!(cov.requestKey)
                        : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.teal,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.person_search_rounded, size: 17),
                    label: Text(
                      cov.hasAssignedCover
                          ? _t('Reassign cover teacher', '重新指派代課教師')
                          : _t('Find cover teacher', '指派代課教師'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (cov.hasAssignedCover && !isConfirmed && coverSvc != null)
                    OutlinedButton.icon(
                      key: ValueKey('inbox-confirm-cover-btn-${cov.requestKey}'),
                      onPressed: () => coverSvc.confirmCover(cov.requestKey),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: p.tealSoft,
                        foregroundColor: p.tealInk,
                        side: BorderSide(color: p.teal),
                      ),
                      icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
                      label: Text(_t('Mark confirmed', '標記已確認')),
                    ),
                  if (coverSvc != null && coverSvc.staffCandidates.isNotEmpty)
                    PopupMenuButton<StaffDirectoryCandidate>(
                      key: const ValueKey('inbox-assign-owner-btn'),
                      onSelected: (staff) => coverSvc.assignOfficeOwner(
                        requestKey: cov.requestKey,
                        ownerUid: staff.uid,
                        ownerName: staff.displayName,
                      ),
                      itemBuilder: (_) => [
                        for (final s in coverSvc.staffCandidates)
                          PopupMenuItem(
                            value: s,
                            child: Text(s.displayName),
                          ),
                      ],
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceMuted,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.person_outline_rounded, size: 16, color: p.inkSecondary),
                            const SizedBox(width: 6),
                            Text(
                              _t('Assign office owner', '指派負責行政'),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: p.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    key: ValueKey('inbox-open-handover-btn-${cov.requestKey}'),
                    onPressed: () => showCoverHandoverWorkspaceSheet(
                      context,
                      requestKey: cov.requestKey,
                      zh: widget.zh,
                    ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: p.tealSoft,
                      foregroundColor: p.tealInk,
                      side: BorderSide(color: p.border),
                    ),
                    icon: const Icon(Icons.description_outlined, size: 16),
                    label: Text(_t('Open handover', '開啟交接單')),
                  ),
                ],
              ),
              if (cov.hasHandback) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.greenBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${_t('Handback', '課後回報')} (${cov.handbackByName ?? 'Cover'}): ${cov.handbackNote}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.greenInk,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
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
                time: formatCommTimestamp(cov.createdAt),
                text: _t(
                  '${cov.requestedByName} submitted cover request (${cov.reason}).',
                  '${cov.requestedByName} 送出代課申請（${cov.reason}）。',
                ),
                accent: p.teal,
              ),
              if (cov.hasAssignedCover)
                _activityDotRow(
                  p,
                  time: formatCommTimestamp(cov.updatedAt),
                  text: _t(
                    'Assigned to ${cov.assignedCoverName} by ${cov.assignedByName ?? 'Staff'} (${_roleLabel(cov.assignedByRoleLabel)}).',
                    '由 ${cov.assignedByName ?? '行政'}（${_roleLabel(cov.assignedByRoleLabel)}）指派 ${cov.assignedCoverName} 代課。',
                  ),
                  accent: p.blue,
                ),
              if (isConfirmed)
                _activityDotRow(
                  p,
                  time: formatCommTimestamp(cov.confirmedAt ?? cov.updatedAt),
                  text: _t('Cover assignment confirmed.', '代課指派已確認。'),
                  accent: p.green,
                ),
            ],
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
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            children: [
              Text(
                'ATT-${rec.studentCode} / ${_t('ATTENDANCE FOLLOW-UP', '點名追蹤紀錄')}',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: p.teal,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${rec.studentDisplayName} · ${rec.className}',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: p.ink,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 6),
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
                      _t('Office owner', '負責行政人員'),
                      (rec.officeOwnerName ?? '').isNotEmpty
                          ? rec.officeOwnerName!
                          : _t('Unassigned', '未指派'),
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
                        if (Provider.of<CoverRequestService?>(context)
                                ?.staffCandidates
                                .isNotEmpty ==
                            true)
                          PopupMenuButton<StaffDirectoryCandidate>(
                            key: const ValueKey('inbox-att-assign-owner-btn'),
                            onSelected: (staff) => service.assignOfficeOwner(
                              recordKey: rec.recordKey,
                              ownerUid: staff.uid,
                              ownerName: staff.displayName,
                            ),
                            itemBuilder: (_) => [
                              for (final s in Provider.of<CoverRequestService?>(
                                    context,
                                    listen: false,
                                  )?.staffCandidates ??
                                  const <StaffDirectoryCandidate>[])
                                PopupMenuItem(
                                  value: s,
                                  child: Text(s.displayName),
                                ),
                            ],
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: p.cardBg,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: p.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.person_outline_rounded, size: 16, color: p.inkSecondary),
                                  const SizedBox(width: 6),
                                  Text(
                                    _t('Assign office owner', '指派負責行政'),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.inkSecondary,
                                    ),
                                  ),
                                ],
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
    Key? key,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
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
