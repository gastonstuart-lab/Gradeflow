import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/components/drive_file_picker_dialog.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/models/school_calendar_models.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/surfaces/equipment_surface.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/cover_request_service.dart';
import 'package:gradeflow/services/dashboard_preferences_service.dart';
import 'package:gradeflow/services/google_auth_service.dart';
import 'package:gradeflow/services/google_drive_service.dart';
import 'package:gradeflow/services/planner_quick_add_service.dart';
import 'package:gradeflow/services/school_calendar_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';

/// InstructOS V2 Administration — Surface 1: My Workspace.
///
/// Aligns with `InstructOS_V2_01_My_Workspace.png` using real account-scoped
/// services (`DashboardPreferencesService`, `PlannerQuickAddService`), real
/// `AttendanceFollowUpService` priority items, and real `SchoolNoticeService`
/// counts. Zero fake metrics or invented school-wide feeds.
class AdminMyWorkspaceView extends StatefulWidget {
  const AdminMyWorkspaceView({
    super.key,
    required this.zh,
    required this.onOpenInboxRecord,
    required this.onOpenInbox,
    required this.onOpenSettings,
    this.onOpenCoverRequest,
    this.preferences = const DashboardPreferencesService(),
    this.quickAdd = const PlannerQuickAddService(),
    this.nowOverride,
  });

  final bool zh;
  final ValueChanged<String> onOpenInboxRecord;
  final VoidCallback onOpenInbox;
  final VoidCallback onOpenSettings;
  final ValueChanged<String>? onOpenCoverRequest;
  final DashboardPreferencesService preferences;
  final PlannerQuickAddService quickAdd;
  final DateTime? nowOverride;

  @override
  State<AdminMyWorkspaceView> createState() => _AdminMyWorkspaceViewState();
}

class _AdminMyWorkspaceViewState extends State<AdminMyWorkspaceView> {
  static const String _legacyRemindersKey = 'dashboard_reminders';
  static const String _migrationFlagKey = 'dashboard_reminders_migrated_v1';

  List<Map<String, dynamic>> _reminders = const [];
  bool _loadingReminders = true;
  String? _loadedUid;
  String _plannerRange = 'today'; // 'today' | 'week'
  bool _showSchoolLayer = true;
  bool _syncingCalendar = false;
  String? _syncError;
  late DateTime _selectedDate;

