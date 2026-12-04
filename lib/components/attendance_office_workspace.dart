import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';

/// Communication Centre Slice D — Approved A3 Attendance Office View &
/// Restricted Teacher Attendance Follow-Ups.
///
/// - When [allowTeacherFollowUps] is `false` (default), strictly enforces
///   Attendance Office / Admin role (preserving direct Office View access control).
/// - When [allowTeacherFollowUps] is `true`, teachers see ONLY their own
///   reported late/absent follow-ups while Office/Admin roles see the school queue.
/// - Completely hidden in Teach Mode (zero student names, IDs, statuses, or
///   semantic labels exposed).
/// - "Mark as handled" records a strictly neutral factual status and never
///   asserts parent contact or external log updates.
class AttendanceOfficeWorkspace extends StatefulWidget {
  const AttendanceOfficeWorkspace({
    super.key,
    this.allowTeacherFollowUps = false,
    this.onBackToInbox,
  });

  final bool allowTeacherFollowUps;
  final VoidCallback? onBackToInbox;

  @override
  State<AttendanceOfficeWorkspace> createState() =>
      _AttendanceOfficeWorkspaceState();
}

class _AttendanceOfficeWorkspaceState extends State<AttendanceOfficeWorkspace> {
  final TextEditingController _replyCtrl = TextEditingController();
  String _filter = 'all'; // 'all' | 'open' | 'handled'
  bool _mobileShowDetail = false;

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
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
      return const CommRestrictedStateCard(
        key: ValueKey('office-teach-mode-redacted'),
        icon: Icons.visibility_off_outlined,
        title: 'Attendance follow-up records are hidden in Teach Mode',
        subtitle:
            'Student attendance statuses and office follow-up threads are completely redacted while presenting.',
      );
    }

    final service = context.watch<AttendanceFollowUpService>();
    if (service.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final isOffice = service.canAccessOfficeView;
    final canView = isOffice || (widget.allowTeacherFollowUps && service.hasAccess);
    if (!canView) {
      return const CommRestrictedStateCard(
        key: ValueKey('office-access-denied'),
        icon: Icons.lock_outline_rounded,
        title: 'Office View restricted',
        subtitle:
            'Office View is restricted to authorized Attendance Office and Admin staff.',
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A3 Gradient Office Banner
        _buildHeaderBanner(context, p, service, isOffice: isOffice),
        const SizedBox(height: 12),
        // A3 3-card KPI Summary Row
        _buildKpiStrip(p, service),
        const SizedBox(height: 12),
        // 2-pane Queue + Detail Workspace
        Expanded(
          child: allFollowUps.isEmpty
              ? CommExpandedPanel(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'No late or absent lesson records require review.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: p.text,
                              ),
                            ),
                            if (!isOffice) ...[
                              const SizedBox(height: 8),
                              Text(
                                'To record lesson attendance, open a class from Classes and choose Attendance (or select a student seat in Classroom).',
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
                                  key: const ValueKey('att-empty-open-classes'),
                                  onPressed: () =>
                                      context.go(AppRoutes.osClasses),
                                  icon: const Icon(
                                    Icons.class_outlined,
                                    size: 17,
                                  ),
                                  label: const Text('Open Classes'),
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
                    );
                    final detailPane = selected == null
                        ? CommExpandedPanel(
                            child: Center(
                              child: Text(
                                'Select an attendance follow-up to inspect.',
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
                          );

                    if (wide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: constraints.maxWidth >= 1180 ? 336 : 300,
                            child: queuePane,
                          ),
                          const SizedBox(width: 14),
                          Expanded(child: detailPane),
                        ],
                      );
                    }
                    return _mobileShowDetail ? detailPane : queuePane;
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildHeaderBanner(
    BuildContext context,
    CommPalette p,
    AttendanceFollowUpService service, {
    required bool isOffice,
  }) {
    final name = service.grant?.displayName ?? 'Staff';
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: BoxDecoration(
        gradient: p.officeGrad,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: p.shadowColor,
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 680;
          final copy = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isOffice
                    ? 'Attendance Office View · Follow-Up Queue'
                    : 'Restricted Attendance Follow-Ups',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: -0.25,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                isOffice
                    ? 'Authorized role view ($name) · Receive late/absent follow-ups directly from Class Attendance, reply to the teacher, or mark handled.'
                    : 'Signed in as $name · Only you and authorized Attendance Office staff can view your submitted attendance follow-ups.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Colors.white.withValues(alpha: 0.88),
                  height: 1.4,
                ),
              ),
            ],
          );

          final controls = Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (widget.onBackToInbox != null)
                OutlinedButton(
                  key: const ValueKey('office-back-to-inbox-btn'),
                  onPressed: widget.onBackToInbox,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    backgroundColor: Colors.white.withValues(alpha: 0.14),
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.34),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  child: const Text(
                    'View Teacher Inbox →',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.lock_outline_rounded,
                      size: 13.5,
                      color: Color(0xFFFDE68A),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isOffice ? 'Restricted office role' : 'Teacher ↔ Office only',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                copy,
                const SizedBox(height: 12),
                controls,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: copy),
              const SizedBox(width: 16),
              controls,
            ],
          );
        },
      ),
    );
  }

  Widget _buildKpiStrip(CommPalette p, AttendanceFollowUpService service) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 600;
        final cards = [
          _KpiCard(
            value: '${service.newFollowUpCount}',
            label: 'New follow-ups awaiting review',
            color: p.warn,
          ),
          _KpiCard(
            value: '${service.repliedInProgressCount}',
            label: 'Replied / in progress',
            color: p.indigo,
          ),
          _KpiCard(
            value: '${service.handledFollowUpCount}',
            label: 'Marked handled today',
            color: p.success,
          ),
        ];

        if (compact) {
          return Row(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: cards[i]),
              ],
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: cards[0]),
            const SizedBox(width: 12),
            Expanded(child: cards[1]),
            const SizedBox(width: 12),
            Expanded(child: cards[2]),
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
  }) {
    return CommExpandedPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Text(
              'Incoming follow-ups ($allCount)',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: p.text,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                CommFilterPill(
                  label: 'All ($allCount)',
                  selected: _filter == 'all',
                  onTap: () => setState(() => _filter = 'all'),
                ),
                CommFilterPill(
                  label: 'Open ($openCount)',
                  selected: _filter == 'open',
                  onTap: () => setState(() => _filter = 'open'),
                ),
                CommFilterPill(
                  label: 'Handled ($handledCount)',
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
                        'No follow-ups match this filter.',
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
                                      ? 'HANDLED'
                                      : (replied ? 'REPLIED' : 'NEW'),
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
                              '${rec.status.name[0].toUpperCase()}${rec.status.name.substring(1)} (${rec.dateIso} · ${rec.period})',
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
  }) {
    final isHandled = rec.followUpStatus == OfficeFollowUpStatus.handled;
    final myUid = service.grant?.uid ?? '';
    final messages = service.selectedRecordKey == rec.recordKey
        ? service.selectedMessages
        : const <AttendanceFollowUpMessage>[];
    final statusLabel =
        '${rec.status.name[0].toUpperCase()}${rec.status.name.substring(1)}';

    return CommExpandedPanel(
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
                  onPressed: () => setState(() => _mobileShowDetail = false),
                  icon: const Icon(Icons.arrow_back_rounded, size: 16),
                  label: const Text('Back to follow-ups'),
                ),
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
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
                          label: isHandled ? 'STATUS: HANDLED' : 'STATUS: OPEN',
                          background: isHandled ? p.successBg : p.warnBg,
                          foreground: isHandled ? p.successText : p.warnText,
                        ),
                      ],
                    ),
                    CommPill(
                      label: 'Restricted · Teacher ↔ Attendance Office',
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
                  'Recorded in Class Attendance: $statusLabel (${rec.dateIso} · ${rec.period}) · Reported by ${rec.reportedByName}',
                  style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                ),
                const SizedBox(height: 14),
                // Structured Metadata Box (exact A3 screenshot layout)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.surfaceMuted,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: p.line),
                  ),
                  child: Column(
                    children: [
                      _metaRow(p, 'Linked Student ID', rec.studentCode),
                      const SizedBox(height: 8),
                      _metaRow(
                        p,
                        'Attendance Record Timestamp',
                        '${formatCommTimestamp(rec.updatedAt)} · rev ${rec.revision}',
                      ),
                      const SizedBox(height: 8),
                      _metaRow(
                        p,
                        'Visibility',
                        'Only ${rec.reportedByName} & Attendance Office',
                        valueColor: p.teal,
                      ),
                      const SizedBox(height: 8),
                      _metaRow(
                        p,
                        'Private Teacher Notes',
                        'Strictly isolated on teacher account',
                        valueColor: p.textMuted,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Follow-up conversation thread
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

                // Neutral factual status entry when handled (never asserts parent contact)
                if (isHandled) ...[
                  _buildReplyBubble(
                    p,
                    senderName: rec.handledByName ?? 'Attendance Office',
                    roleLabel: 'Attendance Office',
                    timestamp: formatCommTimestamp(rec.handledAt ?? rec.updatedAt),
                    body: rec.neutralStatusSummary,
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
                      border: Border.all(color: p.line),
                    ),
                    child: Text(
                      'Operational attendance record synced automatically from Class Attendance. Reply below to coordinate with ${isOffice ? rec.reportedByName : 'Attendance Office'}.',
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
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: p.surfaceMuted,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: p.line),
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
                                  ? 'Replying directly to ${rec.reportedByName} (restricted)'
                                  : 'Replying directly to Attendance Office (restricted)',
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
                        label: 'Handled',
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
                        icon: const Icon(Icons.check_circle_outline_rounded,
                            size: 16),
                        label: const Text(
                          'Mark as handled',
                          style: TextStyle(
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
                                ? 'Reply to ${rec.reportedByName} (factual office update)...'
                                : 'Add a factual follow-up note for Attendance Office...',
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
                        isOffice ? 'Send office reply' : 'Send to Office',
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
    required this.color,
  });

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    return CommSurfacePanel(
      radius: 14,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: color,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
