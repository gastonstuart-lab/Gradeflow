import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/components/pdf_web_viewer.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/platform/browser_file_actions.dart';
import 'package:gradeflow/services/staff_space_service.dart';

/// Reusable inline PDF attachment card matching A3 prototype styling
/// (used in Notices, 1:1 threads, Department/Class spaces, and Documents tab).
class CanonicalPdfAttachmentCard extends StatelessWidget {
  const CanonicalPdfAttachmentCard({
    super.key,
    required this.doc,
    required this.onOpen,
    this.onDetails,
    this.compact = false,
  });

  final CanonicalStaffDocument doc;
  final VoidCallback onOpen;
  final VoidCallback? onDetails;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    final meta =
        '${doc.audienceDisplayLabel} · ${doc.versionLabel} · ${doc.formattedFileSize} · ${formatCommTimestamp(doc.updatedAt)}';
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = compact || constraints.maxWidth < 520;
        final badge = Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            gradient: p.headerGrad,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: const Text(
            'PDF',
            style: TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
        );

        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              doc.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: p.text,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              meta,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: p.textMuted,
              ),
            ),
          ],
        );

        final actions = Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (onDetails != null)
              OutlinedButton(
                onPressed: onDetails,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  side: BorderSide(color: p.lineStrong),
                  foregroundColor: p.text,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('Details'),
              ),
            FilledButton(
              onPressed: onOpen,
              style: FilledButton.styleFrom(
                minimumSize: const Size(44, 38),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                backgroundColor: p.primaryButtonBg,
                foregroundColor: p.primaryButtonFg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'Open PDF',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );

        return Material(
          color: p.surfaceMuted,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(14),
            hoverColor: p.surfaceHover,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.line),
              ),
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            badge,
                            const SizedBox(width: 12),
                            Expanded(child: info),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Align(alignment: Alignment.centerRight, child: actions),
                      ],
                    )
                  : Row(
                      children: [
                        badge,
                        const SizedBox(width: 12),
                        Expanded(child: info),
                        const SizedBox(width: 12),
                        actions,
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// Expanded `840px` readable PDF modal (approved A3 design) with genuine
/// `%PDF-1.4` rendering via [PdfWebViewer] on Web and real `.pdf` downloads
/// via [downloadBrowserBytes], with clean structured-page fallback in non-web
/// or headless test environments.
Future<void> showCanonicalDocumentReaderModal(
  BuildContext context,
  CanonicalStaffDocument doc, {
  Future<Uint8List?> Function(CanonicalStaffDocument doc)? pdfBytesLoader,
}) {
  final service = Provider.of<StaffSpaceService?>(context, listen: false);
  final effectiveLoader = pdfBytesLoader ??
      (service != null ? service.loadDocumentPdfBytes : null);

  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (dialogContext) {
      return _CanonicalPdfReaderDialog(
        doc: doc,
        pdfBytesLoader: effectiveLoader,
      );
    },
  );
}

class _CanonicalPdfReaderDialog extends StatefulWidget {
  const _CanonicalPdfReaderDialog({
    required this.doc,
    this.pdfBytesLoader,
  });

  final CanonicalStaffDocument doc;
  final Future<Uint8List?> Function(CanonicalStaffDocument doc)? pdfBytesLoader;

  @override
  State<_CanonicalPdfReaderDialog> createState() =>
      _CanonicalPdfReaderDialogState();
}

class _CanonicalPdfReaderDialogState extends State<_CanonicalPdfReaderDialog> {
  Uint8List? _pdfBytes;
  bool _loadingBytes = false;
  bool _showEmbeddedPdf = kIsWeb;
  bool _downloaded = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadBytes();
  }

  Future<void> _loadBytes() async {
    final loader = widget.pdfBytesLoader;
    if (loader == null) return;
    setState(() {
      _loadingBytes = true;
      _loadError = null;
    });
    try {
      final bytes = await loader(widget.doc);
      if (!mounted) return;
      final svc = Provider.of<StaffSpaceService?>(context, listen: false);
      final svcError = (bytes == null && svc?.error != null) ? svc!.error : null;
      setState(() {
        _pdfBytes = bytes;
        _loadError = svcError;
        _loadingBytes = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _loadError = err.toString();
        _loadingBytes = false;
      });
    }
  }

  Future<void> _downloadPdf() async {
    final bytes = _pdfBytes;
    if (bytes == null || bytes.isEmpty) return;
    final ok = await downloadBrowserBytes(
      bytes,
      widget.doc.rawFileName,
      'application/pdf',
    );
    if (!mounted) return;
    if (ok) {
      setState(() => _downloaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = CommPalette.of(context);
    final doc = widget.doc;
    final bytes = _pdfBytes;
    final hasRealBytes = bytes != null && bytes.isNotEmpty;
    final sizeLabel = hasRealBytes
        ? '${(bytes.length / 1024).ceil()} KB'
        : doc.formattedFileSize;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840, maxHeight: 720),
        child: CommExpandedPanel(
          radius: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // A3 modal header
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 18, 14),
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
                              Text(
                                'PDF · ${doc.versionLabel}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: p.textMuted,
                                ),
                              ),
                              CommPill(
                                label: doc.audienceDisplayLabel,
                                icon: Icons.visibility_outlined,
                                background: p.indigoBg,
                                foreground: p.indigoText,
                                borderColor: p.indigo.withValues(alpha: 0.24),
                              ),
                              Text(
                                formatCommTimestamp(doc.updatedAt),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          key: const ValueKey('doc-details-btn'),
                          onPressed: () =>
                              showCanonicalDocumentDetailsModal(context, doc),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(44, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            side: BorderSide(color: p.lineStrong),
                            foregroundColor: p.text,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text('Details'),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).pop(),
                          style: IconButton.styleFrom(
                            side: BorderSide(color: p.line),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: Icon(Icons.close_rounded, size: 18, color: p.text),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      doc.displayTitle,
                      key: const ValueKey('doc-reader-title'),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.line),

              // Document body frame
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 16, 22, 14),
                  child: Container(
                    decoration: BoxDecoration(
                      color: p.surfaceMuted,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  hasRealBytes && _showEmbeddedPdf && kIsWeb
                                      ? 'Live PDF Renderer · ${doc.pageCount} page${doc.pageCount == 1 ? '' : 's'}'
                                      : 'PDF Preview · ${doc.pageCount} page${doc.pageCount == 1 ? '' : 's'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: p.textMuted,
                                  ),
                                ),
                              ),
                              if (kIsWeb && hasRealBytes) ...[
                                CommFilterPill(
                                  label: _showEmbeddedPdf
                                      ? 'Structured view'
                                      : 'Live PDF view',
                                  selected: _showEmbeddedPdf,
                                  onTap: () => setState(
                                    () => _showEmbeddedPdf = !_showEmbeddedPdf,
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Text(
                                sizeLabel,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: p.line),
                        Expanded(
                          child: _loadingBytes
                              ? const Center(child: CircularProgressIndicator())
                              : (kIsWeb && hasRealBytes && _showEmbeddedPdf)
                                  ? ClipRRect(
                                      borderRadius: const BorderRadius.vertical(
                                        bottom: Radius.circular(13),
                                      ),
                                      child: PdfWebViewer(bytes: bytes),
                                    )
                                  : _buildStructuredPreview(p, doc, hasRealBytes),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              Divider(height: 1, color: p.line),

              // A3 modal footer (`← Back` + `Download PDF`)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('doc-reader-close-btn'),
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(44, 42),
                        side: BorderSide(color: p.lineStrong),
                        foregroundColor: p.text,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      icon: const Icon(Icons.arrow_back_rounded, size: 16),
                      label: const Text('Back'),
                    ),
                    const Spacer(),
                    if (_downloaded) ...[
                      CommPill(
                        label: 'Downloaded',
                        icon: Icons.check_circle_rounded,
                        background: p.successBg,
                        foreground: p.successText,
                      ),
                      const SizedBox(width: 10),
                    ],
                    FilledButton.icon(
                      key: const ValueKey('doc-reader-download-btn'),
                      onPressed: hasRealBytes ? _downloadPdf : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(44, 42),
                        backgroundColor: p.primaryButtonBg,
                        foregroundColor: p.primaryButtonFg,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      icon: const Icon(Icons.download_rounded, size: 17),
                      label: Text(
                        hasRealBytes
                            ? 'Download PDF ($sizeLabel)'
                            : 'PDF Storage Pending',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStructuredPreview(
    CommPalette p,
    CanonicalStaffDocument doc,
    bool hasRealBytes,
  ) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!hasRealBytes && _loadError != null) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: p.dangerBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.danger.withValues(alpha: 0.35)),
            ),
            child: Text(
              _loadError!.contains('PERMISSION_DENIED')
                  ? 'Access denied or revoked for this PDF. Re-check your school staff provisioning.'
                  : 'Unable to load PDF bytes: $_loadError',
              style: TextStyle(fontSize: 12, color: p.dangerText, fontWeight: FontWeight.w600),
            ),
          ),
        ] else if (!hasRealBytes && widget.pdfBytesLoader != null) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: p.warnBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.warn.withValues(alpha: 0.35)),
            ),
            child: Text(
              'Structured text preview shown. Authorized PDF bytes load automatically once stored on the server.',
              style: TextStyle(fontSize: 12, color: p.warnText),
            ),
          ),
        ],
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (doc.summaryText.isNotEmpty) ...[
                Text(
                  doc.summaryText,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              for (var i = 0; i < doc.previewPages.length; i++) ...[
                if (doc.previewPages.length > 1)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 12, bottom: 6),
                    child: Text(
                      'Page ${i + 1} of ${doc.pageCount}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: p.textMuted,
                      ),
                    ),
                  ),
                Text(
                  doc.previewPages[i],
                  style: TextStyle(
                    fontSize: 13.5,
                    color: p.textSecondary,
                    height: 1.55,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// On-demand Document Details modal holding raw filename, canonical `docId`,
/// uploader, storage path, and staff-only visibility summary (keeps everyday UI calm).
Future<void> showCanonicalDocumentDetailsModal(
  BuildContext context,
  CanonicalStaffDocument doc,
) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final p = CommPalette.of(dialogContext);
      return Dialog(
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: CommSurfacePanel(
            radius: 18,
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Document details',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 14),
                _detailRow(p, 'Title: ${doc.displayTitle}'),
                _detailRow(p, 'File name: ${doc.rawFileName}'),
                _detailRow(p, 'Document ID: ${doc.docId}'),
                _detailRow(p, 'Uploaded by: ${doc.uploadedByName}'),
                _detailRow(p, 'Audience: ${doc.audienceDisplayLabel}'),
                if ((doc.storagePath ?? '').isNotEmpty)
                  _detailRow(p, 'Storage path: ${doc.storagePath}'),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.tealSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Visibility: Provisioned staff only · Students: Never · Parents: Never · Private gradebooks: Isolated',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.tealOnSoft,
                      height: 1.4,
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

Widget _detailRow(CommPalette p, String text) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13.5,
        color: p.textSecondary,
        height: 1.35,
      ),
    ),
  );
}
