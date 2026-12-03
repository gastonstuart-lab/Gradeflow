import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:gradeflow/models/staff_space_models.dart';

String _pdfSafeAscii(String input) {
  return input
      .replaceAll('·', ' - ')
      .replaceAll('–', '-')
      .replaceAll('—', '-')
      .replaceAll('’', "'")
      .replaceAll('“', '"')
      .replaceAll('”', '"')
      .replaceAll('↔', '<->');
}

/// Builds a real, standards-compliant `%PDF-1.4` binary document for a
/// [CanonicalStaffDocument] using the bundled `pdf` package.
///
/// Used by in-memory repositories and interactive review demos so the
/// canonical PDF modal renders actual PDF bytes in [PdfWebViewer] and enables
/// real `.pdf` file downloads without relying on external network fetches.
Future<Uint8List> buildCanonicalStaffPdfBytes(
  CanonicalStaffDocument doc,
) async {
  final pdf = pw.Document(
    title: _pdfSafeAscii(doc.displayTitle),
    author: _pdfSafeAscii(doc.uploadedByName),
    creator: 'GradeFlow / InstructOS Staff Communication',
  );

  final pages = doc.previewPages.isNotEmpty
      ? doc.previewPages
      : <String>[
          doc.summaryText.isNotEmpty
              ? doc.summaryText
              : 'Provisioned staff document.',
        ];

  for (var i = 0; i < pages.length; i++) {
    final pageText = _pdfSafeAscii(pages[i]);
    final lines = pageText
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(42),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: pw.BoxDecoration(
                  color: const PdfColor.fromInt(0xFF173B63),
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'InstructOS - Staff Only Document',
                          style: pw.TextStyle(
                            color: const PdfColor.fromInt(0xFFC4EFE8),
                            fontSize: 9.5,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          _pdfSafeAscii(doc.displayTitle),
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontSize: 15,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: pw.BoxDecoration(
                        color: const PdfColor.fromInt(0xFF187F79),
                        borderRadius: pw.BorderRadius.circular(4),
                      ),
                      child: pw.Text(
                        '${_pdfSafeAscii(doc.versionLabel)} - Page ${i + 1}/${pages.length}',
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 9.5,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 16),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: const PdfColor.fromInt(0xFFF0F5FA),
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(
                    color: const PdfColor.fromInt(0xFFDCE6ED),
                  ),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'Audience: ${_pdfSafeAscii(doc.audienceDisplayLabel)}',
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                        color: const PdfColor.fromInt(0xFF173B63),
                      ),
                    ),
                    pw.Text(
                      'Uploaded by ${_pdfSafeAscii(doc.uploadedByName)}',
                      style: const pw.TextStyle(
                        fontSize: 10,
                        color: PdfColor.fromInt(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
              if (i == 0 && doc.summaryText.isNotEmpty) ...[
                pw.SizedBox(height: 16),
                pw.Text(
                  _pdfSafeAscii(doc.summaryText),
                  style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                    color: const PdfColor.fromInt(0xFF173B63),
                    lineSpacing: 3,
                  ),
                ),
              ],
              pw.SizedBox(height: 16),
              for (final line in lines)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 8),
                  child: pw.Text(
                    line,
                    style: const pw.TextStyle(
                      fontSize: 11,
                      color: PdfColor.fromInt(0xFF1E293B),
                      lineSpacing: 4,
                    ),
                  ),
                ),
              pw.Spacer(),
              pw.Divider(color: const PdfColor.fromInt(0xFFDCE6ED)),
              pw.SizedBox(height: 6),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Canonical ID: ${_pdfSafeAscii(doc.docId)} - ${_pdfSafeAscii(doc.rawFileName)}',
                    style: const pw.TextStyle(
                      fontSize: 8.5,
                      color: PdfColor.fromInt(0xFF64748B),
                    ),
                  ),
                  pw.Text(
                    'Provisioned staff only - Students & parents: never',
                    style: const pw.TextStyle(
                      fontSize: 8.5,
                      color: PdfColor.fromInt(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  return pdf.save();
}
