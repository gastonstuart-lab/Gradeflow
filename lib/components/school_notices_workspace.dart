import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/communication/canonical_pdf_modal.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/services/planner_quick_add_service.dart';
import 'package:gradeflow/services/school_notice_service.dart';
import 'package:gradeflow/services/staff_space_service.dart';

/// Slice B1 School Notices workspace — upgraded to approved A3 InstructOS design:
/// Publisher -> Notice -> Recipient Read -> Optional Version-Specific Ack.
class SchoolNoticesWorkspace extends StatefulWidget {
  const SchoolNoticesWorkspace({
    super.key,
    this.initialNoticeId,
  });

  final String? initialNoticeId;

  @override
  State<SchoolNoticesWorkspace> createState() => _SchoolNoticesWorkspaceState();
}

class _SchoolNoticesWorkspaceState extends State<SchoolNoticesWorkspace> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _filter = 'all'; // 'all' | 'attention' | 'urgent'
  String _searchQuery = '';
  bool _hideList = false;
  bool _mobileShowDetail = false;
  bool _didInitLoad = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initLoad());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant SchoolNoticesWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialNoticeId != null &&
        widget.initialNoticeId != oldWidget.initialNoticeId) {
      _selectNotice(widget.initialNoticeId!, openOnMobile: true);
    }
  }

  Future<void> _initLoad() async {
    if (!mounted || _didInitLoad) return;
    _didInitLoad = true;
    final service = context.read<SchoolNoticeService>();
    await service.load(preferredNoticeId: widget.initialNoticeId);
    if (!mounted) return;
    final targetId = widget.initialNoticeId ?? service.selectedNoticeId;
    if (targetId != null) {
      await service.selectAndMarkRead(targetId);
      if (widget.initialNoticeId != null && mounted) {
        setState(() => _mobileShowDetail = true);
      }
    }
  }

  Future<void> _selectNotice(String noticeId, {bool openOnMobile = false}) async {
    final service = context.read<SchoolNoticeService>();
    await service.selectAndMarkRead(noticeId);
    if (openOnMobile && mounted) {
      setState(() => _mobileShowDetail = true);
    }
  }

  Future<void> _showPublishDialog(BuildContext context) async {
    final service = context.read<SchoolNoticeService>();
    final grant = service.accessGrant;
    if (grant == null || !grant.isPublisher) return;

    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    final urgentReasonCtrl = TextEditingController();
    var audienceId = grant.canPublishAudiences.first;
    var requiresAck = false; // Ordinary notices do NOT require ack by default
    var urgent = false;

    final confirmedDraft = await showDialog<NoticePublishDraft>(
      context: context,
      builder: (dialogContext) {
        final p = CommPalette.of(dialogContext);
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: p.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: p.line),
              ),
              title: Text(
                'Publish school notice',
                style: TextStyle(fontWeight: FontWeight.w800, color: p.text),
              ),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: audienceId,
                        decoration: const InputDecoration(
                          labelText: 'Approved staff audience',
                        ),
                        items: grant.canPublishAudiences
                            .map(
                              (id) => DropdownMenuItem(
                                value: id,
                                child: Text(SchoolNotice.audienceLabelFor(id)),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setDialogState(() => audienceId = v);
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: titleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Notice title',
                          hintText: 'e.g., Friday Staff PD room assignments',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: bodyCtrl,
                        minLines: 3,
                        maxLines: 6,
                        decoration: const InputDecoration(
                          labelText: 'Notice copy',
                          hintText: 'Clear operational details for staff...',
                        ),
                      ),
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: requiresAck,
                        onChanged: (v) =>
                            setDialogState(() => requiresAck = v ?? false),
                        title: const Text(
                          'Explicitly request staff confirmation',
                          style: TextStyle(fontSize: 13.5),
                        ),
                        subtitle: const Text(
                          'Off by default for ordinary notices.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: urgent,
                        onChanged: (v) =>
                            setDialogState(() => urgent = v ?? false),
                        title: const Text(
                          'Mark as urgent',
                          style: TextStyle(fontSize: 13.5),
                        ),
                      ),
                      if (urgent) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: urgentReasonCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Visible urgency reason (required)',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: p.primaryButtonBg,
                    foregroundColor: p.primaryButtonFg,
                  ),
                  onPressed: () {
                    final title = titleCtrl.text.trim();
                    final body = bodyCtrl.text.trim();
                    if (title.isEmpty || body.isEmpty) return;
                    if (urgent && urgentReasonCtrl.text.trim().isEmpty) return;
                    final clientId =
                        'ntc-${DateTime.now().millisecondsSinceEpoch}';
                    Navigator.of(dialogContext).pop(
                      NoticePublishDraft(
                        clientNoticeId: clientId,
                        audienceId: audienceId,
                        title: title,
                        body: body,
                        requiresAck: requiresAck,
                        urgent: urgent,
                        urgencyReason: urgentReasonCtrl.text.trim(),
                      ),
                    );
                  },
                  child: const Text('Review before publishing'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmedDraft == null || !context.mounted) return;

    // Final publication review showing actual notice title & copy
    final proceed = await showDialog<bool>(
      context: context,
      builder: (reviewContext) {
        final p = CommPalette.of(reviewContext);
        return AlertDialog(
          backgroundColor: p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: p.line),
          ),
          title: Text(
            'Final publication review',
            style: TextStyle(fontWeight: FontWeight.w800, color: p.text),
          ),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    confirmedDraft.title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    confirmedDraft.body,
                    style: TextStyle(color: p.textSecondary, height: 1.5),
                  ),
                  Divider(height: 24, color: p.line),
                  Text(
                    'Audience: ${SchoolNotice.audienceLabelFor(confirmedDraft.audienceId)}',
                    style: TextStyle(fontWeight: FontWeight.w700, color: p.text),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    confirmedDraft.requiresAck
                        ? 'Confirmation: Explicitly requested (Confirm I\'ve read this)'
                        : 'Confirmation: Not required (ordinary notice)',
                    style: TextStyle(color: p.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(reviewContext).pop(false),
              child: const Text('Back'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: p.primaryButtonBg,
                foregroundColor: p.primaryButtonFg,
              ),
              onPressed: () => Navigator.of(reviewContext).pop(true),
              child: const Text('Publish notice'),
            ),
          ],
        );
      },
    );

    if (proceed == true && context.mounted) {
      await service.publishNotice(confirmedDraft);
    }
  }

  Future<void> _showCorrectionDialog(
    BuildContext context,
    SchoolNotice notice,
  ) async {
    final titleCtrl = TextEditingController(text: notice.title);
    final bodyCtrl = TextEditingController(text: notice.body);
    final diffCtrl = TextEditingController();
    var requestFreshAck = true;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final p = CommPalette.of(dialogContext);
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            backgroundColor: p.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: p.line),
            ),
            title: Text(
              'Issue v${notice.version + 1} correction',
              style: TextStyle(fontWeight: FontWeight.w800, color: p.text),
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: titleCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Updated title'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: diffCtrl,
                      decoration: const InputDecoration(
                        labelText: 'What changed? (shown to staff)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: bodyCtrl,
                      minLines: 3,
                      maxLines: 6,
                      decoration:
                          const InputDecoration(labelText: 'Updated copy'),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: requestFreshAck,
                      onChanged: (v) =>
                          setDialogState(() => requestFreshAck = v ?? true),
                      title: Text(
                        'Request fresh confirmation for v${notice.version + 1}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: p.primaryButtonBg,
                  foregroundColor: p.primaryButtonFg,
                ),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text('Publish v${notice.version + 1}'),
              ),
            ],
          ),
        );
      },
    );

    if (result == true && context.mounted) {
      await context.read<SchoolNoticeService>().issueCorrection(
            existing: notice,
            updatedTitle: titleCtrl.text,
            updatedBody: bodyCtrl.text,
            changeSummary: diffCtrl.text.trim().isEmpty
                ? 'Updated operational details.'
                : diffCtrl.text.trim(),
            requestFreshAck: requestFreshAck,
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    final service = context.watch<SchoolNoticeService>();
    final spaceService = Provider.of<StaffSpaceService?>(context);

    if (service.isLoading && service.notices.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!service.isProvisioned) {
      return CommRestrictedStateCard(
        icon: Icons.lock_outline_rounded,
        title: 'Access unavailable',
        subtitle: service.error ??
            'School Notices require staff provisioning (/communicationAccess) for this account. Your private Classes, Planner, Classroom, and Gradebook tools work normally.',
        action: OutlinedButton.icon(
          onPressed: () => service.load(),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Retry'),
        ),
      );
    }

    final q = _searchQuery.trim().toLowerCase();
    final filtered = service.notices.where((n) {
      if (_filter == 'attention' &&
          !(service.isUnread(n) || service.needsConfirmation(n))) {
        return false;
      }
      if (_filter == 'urgent' && !n.urgent) {
        return false;
      }
      if (q.isNotEmpty &&
          !n.title.toLowerCase().contains(q) &&
          !n.body.toLowerCase().contains(q) &&
          !n.publishedByName.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList(growable: false);

    final selected = service.selectedNotice;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 780;
        final listPane = _buildListPane(
          context,
          p,
          service,
          filtered,
          selected,
          wide: wide,
        );
        final detailPane = selected == null
            ? CommExpandedPanel(
                child: Center(
                  child: Text(
                    'Select a school notice to read.',
                    style: TextStyle(color: p.textMuted),
                  ),
                ),
              )
            : _buildNoticeDetail(
                context,
                p,
                service,
                spaceService,
                selected,
                showBack: !wide,
                showExpandList: wide && _hideList,
              );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_hideList) ...[
                SizedBox(
                  width: constraints.maxWidth >= 1180 ? 344 : 308,
                  child: listPane,
                ),
                const SizedBox(width: 14),
              ],
              Expanded(child: detailPane),
            ],
          );
        }

        return _mobileShowDetail ? detailPane : listPane;
      },
    );
  }

  Widget _buildListPane(
    BuildContext context,
    CommPalette p,
    SchoolNoticeService service,
    List<SchoolNotice> filtered,
    SchoolNotice? selected, {
    required bool wide,
  }) {
    final urgentCount = service.notices.where((n) => n.urgent).length;

    return CommExpandedPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Notices',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                ),
                if (service.isPublisher)
                  FilledButton.icon(
                    onPressed: service.isPublishing
                        ? null
                        : () => _showPublishDialog(context),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(44, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: p.primaryButtonBg,
                      foregroundColor: p.primaryButtonFg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.campaign_outlined, size: 16),
                    label: const Text(
                      'Publish notice',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                if (wide) ...[
                  const SizedBox(width: 6),
                  OutlinedButton(
                    onPressed: () => setState(() => _hideList = true),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      side: BorderSide(color: p.lineStrong),
                      foregroundColor: p.text,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Hide list',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: CommSearchField(
              controller: _searchCtrl,
              label: 'Search authorized notice titles',
              hintText: 'Filter notice titles...',
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                CommFilterPill(
                  label: 'All (${service.notices.length})',
                  selected: _filter == 'all',
                  onTap: () => setState(() => _filter = 'all'),
                ),
                CommFilterPill(
                  label: 'Needs attention (${service.totalAttentionCount})',
                  selected: _filter == 'attention',
                  onTap: () => setState(() => _filter = 'attention'),
                ),
                CommFilterPill(
                  label: urgentCount > 0 ? 'Urgent ($urgentCount)' : 'Urgent',
                  selected: _filter == 'urgent',
                  onTap: () => setState(() => _filter = 'urgent'),
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _filter == 'attention'
                            ? 'Nothing needs your attention.'
                            : 'No school notices match this filter.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13.5, color: p.textMuted),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 9),
                    itemBuilder: (context, index) {
                      final n = filtered[index];
                      final isSel = selected?.noticeId == n.noticeId;
                      final unread = service.isUnread(n);
                      final needsAck = service.needsConfirmation(n);
                      final confirmed = service.isConfirmedForCurrentVersion(n);
                      return CommSelectableCard(
                        selected: isSel,
                        leftAccentColor: n.urgent ? p.danger : p.teal,
                        onTap: () =>
                            _selectNotice(n.noticeId, openOnMobile: !wide),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              n.title,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: p.text,
                                height: 1.3,
                              ),
                            ),
                            const SizedBox(height: 7),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                if (n.urgent)
                                  CommPill(
                                    label: 'Urgent',
                                    icon: Icons.warning_amber_rounded,
                                    background: p.dangerBg,
                                    foreground: p.dangerText,
                                    fontSize: 11,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                  ),
                                if (unread)
                                  CommPill(
                                    label: 'Unread',
                                    background: p.tealSoft,
                                    foreground: p.tealOnSoft,
                                    fontSize: 11,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                  ),
                                if (!n.requiresAck)
                                  CommPill(
                                    label: 'Info only',
                                    background: p.surfaceMuted,
                                    foreground: p.textSecondary,
                                    borderColor: p.line,
                                    fontSize: 11,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                  ),
                                if (needsAck)
                                  CommPill(
                                    label: n.version > 1
                                        ? 'Re-confirm v${n.version}'
                                        : 'Needs confirmation',
                                    background: p.warnBg,
                                    foreground: p.warnText,
                                    fontSize: 11,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                  ),
                                if (confirmed)
                                  CommPill(
                                    label: 'Confirmed v${n.version}',
                                    icon: Icons.check_rounded,
                                    background: p.successBg,
                                    foreground: p.successText,
                                    fontSize: 11,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                  ),
                                if (n.version > 1)
                                  CommPill(
                                    label: 'v${n.version}',
                                    background: p.indigoBg,
                                    foreground: p.indigoText,
                                    fontSize: 11,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 7),
                            Text(
                              '${n.publishedByName} · ${n.audienceLabel} · ${formatCommTimestamp(n.updatedAt)}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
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

  Widget _buildNoticeDetail(
    BuildContext context,
    CommPalette p,
    SchoolNoticeService service,
    StaffSpaceService? spaceService,
    SchoolNotice notice, {
    required bool showBack,
    required bool showExpandList,
  }) {
    final unread = service.isUnread(notice);
    final confirmed = service.isConfirmedForCurrentVersion(notice);
    final receipt = service.receiptFor(notice.noticeId);
    final tally = service.tallyFor(notice.noticeId);
    final canManage =
        service.accessGrant?.canPublishTo(notice.audienceId) ?? false;
    final signedInName = service.accessGrant?.displayName ?? 'Staff';
    final attachedDocs = spaceService?.documentsForNotice(notice.noticeId) ??
        const <CanonicalStaffDocument>[];

    return CommExpandedPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top signed-in strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.line)),
            ),
            child: Row(
              children: [
                if (showBack) ...[
                  TextButton.icon(
                    onPressed: () => setState(() => _mobileShowDetail = false),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: const Size(44, 36),
                      foregroundColor: p.text,
                    ),
                    icon: const Icon(Icons.arrow_back_rounded, size: 16),
                    label: const Text('Back to notices'),
                  ),
                  const SizedBox(width: 8),
                ] else if (showExpandList) ...[
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _hideList = false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      side: BorderSide(color: p.lineStrong),
                      foregroundColor: p.text,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: const Icon(Icons.menu_open_rounded, size: 15),
                    label:
                        const Text('Show list', style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: RichText(
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      style: TextStyle(fontSize: 12.5, color: p.textMuted),
                      children: [
                        const TextSpan(text: 'Signed in: '),
                        TextSpan(
                          text: signedInName,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: p.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            CommPill(
                              label: '${notice.noticeId.toUpperCase()} · v${notice.version}',
                              background: p.surfaceMuted,
                              foreground: p.textSecondary,
                              borderColor: p.line,
                            ),
                            CommPill(
                              label: unread ? 'Unread' : 'Read',
                              icon: unread ? null : Icons.check_rounded,
                              background: unread ? p.tealSoft : p.surfaceMuted,
                              foreground:
                                  unread ? p.tealOnSoft : p.textSecondary,
                              borderColor: unread ? null : p.line,
                            ),
                            if (notice.urgent)
                              CommPill(
                                label: 'Urgent',
                                icon: Icons.warning_amber_rounded,
                                background: p.dangerBg,
                                foreground: p.dangerText,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      CommPill(
                        label: notice.audienceLabel,
                        icon: Icons.visibility_outlined,
                        background: p.tealSoft,
                        foreground: p.tealOnSoft,
                        borderColor: p.teal.withValues(alpha: 0.25),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    notice.title,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                      letterSpacing: -0.35,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Issued by ${notice.publishedByName} · ${formatCommTimestamp(notice.publishedAt)}',
                    style: TextStyle(fontSize: 12.5, color: p.textMuted),
                  ),
                  if (notice.urgent && notice.urgencyReason.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: p.dangerBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: p.danger.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        'Urgent: ${notice.urgencyReason}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: p.dangerText,
                        ),
                      ),
                    ),
                  ],
                  if (notice.version > 1 &&
                      (notice.changeSummary ?? '').isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: p.warnBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: p.warn.withValues(alpha: 0.38),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Updated to v${notice.version} — What changed',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: p.warnText,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            notice.changeSummary!,
                            style: TextStyle(color: p.warnText, height: 1.45),
                          ),
                          if (receipt != null &&
                              receipt.priorAckVersions.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Text(
                                'Prior confirmation recorded for v${receipt.priorAckVersions.last}.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.warnText,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SelectableText(
                    notice.body,
                    style: TextStyle(
                      fontSize: 15,
                      color: p.text,
                      height: 1.62,
                    ),
                  ),
                  if (attachedDocs.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    for (final doc in attachedDocs) ...[
                      CanonicalPdfAttachmentCard(
                        doc: doc,
                        onOpen: () =>
                            showCanonicalDocumentReaderModal(context, doc),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                  // Version & provenance log (matching A3 screenshot)
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: p.surfaceMuted,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Version & provenance log',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: p.text,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            Text(
                              'v${notice.version} · Published to ${notice.audienceLabel} (${notice.requiresAck ? 'confirmation requested' : 'informational, no ack required'}).',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: p.textSecondary,
                              ),
                            ),
                            Text(
                              '${notice.publishedByName} · ${formatCommTimestamp(notice.updatedAt)}',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (canManage && notice.requiresAck && tally != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: p.indigoBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: p.indigo.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Text(
                        'Publisher tally (v${tally.version}): ${tally.confirmedCount} confirmed · ${tally.readCount} read',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: p.indigoText,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Footer action bar
          Container(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: p.line)),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (notice.requiresAck)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: confirmed
                          ? p.successBg
                          : p.primaryButtonBg,
                      foregroundColor: confirmed
                          ? p.successText
                          : p.primaryButtonFg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: (confirmed || service.isConfirming)
                        ? null
                        : () => service.confirmNotice(notice.noticeId),
                    icon: Icon(
                      confirmed
                          ? Icons.check_circle_rounded
                          : Icons.verified_outlined,
                      size: 18,
                    ),
                    label: Text(
                      service.isConfirming
                          ? 'Confirming...'
                          : confirmed
                              ? 'Confirmed (v${notice.version})'
                              : notice.version > 1
                                  ? 'Confirm I\'ve read v${notice.version}'
                                  : 'Confirm I\'ve read this',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  )
                else
                  Text(
                    'Ordinary notice · No confirmation required',
                    style: TextStyle(fontSize: 12.5, color: p.textMuted),
                  ),
                if (canManage)
                  OutlinedButton.icon(
                    onPressed: () => _showCorrectionDialog(context, notice),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: p.lineStrong),
                      foregroundColor: p.text,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    icon: const Icon(Icons.edit_note_rounded, size: 18),
                    label: Text('Issue v${notice.version + 1} correction'),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey('notice-add-planner-btn'),
                  onPressed: () => showAddToPlannerDialog(
                    context,
                    userId: service.accessGrant?.uid,
                    suggestedTitle: notice.title,
                    sourceLabel:
                        'Notice · ${notice.noticeId.toUpperCase()} v${notice.version}',
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: p.lineStrong),
                    foregroundColor: p.text,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  icon: const Icon(Icons.event_note_outlined, size: 18),
                  label: const Text('Add to Planner'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
