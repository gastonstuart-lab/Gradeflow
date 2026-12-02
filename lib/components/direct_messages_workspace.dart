import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/models/direct_message_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/direct_message_service.dart';

/// Communication Centre Slice B2 — Provisioned 1:1 Colleague Messages.
///
/// Preserves the approved A3 Communication Centre direction:
/// - Scoped staff colleague directory only (never students or parents).
/// - Single audience pill beside thread title (`Private 1:1 · Staff only`).
/// - Recipient confirmation beside the Send button.
/// - Unread indicators, idempotent delivery retry, and Teach Mode redaction.
class DirectMessagesWorkspace extends StatefulWidget {
  const DirectMessagesWorkspace({
    super.key,
    this.initialThreadId,
  });

  final String? initialThreadId;

  @override
  State<DirectMessagesWorkspace> createState() =>
      _DirectMessagesWorkspaceState();
}

class _DirectMessagesWorkspaceState extends State<DirectMessagesWorkspace> {
  final TextEditingController _composerController = TextEditingController();
  bool _appliedInitialThread = false;
  bool _mobileShowingThread = false;

  @override
  void dispose() {
    _composerController.dispose();
    super.dispose();
  }

  Future<void> _openColleaguePicker(
    BuildContext context,
    DirectMessageService service,
  ) async {
    final colleagues = service.availableColleagues;
    final picked = await showDialog<StaffDirectoryMember>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('New 1:1 colleague message'),
          content: SizedBox(
            width: 380,
            child: colleagues.isEmpty
                ? const Text(
                    'No other active staff members are provisioned in your school directory.',
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: colleagues.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final colleague = colleagues[index];
                      return ListTile(
                        leading: CircleAvatar(
                          child: Text(
                            colleague.displayName.isNotEmpty
                                ? colleague.displayName[0].toUpperCase()
                                : '?',
                          ),
                        ),
                        title: Text(colleague.displayName),
                        subtitle: Text(
                          colleague.department.isNotEmpty
                              ? '${colleague.roleLabel} · ${colleague.department}'
                              : colleague.roleLabel,
                        ),
                        onTap: () => Navigator.of(dialogContext).pop(colleague),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );

    if (picked != null && mounted) {
      await service.openOrCreateDirectThread(picked);
      if (mounted) {
        setState(() => _mobileShowingThread = true);
      }
    }
  }

  Future<void> _send(DirectMessageService service) async {
    final text = _composerController.text.trim();
    if (text.isEmpty) return;
    _composerController.clear();
    await service.sendMessage(text);
  }

  @override
  Widget build(BuildContext context) {
    final osCtrl = Provider.of<GradeFlowOSController?>(context);
    final teachMode = osCtrl?.activeSurface == OSSurface.teach;
    if (teachMode) {
      return const Center(
        key: ValueKey('dm-teach-mode-redacted'),
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.visibility_off_outlined, size: 40),
              SizedBox(height: 12),
              Text(
                'Private staff messages are hidden in Teach Mode.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    final service = context.watch<DirectMessageService>();
    if (!_appliedInitialThread &&
        widget.initialThreadId != null &&
        service.hasAccess) {
      _appliedInitialThread = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          service.selectThread(widget.initialThreadId!);
        }
      });
    }

    if (service.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!service.hasAccess) {
      return const Center(
        key: ValueKey('dm-access-unavailable'),
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline_rounded, size: 40),
              SizedBox(height: 12),
              Text(
                'Access unavailable',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 6),
              Text(
                'Your account is not provisioned for school staff messaging.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 720;
        if (compact) {
          if (_mobileShowingThread && service.selectedThread != null) {
            return _buildThreadDetail(
              context,
              service,
              showBack: true,
            );
          }
          return _buildThreadList(context, service, compact: true);
        }

        return Row(
          children: [
            SizedBox(
              width: 300,
              child: _buildThreadList(context, service, compact: false),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: _buildThreadDetail(context, service, showBack: false),
            ),
          ],
        );
      },
    );
  }

  Widget _buildThreadList(
    BuildContext context,
    DirectMessageService service, {
    required bool compact,
  }) {
    final myUid = service.grant!.uid;
    final threads = service.threads;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Direct messages',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey('dm-new-message-btn'),
                onPressed: () => _openColleaguePicker(context, service),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('New 1:1'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: threads.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'No 1:1 conversations yet. Select "New 1:1" to message a provisioned colleague.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: threads.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final thread = threads[index];
                    final selected = thread.threadId == service.selectedThreadId;
                    final unread = service.isThreadUnread(thread.threadId);
                    final otherName = thread.otherParticipantName(myUid);
                    return ListTile(
                      selected: selected,
                      leading: CircleAvatar(
                        child: Text(
                          otherName.isNotEmpty ? otherName[0].toUpperCase() : '?',
                        ),
                      ),
                      title: Text(
                        otherName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight:
                              unread ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      subtitle: Text(
                        thread.lastMessagePreview.isEmpty
                            ? 'No messages yet'
                            : thread.lastMessagePreview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: unread
                          ? Container(
                              key: ValueKey('dm-unread-dot-${thread.threadId}'),
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.primary,
                                shape: BoxShape.circle,
                              ),
                            )
                          : null,
                      onTap: () {
                        service.selectThread(thread.threadId);
                        if (compact) {
                          setState(() => _mobileShowingThread = true);
                        }
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildThreadDetail(
    BuildContext context,
    DirectMessageService service, {
    required bool showBack,
  }) {
    final thread = service.selectedThread;
    if (thread == null) {
      return const Center(
        child: Text('Select a colleague conversation or start a new 1:1 message.'),
      );
    }

    final myUid = service.grant!.uid;
    final recipientName = thread.otherParticipantName(myUid);
    final messages = service.selectedMessages;
    final pending = service.pendingOutbox
        .where((p) => p.threadId == thread.threadId)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Compact header with single audience badge beside title (approved A3 guardrail)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              if (showBack)
                IconButton(
                  tooltip: 'Back to threads',
                  onPressed: () => setState(() => _mobileShowingThread = false),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      recipientName,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Chip(
                      key: ValueKey('dm-audience-badge'),
                      label: Text('Private 1:1 · Staff only'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final msg in messages)
                Align(
                  alignment: msg.senderUid == myUid
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    constraints: const BoxConstraints(maxWidth: 460),
                    decoration: BoxDecoration(
                      color: msg.senderUid == myUid
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          msg.senderName,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(msg.body),
                      ],
                    ),
                  ),
                ),
              for (final p in pending)
                Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    constraints: const BoxConstraints(maxWidth: 460),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .errorContainer
                          .withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: Text(p.body)),
                        const SizedBox(width: 8),
                        if (p.status == DirectMessageDeliveryStatus.failed)
                          TextButton(
                            onPressed: () =>
                                service.retryPendingMessage(p.clientMessageId),
                            child: const Text('Retry'),
                          )
                        else
                          const Text('Sending…'),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('dm-composer-input'),
                  controller: _composerController,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(service),
                  decoration: InputDecoration(
                    hintText: 'Message $recipientName (staff only)…',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const ValueKey('dm-send-btn'),
                onPressed: () => _send(service),
                icon: const Icon(Icons.send_rounded, size: 16),
                label: Text('Send to $recipientName'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
