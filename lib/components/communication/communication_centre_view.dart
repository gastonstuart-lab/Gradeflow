import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/cover_request_sheet.dart';
import 'package:gradeflow/components/attendance_office_workspace.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/components/communication/unified_messages_workspace.dart';
import 'package:gradeflow/components/school_notices_workspace.dart';
import 'package:gradeflow/components/staff_spaces_documents_workspace.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/cover_request_service.dart';
import 'package:gradeflow/services/direct_message_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';
import 'package:gradeflow/services/staff_space_service.dart';

/// Shared A3 Communication Centre surface rendered identically in BOTH
/// production [CommunicationHubScreen] and the interactive review demo
/// (`lib/communication_demo_main.dart`).
///
/// Faithfully implements the approved A3 architecture:
/// - 3 top-level tabs (`Notices`, `Messages`, `Documents`) inside a rounded
///   InstructOS card with teal accent stripe and gradient active pill.
/// - Quiet `Attendance follow-ups` / `Office View` role-aware pill + `Staff only` badge.
/// - Unified `Messages` inbox grouping 1:1 Colleagues, Confidential Admin,
///   Department Spaces, and Class Staff Spaces.
class CommunicationCentreView extends StatefulWidget {
  const CommunicationCentreView({
    super.key,
    this.initialTab = 'messages',
    this.initialNoticeId,
    this.initialThreadId,
    this.initialClassId,
    this.leadingAction,
    this.onTabChanged,
  });

  final String initialTab;
  final String? initialNoticeId;
  final String? initialThreadId;
  final String? initialClassId;
  final Widget? leadingAction;
  final ValueChanged<String>? onTabChanged;

  @override
  State<CommunicationCentreView> createState() =>
      _CommunicationCentreViewState();
}

class _CommunicationCentreViewState extends State<CommunicationCentreView> {
  late String _activeTab; // 'notices' | 'messages' | 'documents' | 'attendance'

  @override
  void initState() {
    super.initState();
    _activeTab = _resolveInitialTab();
  }

  void _selectTab(String tab) {
    if (_activeTab == tab) return;
    setState(() => _activeTab = tab);
    widget.onTabChanged?.call(tab);
  }

  String _resolveInitialTab() {
    if (widget.initialNoticeId != null) return 'notices';
    if (widget.initialThreadId != null || widget.initialClassId != null) {
      return 'messages';
    }
    if (widget.initialTab == 'office' || widget.initialTab == 'attendance') {
      return 'attendance';
    }
    if (widget.initialTab == 'spaces') return 'messages';
    if (widget.initialTab == 'notices' ||
        widget.initialTab == 'messages' ||
        widget.initialTab == 'documents') {
      return widget.initialTab;
    }
    return 'messages';
  }

