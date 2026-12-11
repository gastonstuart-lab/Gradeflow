import 'dart:typed_data';

import 'package:gradeflow/services/shared_equipment_booking_gateway.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Select only items present in a freshly authorized shared inventory snapshot.
List<SharedEquipmentInventoryItem> selectSharedEquipmentLabels(
  SharedEquipmentInventory inventory, {String? itemId, String? categoryId}
) {
  if (itemId != null && categoryId != null) {
    throw const SharedEquipmentFailure('invalid', 'Choose one label scope.');
  }
  if (categoryId != null && !inventory.categories.any((c) => c.id == categoryId)) {
    throw const SharedEquipmentFailure('conflict', 'This category is no longer available.');
  }
  final items = inventory.items.where((item) =>
      (itemId == null || item.id == itemId) &&
      (categoryId == null || item.type == categoryId)).toList()
    ..sort((a,b) => a.id.compareTo(b.id));
  if (items.isEmpty) {
    throw const SharedEquipmentFailure('conflict', 'No matching equipment labels in the shared inventory.');
  }
  return items;
}

const sharedLabelsPerPage = 12;

String _wrapCode(String code) {
  final lines = <String>[];
  for (var i = 0; i < code.length; i += 25) {
    lines.add(code.substring(i, (i + 25).clamp(0, code.length)));
  }
  return lines.join('\n');
}

double _labelFont(SharedEquipmentInventoryItem item) =>
    item.id.length > 25 || (item.slot?.length ?? 0) > 25 || item.type.length > 25 ? 6 : 9;

/// Printable A4 hardware-only labels. Never includes teacher, student or booking details.
Future<Uint8List> buildSharedEquipmentLabelPdf(
  List<SharedEquipmentInventoryItem> items,
) async {
  if (items.isEmpty || items.length > 200 ||
      items.map((i) => i.id).toSet().length != items.length) {
    throw const SharedEquipmentFailure('invalid', 'Invalid equipment label selection.');
  }
  final valid = RegExp(r'^[A-Za-z0-9_-]{1,100}$');
  if (items.any((i) => !valid.hasMatch(i.id) ||
      (i.slot != null && !valid.hasMatch(i.slot!)) ||
      !valid.hasMatch(i.type))) {
    throw const SharedEquipmentFailure('invalid', 'Invalid hardware label data.');
  }
  final doc = pw.Document();
  final pages = (items.length / sharedLabelsPerPage).ceil();
  for (var i = 0; i < items.length; i += sharedLabelsPerPage) {
    final chunk = items.sublist(i, (i + sharedLabelsPerPage).clamp(0, items.length));
    final page = i ~/ sharedLabelsPerPage + 1;
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('GradeFlow equipment labels - page $page of $pages',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 12),
          pw.Wrap(spacing: 8, runSpacing: 8, children: [
            for (final item in chunk)
              pw.Container(width: 250, height: 106,
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400)),
                child: pw.Row(children: [
                  pw.BarcodeWidget(barcode: pw.Barcode.qrCode(),
                    data: item.qrPayload, width: 66, height: 66),
                  pw.SizedBox(width: 8),
                  pw.Expanded(child: pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.center,
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(_wrapCode(item.id),
                        style: pw.TextStyle(fontSize: _labelFont(item), fontWeight: pw.FontWeight.bold)),
                      pw.Text(_wrapCode(item.type), style: pw.TextStyle(fontSize: _labelFont(item))),
                      pw.Text(_wrapCode(item.slot ?? 'Slot not configured'),
                        style: pw.TextStyle(fontSize: _labelFont(item))),
                    ],
                  )),
                ]),
              ),
          ]),
        ],
      ),
    ));
  }
  return doc.save();
}