  DateTime get _now => widget.nowOverride ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _selectedDate = DateUtils.dateOnly(_now);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final uid = Provider.of<AuthService?>(context)?.currentUser?.userId ??
        Provider.of<AttendanceFollowUpService?>(context)?.grant?.uid;
    if (uid != _loadedUid) {
      _loadedUid = uid;
      _loadReminders(uid);
    }
  }

  String _t(String en, String zh) => widget.zh ? zh : en;

  Future<void> _loadReminders(String? uid) async {
    if (uid == null || uid.trim().isEmpty) {
      if (!mounted) return;
      setState(() {
        _reminders = const [];
        _loadingReminders = false;
      });
      return;
    }
    try {
      final items = await widget.preferences.readSyncedReminders(
        userId: uid,
        legacyKey: _legacyRemindersKey,
        migrationFlagKey: _migrationFlagKey,
      );
      if (!mounted) return;
      setState(() {
        _reminders = items;
        _loadingReminders = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _reminders = const [];
        _loadingReminders = false;
      });
    }
  }

  Future<void> _toggleTaskDone(int index) async {
    final uid = _loadedUid;
    if (uid == null || index < 0 || index >= _reminders.length) return;
    final next = [
      for (var i = 0; i < _reminders.length; i++)
        i == index
            ? <String, dynamic>{
                ..._reminders[i],
                'done': _reminders[i]['done'] != true,
              }
            : Map<String, dynamic>.from(_reminders[i]),
    ];
    setState(() => _reminders = next);
    await widget.preferences.writeSyncedReminders(userId: uid, items: next);
  }

  Future<void> _deleteReminder(int index) async {
    final uid = _loadedUid;
    if (uid == null || index < 0 || index >= _reminders.length) return;
    final next = [
      for (var i = 0; i < _reminders.length; i++)
        if (i != index) Map<String, dynamic>.from(_reminders[i]),
    ];
    setState(() => _reminders = next);
    await widget.preferences.writeSyncedReminders(userId: uid, items: next);
  }

  Future<void> _showAddItemDialog({
    required String kind,
    int? editIndex,
  }) async {
    final uid = _loadedUid;
    if (uid == null || uid.trim().isEmpty) return;
    final existing = (editIndex != null &&
            editIndex >= 0 &&
            editIndex < _reminders.length)
        ? _reminders[editIndex]
        : null;
    final ctrl = TextEditingController(
      text: (existing?['text'] as String?) ?? '',
    );
    var targetDate = (existing != null ? _parseItemDate(existing) : null) ??
        _selectedDate;
    final isEvent = kind == 'event';

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text(
                existing != null
                    ? (isEvent
                        ? _t('Edit personal event', '編輯個人行程')
                        : _t('Edit personal task', '編輯個人待辦'))
                    : (isEvent
                        ? _t('Add personal event', '新增個人行程')
                        : _t('Add personal task', '新增個人待辦')),
              ),
              content: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const ValueKey('admin-workspace-add-input'),
                      controller: ctrl,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: isEvent
                            ? _t('Event title', '行程名稱')
                            : _t('Task title', '待辦事項'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_t('Date', '日期')}: ${targetDate.year}-${targetDate.month.toString().padLeft(2, '0')}-${targetDate.day.toString().padLeft(2, '0')}',
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: targetDate,
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2032),
                            );
                            if (picked != null) {
                              setDialogState(
                                () => targetDate = DateUtils.dateOnly(picked),
                              );
                            }
                          },
                          child: Text(_t('Change', '變更')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx, false),
                  child: Text(_t('Cancel', '取消')),
                ),
                FilledButton(
                  key: const ValueKey('admin-workspace-add-confirm'),
                  onPressed: () {
                    if (ctrl.text.trim().isEmpty) return;
                    Navigator.pop(dialogCtx, true);
                  },
                  child: Text(_t('Save', '儲存')),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved == true && ctrl.text.trim().isNotEmpty) {
      if (existing != null && editIndex != null) {
        final next = [
          for (var i = 0; i < _reminders.length; i++)
            i == editIndex
                ? <String, dynamic>{
                    ..._reminders[i],
                    'text': ctrl.text.trim(),
                    'timestamp': targetDate.toIso8601String(),
                  }
                : Map<String, dynamic>.from(_reminders[i]),
        ];
        setState(() => _reminders = next);
        await widget.preferences.writeSyncedReminders(userId: uid, items: next);
      } else {
        await widget.quickAdd.addReminder(
          userId: uid,
          text: ctrl.text.trim(),
          date: targetDate,
          kind: kind,
        );
        await _loadReminders(uid);
      }
    }
    ctrl.dispose();
  }

  DateTime? _parseItemDate(Map<String, dynamic> item) {
    final raw = item['timestamp'] as String?;
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw);
    return parsed == null ? null : DateUtils.dateOnly(parsed);
  }

  String _greeting(String firstName) {
    final hour = _now.hour;
    if (widget.zh) {
      if (hour < 12) return '早安，$firstName。';
      if (hour < 18) return '午安，$firstName。';
      return '晚安，$firstName。';
    }
    if (hour < 12) return 'Good morning, $firstName.';
    if (hour < 18) return 'Good afternoon, $firstName.';
    return 'Good evening, $firstName.';
  }

  Future<void> _showSyncCalendarDialog(
    BuildContext context,
    SchoolCalendarService calSvc,
  ) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(_t('Sync school semester calendar', '同步全校學期行事曆')),
        content: Text(
          _t(
            'Publish the school\'s semester calendar (.xlsx) from Google Drive or a local file. Once published, all teachers and office staff see the shared School calendar layer automatically.',
            '從共享 Google 雲端硬碟或本機發佈學期行事曆（.xlsx），發佈後全校教師與行政人員將自動同步學校行事曆圖層。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text(_t('Cancel', '取消')),
          ),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(dialogCtx, 'upload'),
            icon: const Icon(Icons.upload_file_rounded, size: 17),
            label: Text(_t('Upload .xlsx', '上傳 .xlsx')),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogCtx, 'drive'),
            icon: const Icon(Icons.cloud_sync_rounded, size: 17),
            label: Text(_t('Import from Google Drive', '從 Google 雲端匯入')),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    setState(() {
      _syncingCalendar = true;
      _syncError = null;
    });
    try {
      if (choice == 'upload') {
        final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['xlsx'],
          withData: true,
        );
        final file = picked?.files.firstOrNull;
        if (file?.bytes != null) {
          await calSvc.parseAndPublishXlsx(
            bytes: file!.bytes!,
            fileName: file.name,
          );
        }
      } else if (choice == 'drive') {
        final driveSvc = GoogleDriveService(
          authService: Provider.of<GoogleAuthService?>(context, listen: false),
        );
        final selected = await showDialog<DriveFile>(
          context: context,
          builder: (_) => DriveFilePickerDialog(
            driveService: driveSvc,
            allowedExtensions: const ['xlsx'],
          ),
        );
        if (selected != null) {
          final bytes = selected.mimeType == GoogleDriveService.googleSheetMimeType
              ? await driveSvc.exportFileBytes(
                  selected.id,
                  GoogleDriveService.exportXlsxMimeType,
                )
              : await driveSvc.downloadFileBytes(selected.id);
          await calSvc.parseAndPublishXlsx(
            bytes: bytes,
            fileName: selected.name,
            sourceDriveFileId: selected.id,
            sourceDriveMimeType: selected.mimeType,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _syncError = e.toString());
      }
    } finally {
      if (mounted) setState(() => _syncingCalendar = false);
    }
  }

  Future<void> _resyncCalendarFromDrive(
    BuildContext context,
    SchoolCalendarService calSvc,
  ) async {
    final published = calSvc.published;
    final fileId = published?.sourceDriveFileId;
    if (fileId == null || fileId.isEmpty) return;
    setState(() {
      _syncingCalendar = true;
      _syncError = null;
    });
    try {
      final driveSvc = GoogleDriveService(
        authService: Provider.of<GoogleAuthService?>(context, listen: false),
      );
      final bytes =
          published!.sourceDriveMimeType == GoogleDriveService.googleSheetMimeType
              ? await driveSvc.exportFileBytes(
                  fileId,
                  GoogleDriveService.exportXlsxMimeType,
                )
              : await driveSvc.downloadFileBytes(fileId);
      await calSvc.parseAndPublishXlsx(
        bytes: bytes,
        fileName: published.sourceFileName,
        sourceDriveFileId: fileId,
        sourceDriveMimeType: published.sourceDriveMimeType,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _syncError = e.toString());
      }
    } finally {
      if (mounted) setState(() => _syncingCalendar = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    final attSvc = context.watch<AttendanceFollowUpService>();
    final coverSvc = Provider.of<CoverRequestService?>(context);
    final calSvc = Provider.of<SchoolCalendarService?>(context);
    final noticeSvc = Provider.of<SchoolNoticeService?>(context);
    final displayName = attSvc.grant?.displayName ??
        Provider.of<AuthService?>(context)?.currentUser?.fullName ??
        _t('Office Staff', '行政人員');
    final firstName = displayName.trim().split(' ').first;
    final today = DateUtils.dateOnly(_now);

    final tasks = <(int, Map<String, dynamic>)>[];
    final events = <(int, Map<String, dynamic>)>[];
    final reminderDays = <DateTime>{};

    for (var i = 0; i < _reminders.length; i++) {
      final item = _reminders[i];
      final dt = _parseItemDate(item);
      if (dt != null) reminderDays.add(dt);
      final kind = (item['kind'] as String?) ?? 'task';
      if (kind == 'event') {
        events.add((i, item));
      } else {
        tasks.add((i, item));
      }
    }

    final openTasks = tasks.where((e) => e.$2['done'] != true).toList();
    final tasksDueToday = openTasks.where((e) => _parseItemDate(e.$2) == today);
    final eventsToday = events.where((e) => _parseItemDate(e.$2) == today);
    final publishedCal = calSvc?.published;
    final schoolEventsToday = _showSchoolLayer && publishedCal != null
        ? publishedCal.eventsForDay(today)
        : const <PublishedSchoolEvent>[];
    final visibleSchoolEvents = _showSchoolLayer && publishedCal != null
        ? (_plannerRange == 'today'
            ? publishedCal.eventsForDay(_selectedDate)
            : publishedCal.eventsInWindow(_selectedDate, 7))
        : const <PublishedSchoolEvent>[];
    final schoolMonthDays = _showSchoolLayer && publishedCal != null
        ? publishedCal.eventDaysInMonth(_selectedDate.year, _selectedDate.month)
        : const <DateTime>{};
    final visibleEvents = events.where((e) {
      final dt = _parseItemDate(e.$2);
      if (dt == null) return false;
      if (_plannerRange == 'today') return dt == _selectedDate;
      final diff = dt.difference(_selectedDate).inDays;
      return diff >= 0 && diff < 7;
    }).toList();

    final openOfficeItems = attSvc.followUpRecords
        .where((r) => r.followUpStatus == OfficeFollowUpStatus.open)
        .toList();
    final unassignedCovers = (coverSvc?.activeRequests ?? const <CoverRequestRecord>[])
        .where((c) => c.isUnassigned)
        .toList();
    final totalOpenOffice = attSvc.openFollowUpCount + unassignedCovers.length;
    final noticesCount = noticeSvc?.notices.length ?? 0;
    final noticesAttention = noticeSvc?.totalAttentionCount ?? 0;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminV2PageHeader(
            breadcrumb: _t(
              'STAFF HOME / MY WORKSPACE',
              '教職員首頁 / 我的工作區',
            ),
            title: _greeting(firstName),
            subtitle: _t(
              'Your own day and your office work, organised together.',
              '在同一處整理您的個人行程與授權行政待辦。',
            ),
            dateLabel: formatAdminDateBadge(_now, zh: widget.zh),
            subDateLabel: _t(
              'Account-scoped personal workspace',
              '個人專屬工作區（與校務資料隔離）',
            ),
          ),
          if (_syncError != null || calSvc?.error != null) ...[
            const SizedBox(height: 8),
            Container(
              key: const ValueKey('workspace-sync-error-banner'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: p.dangerBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.danger.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline_rounded, size: 17, color: p.dangerInk),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _syncError ?? calSvc!.error!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.dangerInk,
                      ),
                    ),
                  ),
                  if (_syncError != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _syncError = null),
                      icon: Icon(Icons.close_rounded, size: 16, color: p.dangerInk),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 11),

          // 4-card KPI row (100% real counts, zero fake metrics)
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 700;
              final cards = [
                AdminV2KpiCard(
                  title: _t('My tasks', '我的待辦'),
                  value: '${openTasks.length}',
                  subtitle: _t(
                    '${tasksDueToday.length} due today',
                    '今日到期 ${tasksDueToday.length} 項',
                  ),
                  badgeBg: p.amberBg,
                  badgeColor: p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Office items open', '行政待辦項目'),
                  value: '$totalOpenOffice',
                  subtitle: _t(
                    '${unassignedCovers.length} cover · ${attSvc.openFollowUpCount} attendance',
                    '代課 ${unassignedCovers.length}・點名 ${attSvc.openFollowUpCount}',
                  ),
                  badgeBg: p.amberBg,
                  badgeColor: p.amber,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('Events today', '今日行程'),
                  value: '${eventsToday.length + schoolEventsToday.length}',
                  subtitle: (eventsToday.isEmpty && schoolEventsToday.isEmpty)
                      ? _t('Calendar clear', '今日尚無行程')
                      : _t(
                          '${eventsToday.length} personal · ${schoolEventsToday.length} school',
                          '個人 ${eventsToday.length}・校務 ${schoolEventsToday.length}',
                        ),
                  badgeBg: p.greenBg,
                  badgeColor: p.green,
                  compact: narrow,
                ),
                AdminV2KpiCard(
                  title: _t('School notices', '學校公告'),
                  value: '$noticesCount',
                  subtitle: _t(
                    '$noticesAttention need attention',
                    '$noticesAttention 則需關注',
                  ),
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

          // Main 2-column V2 layout (stacked cleanly on mobile)
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 820;
              final leftColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildPlannerCard(p, visibleEvents, visibleSchoolEvents),
                  const SizedBox(height: 10),
                  _buildTodoCard(p, tasks),
                ],
              );
              final rightColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildCalendarCard(
                    context,
                    p,
                    reminderDays,
                    schoolMonthDays,
                    today,
                    calSvc,
                  ),
                  const SizedBox(height: 10),
                  _buildPriorityOfficeInboxCard(
                    p,
                    openOfficeItems,
                    unassignedCovers,
                  ),
                  const SizedBox(height: 10),
                  _buildWithinReachCard(context, p),
                ],
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 60, child: leftColumn),
                    const SizedBox(width: 12),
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

  Widget _buildPlannerCard(
    AdminV2Palette p,
    List<(int, Map<String, dynamic>)> visibleEvents,
    List<PublishedSchoolEvent> visibleSchoolEvents,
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
                      _t('My planner', '我的行事曆'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formatAdminDateBadge(_selectedDate, zh: widget.zh),
                      style: TextStyle(fontSize: 12, color: p.inkMuted),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                key: const ValueKey('admin-workspace-add-event-btn'),
                onPressed: () => _showAddItemDialog(kind: 'event'),
                style: FilledButton.styleFrom(
                  backgroundColor: p.teal,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: Text(
                  _t('Add event', '新增行程'),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _rangePill(
                p,
                label: _t('Today', '今天'),
                active: _plannerRange == 'today',
                onTap: () => setState(() => _plannerRange = 'today'),
              ),
              _rangePill(
                p,
                label: _t('Next 7 days', '未來 7 天'),
                active: _plannerRange == 'week',
                onTap: () => setState(() => _plannerRange = 'week'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loadingReminders)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (visibleEvents.isEmpty && visibleSchoolEvents.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.surfaceMuted,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t(
                      'No personal or school events scheduled for this view.',
                      '此區間目前沒有個人或學校行程。',
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _t(
                      'Use "+ Add event" for private events, or sync the school semester calendar on the right.',
                      '點擊「新增行程」儲存私人行程，或從右側同步全校學期行事曆。',
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: p.inkMuted,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final sev in visibleSchoolEvents) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 7),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: p.amberBg.withValues(alpha: p.dark ? 0.35 : 0.75),
                          borderRadius: BorderRadius.circular(11),
                          border: Border(
                            left: BorderSide(color: p.amber, width: 3.5),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                sev.title,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _t('Shared school calendar', '全校共享行事曆'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: p.amberInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    for (final entry in visibleEvents) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: p.tealSoft.withValues(alpha: p.dark ? 0.45 : 0.7),
                          borderRadius: BorderRadius.circular(11),
                          border: Border(
                            left: BorderSide(color: p.teal, width: 3.5),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                (entry.$2['text'] as String?) ?? '',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink,
                                ),
                              ),
                            ),
                            IconButton(
                              key: ValueKey('workspace-edit-event-${entry.$1}'),
                              tooltip: _t('Edit event', '編輯行程'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _showAddItemDialog(
                                kind: 'event',
                                editIndex: entry.$1,
                              ),
                              icon: Icon(Icons.edit_outlined, size: 15, color: p.inkMuted),
                            ),
                            IconButton(
                              key: ValueKey('workspace-delete-event-${entry.$1}'),
                              tooltip: _t('Delete event', '刪除行程'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _deleteReminder(entry.$1),
                              icon: Icon(Icons.delete_outline_rounded, size: 15, color: p.inkMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTodoCard(
    AdminV2Palette p,
    List<(int, Map<String, dynamic>)> tasks,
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
                      _t('My to-do list', '我的待辦清單'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _t(
                        'Personal tasks stay private; office items link to the shared record.',
                        '個人待辦維持私密；行政待辦直接連結共享紀錄。',
                      ),
                      style: TextStyle(fontSize: 12, color: p.inkMuted),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey('admin-workspace-add-task-btn'),
                onPressed: () => _showAddItemDialog(kind: 'task'),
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
                  _t('Task', '待辦'),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (tasks.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.surfaceMuted,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Text(
                _t(
                  'No personal tasks yet. Add a private task above — it stays scoped to your account.',
                  '尚無個人待辦事項。可從上方新增私人待辦，僅保留於您的帳號。',
                ),
                style: TextStyle(fontSize: 12.5, color: p.inkMuted),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final entry in tasks) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _toggleTaskDone(entry.$1),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Icon(
                                entry.$2['done'] == true
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded,
                                size: 20,
                                color: entry.$2['done'] == true
                                    ? p.teal
                                    : p.inkMuted,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  (entry.$2['text'] as String?) ?? '',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: entry.$2['done'] == true
                                        ? p.inkMuted
                                        : p.ink,
                                    decoration: entry.$2['done'] == true
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                              IconButton(
                                key: ValueKey('workspace-edit-task-${entry.$1}'),
                                tooltip: _t('Edit task', '編輯待辦'),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _showAddItemDialog(
                                  kind: 'task',
                                  editIndex: entry.$1,
                                ),
                                icon: Icon(Icons.edit_outlined, size: 15, color: p.inkMuted),
                              ),
                              IconButton(
                                key: ValueKey('workspace-delete-task-${entry.$1}'),
                                tooltip: _t('Delete task', '刪除待辦'),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _deleteReminder(entry.$1),
                                icon: Icon(Icons.delete_outline_rounded, size: 15, color: p.inkMuted),
                              ),
                              AdminV2Pill(
                                label: _t('Private', '私人'),
                                background: p.blueBg,
                                foreground: p.blueInk,
                                fontSize: 10.5,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Divider(height: 1, color: p.border),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCalendarCard(
    BuildContext context,
    AdminV2Palette p,
    Set<DateTime> reminderDays,
    Set<DateTime> schoolMonthDays,
    DateTime today,
    SchoolCalendarService? calSvc,
  ) {
    final firstOfMonth = DateTime(_selectedDate.year, _selectedDate.month, 1);
    final daysInMonth =
        DateUtils.getDaysInMonth(_selectedDate.year, _selectedDate.month);
    final leadingBlanks = firstOfMonth.weekday - 1;
    final weekdays = widget.zh
        ? const ['一', '二', '三', '四', '五', '六', '日']
        : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final hasSchoolCal = calSvc?.hasPublishedCalendar == true;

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
                      formatAdminMonthYear(_selectedDate, zh: widget.zh),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasSchoolCal
                          ? _t(
                              'My calendar · school layer synced',
                              '個人月曆・全校行事曆已同步',
                            )
                          : _t(
                              'Personal calendar · sync school layer',
                              '個人月曆・可同步全校行事曆',
                            ),
                      style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                    ),
                  ],
                ),
              ),
              if (calSvc != null && calSvc.canPublish) ...[
                if ((calSvc.published?.sourceDriveFileId ?? '').isNotEmpty)
                  IconButton(
                    key: const ValueKey('workspace-resync-drive-btn'),
                    tooltip: _t(
                      'Re-sync calendar from saved Google Drive file',
                      '從已連結的雲端硬碟檔案重新同步行事曆',
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: _syncingCalendar
                        ? null
                        : () => _resyncCalendarFromDrive(context, calSvc),
                    icon: Icon(Icons.refresh_rounded, size: 18, color: p.teal),
                  ),
                IconButton(
                  key: const ValueKey('workspace-sync-calendar-btn'),
                  tooltip: _t('Sync school calendar', '同步全校行事曆'),
                  visualDensity: VisualDensity.compact,
                  onPressed: _syncingCalendar
                      ? null
                      : () => _showSyncCalendarDialog(context, calSvc),
                  icon: Icon(
                    Icons.cloud_sync_outlined,
                    size: 18,
                    color: p.teal,
                  ),
                ),
              ],
              IconButton(
                key: const ValueKey('workspace-cal-prev-month'),
                tooltip: _t('Previous month', '上個月'),
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() {
                  _selectedDate =
                      DateTime(_selectedDate.year, _selectedDate.month - 1, 1);
                }),
                icon: Icon(Icons.chevron_left_rounded, size: 19, color: p.inkSecondary),
              ),
              IconButton(
                key: const ValueKey('workspace-cal-next-month'),
                tooltip: _t('Next month', '下個月'),
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() {
                  _selectedDate =
                      DateTime(_selectedDate.year, _selectedDate.month + 1, 1);
                }),
                icon: Icon(Icons.chevron_right_rounded, size: 19, color: p.inkSecondary),
              ),
              OutlinedButton(
                onPressed: () => setState(() => _selectedDate = today),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  backgroundColor: p.tealSoft,
                  foregroundColor: p.tealInk,
                  side: BorderSide(color: p.border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                child: Text(
                  _t('Today', '今天'),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final w in weekdays)
                Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: p.inkMuted,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: leadingBlanks + daysInMonth,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisExtent: 25,
            ),
            itemBuilder: (context, index) {
              if (index < leadingBlanks) return const SizedBox.shrink();
              final dayNum = index - leadingBlanks + 1;
              final cellDate =
                  DateTime(_selectedDate.year, _selectedDate.month, dayNum);
              final isSelected = cellDate == _selectedDate;
              final hasPersonalDot = reminderDays.contains(cellDate);
              final hasSchoolDot = schoolMonthDays.contains(cellDate);
              final hasDot = hasPersonalDot || hasSchoolDot;
              return InkWell(
                borderRadius: BorderRadius.circular(7),
                onTap: () => setState(() => _selectedDate = cellDate),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 24,
                      height: 20,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isSelected ? p.teal : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '$dayNum',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight:
                              isSelected ? FontWeight.w800 : FontWeight.w600,
                          color: isSelected ? Colors.white : p.ink,
                        ),
                      ),
                    ),
                    if (hasDot)
                      Container(
                        width: 3.5,
                        height: 3.5,
                        margin: const EdgeInsets.only(top: 1),
                        decoration: BoxDecoration(
                          color: hasSchoolDot ? p.amber : p.teal,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              AdminV2Pill(
                label: _t('Personal', '個人'),
                background: p.tealSoft,
                foreground: p.tealInk,
                fontSize: 11,
              ),
              AdminV2Pill(
                label: _t('Department (soon)', '處室（未啟用）'),
                background: p.surfaceMuted,
                foreground: p.inkMuted,
                borderColor: p.border,
                fontSize: 11,
              ),
              InkWell(
                key: const ValueKey('workspace-school-layer-toggle'),
                borderRadius: BorderRadius.circular(999),
                onTap: () =>
                    setState(() => _showSchoolLayer = !_showSchoolLayer),
                child: AdminV2Pill(
                  label: hasSchoolCal
                      ? _t('School', '全校')
                      : _t('School (sync)', '全校（未同步）'),
                  background: hasSchoolCal && _showSchoolLayer
                      ? p.amberBg
                      : p.surfaceMuted,
                  foreground: hasSchoolCal && _showSchoolLayer
                      ? p.amberInk
                      : p.inkMuted,
                  borderColor: hasSchoolCal && _showSchoolLayer
                      ? p.amber
                      : p.border,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPriorityOfficeInboxCard(
    AdminV2Palette p,
    List<AttendanceFollowUpRecord> openItems,
    List<CoverRequestRecord> unassignedCovers,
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
                      _t('Office Inbox · priority items', '行政收件匣・優先項目'),
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _t(
                        'Shared requests, not duplicated personal tasks',
                        '連結共享行政紀錄，不重複建立私人待辦',
                      ),
                      style: TextStyle(fontSize: 11.5, color: p.inkMuted),
                    ),
                  ],
                ),
              ),
              TextButton(
                key: const ValueKey('admin-workspace-open-inbox-link'),
                onPressed: widget.onOpenInbox,
                child: Text(_t('Open all', '檢視全部')),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (unassignedCovers.isEmpty && openItems.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surfaceMuted,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: p.border),
              ),
              child: Text(
                _t(
                  'No open cover or attendance items awaiting office review.',
                  '目前沒有待審閱的代課或點名追蹤項目。',
                ),
                style: TextStyle(fontSize: 12.5, color: p.inkMuted),
              ),
            )
          else
            Column(
              children: [
                for (final cov in unassignedCovers.take(2)) ...[
                  InkWell(
                    key: ValueKey('admin-priority-cover-${cov.requestKey}'),
                    borderRadius: BorderRadius.circular(11),
                    onTap: () {
                      if (widget.onOpenCoverRequest != null) {
                        widget.onOpenCoverRequest!(cov.requestKey);
                      } else {
                        widget.onOpenInbox();
                      }
                    },
                    child: Container(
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
                                  '${_t('Cover needed', '需要代課')} · ${cov.className} ${cov.period}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${cov.requestedByName} · ${cov.dateIso} · ${cov.reason}',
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
                            label: _t('Unassigned', '未指派'),
                            background: p.amberBg,
                            foreground: p.amberInk,
                            fontSize: 10.5,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                for (final rec in openItems.take(3)) ...[
                  InkWell(
                    key: ValueKey('admin-priority-item-${rec.recordKey}'),
                    borderRadius: BorderRadius.circular(11),
                    onTap: () => widget.onOpenInboxRecord(rec.recordKey),
                    child: Container(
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
                                  '${rec.studentDisplayName} · ${rec.className}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${switch (rec.status) {
                                    LessonAttendanceStatus.present => _t('Present', '出席'),
                                    LessonAttendanceStatus.late => _t('Late', '遲到'),
                                    LessonAttendanceStatus.absent => _t('Absent', '缺席'),
                                  }} · ${rec.period} · ${rec.reportedByName}',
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
                            label: _t('Open', '待處理'),
                            background: p.amberBg,
                            foreground: p.amberInk,
                            fontSize: 10.5,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildWithinReachCard(BuildContext context, AdminV2Palette p) {
    final hasRouter = GoRouter.maybeOf(context) != null;
    return AdminV2Card(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _t('Within reach', '常用工具'),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 7),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ActionChip(
                backgroundColor: p.tealSoft,
                side: BorderSide(color: p.border),
                label: Text(
                  _t('Office Inbox', '行政收件匣'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.tealInk,
                  ),
                ),
                onPressed: widget.onOpenInbox,
              ),
              if (widget.onOpenCoverRequest != null)
                ActionChip(
                  backgroundColor: p.tealSoft,
                  side: BorderSide(color: p.border),
                  label: Text(
                    _t('Timetable & Cover', '課表與代課'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.tealInk,
                    ),
                  ),
                  onPressed: () => widget.onOpenCoverRequest!(''),
                ),
              ActionChip(
                backgroundColor: p.tealSoft,
                side: BorderSide(color: p.border),
                label: Text(
                  _t('School notices', '學校公告'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.tealInk,
                  ),
                ),
                onPressed: hasRouter
                    ? () => context.go('${AppRoutes.communication}?tab=notices')
                    : null,
              ),
              if (EquipmentSurface.routeAvailable)
                ActionChip(
                  backgroundColor: p.tealSoft,
                  side: BorderSide(color: p.border),
                  label: Text(
                    _t('Equipment', '設備管理'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.tealInk,
                    ),
                  ),
                  onPressed: hasRouter
                      ? () => context.go(AppRoutes.osEquipment)
                      : null,
                ),
              ActionChip(
                backgroundColor: p.tealSoft,
                side: BorderSide(color: p.border),
                label: Text(
                  _t('Appearance & access', '外觀與權限'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.tealInk,
                  ),
                ),
                onPressed: widget.onOpenSettings,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _rangePill(
    AdminV2Palette p, {
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? p.tealSoft : p.surfaceMuted,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? p.teal : p.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active ? p.tealInk : p.inkSecondary,
          ),
        ),
      ),
    );
  }
}