  @override
  void didUpdateWidget(covariant CommunicationCentreView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialNoticeId != null &&
        widget.initialNoticeId != oldWidget.initialNoticeId) {
      setState(() => _activeTab = 'notices');
    } else if ((widget.initialThreadId != null &&
            widget.initialThreadId != oldWidget.initialThreadId) ||
        (widget.initialClassId != null &&
            widget.initialClassId != oldWidget.initialClassId)) {
      setState(() => _activeTab = 'messages');
    } else if (widget.initialTab != oldWidget.initialTab) {
      setState(() => _activeTab = _resolveInitialTab());
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    final noticeSvc = Provider.of<SchoolNoticeService?>(context);
    final dmSvc = Provider.of<DirectMessageService?>(context);
    final spaceSvc = Provider.of<StaffSpaceService?>(context);
    final attSvc = Provider.of<AttendanceFollowUpService?>(context);
    final coverSvc = Provider.of<CoverRequestService?>(context);
    final inTeachMode =
        Provider.of<GradeFlowOSController?>(context)?.activeSurface ==
            OSSurface.teach;

    final noticeAttention = noticeSvc?.totalAttentionCount ?? 0;
    final dmUnread = dmSvc?.totalUnreadCount ?? 0;
    final docsCount = spaceSvc?.documents.length ?? 0;
    final openFollowUps = attSvc?.openFollowUpCount ?? 0;
    final totalFollowUps = attSvc?.followUpRecords.length ?? 0;
    final isOffice = attSvc?.canAccessOfficeView == true;
    final showAttendancePill =
        !inTeachMode && attSvc != null && attSvc.hasAccess;
    final showCoverPill = !inTeachMode && coverSvc != null && coverSvc.hasAccess;
    final activeCoverCount = coverSvc?.activeRequests.length ?? 0;

    final inAttendanceView = _activeTab == 'attendance';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!inAttendanceView) ...[
          CommSurfacePanel(
            radius: 20,
            topAccentColor: p.teal,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final narrow = constraints.maxWidth < 560;
                    final title = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.leadingAction != null) ...[
                          widget.leadingAction!,
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            'Communication',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: p.text,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                      ],
                    );
                    final pills = Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (showCoverPill)
                          _AttendanceEntryPill(
                            key: const ValueKey('comm-cover-entry-btn'),
                            label: 'Cover',
                            count: activeCoverCount,
                            onTap: () => showCoverRequestSheet(context),
                          ),
                        if (showAttendancePill)
                          _AttendanceEntryPill(
                            key: const ValueKey('comm-attendance-entry-btn'),
                            label: isOffice
                                ? 'Office Inbox'
                                : 'Attendance follow-ups',
                            count: openFollowUps > 0
                                ? openFollowUps
                                : totalFollowUps,
                            onTap: () => _selectTab('attendance'),
                          ),
                        CommPill(
                          label: 'Staff only',
                          icon: Icons.lock_outline_rounded,
                          background: p.surfaceMuted,
                          foreground: p.textSecondary,
                          borderColor: p.lineStrong,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                        ),
                      ],
                    );

                    if (narrow) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          title,
                          const SizedBox(height: 10),
                          pills,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: title),
                        const SizedBox(width: 12),
                        pills,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                // Exact A3 3-tab gradient pill switcher
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: p.surfaceMuted,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.line),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _CommSegmentTab(
                          key: const ValueKey('comm-tab-notices'),
                          label: 'Notices',
                          count: noticeAttention,
                          urgentBadge: noticeAttention > 0,
                          active: _activeTab == 'notices',
                          onTap: () => _selectTab('notices'),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _CommSegmentTab(
                          key: const ValueKey('comm-tab-messages'),
                          label: 'Messages',
                          count: dmUnread,
                          urgentBadge: false,
                          active: _activeTab == 'messages',
                          onTap: () => _selectTab('messages'),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _CommSegmentTab(
                          key: const ValueKey('comm-tab-documents'),
                          label: 'Documents',
                          count: docsCount,
                          urgentBadge: false,
                          active: _activeTab == 'documents',
                          onTap: () => _selectTab('documents'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        Expanded(
          // Retain the existing message composer while changing Centre tabs.
          // Other workspaces are built only when active (notices mark read).
          child: IndexedStack(
            index: _activeTab == 'messages' ? 0 : 1,
            sizing: StackFit.expand,
            children: [
              UnifiedMessagesWorkspace(
                initialThreadId: widget.initialThreadId,
                initialClassId: widget.initialClassId,
              ),
              switch (_activeTab) {
                'notices' => SchoolNoticesWorkspace(
                    initialNoticeId: widget.initialNoticeId,
                  ),
                'documents' => const StaffDocumentsWorkspace(),
                'attendance' => AttendanceOfficeWorkspace(
                    allowTeacherFollowUps: true,
                    onBackToInbox: () => _selectTab('messages'),
                  ),
                _ => const SizedBox.shrink(),
              },
            ],
          ),
        ),
      ],
    );
  }
}

class _AttendanceEntryPill extends StatelessWidget {
  const _AttendanceEntryPill({
    super.key,
    required this.label,
    required this.count,
    required this.onTap,
  });

  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return Material(
      color: p.surfaceMuted,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        hoverColor: p.surfaceHover,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: p.lineStrong,
              style: BorderStyle.solid,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline_rounded, size: 13.5, color: p.warn),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 6),
                CommCountBadge(
                  count: count,
                  background: p.indigoBg,
                  foreground: p.indigoText,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CommSegmentTab extends StatelessWidget {
  const _CommSegmentTab({
    super.key,
    required this.label,
    required this.count,
    required this.urgentBadge,
    required this.active,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool urgentBadge;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 42),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: BoxDecoration(
            gradient: active ? p.headerGrad : null,
            borderRadius: BorderRadius.circular(11),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: active ? Colors.white : p.text,
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 6),
                  CommCountBadge(
                    count: count,
                    background: urgentBadge
                        ? p.danger
                        : (active
                            ? Colors.white.withValues(alpha: 0.22)
                            : p.surface),
                    foreground: urgentBadge
                        ? Colors.white
                        : (active ? Colors.white : p.text),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
