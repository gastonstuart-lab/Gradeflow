import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_academic_affairs_view.dart';
import 'package:gradeflow/components/admin/admin_exams_grades_view.dart';
import 'package:gradeflow/components/admin/admin_my_workspace_view.dart';
import 'package:gradeflow/components/admin/admin_office_inbox_view.dart';
import 'package:gradeflow/components/admin/admin_people_classes_view.dart';
import 'package:gradeflow/components/admin/admin_reports_view.dart';
import 'package:gradeflow/components/admin/admin_school_today_view.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/surfaces/equipment_surface.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/cover_request_service.dart';
import 'package:gradeflow/services/google_auth_service.dart';
import 'package:gradeflow/services/locale_controller.dart';

/// InstructOS V2 Administration Shell (`/admin`).
///
/// Replaces the legacy School Support screen with the approved V2
/// administration workspace shell matching:
/// - `InstructOS_V2_01_My_Workspace.png` (`workspace`)
/// - `InstructOS_V2_02_Office_Inbox.png` (`inbox`)
/// - `InstructOS_V2_03_Academic_Affairs.png` (`academic` / `today`)
///
/// Strictly role-gated by server-provisioned `AttendanceFollowUpService.canAccessOfficeView`
/// (`communicationAccess/{uid}`) and fully redacted in Teach Mode.
class AdminWorkspaceScreen extends StatefulWidget {
  const AdminWorkspaceScreen({
    super.key,
    this.initialTab,
    this.initialTraditionalChinese = false,
    this.nowOverride,
  });

  final String? initialTab;
  final bool initialTraditionalChinese;
  final DateTime? nowOverride;

  @override
  State<AdminWorkspaceScreen> createState() => _AdminWorkspaceScreenState();
}

