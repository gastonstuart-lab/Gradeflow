import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/services/staff_space_service.dart';

/// Shows the expanded readable PDF / document modal (approved A3 design:
/// replaces cramped 3rd-column inspector, moves raw filename/ID/policy into
/// on-demand Details, and preserves Back/Close focus).
Future<void> showCanonicalDocumentReaderModal(
  BuildContext context,
  CanonicalStaffDocument doc,
) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return Dialog(
        insetPadding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840, maxHeight: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                child: Row(
                  children: [
                    const Icon(Icons.picture_as_pdf_outlined),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            doc.displayTitle,
                            key: const ValueKey('doc-reader-title'),
                            style: Theme.of(dialogContext).textTheme.titleMedium,
                          ),
                          Text(
                            '${doc.versionLabel} · ${doc.pageCount} page${doc.pageCount == 1 ? '' : 's'} · Staff only',
                            style: Theme.of(dialogContext).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('doc-details-btn'),
                      onPressed: () =>
                          showCanonicalDocumentDetailsModal(dialogContext, doc),
                      icon: const Icon(Icons.info_outline_rounded, size: 16),
                      label: const Text('Details'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      key: const ValueKey('doc-reader-close-btn'),
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text('Back'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    if (doc.summaryText.isNotEmpty) ...[
                      Text(
                        doc.summaryText,
                        style: Theme.of(dialogContext).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 16),
                    ],
                    for (var i = 0; i < doc.previewPages.length; i++)
                      Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Page ${i + 1} of ${doc.pageCount}',
                                style: Theme.of(dialogContext)
                                    .textTheme
                                    .labelMedium,
                              ),
                              const SizedBox(height: 8),
                              Text(doc.previewPages[i]),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showCanonicalDocumentDetailsModal(
  BuildContext context,
  CanonicalStaffDocument doc,
) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('Document details'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Title: ${doc.displayTitle}'),
            const SizedBox(height: 6),
            Text('File name: ${doc.rawFileName}'),
            const SizedBox(height: 6),
            Text('Document ID: ${doc.docId}'),
            const SizedBox(height: 6),
            Text('Uploaded by: ${doc.uploadedByName}'),
            const SizedBox(height: 10),
            const Text(
              'Visibility: Provisioned staff only · Students: Never · Parents: Never · Private gradebooks: Isolated',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

/// Department & Class Staff Spaces workspace (Slice C).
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
    final osCtrl = Provider.of<GradeFlowOSController?>(context);
    if (osCtrl?.activeSurface == OSSurface.teach) {
      return const Center(
        key: ValueKey('spaces-teach-mode-redacted'),
        child: Text('Staff spaces are hidden in Teach Mode.'),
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
      return const Center(
        key: ValueKey('spaces-access-unavailable'),
        child: Text('Access unavailable — not provisioned for staff spaces.'),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 720;
        if (compact) {
          if (_mobileShowingDetail && service.selectedSpace != null) {
            return _buildSpaceDetail(context, service, showBack: true);
          }
          return _buildSpaceList(context, service, compact: true);
        }
        return Row(
          children: [
            SizedBox(
              width: 280,
              child: _buildSpaceList(context, service, compact: false),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: _buildSpaceDetail(context, service, showBack: false),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSpaceList(
    BuildContext context,
    StaffSpaceService service, {
    required bool compact,
  }) {
    if (service.spaces.isEmpty) {
      return const Center(child: Text('No department or class spaces assigned.'));
    }
    return ListView.separated(
      itemCount: service.spaces.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final space = service.spaces[i];
        return ListTile(
          selected: space.spaceId == service.selectedSpaceId,
          leading: Icon(
            space.kind == StaffSpaceKind.classSpace
                ? Icons.class_outlined
                : Icons.groups_outlined,
          ),
          title: Text(space.name),
          subtitle: Text(
            space.lastMessagePreview.isEmpty
                ? space.description
                : space.lastMessagePreview,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () {
            service.selectSpace(space.spaceId);
            if (compact) setState(() => _mobileShowingDetail = true);
          },
        );
      },
    );
  }

  Widget _buildSpaceDetail(
    BuildContext context,
    StaffSpaceService service, {
    required bool showBack,
  }) {
    final space = service.selectedSpace;
    if (space == null) {
      return const Center(child: Text('Select a staff space.'));
    }
    final linkedDocs = service.documentsForSpace(space.spaceId);
    final messages = service.selectedMessages;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              if (showBack)
                IconButton(
                  tooltip: 'Back to spaces',
                  onPressed: () => setState(() => _mobileShowingDetail = false),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      space.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Chip(
                      label: Text(space.audienceSummary),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (linkedDocs.isNotEmpty) ...[
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final doc in linkedDocs)
                  ActionChip(
                    key: ValueKey('space-resource-${doc.docId}'),
                    avatar: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                    label: Text(doc.displayTitle),
                    onPressed: () =>
                        showCanonicalDocumentReaderModal(context, doc),
                  ),
              ],
            ),
          ),
        ],
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: messages.length,
            itemBuilder: (context, i) {
              final msg = messages[i];
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(msg.senderName),
                  subtitle: Text(msg.body),
                ),
              );
            },
          ),
        ),
        const Divider(height: 1),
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
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey('space-send-btn'),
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
    );
  }
}

/// Shared Canonical Staff Documents workspace (Slice C).
class StaffDocumentsWorkspace extends StatelessWidget {
  const StaffDocumentsWorkspace({super.key});

  @override
  Widget build(BuildContext context) {
    final osCtrl = Provider.of<GradeFlowOSController?>(context);
    if (osCtrl?.activeSurface == OSSurface.teach) {
      return const Center(
        key: ValueKey('docs-teach-mode-redacted'),
        child: Text('Shared staff documents are hidden in Teach Mode.'),
      );
    }

    final service = context.watch<StaffSpaceService>();
    if (service.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!service.hasAccess) {
      return const Center(
        key: ValueKey('docs-access-unavailable'),
        child: Text('Access unavailable — not provisioned for staff documents.'),
      );
    }

    if (service.documents.isEmpty) {
      return const Center(child: Text('No shared staff documents available.'));
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: service.documents.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final doc = service.documents[i];
        return ListTile(
          key: ValueKey('docs-list-item-${doc.docId}'),
          leading: const Icon(Icons.picture_as_pdf_outlined),
          title: Text(doc.displayTitle),
          subtitle: Text(
            '${doc.versionLabel} · ${doc.pageCount} pages · Uploaded by ${doc.uploadedByName}',
          ),
          trailing: Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => showCanonicalDocumentDetailsModal(context, doc),
                child: const Text('Details'),
              ),
              FilledButton.tonal(
                onPressed: () => showCanonicalDocumentReaderModal(context, doc),
                child: const Text('Open'),
              ),
            ],
          ),
        );
      },
    );
  }
}
