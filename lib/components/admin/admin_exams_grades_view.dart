import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/components/communication/canonical_pdf_modal.dart';
import 'package:gradeflow/models/school_calendar_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/services/school_calendar_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';
import 'package:gradeflow/services/staff_space_service.dart';

/// InstructOS V2 Administration — Exams & Grades Coordination (Non-PII).
///
/// Surfaces real published exam/assessment dates, related staff notices, and
/// canonical shared PDFs. Individual student gradebooks stay strictly private
/// to their assigned class teachers.
class AdminExamsGradesView extends StatelessWidget {
  const AdminExamsGradesView({
    super.key,
    required this.zh,
    this.nowOverride,
  });

  final bool zh;
  final DateTime? nowOverride;

  String _t(String en, String tc) => zh ? tc : en;

  static final RegExp _examPattern = RegExp(
    r'exam|test|midterm|final|assessment|quiz|grade|score|report\s*card|考試|段考|期末|期中|評量|成績',
    caseSensitive: false,
  );

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    final now = nowOverride ?? DateTime.now();
    final calSvc = Provider.of<SchoolCalendarService?>(context);
    final noticeSvc = Provider.of<SchoolNoticeService?>(context);
    final spaceSvc = Provider.of<StaffSpaceService?>(context);

    final examEvents = (calSvc?.published?.events ?? const <PublishedSchoolEvent>[])
        .where((e) => _examPattern.hasMatch(e.title))
        .toList(growable: false);
    final examNotices = (noticeSvc?.notices ?? const <SchoolNotice>[])
        .where((n) => _examPattern.hasMatch('${n.title} ${n.body}'))
        .toList(growable: false);
    final examDocs = (spaceSvc?.documents ?? const <CanonicalStaffDocument>[])
        .where((d) => _examPattern.hasMatch('${d.displayTitle} ${d.summaryText}'))
        .toList(growable: false);

    return SingleChildScrollView(
      key: const ValueKey('admin-exams-grades-view'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminV2PageHeader(
            breadcrumb: _t(
              'LEADERSHIP / EXAMS & GRADES',
              '行政領導 / 考試與成績',
            ),
            title: _t('Exams & grades', '考試與成績'),
            subtitle: _t(
              'School-wide assessment schedule, guidance notices, and policy PDFs. Per-student grades remain private to each class teacher.',
              '全校評量時程、成績繳交通知與相關規範 PDF。學生個人分數維持由授課教師獨立保管。',
            ),
            dateLabel: formatAdminDateBadge(now, zh: zh),
            subDateLabel: _t(
              '${examEvents.length} dates · ${examNotices.length} notices · ${examDocs.length} PDFs',
              '${examEvents.length} 項時程・${examNotices.length} 則公告・${examDocs.length} 份 PDF',
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: p.blueBg.withValues(alpha: p.dark ? 0.35 : 0.7),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.blue.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.lock_outline_rounded, size: 17, color: p.blueInk),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _t(
                      'Privacy boundary: InstructOS does not expose individual teacher gradebooks or student scores to Office views without separate school-level authorisation.',
                      '隱私保護原則：未經額外授權前，行政頁面不顯示各班教師私人成績冊或學生個人分數。',
                    ),
                    style: TextStyle(fontSize: 12, color: p.blueInk),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final eventsCard = AdminV2Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _t(
                        'Assessment dates (${examEvents.length})',
                        '評量與考試日程（${examEvents.length}）',
                      ),
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (examEvents.isEmpty)
                      Text(
                        _t(
                          'No exam or assessment dates matched in the published school calendar.',
                          '已發布的全校行事曆中尚無符合之評量日程。',
                        ),
                        style: TextStyle(fontSize: 12.5, color: p.inkMuted),
                      )
                    else
                      for (final ev in examEvents)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: p.surfaceMuted,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  ev.title,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                              ),
                              AdminV2Pill(
                                label: ev.startIso == ev.endIso
                                    ? ev.startIso
                                    : '${ev.startIso} – ${ev.endIso}',
                                background: p.tealSoft,
                                foreground: p.tealInk,
                                fontSize: 10.5,
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              );
              final rightCol = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AdminV2Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _t(
                            'Assessment notices (${examNotices.length})',
                            '評量相關公告（${examNotices.length}）',
                          ),
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (examNotices.isEmpty)
                          Text(
                            _t(
                              'No assessment notices published yet.',
                              '尚無評量相關公告。',
                            ),
                            style: TextStyle(fontSize: 12.5, color: p.inkMuted),
                          )
                        else
                          for (final n in examNotices)
                            Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: p.surfaceMuted,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: p.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    n.title,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: p.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    n.body,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  AdminV2Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _t(
                            'Policy & guideline PDFs (${examDocs.length})',
                            '評量規範 PDF（${examDocs.length}）',
                          ),
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (examDocs.isEmpty)
                          Text(
                            _t(
                              'No matching shared PDFs yet.',
                              '尚無符合之共用規範 PDF。',
                            ),
                            style: TextStyle(fontSize: 12.5, color: p.inkMuted),
                          )
                        else
                          for (final d in examDocs)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.picture_as_pdf_outlined),
                              title: Text(d.displayTitle),
                              subtitle: Text(d.rawFileName),
                              trailing: TextButton(
                                onPressed: () =>
                                    showCanonicalDocumentReaderModal(context, d),
                                child: Text(_t('Open', '開啟')),
                              ),
                            ),
                      ],
                    ),
                  ),
                ],
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: eventsCard),
                    const SizedBox(width: 12),
                    Expanded(flex: 6, child: rightCol),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [eventsCard, const SizedBox(height: 12), rightCol],
              );
            },
          ),
        ],
      ),
    );
  }
}
