import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/services/cover_request_service.dart';
import 'package:gradeflow/services/school_timetable_service.dart';

/// InstructOS V2 Administration — People & Classes Directory.
///
/// Displays real provisioned staff (`staffDirectory`) and non-sensitive class
/// summaries derived from the published master timetable. Zero student PII.
class AdminPeopleClassesView extends StatefulWidget {
  const AdminPeopleClassesView({
    super.key,
    required this.zh,
    this.nowOverride,
  });

  final bool zh;
  final DateTime? nowOverride;

  @override
  State<AdminPeopleClassesView> createState() => _AdminPeopleClassesViewState();
}

class _AdminPeopleClassesViewState extends State<AdminPeopleClassesView> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String _roleFilter = 'all'; // 'all' | 'admin' | 'deptLead' | 'teacher'

  String _t(String en, String tc) => widget.zh ? tc : en;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    final coverSvc = Provider.of<CoverRequestService?>(context);
    final ttSvc = Provider.of<SchoolTimetableService?>(context);
    final now = widget.nowOverride ?? DateTime.now();

    final staffAll =
        coverSvc?.staffCandidates ?? const <StaffDirectoryCandidate>[];
    final q = _query.trim().toLowerCase();
    final filteredStaff = staffAll.where((s) {
      if (_roleFilter != 'all' &&
          s.role.toLowerCase() != _roleFilter.toLowerCase()) {
        return false;
      }
      if (q.isEmpty) return true;
      return s.displayName.toLowerCase().contains(q) ||
          s.department.toLowerCase().contains(q) ||
          s.role.toLowerCase().contains(q);
    }).toList(growable: false);

    // Build non-sensitive class summary from published master timetable.
    final tt = ttSvc?.published;
    final classMap = <String, ({Set<String> teachers, Set<String> subjects, int periods})>{};
    if (tt != null) {
      for (final lesson in tt.lessons) {
        final key = lesson.classLabel.trim().isNotEmpty
            ? lesson.classLabel.trim()
            : lesson.subject.trim();
        if (key.isEmpty) continue;
        final prev = classMap[key] ??
            (teachers: <String>{}, subjects: <String>{}, periods: 0);
        if (lesson.teacherName.trim().isNotEmpty) {
          prev.teachers.add(lesson.teacherName.trim());
        }
        if (lesson.subject.trim().isNotEmpty) {
          prev.subjects.add(lesson.subject.trim());
        }
        classMap[key] = (
          teachers: prev.teachers,
          subjects: prev.subjects,
          periods: prev.periods + 1,
        );
      }
    }
    final classEntries = classMap.entries.where((e) {
      if (q.isEmpty) return true;
      return e.key.toLowerCase().contains(q) ||
          e.value.teachers.any((t) => t.toLowerCase().contains(q)) ||
          e.value.subjects.any((s) => s.toLowerCase().contains(q));
    }).toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    return SingleChildScrollView(
      key: const ValueKey('admin-people-classes-view'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminV2PageHeader(
            breadcrumb: _t(
              'OPERATIONS / PEOPLE & CLASSES',
              '行政作業 / 人員與班級',
            ),
            title: _t('People & classes', '人員與班級'),
            subtitle: _t(
              'Provisioned staff directory and non-sensitive class load overview. Student records remain isolated per teacher.',
              '已核發教職員通訊錄與班級節數總覽（不含學生個人隱私資料）。',
            ),
            dateLabel: formatAdminDateBadge(now, zh: widget.zh),
            subDateLabel: _t(
              '${staffAll.length} staff · ${classMap.length} classes',
              '${staffAll.length} 位教職員・${classMap.length} 個班級',
            ),
          ),
          const SizedBox(height: 12),
          AdminV2Card(
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 280,
                  child: TextField(
                    key: const ValueKey('people-search-input'),
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      hintText: _t(
                        'Search staff, department, or class...',
                        '搜尋教職員、科別或班級...',
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                for (final entry in const [
                  ('all', 'All', '全部'),
                  ('admin', 'Admin', '行政'),
                  ('deptLead', 'Dept lead', '科召'),
                  ('teacher', 'Teacher', '教師'),
                ])
                  ChoiceChip(
                    label: Text(_t(entry.$2, entry.$3)),
                    selected: _roleFilter == entry.$1,
                    onSelected: (_) => setState(() => _roleFilter = entry.$1),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final staffCard = AdminV2Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _t(
                        'Staff directory (${filteredStaff.length})',
                        '教職員通訊錄（${filteredStaff.length}）',
                      ),
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (filteredStaff.isEmpty)
                      Text(
                        _t(
                          'No matching staff members found.',
                          '查無符合條件的教職員。',
                        ),
                        style: TextStyle(fontSize: 12.5, color: p.inkMuted),
                      )
                    else
                      for (final s in filteredStaff)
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
                              CircleAvatar(
                                radius: 16,
                                backgroundColor: p.tealSoft,
                                child: Text(
                                  s.displayName.isNotEmpty
                                      ? s.displayName.characters.first
                                      : '?',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: p.tealInk,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.displayName,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: p.ink,
                                      ),
                                    ),
                                    Text(
                                      s.department.isNotEmpty
                                          ? s.department
                                          : _t('School staff', '校內教職員'),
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
                              AdminV2Pill(
                                label: s.role,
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

              final classesCard = AdminV2Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _t(
                        'School classes (${classEntries.length})',
                        '全校班級概覽（${classEntries.length}）',
                      ),
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tt != null
                          ? _t(
                              'Source: ${tt.sourceFileName}',
                              '資料來源：${tt.sourceFileName}',
                            )
                          : _t(
                              'Publish a master timetable in Academic Affairs to populate class load summaries.',
                              '請先於教務處同步全校總課表以顯示班級節數。',
                            ),
                      style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                    ),
                    const SizedBox(height: 10),
                    if (classEntries.isEmpty)
                      Text(
                        _t(
                          'No published class schedule entries yet.',
                          '尚無已發布的班級課表資料。',
                        ),
                        style: TextStyle(fontSize: 12.5, color: p.inkMuted),
                      )
                    else
                      for (final e in classEntries)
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
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      e.key,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: p.ink,
                                      ),
                                    ),
                                    Text(
                                      '${e.value.teachers.join(', ')}'
                                      '${e.value.subjects.isNotEmpty ? ' · ${e.value.subjects.join(', ')}' : ''}',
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
                              const SizedBox(width: 8),
                              AdminV2Pill(
                                label: _t(
                                  '${e.value.periods} ${e.value.periods == 1 ? 'period' : 'periods'}/wk',
                                  '${e.value.periods} 節／週',
                                ),
                                background: p.blueBg,
                                foreground: p.blueInk,
                                fontSize: 10.5,
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: staffCard),
                    const SizedBox(width: 12),
                    Expanded(flex: 5, child: classesCard),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  staffCard,
                  const SizedBox(height: 12),
                  classesCard,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
