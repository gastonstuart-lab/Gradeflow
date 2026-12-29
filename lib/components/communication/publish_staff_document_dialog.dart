import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:gradeflow/models/staff_space_models.dart';
import 'package:gradeflow/services/staff_space_service.dart';

/// Opens a modal dialog for active school admins / department leads to upload
/// and publish a canonical PDF (<= 6 MB, `%PDF-`) via `publishStaffDocumentPdf`.
Future<CanonicalStaffDocument?> showPublishStaffDocumentDialog(
  BuildContext context, {
  required StaffSpaceService service,
}) {
  return showDialog<CanonicalStaffDocument>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PublishStaffDocumentDialog(service: service),
  );
}

class _PublishStaffDocumentDialog extends StatefulWidget {
  const _PublishStaffDocumentDialog({required this.service});

  final StaffSpaceService service;

  @override
  State<_PublishStaffDocumentDialog> createState() =>
      _PublishStaffDocumentDialogState();
}

class _PublishStaffDocumentDialogState
    extends State<_PublishStaffDocumentDialog> {
  static const int _maxPdfBytes = 6 * 1024 * 1024;

  final _titleCtrl = TextEditingController();
  final _summaryCtrl = TextEditingController();
  Uint8List? _pdfBytes;
  String? _fileName;
  late final Set<String> _selectedAudiences;
  final Set<String> _selectedSpaces = <String>{};
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final grant = widget.service.grant;
    final available = grant?.audienceIds ?? const <String>[];
    _selectedAudiences = available.isNotEmpty ? {available.first} : <String>{};
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _summaryCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPdf() async {
    setState(() => _error = null);
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      withData: true,
    );
    final file = result?.files.firstOrNull;
    if (file == null) return;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      setState(() => _error = 'Could not read bytes from the selected PDF.');
      return;
    }
    if (bytes.length > _maxPdfBytes) {
      setState(() => _error = 'PDF exceeds the 6 MB upload limit.');
      return;
    }
    if (bytes.length < 5 ||
        String.fromCharCodes(bytes.sublist(0, 5)) != '%PDF-') {
      setState(
        () => _error = 'Selected file is not a valid PDF (%PDF- header missing).',
      );
      return;
    }
    setState(() {
      _pdfBytes = bytes;
      _fileName = file.name.toLowerCase().endsWith('.pdf')
          ? file.name
          : '${file.name}.pdf';
      if (_titleCtrl.text.trim().isEmpty) {
        _titleCtrl.text =
            file.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
      }
    });
  }

  Future<void> _publish() async {
    final title = _titleCtrl.text.trim();
    final bytes = _pdfBytes;
    final fileName = _fileName;
    if (title.isEmpty) {
      setState(() => _error = 'Enter a document title.');
      return;
    }
    if (bytes == null || fileName == null) {
      setState(() => _error = 'Select a PDF file to publish.');
      return;
    }
    if (_selectedAudiences.isEmpty) {
      setState(() => _error = 'Select at least one staff audience.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final slug = title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final docId =
        'doc-${slug.isEmpty ? 'shared' : slug.substring(0, slug.length > 36 ? 36 : slug.length)}-${DateTime.now().millisecondsSinceEpoch}';
    final published = await widget.service.publishDocumentPdf(
      docId: docId,
      title: title,
      summary: _summaryCtrl.text.trim(),
      fileName: fileName,
      pdfBytes: bytes,
      audienceIds: _selectedAudiences.toList(growable: false),
      spaceIds: _selectedSpaces.toList(growable: false),
    );
    if (!mounted) return;
    if (published == null) {
      setState(() {
        _submitting = false;
        _error = widget.service.error ?? 'Could not publish PDF.';
      });
      return;
    }
    Navigator.of(context).pop(published);
  }

  @override
  Widget build(BuildContext context) {
    final grant = widget.service.grant;
    final audiences = grant?.audienceIds ?? const <String>[];
    final spaces = widget.service.spaces;

    return AlertDialog(
      title: const Text('Publish shared PDF'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('publish-pdf-pick-btn'),
                onPressed: _submitting ? null : _pickPdf,
                icon: const Icon(Icons.upload_file_outlined),
                label: Text(
                  _fileName ?? 'Choose PDF file (max 6 MB)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('publish-pdf-title-field'),
                controller: _titleCtrl,
                enabled: !_submitting,
                maxLength: 160,
                decoration: const InputDecoration(
                  labelText: 'Document title',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('publish-pdf-summary-field'),
                controller: _summaryCtrl,
                enabled: !_submitting,
                maxLines: 2,
                maxLength: 600,
                decoration: const InputDecoration(
                  labelText: 'Summary (optional)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Authorized audiences',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final aud in audiences)
                    FilterChip(
                      label: Text(aud),
                      selected: _selectedAudiences.contains(aud),
                      onSelected: _submitting
                          ? null
                          : (sel) => setState(() {
                                if (sel) {
                                  _selectedAudiences.add(aud);
                                } else {
                                  _selectedAudiences.remove(aud);
                                }
                              }),
                    ),
                ],
              ),
              if (spaces.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Link to staff spaces (optional)',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final sp in spaces)
                      FilterChip(
                        label: Text(sp.name),
                        selected: _selectedSpaces.contains(sp.spaceId),
                        onSelected: _submitting
                            ? null
                            : (sel) => setState(() {
                                  if (sel) {
                                    _selectedSpaces.add(sp.spaceId);
                                  } else {
                                    _selectedSpaces.remove(sp.spaceId);
                                  }
                                }),
                      ),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('publish-pdf-submit-btn'),
          onPressed: _submitting ? null : _publish,
          child: Text(_submitting ? 'Publishing...' : 'Publish PDF'),
        ),
      ],
    );
  }
}
