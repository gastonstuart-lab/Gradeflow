import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/services/school_notice_service.dart';

/// Slice B1 School Notices workspace:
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
  String _filter = 'all'; // 'all' | 'attention'
  bool _mobileShowDetail = false;
  bool _didInitLoad = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initLoad());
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
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Publish school notice'),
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
      builder: (reviewContext) => AlertDialog(
        title: const Text('Final publication review'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  confirmedDraft.title,
                  style: Theme.of(reviewContext)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(confirmedDraft.body),
                const Divider(height: 24),
                Text(
                  'Audience: ${SchoolNotice.audienceLabelFor(confirmedDraft.audienceId)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  confirmedDraft.requiresAck
                      ? 'Confirmation: Explicitly requested (Confirm I\'ve read this)'
                      : 'Confirmation: Not required (ordinary notice)',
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
            onPressed: () => Navigator.of(reviewContext).pop(true),
            child: const Text('Publish notice'),
          ),
        ],
      ),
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
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Issue v${notice.version + 1} correction'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: 'Updated title'),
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
                    decoration: const InputDecoration(labelText: 'Updated copy'),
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
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text('Publish v${notice.version + 1}'),
            ),
          ],
        ),
      ),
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
    final service = context.watch<SchoolNoticeService>();
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 840;

    if (service.isLoading && service.notices.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!service.isProvisioned) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline_rounded, size: 40),
                  const SizedBox(height: 12),
                  Text(
                    'Access unavailable',
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    service.error ??
                        'School Notices access has not been provisioned for this account.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () => service.load(),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final filtered = service.notices.where((n) {
      if (_filter == 'attention') {
        return service.isUnread(n) || service.needsConfirmation(n);
      }
      return true;
    }).toList(growable: false);

    final selected = service.selectedNotice;

    final listPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              ChoiceChip(
                label: Text('All (${service.notices.length})'),
                selected: _filter == 'all',
                onSelected: (_) => setState(() => _filter = 'all'),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text('Needs attention (${service.totalAttentionCount})'),
                selected: _filter == 'attention',
                onSelected: (_) => setState(() => _filter = 'attention'),
              ),
              const Spacer(),
              if (service.isPublisher)
                FilledButton.icon(
                  onPressed: service.isPublishing
                      ? null
                      : () => _showPublishDialog(context),
                  icon: const Icon(Icons.campaign_outlined, size: 18),
                  label: const Text('Publish notice'),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _filter == 'attention'
                          ? 'Nothing needs your attention.'
                          : 'No school notices yet.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(10),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final n = filtered[index];
                    final isSel = selected?.noticeId == n.noticeId;
                    final unread = service.isUnread(n);
                    final needsAck = service.needsConfirmation(n);
                    final confirmed = service.isConfirmedForCurrentVersion(n);
                    return Material(
                      color: isSel
                          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
                          : theme.colorScheme.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isSel
                              ? theme.colorScheme.primary
                              : theme.dividerColor,
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () =>
                            _selectNotice(n.noticeId, openOnMobile: !wide),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                n.title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if (n.urgent)
                                    const _StatusBadge(
                                      label: 'Urgent',
                                      color: Colors.red,
                                    ),
                                  if (n.version > 1)
                                    _StatusBadge(
                                      label: 'v${n.version}',
                                      color: Colors.indigo,
                                    ),
                                  if (unread)
                                    const _StatusBadge(
                                      label: 'Unread',
                                      color: Colors.teal,
                                    ),
                                  if (needsAck)
                                    _StatusBadge(
                                      label: n.version > 1
                                          ? 'Re-confirm v${n.version}'
                                          : 'Needs confirmation',
                                      color: Colors.orange,
                                    ),
                                  if (confirmed)
                                    _StatusBadge(
                                      label: 'Confirmed v${n.version}',
                                      color: Colors.green,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${n.publishedByName} · ${n.audienceLabel}',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );

    final detailPane = selected == null
        ? const Center(child: Text('Select a school notice to read.'))
        : _buildNoticeDetail(context, service, selected, showBack: !wide);

    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 340, child: listPane),
          const VerticalDivider(width: 1),
          Expanded(child: detailPane),
        ],
      );
    }

    return _mobileShowDetail ? detailPane : listPane;
  }

  Widget _buildNoticeDetail(
    BuildContext context,
    SchoolNoticeService service,
    SchoolNotice notice, {
    required bool showBack,
  }) {
    final theme = Theme.of(context);
    final unread = service.isUnread(notice);
    final confirmed = service.isConfirmedForCurrentVersion(notice);
    final receipt = service.receiptFor(notice.noticeId);
    final tally = service.tallyFor(notice.noticeId);
    final canManage =
        service.accessGrant?.canPublishTo(notice.audienceId) ?? false;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showBack) ...[
            TextButton.icon(
              onPressed: () => setState(() => _mobileShowDetail = false),
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: const Text('Back to notices'),
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _StatusBadge(
                label: unread ? 'Unread' : 'Read',
                color: unread ? Colors.teal : Colors.blueGrey,
              ),
              _StatusBadge(label: 'v${notice.version}', color: Colors.indigo),
              _StatusBadge(label: notice.audienceLabel, color: Colors.teal),
              if (notice.urgent)
                const _StatusBadge(label: 'Urgent', color: Colors.red),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            notice.title,
            style: theme.textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Issued by ${notice.publishedByName}',
            style: theme.textTheme.bodySmall,
          ),
          if (notice.urgent && notice.urgencyReason.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
              ),
              child: Text('Urgent: ${notice.urgencyReason}'),
            ),
          ],
          if (notice.version > 1 &&
              (notice.changeSummary ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.orange.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Updated to v${notice.version} — What changed',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(notice.changeSummary!),
                  if (receipt != null && receipt.priorAckVersions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Prior confirmation recorded for v${receipt.priorAckVersions.last}.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SelectableText(
            notice.body,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.55),
          ),
          if (canManage && notice.requiresAck && tally != null) ...[
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Publisher tally (v${tally.version}): ${tally.confirmedCount} confirmed · ${tally.readCount} read',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (notice.requiresAck)
                FilledButton.icon(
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
                  ),
                )
              else
                Text(
                  'Ordinary notice · No confirmation required',
                  style: theme.textTheme.bodySmall,
                ),
              if (canManage)
                OutlinedButton.icon(
                  onPressed: () => _showCorrectionDialog(context, notice),
                  icon: const Icon(Icons.edit_note_rounded, size: 18),
                  label: Text('Issue v${notice.version + 1} correction'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
