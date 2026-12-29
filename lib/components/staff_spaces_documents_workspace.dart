import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/communication/canonical_pdf_modal.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/components/communication/publish_staff_document_dialog.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/staff_space_service.dart';

export 'package:gradeflow/components/communication/canonical_pdf_modal.dart'
    show
        CanonicalPdfAttachmentCard,
        showCanonicalDocumentDetailsModal,
        showCanonicalDocumentReaderModal;

/// Department & Class Staff Spaces standalone workspace (Slice C) —
/// upgraded to approved A3 InstructOS visual primitives.
class StaffSpacesWorkspace extends StatefulWidget {
  const StaffSpacesWorkspace({
    super.key,
    this.initialClassId,
  });

  final String? initialClassId;

  @override
  State<StaffSpacesWorkspace> createState() => _StaffSpacesWorkspaceState();
}

class _StaffSpacesWorkspaceState extends State<StaffSpacesWorkspace> {
  final TextEditingController _composer = TextEditingController();
  bool _appliedInitialClass = false;
  bool _mobileShowingDetail = false;

  @override
  void dispose() {
    _composer.dispose();
    super.dispose();
  }

  Future<void> _send(StaffSpaceService service) async {
    final text = _composer.text.trim();
    if (text.isEmpty) return;
    _composer.clear();
    await service.sendMessage(text);
  }

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    final osCtrl = Provider.of<GradeFlowOSController?>(context);
    if (osCtrl?.activeSurface == OSSurface.teach) {
      return const CommRestrictedStateCard(
        key: ValueKey('spaces-teach-mode-redacted'),
        icon: Icons.visibility_off_outlined,
        title: 'Staff spaces are hidden in Teach Mode',
        subtitle:
            'Exit Teach Mode on your private device to view department and class staff discussions.',
      );
    }

