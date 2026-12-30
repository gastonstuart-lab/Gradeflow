import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/platform/browser_file_actions.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/cover_request_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';
import 'package:gradeflow/services/school_timetable_service.dart';

/// Builds a UTF-8 BOM-prefixed RFC-4180 CSV string so Windows Excel displays
/// Traditional Chinese characters cleanly without mojibake.
String buildUtf8BomCsv(List<String> headers, List<List<Object?>> rows) {
  String esc(Object? cell) {
    final s = (cell ?? '').toString();
    if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  final buf = StringBuffer('\uFEFF');
  buf.writeln(headers.map(esc).join(','));
  for (final row in rows) {
    buf.writeln(row.map(esc).join(','));
  }
  return buf.toString();
}

/// InstructOS V2 Administration — Operational Reports & Audit Exports.
///
/// 100% real counts from connected services with one-click UTF-8 BOM CSV
/// exports for Windows Excel (EN / 繁中 safe).
class AdminReportsView extends StatefulWidget {
  const AdminReportsView({
    super.key,
    required this.zh,
    this.nowOverride,
  });

  final bool zh;
  final DateTime? nowOverride;

  @override
  State<AdminReportsView> createState() => _AdminReportsViewState();
}

class _AdminReportsViewState extends State<AdminReportsView> {
  String? _statusMessage;

  String _t(String en, String tc) => widget.zh ? tc : en;

  Future<void> _exportCsv(String filename, String csv) async {
    final ok = await downloadBrowserText(csv, filename, 'text/csv;charset=utf-8');
    if (!mounted) return;
    setState(() {
      _statusMessage = ok
          ? _t('Exported $filename', '已匯出 $filename')
          : _t(
              'Download unavailable in this environment ($filename prepared).',
              '此環境無法直接觸發下載（已產生 $filename）。',
            );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    final now = widget.nowOverride ?? DateTime.now();
    final attSvc = context.watch<AttendanceFollowUpService>();
    final coverSvc = Provider.of<CoverRequestService?>(context);
    final noticeSvc = Provider.of<SchoolNoticeService?>(context);
    final ttSvc = Provider.of<SchoolTimetableService?>(context);

    final covers = coverSvc?.activeRequests ?? const <CoverRequestRecord>[];
    final records = attSvc.followUpRecords;
    final notices = noticeSvc?.notices ?? const <SchoolNotice>[];
    final lessonsCount = ttSvc?.published?.lessons.length ?? 0;

    return SingleChildScrollView(
      key: const ValueKey('admin-reports-view'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminV2PageHeader(
            breadcrumb: _t(
              'LEADERSHIP / REPORTS & EXPORTS',
              '行政領導 / 報表與匯出',
            ),
            title: _t('Reports', '報表中心'),
            subtitle: _t(
              'Live operational summaries and Excel-safe UTF-8 (Traditional Chinese) CSV exports from real school records.',
              '即時行政統計與相容 Excel 繁體中文（UTF-8 BOM）之 CSV 稽核匯出。',
            ),
            dateLabel: formatAdminDateBadge(now, zh: widget.zh),
            subDateLabel: _t('Live operational data', '即時行政紀錄'),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 700;
              final cards = [
                AdminV2KpiCard(
                  title: _t('Cover requests', '代課紀錄'),
                  value: '${covers.length}',
                  subtitle: _t(
                    '${coverSvc?.unassignedCount ?? 0} unassigned',
                    '未指派 ${coverSvc?.unassignedCount ?? 0}',
                  ),
                  badgeBg: p.amberBg,
                  badgeColor: p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Attendance reports', '點名追蹤'),
                  value: '${records.length}',
                  subtitle: _t(
                    '${attSvc.openFollowUpCount} open',
                    '待處理 ${attSvc.openFollowUpCount}',
                  ),
                  badgeBg: p.blueBg,
                  badgeColor: p.blue,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('School notices', '校務公告'),
                  value: '${notices.length}',
                  subtitle: _t(
                    '${noticeSvc?.totalAttentionCount ?? 0} needing attention',
                    '待關注 ${noticeSvc?.totalAttentionCount ?? 0}',
                  ),
                  badgeBg: p.tealSoft,
                  badgeColor: p.teal,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Weekly lessons', '每週總節數'),
                  value: '$lessonsCount',
                  subtitle: _t('Master timetable', '全校總課表'),
                  badgeBg: p.greenBg,
                  badgeColor: p.green,
                  compact: narrow,
                ),
              ];
              if (narrow) {
                return Column(
                  children: [
                    Row(children: [
                      Expanded(child: cards[0]),
                      const SizedBox(width: 8),
                      Expanded(child: cards[1]),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: cards[2]),
                      const SizedBox(width: 8),
                      Expanded(child: cards[3]),
                    ]),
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
          if (_statusMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: p.tealSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _statusMessage!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: p.tealInk,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          AdminV2Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _t('Operational CSV exports', '行政紀錄 CSV 匯出'),
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 10),
                _exportRow(
                  p,
                  key: const ValueKey('reports-export-cover-btn'),
                  title: _t('Cover requests log', '代課申請與交接紀錄'),
                  subtitle: _t(
                    '${covers.length} active cover records (date, period, class, requester, assigned cover, status, handback).',
                    '共 ${covers.length} 筆（日期、節次、班級、申請人、代課教師、狀態、回報）。',
                  ),
                  onPressed: () {
                    final csv = buildUtf8BomCsv(
                      const [
                        'RequestKey',
                        'Date',
                        'Period',
                        'Class',
                        'Requester',
                        'Reason',
                        'Status',
                        'AssignedCover',
                        'OfficeOwner',
                        'HandbackNote',
                      ],
                      [
                        for (final c in covers)
                          [
                            c.requestKey,
                            c.dateIso,
                            c.period,
                            c.className,
                            c.requestedByName,
                            c.reason,
                            c.status.name,
                            c.assignedCoverName ?? '',
                            c.officeOwnerName ?? '',
                            c.handbackNote,
                          ],
                      ],
                    );
                    _exportCsv('instructos-cover-log.csv', csv);
                  },
                ),
                Divider(height: 18, color: p.border),
                _exportRow(
                  p,
                  key: const ValueKey('reports-export-attendance-btn'),
                  title: _t('Attendance follow-up log', '點名追蹤紀錄'),
                  subtitle: _t(
                    '${records.length} teacher-submitted attendance reports (period, status, reporter, office follow-up status).',
                    '共 ${records.length} 筆（節次、出缺席狀態、回報教師、行政處理狀態）。',
                  ),
                  onPressed: () {
                    final csv = buildUtf8BomCsv(
                      const [
                        'RecordKey',
                        'Date',
                        'Period',
                        'Class',
                        'Student',
                        'Status',
                        'ReportedBy',
                        'FollowUpStatus',
                        'OfficeOwner',
                      ],
                      [
                        for (final r in records)
                          [
                            r.recordKey,
                            r.dateIso,
                            r.period,
                            r.className,
                            r.studentDisplayName,
                            r.status.name,
                            r.reportedByName,
                            r.followUpStatus.name,
                            r.officeOwnerName ?? '',
                          ],
                      ],
                    );
                    _exportCsv('instructos-attendance-log.csv', csv);
                  },
                ),
                Divider(height: 18, color: p.border),
                _exportRow(
                  p,
                  key: const ValueKey('reports-export-notices-btn'),
                  title: _t('School notices audit log', '校務公告稽核清單'),
                  subtitle: _t(
                    '${notices.length} published notices (audience, author, status, version).',
                    '共 ${notices.length} 則（發布群組、發布人、狀態、版本）。',
                  ),
                  onPressed: () {
                    final csv = buildUtf8BomCsv(
                      const [
                        'NoticeId',
                        'Title',
                        'Audience',
                        'PublishedBy',
                        'Status',
                        'Version',
                        'RequiresAck',
                      ],
                      [
                        for (final n in notices)
                          [
                            n.noticeId,
                            n.title,
                            n.audienceLabel,
                            n.publishedByName,
                            n.status.name,
                            n.version,
                            n.requiresAck,
                          ],
                      ],
                    );
                    _exportCsv('instructos-notices-log.csv', csv);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _exportRow(
    AdminV2Palette p, {
    required Key key,
    required String title,
    required String subtitle,
    required VoidCallback onPressed,
  }) {
    return Row(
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
              Text(
                subtitle,
                style: TextStyle(fontSize: 11.5, color: p.inkMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        OutlinedButton.icon(
          key: key,
          onPressed: onPressed,
          icon: const Icon(Icons.download_rounded, size: 16),
          label: Text(_t('Export CSV', '匯出 CSV')),
        ),
      ],
    );
  }
}
