import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/models/direct_message_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/direct_message_service.dart';

/// Communication Centre Slice B2 — Provisioned 1:1 Colleague Messages.
///
/// Upgraded to approved A3 InstructOS design primitives while preserving
/// every Slice B2 security guardrail, ValueKey, and responsive contract.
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
        final p = CommPalette.of(dialogContext);
        return Dialog(
          backgroundColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, maxHeight: 500),
            child: CommSurfacePanel(
              radius: 18,
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'New 1:1 colleague message',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (colleagues.isEmpty)
                    Text(
                      'No other active staff members are provisioned in your school directory.',
                      style: TextStyle(color: p.textSecondary),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: colleagues.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final colleague = colleagues[index];
                          return CommSelectableCard(
                            selected: false,
                            leftAccentColor: p.teal,
                            onTap: () =>
                                Navigator.of(dialogContext).pop(colleague),
                            child: Row(
                              children: [
                                CommInitialsAvatar(name: colleague.displayName),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        colleague.displayName,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: p.text,
                                        ),
                                      ),
                                      Text(
                                        colleague.department.isNotEmpty
                                            ? '${colleague.roleLabel} · ${colleague.department}'
                                            : colleague.roleLabel,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                ],
              ),
            ),
          ),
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
    final p = CommPalette.of(context);
    final osCtrl = Provider.of<GradeFlowOSController?>(context);
    final teachMode = osCtrl?.activeSurface == OSSurface.teach;
    if (teachMode) {
      return const CommRestrictedStateCard(
        key: ValueKey('dm-teach-mode-redacted'),
        icon: Icons.visibility_off_outlined,
        title: 'Private staff messages are hidden in Teach Mode.',
        subtitle:
            'Exit Teach Mode on your private device to view 1:1 colleague conversations.',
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
      return const CommRestrictedStateCard(
        key: ValueKey('dm-access-unavailable'),
        icon: Icons.lock_outline_rounded,
        title: 'Access unavailable',
        subtitle:
            'School staff messaging requires staff provisioning (/communicationAccess) for this account. Your private Classes, Planner, Classroom, and Gradebook tools work normally.',
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 720;
        if (compact) {
          if (_mobileShowingThread && service.selectedThread != null) {
            return _buildThreadDetail(context, p, service, showBack: true);
          }
          return _buildThreadList(context, p, service, compact: true);
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 312,
              child: _buildThreadList(context, p, service, compact: false),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildThreadDetail(context, p, service, showBack: false),
            ),
          ],
        );
      },
    );
  }

  Widget _buildThreadList(
    BuildContext context,
    CommPalette p,
    DirectMessageService service, {
    required bool compact,
  }) {
    final myUid = service.grant!.uid;
    final threads = service.threads;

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
                    'Direct messages',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                ),
                FilledButton.icon(
                  key: const ValueKey('dm-new-message-btn'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(44, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    backgroundColor: p.primaryButtonBg,
                    foregroundColor: p.primaryButtonFg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => _openColleaguePicker(context, service),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('New 1:1'),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.line),
          Expanded(
            child: threads.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'No 1:1 conversations yet. Select "New 1:1" to message a provisioned colleague.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: p.textMuted),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: threads.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final thread = threads[index];
                      final selected =
                          thread.threadId == service.selectedThreadId;
                      final unread = service.isThreadUnread(thread.threadId);
                      final otherName = thread.otherParticipantName(myUid);
                      return CommSelectableCard(
                        selected: selected,
                        leftAccentColor: p.teal,
                        onTap: () {
                          service.selectThread(thread.threadId);
                          if (compact) {
                            setState(() => _mobileShowingThread = true);
                          }
                        },
                        child: Row(
                          children: [
                            CommInitialsAvatar(name: otherName, size: 34),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    otherName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: unread
                                          ? FontWeight.w800
                                          : FontWeight.w700,
                                      color: p.text,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    thread.lastMessagePreview.isEmpty
                                        ? 'No messages yet'
                                        : thread.lastMessagePreview,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (unread) ...[
                              const SizedBox(width: 8),
                              Container(
                                key: ValueKey(
                                  'dm-unread-dot-${thread.threadId}',
                                ),
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: p.teal,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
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

  Widget _buildThreadDetail(
    BuildContext context,
    CommPalette p,
    DirectMessageService service, {
    required bool showBack,
  }) {
    final thread = service.selectedThread;
    if (thread == null) {
      return CommExpandedPanel(
        child: Center(
          child: Text(
            'Select a colleague conversation or start a new 1:1 message.',
            style: TextStyle(color: p.textMuted),
          ),
        ),
      );
    }

    final myUid = service.grant!.uid;
    final recipientName = thread.otherParticipantName(myUid);
    final messages = service.selectedMessages;
    final pending = service.pendingOutbox
        .where((item) => item.threadId == thread.threadId)
        .toList();

    return CommExpandedPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              children: [
                if (showBack)
                  IconButton(
                    tooltip: 'Back to threads',
                    onPressed: () =>
                        setState(() => _mobileShowingThread = false),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        recipientName,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: p.text,
                        ),
                      ),
                      CommPill(
                        key: const ValueKey('dm-audience-badge'),
                        label: 'Private 1:1 · Staff only',
                        icon: Icons.visibility_outlined,
                        background: p.indigoBg,
                        foreground: p.indigoText,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.line),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final msg in messages)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: msg.senderUid == myUid
                          ? MainAxisAlignment.end
                          : MainAxisAlignment.start,
                      children: [
                        if (msg.senderUid != myUid) ...[
                          CommInitialsAvatar(name: msg.senderName),
                          const SizedBox(width: 10),
                        ],
                        Flexible(
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 480),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: msg.senderUid == myUid
                                  ? p.tealSoft
                                  : p.surfaceMuted,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: msg.senderUid == myUid
                                    ? p.teal.withValues(alpha: 0.32)
                                    : p.line,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  msg.senderName,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: p.text,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  msg.body,
                                  style:
                                      TextStyle(fontSize: 13.5, color: p.text),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                for (final pItem in pending)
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
                        color: p.dangerBg,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              pItem.body,
                              style: TextStyle(color: p.dangerText),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (pItem.status ==
                              DirectMessageDeliveryStatus.failed)
                            TextButton(
                              onPressed: () => service.retryPendingMessage(
                                pItem.clientMessageId,
                              ),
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
          Divider(height: 1, color: p.line),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(
                        LogicalKeyboardKey.enter,
                        control: true,
                      ): () => _send(service),
                    },
                    child: TextField(
                      key: const ValueKey('dm-composer-input'),
                      controller: _composerController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(service),
                      decoration: InputDecoration(
                        hintText: 'Message $recipientName (staff only)…',
                        filled: true,
                        fillColor: p.surfaceMuted,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                        isDense: true,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: const ValueKey('dm-send-btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.primaryButtonBg,
                    foregroundColor: p.primaryButtonFg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: () => _send(service),
                  icon: const Icon(Icons.send_rounded, size: 16),
                  label: Text('Send to $recipientName'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