    final service = context.watch<StaffSpaceService>();
    if (!_appliedInitialClass &&
        widget.initialClassId != null &&
        service.hasAccess) {
      _appliedInitialClass = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) service.selectSpaceForClass(widget.initialClassId!);
      });
    }

    if (service.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!service.hasAccess) {
      return const CommRestrictedStateCard(
        key: ValueKey('spaces-access-unavailable'),
        icon: Icons.lock_outline_rounded,
        title: 'Access unavailable',
        subtitle:
            'Department staff spaces require staff provisioning (/communicationAccess) for this account. Your private Classes, Planner, Classroom, and Gradebook tools work normally.',
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 720;
        if (compact) {
          if (_mobileShowingDetail && service.selectedSpace != null) {
            return _buildSpaceDetail(context, p, service, showBack: true);
          }
          return _buildSpaceList(context, p, service, compact: true);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 300,
              child: _buildSpaceList(context, p, service, compact: false),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildSpaceDetail(context, p, service, showBack: false),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSpaceList(
    BuildContext context,
    CommPalette p,
    StaffSpaceService service, {
    required bool compact,
  }) {
    return CommExpandedPanel(
      child: service.spaces.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'No department or class spaces assigned.',
                  style: TextStyle(color: p.textMuted),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: service.spaces.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final space = service.spaces[i];
                final isClass = space.kind == StaffSpaceKind.classSpace;
                return CommSelectableCard(
                  selected: space.spaceId == service.selectedSpaceId,
                  leftAccentColor: isClass ? p.indigo : p.teal,
                  onTap: () {
                    service.selectSpace(space.spaceId);
                    if (compact) setState(() => _mobileShowingDetail = true);
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isClass
                                ? Icons.class_outlined
                                : Icons.groups_outlined,
                            size: 16,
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
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        space.lastMessagePreview.isEmpty
                            ? space.description
                            : space.lastMessagePreview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: p.textSecondary),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildSpaceDetail(
    BuildContext context,
    CommPalette p,
    StaffSpaceService service, {
    required bool showBack,
  }) {
    final space = service.selectedSpace;
    if (space == null) {
      return CommExpandedPanel(
        child: Center(
          child: Text(
            'Select a staff space.',
            style: TextStyle(color: p.textMuted),
          ),
        ),
      );
    }
    final myUid = service.grant?.uid ?? '';
    final linkedDocs = service.documentsForSpace(space.spaceId);
    final messages = service.selectedMessages;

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
                    tooltip: 'Back to spaces',
                    onPressed: () =>
                        setState(() => _mobileShowingDetail = false),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        space.name,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: p.text,
                        ),
                      ),
                      CommPill(
                        label: space.audienceSummary,
                        background: p.tealSoft,
                        foreground: p.tealOnSoft,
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
                    const SizedBox(height: 10),
                  ],
                ],
                for (final msg in messages) ...[
                  Row(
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
                          constraints: const BoxConstraints(maxWidth: 540),
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: msg.senderUid == myUid
                                ? p.tealSoft
                                : p.surfaceMuted,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: p.line),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                msg.senderName,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: p.text,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                msg.body,
                                style: TextStyle(fontSize: 13.5, color: p.text),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: p.line),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('space-composer-input'),
                    controller: _composer,
                    onSubmitted: (_) => _send(service),
                    decoration: InputDecoration(
                      hintText: 'Post in ${space.name} (staff only)…',
                      filled: true,
                      fillColor: p.surfaceMuted,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('space-send-btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.primaryButtonBg,
                    foregroundColor: p.primaryButtonFg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: () => _send(service),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 150),
                    child: Text(
                      'Post to ${space.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared Canonical Staff Documents workspace (Slice C) —
/// upgraded to approved A3 Documents tab design with search, scope filters,
/// and canonical PDF cards opening the real [PdfWebViewer] modal.
class StaffDocumentsWorkspace extends StatefulWidget {
  const StaffDocumentsWorkspace({super.key});

  @override
  State<StaffDocumentsWorkspace> createState() =>
      _StaffDocumentsWorkspaceState();
}

class _StaffDocumentsWorkspaceState extends State<StaffDocumentsWorkspace> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _scope = 'all'; // 'all' | 'school' | 'dept' | 'class'
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    final osCtrl = Provider.of<GradeFlowOSController?>(context);
    if (osCtrl?.activeSurface == OSSurface.teach) {
      return const CommRestrictedStateCard(
        key: ValueKey('docs-teach-mode-redacted'),
        icon: Icons.visibility_off_outlined,
        title: 'Shared staff documents are hidden in Teach Mode',
        subtitle:
            'Exit Teach Mode on your private device to browse or open shared staff PDFs.',
      );
    }

    final service = context.watch<StaffSpaceService>();
    if (service.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!service.hasAccess) {
      return const CommRestrictedStateCard(
        key: ValueKey('docs-access-unavailable'),
        icon: Icons.lock_outline_rounded,
        title: 'Access unavailable',
        subtitle:
            'Shared staff documents require staff provisioning (/communicationAccess) for this account. Your private Classes, Planner, Classroom, and Gradebook tools work normally.',
      );
    }

    final q = _query.trim().toLowerCase();
    final docs = service.documents.where((d) {
      if (_scope == 'school' && !d.audienceIds.contains('all-staff')) {
        return false;
      }
      if (_scope == 'dept' &&
          !d.audienceIds.any((a) => a.contains('dept'))) {
        return false;
      }
      if (_scope == 'class' && d.classIds.isEmpty) {
        return false;
      }
      if (q.isNotEmpty &&
          !d.displayTitle.toLowerCase().contains(q) &&
          !d.summaryText.toLowerCase().contains(q) &&
          !d.uploadedByName.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList(growable: false);

    return CommExpandedPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 640;
                final header = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Shared staff documents',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Canonical PDFs shared across Notices, Department spaces, and Class resources with identical audience enforcement.',
                      style: TextStyle(fontSize: 12.5, color: p.textMuted),
                    ),
                  ],
                );
                final search = SizedBox(
                  width: narrow ? double.infinity : 260,
                  child: CommSearchField(
                    controller: _searchCtrl,
                    hintText: 'Filter shared documents...',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                );
                final publishBtn = service.canPublishDocuments
                    ? FilledButton.icon(
                        key: const ValueKey('docs-publish-pdf-btn'),
                        onPressed: () => showPublishStaffDocumentDialog(
                          context,
                          service: service,
                        ),
                        icon: const Icon(Icons.upload_file_outlined, size: 17),
                        label: const Text('Publish PDF'),
                      )
                    : null;
                if (narrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: 12),
                      search,
                      if (publishBtn != null) ...[
                        const SizedBox(height: 10),
                        publishBtn,
                      ],
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: header),
                    const SizedBox(width: 16),
                    search,
                    if (publishBtn != null) ...[
                      const SizedBox(width: 10),
                      publishBtn,
                    ],
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                CommFilterPill(
                  label: 'All (${service.documents.length})',
                  selected: _scope == 'all',
                  onTap: () => setState(() => _scope = 'all'),
                ),
                CommFilterPill(
                  label: 'All Staff',
                  selected: _scope == 'school',
                  onTap: () => setState(() => _scope = 'school'),
                ),
                CommFilterPill(
                  label: 'Departments',
                  selected: _scope == 'dept',
                  onTap: () => setState(() => _scope = 'dept'),
                ),
                CommFilterPill(
                  label: 'Classes',
                  selected: _scope == 'class',
                  onTap: () => setState(() => _scope = 'class'),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.line),
          Expanded(
            child: docs.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        service.documents.isEmpty
                            ? 'No shared staff documents available.'
                            : 'No shared documents match this filter.',
                        style: TextStyle(color: p.textMuted),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: docs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final doc = docs[i];
                      return CanonicalPdfAttachmentCard(
                        key: ValueKey('docs-list-item-${doc.docId}'),
                        doc: doc,
                        onOpen: () =>
                            showCanonicalDocumentReaderModal(context, doc),
                        onDetails: () =>
                            showCanonicalDocumentDetailsModal(context, doc),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
