import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/communication/canonical_pdf_modal.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/models/direct_message_models.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/direct_message_service.dart';
import 'package:gradeflow/services/planner_quick_add_service.dart';
import 'package:gradeflow/services/staff_space_service.dart';

enum _SelectionKind { directThread, staffSpace }

/// Unified A3 Messages workspace combining:
/// 1. `1:1 COLLEAGUES & CONFIDENTIAL ADMIN` ([DirectMessageService])
/// 2. `DEPARTMENT SPACES` ([StaffSpaceService])
/// 3. `CLASS STAFF SPACES` ([StaffSpaceService])
///
/// Matches the approved A3 prototype's single calm 2-pane inbox without splitting
/// everyday staff conversations across separate tabs.
class UnifiedMessagesWorkspace extends StatefulWidget {
  const UnifiedMessagesWorkspace({
    super.key,
    this.initialThreadId,
    this.initialSpaceId,
    this.initialClassId,
  });

  final String? initialThreadId;
  final String? initialSpaceId;
  final String? initialClassId;

  @override
  State<UnifiedMessagesWorkspace> createState() =>
      _UnifiedMessagesWorkspaceState();
}

class _UnifiedMessagesWorkspaceState extends State<UnifiedMessagesWorkspace> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _composerCtrl = TextEditingController();
  final Map<String, String> _drafts = <String, String>{};

  _SelectionKind _selectionKind = _SelectionKind.directThread;
  String _searchQuery = '';
  bool _hideList = false;
  bool _mobileShowingDetail = false;
  bool _showSpaceResources = false;
  bool _appliedInitial = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _composerCtrl.dispose();
    super.dispose();
  }

  String _activeDraftKey(
    DirectMessageService? dm,
    StaffSpaceService? spaces,
  ) {
    if (_selectionKind == _SelectionKind.staffSpace) {
      return 'space:${spaces?.selectedSpaceId ?? ''}';
    }
    return 'dm:${dm?.selectedThreadId ?? ''}';
  }

  void _saveDraft(String key) {
    _drafts[key] = _composerCtrl.text;
  }

  void _restoreDraft(String key) {
    final text = _drafts[key] ?? '';
    _composerCtrl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  bool _isConfidentialAdminThread(
    DirectMessageThread thread,
    String myUid,
  ) {
    final role = thread.otherParticipantRole(myUid).toLowerCase();
    final name = thread.otherParticipantName(myUid).toLowerCase();
    return role.contains('admin') ||
        role.contains('principal') ||
        name.contains('principal');
  }

  Future<void> _openColleaguePicker(
    BuildContext context,
    DirectMessageService dmService,
  ) async {
    final colleagues = dmService.availableColleagues;
    final picked = await showDialog<StaffDirectoryMember>(
      context: context,
      builder: (dialogContext) {
        final p = CommPalette.of(dialogContext);
        return Dialog(
          backgroundColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440, maxHeight: 520),
            child: CommSurfacePanel(
              radius: 18,
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'New 1:1 colleague message',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: p.text,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        icon: Icon(Icons.close_rounded, color: p.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Scoped strictly to provisioned staff in your school directory (never students or parents).',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: p.textMuted,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (colleagues.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'No other active staff members are provisioned in your school directory.',
                        style: TextStyle(color: p.textSecondary),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: colleagues.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final c = colleagues[index];
                          return CommSelectableCard(
                            selected: false,
                            leftAccentColor: p.teal,
                            onTap: () => Navigator.of(dialogContext).pop(c),
                            child: Row(
                              children: [
                                CommInitialsAvatar(name: c.displayName),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        c.displayName,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: p.text,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        c.department.isNotEmpty
                                            ? '${c.roleLabel} · ${c.department}'
                                            : c.roleLabel,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: p.textMuted,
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
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: p.lineStrong),
                        foregroundColor: p.text,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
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
      final dm = context.read<DirectMessageService>();
      final spaces = Provider.of<StaffSpaceService?>(context, listen: false);
      _saveDraft(_activeDraftKey(dm, spaces));
      final thread = await dm.openOrCreateDirectThread(picked);
      if (mounted && thread != null) {
        setState(() {
          _selectionKind = _SelectionKind.directThread;
          _mobileShowingDetail = true;
          _showSpaceResources = false;
        });
        _restoreDraft('dm:${thread.threadId}');
      }
    }
  }

  Future<void> _showThreadDetailsModal(
    BuildContext context, {
    required String title,
    required String audience,
    required String idLabel,
    required String extra,
  }) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final p = CommPalette.of(dialogContext);
        return Dialog(
          backgroundColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: CommSurfacePanel(
              radius: 18,
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Conversation details',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('Name: $title',
                      style: TextStyle(color: p.textSecondary)),
                  const SizedBox(height: 6),
                  Text('Audience: $audience',
                      style: TextStyle(color: p.textSecondary)),
                  const SizedBox(height: 6),
                  Text('Record ID: $idLabel',
                      style: TextStyle(color: p.textSecondary)),
                  if (extra.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(extra, style: TextStyle(color: p.textSecondary)),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.tealSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Provisioned school staff only. Students and parents never have access. Private gradebooks stay isolated.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.tealOnSoft,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: p.lineStrong),
                        foregroundColor: p.text,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text('Close'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _sendActive(
    DirectMessageService? dm,
    StaffSpaceService? spaces,
  ) async {
    final text = _composerCtrl.text.trim();
    if (text.isEmpty) return;
    final key = _activeDraftKey(dm, spaces);
    _composerCtrl.clear();
    _drafts.remove(key);
    if (_selectionKind == _SelectionKind.staffSpace && spaces != null) {
      await spaces.sendMessage(text);
    } else if (dm != null) {
      await dm.sendMessage(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    final osCtrl = Provider.of<GradeFlowOSController?>(context);
    if (osCtrl?.activeSurface == OSSurface.teach) {
      return const CommRestrictedStateCard(
        key: ValueKey('dm-teach-mode-redacted'),
        icon: Icons.visibility_off_outlined,
        title: 'Private staff messages are hidden in Teach Mode',
        subtitle:
            'Exit Teach Mode on your private device to view 1:1 messages, confidential admin notes, and staff spaces.',
      );
    }

    final dm = Provider.of<DirectMessageService?>(context);
    final spaces = Provider.of<StaffSpaceService?>(context);

    final isLoading = (dm?.isLoading ?? false) || (spaces?.isLoading ?? false);
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final hasAnyAccess =
        (dm?.hasAccess ?? false) || (spaces?.hasAccess ?? false);
    if (!hasAnyAccess) {
      return const CommRestrictedStateCard(
        key: ValueKey('dm-access-unavailable'),
        icon: Icons.lock_outline_rounded,
        title: 'Access unavailable',
        subtitle:
            'School staff messaging and department spaces require staff provisioning (/communicationAccess) for this account. Your private Classes, Planner, Classroom, and Gradebook tools work normally.',
      );
    }

    // Apply initial deep-link once
    if (!_appliedInitial) {
      _appliedInitial = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (widget.initialClassId != null &&
            spaces != null &&
            spaces.hasAccess) {
          spaces.selectSpaceForClass(widget.initialClassId!);
          setState(() {
            _selectionKind = _SelectionKind.staffSpace;
            _mobileShowingDetail = true;
          });
        } else if (widget.initialSpaceId != null &&
            spaces != null &&
            spaces.hasAccess) {
          spaces.selectSpace(widget.initialSpaceId!);
          setState(() {
            _selectionKind = _SelectionKind.staffSpace;
            _mobileShowingDetail = true;
          });
        } else if (widget.initialThreadId != null &&
            dm != null &&
            dm.hasAccess) {
          dm.selectThread(widget.initialThreadId!);
          setState(() {
            _selectionKind = _SelectionKind.directThread;
            _mobileShowingDetail = true;
          });
        } else if ((dm == null || dm.threads.isEmpty) &&
            spaces != null &&
            spaces.spaces.isNotEmpty) {
          setState(() => _selectionKind = _SelectionKind.staffSpace);
        }
      });
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        if (compact) {
          if (_mobileShowingDetail) {
            return _buildDetailPane(
              context,
              p,
              dm,
              spaces,
              compact: true,
            );
          }
          return _buildSidebarPane(context, p, dm, spaces, compact: true);
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_hideList) ...[
              SizedBox(
                width: constraints.maxWidth >= 1180 ? 336 : 300,
                child:
                    _buildSidebarPane(context, p, dm, spaces, compact: false),
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: _buildDetailPane(
                context,
                p,
                dm,
                spaces,
                compact: false,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSidebarPane(
    BuildContext context,
    CommPalette p,
    DirectMessageService? dm,
    StaffSpaceService? spaces, {
    required bool compact,
  }) {
    final myUid = dm?.grant?.uid ?? spaces?.grant?.uid ?? '';
    final q = _searchQuery.trim().toLowerCase();

    final selectedDmMessages = dm?.selectedMessages ?? const <DirectMessageItem>[];
    final selectedSpaceMessages =
        spaces?.selectedMessages ?? const <StaffSpaceMessage>[];

    final threads = (dm?.threads ?? const <DirectMessageThread>[]).where((t) {
      if (q.isEmpty) return true;
      final loadedMatch = dm?.selectedThreadId == t.threadId &&
          selectedDmMessages.any(
            (m) =>
                m.body.toLowerCase().contains(q) ||
                m.senderName.toLowerCase().contains(q),
          );
      return loadedMatch ||
          t.otherParticipantName(myUid).toLowerCase().contains(q) ||
          t.otherParticipantRole(myUid).toLowerCase().contains(q) ||
          t.lastMessagePreview.toLowerCase().contains(q);
    }).toList();

    final deptSpaces = (spaces?.spaces ?? const <StaffSpace>[])
        .where((s) => s.kind == StaffSpaceKind.department)
        .where((s) {
      if (q.isEmpty) return true;
      final loadedMatch = spaces?.selectedSpaceId == s.spaceId &&
          selectedSpaceMessages.any(
            (m) =>
                m.body.toLowerCase().contains(q) ||
                m.senderName.toLowerCase().contains(q),
          );
      return loadedMatch ||
          s.name.toLowerCase().contains(q) ||
          s.description.toLowerCase().contains(q) ||
          s.lastMessagePreview.toLowerCase().contains(q);
    }).toList();

    final classSpaces = (spaces?.spaces ?? const <StaffSpace>[])
        .where((s) => s.kind == StaffSpaceKind.classSpace)
        .where((s) {
      if (q.isEmpty) return true;
      final loadedMatch = spaces?.selectedSpaceId == s.spaceId &&
          selectedSpaceMessages.any(
            (m) =>
                m.body.toLowerCase().contains(q) ||
                m.senderName.toLowerCase().contains(q),
          );
      return loadedMatch ||
          s.name.toLowerCase().contains(q) ||
          s.description.toLowerCase().contains(q) ||
          s.lastMessagePreview.toLowerCase().contains(q);
    }).toList();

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
                    'Messages',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                ),
                if (dm != null && dm.hasAccess)
                  FilledButton.icon(
                    key: const ValueKey('dm-new-message-btn'),
                    onPressed: () => _openColleaguePicker(context, dm),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(44, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: p.primaryButtonBg,
                      foregroundColor: p.primaryButtonFg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text(
                      'New 1:1',
                      style: TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                if (!compact) ...[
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
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: CommSearchField(
              controller: _searchCtrl,
              label: 'Search scoped thread & colleague names',
              hintText: 'Filter thread names...',
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
              children: [
                if (threads.isNotEmpty) ...[
                  _sectionLabel(p, '1:1 COLLEAGUES & CONFIDENTIAL ADMIN'),
                  const SizedBox(height: 8),
                  for (final thread in threads) ...[
                    _buildThreadCard(context, p, dm!, spaces, thread, myUid,
                        compact: compact),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 6),
                ],
                if (deptSpaces.isNotEmpty) ...[
                  _sectionLabel(p, 'DEPARTMENT SPACES'),
                  const SizedBox(height: 8),
                  for (final space in deptSpaces) ...[
                    _buildSpaceCard(context, p, dm, spaces!, space,
                        compact: compact),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 6),
                ],
                if (classSpaces.isNotEmpty) ...[
                  _sectionLabel(p, 'CLASS STAFF SPACES'),
                  const SizedBox(height: 8),
                  for (final space in classSpaces) ...[
                    _buildSpaceCard(context, p, dm, spaces!, space,
                        compact: compact),
                    const SizedBox(height: 8),
                  ],
                ],
                if (threads.isEmpty &&
                    deptSpaces.isEmpty &&
                    classSpaces.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      q.isNotEmpty
                          ? 'No matching staff conversations.'
                          : 'No conversations yet. Select "New 1:1" to message a provisioned colleague.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: p.textMuted),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(CommPalette p, String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.65,
        color: p.textMuted,
      ),
    );
  }

  Widget _buildThreadCard(
    BuildContext context,
    CommPalette p,
    DirectMessageService dm,
    StaffSpaceService? spaces,
    DirectMessageThread thread,
    String myUid, {
    required bool compact,
  }) {
    final selected = _selectionKind == _SelectionKind.directThread &&
        dm.selectedThreadId == thread.threadId;
    final unread = dm.isThreadUnread(thread.threadId);
    final isConf = _isConfidentialAdminThread(thread, myUid);
    final otherName = thread.otherParticipantName(myUid);

    return Semantics(
        identifier: 'comm-thread:${thread.threadId}',
        child: CommSelectableCard(
          selected: selected,
          leftAccentColor: isConf ? p.purple : p.teal,
          onTap: () {
            _saveDraft(_activeDraftKey(dm, spaces));
            dm.selectThread(thread.threadId);
            setState(() {
              _selectionKind = _SelectionKind.directThread;
              _showSpaceResources = false;
              if (compact) _mobileShowingDetail = true;
            });
            _restoreDraft('dm:${thread.threadId}');
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isConf
                        ? Icons.lock_rounded
                        : Icons.chat_bubble_outline_rounded,
                    size: 15,
                    color: isConf ? p.purple : p.teal,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isConf ? '$otherName (Confidential)' : otherName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                      ),
                    ),
                  ),
                  if (unread) ...[
                    const SizedBox(width: 6),
                    CommPill(
                      key: ValueKey('dm-unread-dot-${thread.threadId}'),
                      label: '1 new',
                      background: p.tealSoft,
                      foreground: p.tealOnSoft,
                      fontSize: 11,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                isConf
                    ? 'Confidential 1:1 · $otherName (2)'
                    : 'Colleague 1:1 · $otherName (2)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                thread.lastMessagePreview.isEmpty
                    ? 'No messages yet'
                    : thread.lastMessagePreview,
                maxLines: isConf ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
        ));
  }

  Widget _buildSpaceCard(
    BuildContext context,
    CommPalette p,
    DirectMessageService? dm,
    StaffSpaceService spaces,
    StaffSpace space, {
    required bool compact,
  }) {
    final selected = _selectionKind == _SelectionKind.staffSpace &&
        spaces.selectedSpaceId == space.spaceId;
    final isClass = space.kind == StaffSpaceKind.classSpace;
    final docsCount = spaces.documentsForSpace(space.spaceId).length;

    return Semantics(
        identifier: 'comm-space:${space.spaceId}',
        child: CommSelectableCard(
          selected: selected,
          leftAccentColor: isClass ? p.indigo : p.teal,
          onTap: () {
            _saveDraft(_activeDraftKey(dm, spaces));
            spaces.selectSpace(space.spaceId);
            setState(() {
              _selectionKind = _SelectionKind.staffSpace;
              _showSpaceResources = false;
              if (compact) _mobileShowingDetail = true;
            });
            _restoreDraft('space:${space.spaceId}');
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isClass ? Icons.class_outlined : Icons.science_outlined,
                    size: 15,
                    color: isClass ? p.indigo : p.teal,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      space.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                      ),
                    ),
                  ),
                  if (docsCount > 0)
                    CommPill(
                      label: '$docsCount PDF',
                      background: p.surfaceMuted,
                      foreground: p.textMuted,
                      borderColor: p.line,
                      fontSize: 10.5,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                space.description.isNotEmpty
                    ? space.description
                    : space.audienceSummary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                space.lastMessagePreview.isEmpty
                    ? 'Shared staff notes & resources'
                    : space.lastMessagePreview,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
        ));
  }

  Widget _buildDetailPane(
    BuildContext context,
    CommPalette p,
    DirectMessageService? dm,
    StaffSpaceService? spaces, {
    required bool compact,
  }) {
    final signedInName =
        dm?.grant?.displayName ?? spaces?.grant?.displayName ?? 'Staff';

    if (_selectionKind == _SelectionKind.staffSpace &&
        spaces != null &&
        spaces.selectedSpace != null) {
      return _buildSpaceDetail(
        context,
        p,
        dm,
        spaces,
        spaces.selectedSpace!,
        signedInName: signedInName,
        compact: compact,
      );
    }

    if (dm != null && dm.selectedThread != null) {
      return _buildDirectThreadDetail(
        context,
        p,
        dm,
        spaces,
        dm.selectedThread!,
        signedInName: signedInName,
        compact: compact,
      );
    }

    if (spaces != null && spaces.selectedSpace != null) {
      return _buildSpaceDetail(
        context,
        p,
        dm,
        spaces,
        spaces.selectedSpace!,
        signedInName: signedInName,
        compact: compact,
      );
    }

    return CommExpandedPanel(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Select a colleague conversation or staff space.',
            style: TextStyle(fontSize: 14, color: p.textMuted),
          ),
        ),
      ),
    );
  }

  Widget _buildDirectThreadDetail(
    BuildContext context,
    CommPalette p,
    DirectMessageService dm,
    StaffSpaceService? spaces,
    DirectMessageThread thread, {
    required String signedInName,
    required bool compact,
  }) {
    final myUid = dm.grant!.uid;
    final recipientName = thread.otherParticipantName(myUid);
    final recipientRole = thread.otherParticipantRole(myUid);
    final isConf = _isConfidentialAdminThread(thread, myUid);
    final audienceText = isConf
        ? 'Confidential 1:1 · $recipientName (2)'
        : 'Colleague 1:1 · $recipientName (2)';
    final messages = dm.selectedMessages;
    final pending = dm.pendingOutbox
        .where((item) => item.threadId == thread.threadId)
        .toList();
    final threadDocs = spaces?.documentsForThread(thread.threadId) ??
        const <CanonicalStaffDocument>[];

    return CommExpandedPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSignedInHeader(
            p,
            signedInName: signedInName,
            showBack: compact,
            showExpandList: !compact && _hideList,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isConf ? '$recipientName (Confidential)' : recipientName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      CommPill(
                        key: const ValueKey('dm-audience-badge'),
                        label: audienceText,
                        icon: isConf
                            ? Icons.lock_outline_rounded
                            : Icons.visibility_outlined,
                        background: isConf ? p.purpleBg : p.indigoBg,
                        foreground: isConf ? p.purpleText : p.indigoText,
                        borderColor: (isConf ? p.purple : p.indigo)
                            .withValues(alpha: 0.25),
                      ),
                      OutlinedButton(
                        onPressed: () => _showThreadDetailsModal(
                          context,
                          title: recipientName,
                          audience: audienceText,
                          idLabel: thread.threadId,
                          extra: 'Participant role: $recipientRole',
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(44, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          side: BorderSide(color: p.lineStrong),
                          foregroundColor: p.text,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text(
                          'Details',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('dm-add-planner-btn'),
                        onPressed: () {
                          final lastBody = messages.isNotEmpty
                              ? messages.last.body
                              : thread.lastMessagePreview;
                          showAddToPlannerDialog(
                            context,
                            userId: myUid.isEmpty ? null : myUid,
                            suggestedTitle: lastBody.isNotEmpty
                                ? lastBody
                                : 'Follow up with $recipientName',
                            sourceLabel: 'DM · $recipientName',
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(44, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          side: BorderSide(color: p.lineStrong),
                          foregroundColor: p.text,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.event_note_outlined, size: 15),
                        label: const Text(
                          'To Planner',
                          style: TextStyle(fontSize: 12.5),
                        ),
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
              padding: const EdgeInsets.all(18),
              children: [
                if (_searchQuery.trim().isNotEmpty) ...[
                  Builder(
                    builder: (context) {
                      final q = _searchQuery.trim().toLowerCase();
                      final hits = messages
                          .where(
                            (m) =>
                                m.body.toLowerCase().contains(q) ||
                                m.senderName.toLowerCase().contains(q),
                          )
                          .length;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: CommPill(
                          key: const ValueKey('dm-search-matches-pill'),
                          label:
                              '$hits matching message(s) in this conversation',
                          icon: Icons.search_rounded,
                          background: p.tealSoft,
                          foreground: p.tealOnSoft,
                        ),
                      );
                    },
                  ),
                ],
                for (var i = 0; i < messages.length; i++) ...[
                  if (_searchQuery.trim().isEmpty ||
                      messages[i]
                          .body
                          .toLowerCase()
                          .contains(_searchQuery.trim().toLowerCase()) ||
                      messages[i]
                          .senderName
                          .toLowerCase()
                          .contains(_searchQuery.trim().toLowerCase())) ...[
                    _buildMessageBubble(
                      context,
                      p,
                      senderName: messages[i].senderName,
                      roleLabel: messages[i].senderUid == myUid
                          ? 'You'
                          : recipientRole,
                      timestamp: formatCommTimestamp(messages[i].createdAt),
                      body: messages[i].body,
                      isMe: messages[i].senderUid == myUid,
                      attachments: i == 0 ? threadDocs : const [],
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
                if (messages.isEmpty && threadDocs.isNotEmpty) ...[
                  for (final doc in threadDocs) ...[
                    CanonicalPdfAttachmentCard(
                      doc: doc,
                      onOpen: () =>
                          showCanonicalDocumentReaderModal(context, doc),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
                for (final pItem in pending) ...[
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 520),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.dangerBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: p.danger.withValues(alpha: 0.35),
                        ),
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
                          const SizedBox(width: 10),
                          if (pItem.status ==
                              DirectMessageDeliveryStatus.failed)
                            FilledButton.tonal(
                              onPressed: () => dm.retryPendingMessage(
                                pItem.clientMessageId,
                              ),
                              child: const Text('Retry'),
                            )
                          else
                            Text(
                              'Sending…',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.dangerText,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
          _buildComposer(
            context,
            p,
            inputKey: const ValueKey('dm-composer-input'),
            sendKey: const ValueKey('dm-send-btn'),
            hintText: 'Reply to $recipientName...',
            sendLabel: 'Send to $recipientName',
            footerAudience: 'To: $audienceText',
            onSend: () => _sendActive(dm, spaces),
          ),
        ],
      ),
    );
  }

  Widget _buildSpaceDetail(
    BuildContext context,
    CommPalette p,
    DirectMessageService? dm,
    StaffSpaceService spaces,
    StaffSpace space, {
    required String signedInName,
    required bool compact,
  }) {
    final myUid = spaces.grant?.uid ?? '';
    final linkedDocs = spaces.documentsForSpace(space.spaceId);
    final messages = spaces.selectedMessages;
    final isClass = space.kind == StaffSpaceKind.classSpace;

    return CommExpandedPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSignedInHeader(
            p,
            signedInName: signedInName,
            showBack: compact,
            showExpandList: !compact && _hideList,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        space.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: p.text,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          CommPill(
                            label: space.audienceSummary,
                            icon: isClass
                                ? Icons.class_outlined
                                : Icons.groups_outlined,
                            background: isClass ? p.indigoBg : p.tealSoft,
                            foreground: isClass ? p.indigoText : p.tealOnSoft,
                            borderColor: (isClass ? p.indigo : p.teal)
                                .withValues(alpha: 0.25),
                          ),
                          OutlinedButton(
                            onPressed: () => _showThreadDetailsModal(
                              context,
                              title: space.name,
                              audience: space.audienceSummary,
                              idLabel: space.spaceId,
                              extra: space.description,
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(44, 34),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              side: BorderSide(color: p.lineStrong),
                              foregroundColor: p.text,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text(
                              'Details',
                              style: TextStyle(fontSize: 12.5),
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey('space-add-planner-btn'),
                            onPressed: () {
                              final lastBody = messages.isNotEmpty
                                  ? messages.last.body
                                  : space.lastMessagePreview;
                              showAddToPlannerDialog(
                                context,
                                userId: myUid.isEmpty ? null : myUid,
                                suggestedTitle: lastBody.isNotEmpty
                                    ? lastBody
                                    : 'Follow up: ${space.name}',
                                sourceLabel: 'Space · ${space.name}',
                                classIds: space.classId != null &&
                                        space.classId!.trim().isNotEmpty
                                    ? [space.classId!]
                                    : const [],
                              );
                            },
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(44, 34),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              side: BorderSide(color: p.lineStrong),
                              foregroundColor: p.text,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon:
                                const Icon(Icons.event_note_outlined, size: 15),
                            label: const Text(
                              'To Planner',
                              style: TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // A3 sub-tab switcher: Discussion | Department/Class resources
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    CommFilterPill(
                      label: 'Discussion (${messages.length})',
                      selected: !_showSpaceResources,
                      onTap: () => setState(() => _showSpaceResources = false),
                    ),
                    CommFilterPill(
                      label: isClass
                          ? 'Class resources (${linkedDocs.length})'
                          : 'Department resources (${linkedDocs.length})',
                      selected: _showSpaceResources,
                      onTap: () => setState(() => _showSpaceResources = true),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.line),
          Expanded(
            child: _showSpaceResources
                ? ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      if (linkedDocs.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Text(
                            'No canonical PDF resources are linked to ${space.name} yet.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      else
                        for (final doc in linkedDocs) ...[
                          CanonicalPdfAttachmentCard(
                            key: ValueKey('space-resource-${doc.docId}'),
                            doc: doc,
                            onOpen: () =>
                                showCanonicalDocumentReaderModal(context, doc),
                            onDetails: () =>
                                showCanonicalDocumentDetailsModal(context, doc),
                          ),
                          const SizedBox(height: 10),
                        ],
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      if (linkedDocs.isNotEmpty) ...[
                        for (final doc in linkedDocs) ...[
                          CanonicalPdfAttachmentCard(
                            key: ValueKey('space-resource-${doc.docId}'),
                            doc: doc,
                            onOpen: () =>
                                showCanonicalDocumentReaderModal(context, doc),
                            onDetails: () =>
                                showCanonicalDocumentDetailsModal(context, doc),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                      if (messages.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Text(
                            'No notes posted in ${space.name} yet. Post below to coordinate with colleagues.',
                            style:
                                TextStyle(fontSize: 13.5, color: p.textMuted),
                          ),
                        )
                      else
                        for (final msg in messages) ...[
                          if (_searchQuery.trim().isEmpty ||
                              msg.body
                                  .toLowerCase()
                                  .contains(_searchQuery.trim().toLowerCase()) ||
                              msg.senderName
                                  .toLowerCase()
                                  .contains(_searchQuery.trim().toLowerCase())) ...[
                            _buildMessageBubble(
                              context,
                              p,
                              senderName: msg.senderName,
                              roleLabel:
                                  msg.senderUid == myUid ? 'You' : 'Staff',
                              timestamp: formatCommTimestamp(msg.createdAt),
                              body: msg.body,
                              isMe: msg.senderUid == myUid,
                            ),
                            const SizedBox(height: 12),
                          ],
                        ],
                    ],
                  ),
          ),
          if (!_showSpaceResources)
            _buildComposer(
              context,
              p,
              inputKey: const ValueKey('space-composer-input'),
              sendKey: const ValueKey('space-send-btn'),
              hintText: 'Post in ${space.name} (staff only)...',
              sendLabel: 'Post to ${space.name}',
              footerAudience: 'To: ${space.name} (${space.audienceSummary})',
              onSend: () => _sendActive(dm, spaces),
            ),
        ],
      ),
    );
  }

  Widget _buildSignedInHeader(
    CommPalette p, {
    required String signedInName,
    required bool showBack,
    required bool showExpandList,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      child: Row(
        children: [
          if (showBack) ...[
            TextButton.icon(
              onPressed: () => setState(() => _mobileShowingDetail = false),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: const Size(44, 36),
                foregroundColor: p.text,
              ),
              icon: const Icon(Icons.arrow_back_rounded, size: 16),
              label: const Text('Threads'),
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
              label: const Text('Show list', style: TextStyle(fontSize: 12)),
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
    );
  }

  Widget _buildMessageBubble(
    BuildContext context,
    CommPalette p, {
    required String senderName,
    required String roleLabel,
    required String timestamp,
    required String body,
    required bool isMe,
    List<CanonicalStaffDocument> attachments = const [],
  }) {
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 620),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isMe
            ? p.tealSoft.withValues(alpha: p.dark ? 0.55 : 0.72)
            : p.surfaceMuted,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isMe ? p.teal.withValues(alpha: 0.35) : p.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                senderName,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: p.text,
                ),
              ),
              Text(
                '$roleLabel · $timestamp',
                style: TextStyle(
                  fontSize: 11.5,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Semantics(
            identifier: 'comm-message-body',
            label: body,
            excludeSemantics: true,
            child: Text(
              body,
              style: TextStyle(
                fontSize: 14,
                color: p.text,
                height: 1.48,
              ),
            ),
          ),
          if (attachments.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final doc in attachments) ...[
              CanonicalPdfAttachmentCard(
                doc: doc,
                onOpen: () => showCanonicalDocumentReaderModal(context, doc),
              ),
              const SizedBox(height: 6),
            ],
          ],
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

  Widget _buildComposer(
    BuildContext context,
    CommPalette p, {
    required Key inputKey,
    required Key sendKey,
    required String hintText,
    required String sendLabel,
    required String footerAudience,
    required VoidCallback onSend,
  }) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: p.surfaceMuted,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(
                      LogicalKeyboardKey.enter,
                      control: true,
                    ): onSend,
                  },
                  child: TextField(
                    key: inputKey,
                    controller: _composerCtrl,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSend(),
                    style: TextStyle(fontSize: 14, color: p.text),
                    decoration: InputDecoration(
                      hintText: hintText,
                      hintStyle: TextStyle(color: p.textMuted, fontSize: 13.5),
                      filled: true,
                      fillColor: p.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: p.lineStrong),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: p.teal, width: 1.5),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                key: sendKey,
                onPressed: onSend,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(44, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  backgroundColor: p.primaryButtonBg,
                  foregroundColor: p.primaryButtonFg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 168),
                  child: Text(
                    sendLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  footerAudience,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Ctrl+Enter to send · Drafts saved',
                style: TextStyle(
                  fontSize: 11.5,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