class _AdminWorkspaceScreenState extends State<AdminWorkspaceScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late String _activeTab;
  late String _activeSidebarKey;
  late bool _zh;
  String? _selectedOfficeScope;

  static const Set<String> _validTabs = {
    'workspace',
    'today',
    'inbox',
    'academic',
    'people',
    'exams',
    'reports',
    'settings',
  };

  @override
  void initState() {
    super.initState();
    _activeTab = _normalizeTab(widget.initialTab);
    _activeSidebarKey = _sidebarKeyForInitialTab(widget.initialTab, _activeTab);
    _zh = widget.initialTraditionalChinese;
  }

  @override
  void didUpdateWidget(covariant AdminWorkspaceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab &&
        widget.initialTab != null) {
      setState(() {
        _activeTab = _normalizeTab(widget.initialTab);
        _activeSidebarKey =
            _sidebarKeyForInitialTab(widget.initialTab, _activeTab);
      });
    }
  }

  String _sidebarKeyForInitialTab(String? raw, String normalized) {
    final clean = (raw ?? '').trim().toLowerCase();
    if (clean == 'attendance') return 'attendance';
    if (clean == 'timetable' || clean == 'cover') return 'timetable';
    return normalized;
  }

  String _normalizeTab(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    if (clean == 'office' || clean == 'attendance') return 'inbox';
    if (clean == 'timetable' || clean == 'cover') return 'academic';
    if (_validTabs.contains(clean)) return clean;
    return 'workspace';
  }

  bool get _effectiveZh =>
      Provider.of<LocaleController?>(context, listen: true)?.isZh ?? _zh;

  String _t(String en, String zh) => _effectiveZh ? zh : en;

  void _toggleLocale() {
    final ctrl = Provider.of<LocaleController?>(context, listen: false);
    if (ctrl != null) {
      ctrl.toggle();
    } else {
      setState(() => _zh = !_zh);
    }
  }

  String _tabForOfficeScope(String scope) => switch (scope) {
        OfficeScopes.attendanceOffice => 'inbox',
        OfficeScopes.equipmentAdmin => 'equipment',
        OfficeScopes.leadership => 'reports',
        OfficeScopes.generalAffairs => 'today',
        OfficeScopes.studentAffairs => 'today',
        _ => 'academic',
      };

  void _selectTab(String tab, {String? sidebarKey}) {
    setState(() {
      _activeTab = tab;
      _activeSidebarKey = sidebarKey ?? tab;
    });
    if (_scaffoldKey.currentState?.isDrawerOpen == true) {
      _scaffoldKey.currentState?.closeDrawer();
    }
  }

  Future<void> _logout() async {
    final googleAuth = Provider.of<GoogleAuthService?>(context, listen: false);
    final auth = Provider.of<AuthService?>(context, listen: false);
    try {
      await googleAuth?.signOut();
    } catch (_) {}
    try {
      await auth?.logout();
    } catch (_) {}
    if (!mounted) return;
    if (GoRouter.maybeOf(context) != null) {
      context.go(AppRoutes.home);
    }
  }

  bool _canSwitchToTeacherWorkspace(
    AttendanceFollowUpService attSvc,
    ClassService? classSvc,
  ) {
    final grant = attSvc.grant;
    if (grant == null) return false;
    final hasClasses = classSvc != null && classSvc.classes.isNotEmpty;
    // Office-only staff (no teaching classes, or admin-only grant with no classes)
    // must never be sent to Teacher Home. Dual-role staff with actual classes
    // can switch independently.
    return hasClasses ||
        (grant.role == NoticeStaffRole.teacher &&
            grant.audienceIds.any((a) => a.startsWith('class-')));
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    final osCtrl = Provider.of<GradeFlowOSController?>(context);
    final attSvc = context.watch<AttendanceFollowUpService>();
    final coverSvc = Provider.of<CoverRequestService?>(context);
    final classSvc = Provider.of<ClassService?>(context);

    // 1. Teach Mode redaction
    if (osCtrl?.activeSurface == OSSurface.teach) {
      return Scaffold(
        backgroundColor: p.canvasBottom,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: CommRestrictedStateCard(
                key: const ValueKey('office-teach-mode-redacted'),
                icon: Icons.visibility_off_outlined,
                title: _t(
                  'Administration workspace is hidden in Teach Mode',
                  '教學模式中已隱藏行政工作區',
                ),
                subtitle: _t(
                  'Student attendance statuses and office follow-up threads are completely redacted while presenting.',
                  '簡報或課堂投影期間，所有學生出缺席狀態與行政追蹤對話均已完全遮蔽。',
                ),
              ),
            ),
          ),
        ),
      );
    }

    // 2. Loading grant
    if (attSvc.isLoading) {
      return Scaffold(
        backgroundColor: p.canvasBottom,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    // 3. Strict role gate (no privilege via navigation; never shows legacy School Support)
    if (!attSvc.canAccessOfficeView) {
      return Scaffold(
        backgroundColor: p.canvasBottom,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CommRestrictedStateCard(
                    key: const ValueKey('office-access-denied'),
                    icon: Icons.lock_outline_rounded,
                    title: _t('Office View restricted', '行政檢視權限受限'),
                    subtitle: _t(
                      'School administration workspace is restricted to authorized Attendance Office and Admin staff.',
                      '校務行政工作區僅限經授權的學務／教務行政人員與管理員存取。',
                    ),
                  ),
                  if (GoRouter.maybeOf(context) != null) ...[
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      key: const ValueKey('admin-denied-back-home-btn'),
                      onPressed: () => context.go(AppRoutes.osHome),
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: Text(_t('Return to Teacher Home', '返回教師首頁')),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    final displayName = attSvc.grant?.displayName ??
        Provider.of<AuthService?>(context)?.currentUser?.fullName ??
        _t('Office Staff', '行政人員');
    final canSwitchTeacher = _canSwitchToTeacherWorkspace(attSvc, classSvc);

        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 900;
            final sidebar = _buildSidebar(
              context,
              p,
              attSvc: attSvc,
              coverSvc: coverSvc,
              canSwitchTeacher: canSwitchTeacher,
              isDrawer: !isDesktop,
            );

            return Scaffold(
              key: _scaffoldKey,
              backgroundColor: p.canvasBottom,
              drawer: isDesktop
                  ? null
                  : Drawer(
                      backgroundColor: p.sidebarBg,
                      width: 264,
                      child: SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                          child: sidebar,
                        ),
                      ),
                    ),
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [p.canvasTop, p.canvasBottom],
              ),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  _buildTopBar(
                    context,
                    p,
                    displayName: displayName,
                    isDesktop: isDesktop,
                  ),
                  Expanded(
                    child: isDesktop
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 10, 0, 10),
                                child: SizedBox(
                                  width: 216,
                                  child: AdminV2Card(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                      horizontal: 10,
                                    ),
                                    color: p.sidebarBg,
                                    child: sidebar,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: _buildActiveSurface(p, attSvc, coverSvc),
                              ),
                            ],
                          )
                        : _buildActiveSurface(p, attSvc, coverSvc),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    AdminV2Palette p, {
    required String displayName,
    required bool isDesktop,
  }) {
    final initial =
        displayName.trim().isNotEmpty ? displayName.trim()[0].toUpperCase() : 'O';
    return Container(
      height: 52,
      padding: EdgeInsets.symmetric(horizontal: isDesktop ? 18 : 12),
      decoration: BoxDecoration(
        color: p.topBarBg,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          if (!isDesktop) ...[
            IconButton(
              key: const ValueKey('admin-mobile-menu-btn'),
              tooltip: _t('Navigation', '導覽選單'),
              onPressed: () => _scaffoldKey.currentState?.openDrawer(),
              icon: Icon(Icons.menu_rounded, color: p.ink),
            ),
            const SizedBox(width: 4),
          ],
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: p.ink,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.layers_rounded,
              color: Colors.white,
              size: 19,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'InstructOS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isDesktop ? 16 : 15,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                    height: 1.1,
                  ),
                ),
                if (isDesktop)
                  Text(
                    _t('School administration workspace', '校務行政工作區'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.inkMuted),
                  ),
              ],
            ),
          ),
          if (isDesktop) ...[
            Builder(builder: (context) {
              final grant = Provider.of<AttendanceFollowUpService?>(context)?.grant;
              final scopes = grant?.effectiveOfficeScopes ??
                  const [OfficeScopes.academicAffairs];
              final currentScope =
                  (_selectedOfficeScope != null && scopes.contains(_selectedOfficeScope))
                      ? _selectedOfficeScope!
                      : (scopes.isNotEmpty
                          ? scopes.first
                          : OfficeScopes.academicAffairs);
              final label = OfficeScopes.label(currentScope, zh: _effectiveZh);
              if (scopes.length <= 1) {
                return AdminV2Pill(
                  key: const ValueKey('admin-office-scope-pill'),
                  label: label,
                  background: p.tealSoft,
                  foreground: p.tealInk,
                  borderColor: p.teal.withValues(alpha: 0.25),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                );
              }
              return MenuAnchor(
                key: const ValueKey('admin-office-switcher-anchor'),
                menuChildren: [
                  for (final s in scopes)
                    MenuItemButton(
                      leadingIcon: s == currentScope
                          ? Icon(Icons.check_rounded, size: 16, color: p.teal)
                          : const SizedBox(width: 16),
                      onPressed: () {
                        setState(() => _selectedOfficeScope = s);
                        _selectTab(_tabForOfficeScope(s));
                      },
                      child: Text(OfficeScopes.label(s, zh: _effectiveZh)),
                    ),
                ],
                builder: (context, menuController, child) {
                  return OutlinedButton(
                    key: const ValueKey('admin-office-switcher'),
                    onPressed: () {
                      if (menuController.isOpen) {
                        menuController.close();
                      } else {
                        menuController.open();
                      }
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: p.tealSoft,
                      foregroundColor: p.tealInk,
                      side: BorderSide(color: p.teal.withValues(alpha: 0.25)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    child: Text(
                      '$label ▾',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  );
                },
              );
            }),
            const SizedBox(width: 8),
          ],
          OutlinedButton(
            key: const ValueKey('admin-locale-toggle'),
            onPressed: _toggleLocale,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(44, 34),
              padding: const EdgeInsets.symmetric(horizontal: 11),
              backgroundColor: p.surfaceMuted,
              foregroundColor: p.ink,
              side: BorderSide(color: p.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            child: Text(
              _effectiveZh ? 'EN / 繁中' : 'EN / ZH',
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 10),
          CircleAvatar(
            radius: 16,
            backgroundColor: p.tealSoft,
            child: Text(
              initial,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: p.tealInk,
              ),
            ),
          ),
          if (isDesktop) ...[
            const SizedBox(width: 8),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                    height: 1.1,
                  ),
                ),
                Text(
                  _t('Office staff', '行政人員'),
                  style: TextStyle(fontSize: 10.5, color: p.inkMuted),
                ),
              ],
            ),
          ],
          const SizedBox(width: 4),
          IconButton(
            key: const ValueKey('admin-logout-btn'),
            tooltip: _t('Sign out', '登出'),
            onPressed: _logout,
            icon: Icon(Icons.logout_rounded, size: 19, color: p.inkSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar(
    BuildContext context,
    AdminV2Palette p, {
    required AttendanceFollowUpService attSvc,
    required CoverRequestService? coverSvc,
    required bool canSwitchTeacher,
    bool isDrawer = false,
  }) {
    final openAttCount = attSvc.openFollowUpCount;
    final openCoverCount = coverSvc?.unassignedCount ?? 0;
    final totalInboxOpen = openAttCount + openCoverCount;
    final hasRouter = GoRouter.maybeOf(context) != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isDrawer) ...[
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: p.ink,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.layers_rounded,
                  color: Colors.white,
                  size: 16,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'InstructOS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('admin-drawer-close-btn'),
                tooltip: _t('Close navigation', '關閉導覽'),
                onPressed: () => _scaffoldKey.currentState?.closeDrawer(),
                icon: Icon(Icons.close_rounded, color: p.inkSecondary, size: 20),
              ),
            ],
          ),
          Builder(builder: (context) {
            final scopes = attSvc.grant?.effectiveOfficeScopes ??
                const [OfficeScopes.academicAffairs];
            if (scopes.length <= 1) return const SizedBox.shrink();
            final currentScope = (_selectedOfficeScope != null &&
                    scopes.contains(_selectedOfficeScope))
                ? _selectedOfficeScope!
                : scopes.first;
            final label = OfficeScopes.label(currentScope, zh: _effectiveZh);
            return Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 10),
              child: MenuAnchor(
                key: const ValueKey('admin-drawer-office-switcher-anchor'),
                menuChildren: [
                  for (final s in scopes)
                    MenuItemButton(
                      leadingIcon: s == currentScope
                          ? Icon(Icons.check_rounded, size: 16, color: p.teal)
                          : const SizedBox(width: 16),
                      onPressed: () {
                        setState(() => _selectedOfficeScope = s);
                        _selectTab(_tabForOfficeScope(s));
                      },
                      child: Text(OfficeScopes.label(s, zh: _effectiveZh)),
                    ),
                ],
                builder: (context, menuController, child) => OutlinedButton(
                  key: const ValueKey('admin-drawer-office-switcher'),
                  onPressed: () {
                    if (menuController.isOpen) {
                      menuController.close();
                    } else {
                      menuController.open();
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(36),
                    backgroundColor: p.tealSoft,
                    foregroundColor: p.tealInk,
                    side: BorderSide(color: p.teal.withValues(alpha: 0.25)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          _t('Office: $label', '處室：$label'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down_rounded, size: 18),
                    ],
                  ),
                ),
              ),
            );
          }),
          Divider(height: 1, color: p.border),
          const SizedBox(height: 10),
        ],
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _navGroupHeader(p, _t('MY WORKSPACE', '我的工作區')),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-workspace'),
                  icon: Icons.home_outlined,
                  label: _t('My Workspace', '我的工作區'),
                  active: _activeTab == 'workspace',
                  onTap: () => _selectTab('workspace'),
                ),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-today'),
                  icon: Icons.grid_view_outlined,
                  label: _t('School Today', '今日校務'),
                  active: _activeTab == 'today',
                  onTap: () => _selectTab('today'),
                ),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-inbox'),
                  icon: Icons.inbox_outlined,
                  label: _t('Office Inbox', '行政收件匣'),
                  badgeCount: totalInboxOpen,
                  active: _activeSidebarKey == 'inbox',
                  onTap: () => _selectTab('inbox', sidebarKey: 'inbox'),
                ),
                const SizedBox(height: 10),
                _navGroupHeader(p, _t('OPERATIONS', '日常校務')),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-academic'),
                  icon: Icons.account_balance_outlined,
                  label: _t('Academic Affairs', '教務處'),
                  active: _activeSidebarKey == 'academic',
                  onTap: () => _selectTab('academic', sidebarKey: 'academic'),
                ),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-people'),
                  icon: Icons.people_outline_rounded,
                  label: _t('People & classes', '人員與班級'),
                  active: _activeTab == 'people',
                  onTap: () => _selectTab('people'),
                ),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-timetable'),
                  icon: Icons.swap_horiz_rounded,
                  label: _t('Timetable & Cover', '課表與代課'),
                  badgeCount: openCoverCount,
                  active: _activeSidebarKey == 'timetable',
                  onTap: () => _selectTab('academic', sidebarKey: 'timetable'),
                ),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-attendance'),
                  icon: Icons.fact_check_outlined,
                  label: _t('Attendance', '出缺席追蹤'),
                  badgeCount: openAttCount,
                  active: _activeSidebarKey == 'attendance',
                  onTap: () => _selectTab('inbox', sidebarKey: 'attendance'),
                ),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-equipment'),
                  icon: Icons.devices_other_outlined,
                  label: _t('Equipment', '設備管理'),
                  active: _activeTab == 'equipment',
                  unavailable: !EquipmentSurface.routeAvailable,
                  onTap: () => _selectTab('equipment', sidebarKey: 'equipment'),
                ),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-communication'),
                  icon: Icons.forum_outlined,
                  label: _t('Communication', '校內通訊'),
                  active: false,
                  onTap: hasRouter
                      ? () => context.go(AppRoutes.communication)
                      : () => _selectTab('inbox'),
                ),
                const SizedBox(height: 10),
                _navGroupHeader(p, _t('LEADERSHIP', '行政領導')),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-exams'),
                  icon: Icons.grading_outlined,
                  label: _t('Exams & grades', '考試與成績'),
                  active: _activeTab == 'exams',
                  onTap: () => _selectTab('exams'),
                ),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-reports'),
                  icon: Icons.bar_chart_outlined,
                  label: _t('Reports', '報表中心'),
                  active: _activeTab == 'reports',
                  onTap: () => _selectTab('reports'),
                ),
                _navItem(
                  p,
                  key: const ValueKey('admin-nav-settings'),
                  icon: Icons.settings_outlined,
                  label: _t('Settings & access', '設定與權限'),
                  active: _activeTab == 'settings',
                  onTap: () => _selectTab('settings'),
                ),
              ],
            ),
          ),
        ),
        Divider(height: 18, color: p.border),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _t('Switch workspace', '切換工作區'),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('admin-switch-teacher-btn'),
                      onPressed: canSwitchTeacher && hasRouter
                          ? () =>
                              context.go('${AppRoutes.osHome}?workspace=teacher')
                          : null,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        backgroundColor: p.surfaceMuted,
                        foregroundColor: p.inkSecondary,
                        side: BorderSide(color: p.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      child: Text(
                        _t('Teacher', '教師'),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Container(
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.tealSoft,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: p.teal),
                      ),
                      child: Text(
                        _t('Office', '行政'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: p.tealInk,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                canSwitchTeacher
                    ? _t('Authorised roles only', '僅限授權角色')
                    : _t('Office-only grant', '僅具行政權限'),
                style: TextStyle(fontSize: 10.5, color: p.inkMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _navGroupHeader(AdminV2Palette p, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.7,
          color: p.inkMuted,
        ),
      ),
    );
  }

  Widget _navItem(
    AdminV2Palette p, {
    Key? key,
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
    int badgeCount = 0,
    bool unavailable = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: active ? p.tealSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: active
                ? Border(left: BorderSide(color: p.teal, width: 3))
                : null,
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 16,
                color: active
                    ? p.teal
                    : (unavailable ? p.inkMuted.withValues(alpha: 0.7) : p.inkSecondary),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                    color: active
                        ? p.ink
                        : (unavailable ? p.inkMuted : p.inkSecondary),
                  ),
                ),
              ),
              if (badgeCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.amberBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: p.amberInk,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveSurface(
    AdminV2Palette p,
    AttendanceFollowUpService attSvc,
    CoverRequestService? coverSvc,
  ) {
    void openCoverInAcademicAffairs(String requestKey) {
      coverSvc?.selectRequest(requestKey);
      _selectTab('academic');
    }

    final zh = _effectiveZh;
    return switch (_activeTab) {
      'workspace' => AdminMyWorkspaceView(
          zh: zh,
          nowOverride: widget.nowOverride,
          onOpenInbox: () => _selectTab('inbox'),
          onOpenInboxRecord: (recordKey) {
            attSvc.selectRecord(recordKey);
            _selectTab('inbox');
          },
          onOpenCoverRequest: openCoverInAcademicAffairs,
          onOpenSettings: () => _selectTab('settings'),
        ),
      'inbox' => AdminOfficeInboxView(
          zh: zh,
          nowOverride: widget.nowOverride,
          onAssignCoverInAcademicAffairs: openCoverInAcademicAffairs,
          onOpenEquipment: () =>
              _selectTab('equipment', sidebarKey: 'equipment'),
        ),
      'academic' => AdminAcademicAffairsView(
          zh: zh,
          isSchoolToday: false,
          nowOverride: widget.nowOverride,
          onOpenInbox: () => _selectTab('inbox'),
        ),
      'today' => AdminSchoolTodayView(
          zh: zh,
          nowOverride: widget.nowOverride,
          onOpenInbox: () => _selectTab('inbox'),
          onOpenInboxRecord: (recordKey) {
            attSvc.selectRecord(recordKey);
            _selectTab('inbox', sidebarKey: 'attendance');
          },
          onOpenAcademicAffairs: () =>
              _selectTab('academic', sidebarKey: 'timetable'),
          onOpenEquipment: () =>
              _selectTab('equipment', sidebarKey: 'equipment'),
          onOpenCoverRequest: openCoverInAcademicAffairs,
          onOpenSettings: () => _selectTab('settings'),
        ),
      'people' => AdminPeopleClassesView(
          zh: zh,
          nowOverride: widget.nowOverride,
        ),
      'exams' => (attSvc.grant?.hasOfficeScope(OfficeScopes.academicAffairs) ??
              false)
          ? AdminExamsGradesView(
              zh: zh,
              nowOverride: widget.nowOverride,
            )
          : _buildUnavailableSurface(p, _activeTab),
      'reports' => AdminReportsView(
          zh: zh,
          nowOverride: widget.nowOverride,
        ),
      'equipment' => _buildEquipmentSurface(p),
      'settings' => _buildSettingsAccessSurface(p, attSvc),
      _ => _buildUnavailableSurface(p, _activeTab),
    };
  }

  Widget _buildEquipmentSurface(AdminV2Palette p) {
    if (EquipmentSurface.routeAvailable) {
      return const ClipRect(
        key: ValueKey('admin-equipment-embedded'),
        child: EquipmentSurface(embedded: true),
      );
    }
    final hasRouter = GoRouter.maybeOf(context) != null;
    return Center(
      key: const ValueKey('admin-equipment-unavailable'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: AdminV2Card(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AdminV2Pill(
                  label: _t('Backend not enabled in this build', '此環境尚未啟用設備後端'),
                  icon: Icons.devices_other_outlined,
                  background: p.amberBg,
                  foreground: p.amberInk,
                ),
                const SizedBox(height: 10),
                Text(
                  _t('Equipment Centre', '設備管理中心'),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _t(
                    'Shared iPad and laptop custody is gated behind the school equipment pilot configuration. Once enabled for this project, live reservations, QR pickup/return, overdue holds, and maintenance history appear directly in this tab.',
                    '共用 iPad 與筆電借用管理須先啟用學校設備後端設定。啟用後，即時預約、QR 領取歸還、逾期追蹤與維修紀錄將直接顯示於此分頁。',
                  ),
                  style: TextStyle(
                    fontSize: 13,
                    color: p.inkSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: () => _selectTab('today'),
                      style: FilledButton.styleFrom(
                        backgroundColor: p.teal,
                        foregroundColor: Colors.white,
                      ),
                      child: Text(_t('Back to School Today', '返回今日校務')),
                    ),
                    if (hasRouter)
                      OutlinedButton(
                        onPressed: () => _selectTab('settings'),
                        child: Text(_t('Settings & access', '設定與權限')),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsAccessSurface(
    AdminV2Palette p,
    AttendanceFollowUpService attSvc,
  ) {
    final themeNotifier = Provider.of<ThemeModeNotifier?>(context);
    final isDark = themeNotifier?.themeMode == ThemeMode.dark;
    final grant = attSvc.grant;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminV2PageHeader(
            breadcrumb: _t(
              'LEADERSHIP / SETTINGS & ACCESS',
              '行政領導 / 設定與權限',
            ),
            title: _t('Settings & access', '設定與權限'),
            subtitle: _t(
              'Personal appearance preferences and read-only server-provisioned access summary.',
              '個人外觀設定與伺服器核發權限摘要（唯讀）。',
            ),
            dateLabel: formatAdminDateBadge(
              widget.nowOverride ?? DateTime.now(),
              zh: _zh,
            ),
            subDateLabel: _t('Read-only role inspection', '唯讀權限檢視'),
          ),
          const SizedBox(height: 16),
          AdminV2Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _t('Personal appearance', '個人外觀'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 10),
                if (themeNotifier != null)
                  OutlinedButton.icon(
                    onPressed: themeNotifier.toggleTheme,
                    icon: Icon(
                      isDark ? Icons.light_mode : Icons.dark_mode,
                      size: 18,
                    ),
                    label: Text(
                      isDark
                          ? _t('Switch to light mode', '切換至淺色模式')
                          : _t('Switch to dark mode', '切換至深色模式'),
                    ),
                  ),
                const SizedBox(height: 16),
                Text(
                  _t('Provisioned access grant', '已核發權限'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${_t('School key', '學校代碼')}: ${grant?.schoolKey ?? '—'}\n'
                  '${_t('Role', '角色')}: ${grant?.role.name ?? '—'}\n'
                  '${_t('Audiences', '權限群組')}: ${grant?.audienceIds.join(', ') ?? '—'}',
                  style: TextStyle(
                    fontSize: 13,
                    color: p.inkSecondary,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnavailableSurface(AdminV2Palette p, String tab) {
    final title = switch (tab) {
      'people' => _t('People & classes', '人員與班級'),
      'exams' => _t('Exams & grades', '考試與成績'),
      _ => _t('Reports', '報表中心'),
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: AdminV2Card(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AdminV2Pill(
                  label: _t('Not enabled in Phase 1', '第一階段尚未啟用'),
                  icon: Icons.info_outline_rounded,
                  background: p.amberBg,
                  foreground: p.amberInk,
                ),
                const SizedBox(height: 10),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _t(
                    'This administration destination is not yet backed by approved school-wide permissions or data models. It stays visibly unavailable inside the V2 shell rather than redirecting to unrelated legacy teacher screens.',
                    '此校務功能尚未啟用對應的全校權限與資料模型。為確保資料邊界清晰，本頁明確標示尚未啟用，不會導向舊版教師頁面。',
                  ),
                  style: TextStyle(
                    fontSize: 13,
                    color: p.inkSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () => _selectTab('inbox'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.teal,
                    foregroundColor: Colors.white,
                  ),
                  child: Text(_t('Open Office Inbox', '前往行政收件匣')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
