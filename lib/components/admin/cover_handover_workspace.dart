import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:go_router/go_router.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/components/admin/admin_v2_theme.dart';
import 'package:gradeflow/components/communication/communication_design.dart';
import 'package:gradeflow/models/attendance_followup_models.dart';
import 'package:gradeflow/models/cover_request_models.dart';
import 'package:gradeflow/models/seating_layout.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/platform/browser_file_actions.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/cover_request_service.dart';

/// Builds a compact, A4-readable seating snapshot from a class's saved
/// [SeatingLayout] and [students]. Clusters seats by Y coordinate into rows and
/// sorts left-to-right by X coordinate so the rendered seating map is tight and
/// legible on A4 paper (never a zoomed-out screenshot of empty canvas).
List<CoverSeatEntry> buildCoverSeatingSnapshot({
  required SeatingLayout? layout,
  required List<Student> students,
}) {
  final byId = {for (final s in students) s.studentId: s};
  if (layout != null && layout.seats.isNotEmpty) {
    final occupied = layout.seats
        .where((s) => (s.studentId ?? '').trim().isNotEmpty)
        .toList()
      ..sort((a, b) => a.y.compareTo(b.y));

    if (occupied.isNotEmpty) {
      // Cluster seats within 48px vertically into the same row.
      final rows = <List<SeatingSeat>>[];
      for (final seat in occupied) {
        if (rows.isEmpty || (seat.y - rows.last.first.y).abs() > 48) {
          rows.add([seat]);
        } else {
          rows.last.add(seat);
        }
      }
      final result = <CoverSeatEntry>[];
      for (var r = 0; r < rows.length; r++) {
        final rowSeats = rows[r]..sort((a, b) => a.x.compareTo(b.x));
        for (var c = 0; c < rowSeats.length; c++) {
          final seat = rowSeats[c];
          final st = byId[seat.studentId];
          final displayName = st == null
              ? 'Student'
              : (st.englishFullName.trim().isNotEmpty
                  ? st.englishFullName.trim()
                  : st.chineseName.trim());
          result.add(
            CoverSeatEntry(
              seatNo: (st?.seatNo ?? '').trim().isNotEmpty
                  ? st!.seatNo!.trim()
                  : '${result.length + 1}',
              studentName: displayName.isEmpty ? 'Student' : displayName,
              studentCode: st?.studentId ?? '',
              row: r,
              col: c,
            ),
          );
        }
      }
      return result;
    }
  }

  // Fallback: compact 6-column roster layout when no seating plan is saved yet.
  final sorted = List<Student>.from(students)
    ..sort((a, b) => (a.seatNo ?? '').compareTo(b.seatNo ?? ''));
  return [
    for (var i = 0; i < sorted.length; i++)
      CoverSeatEntry(
        seatNo: (sorted[i].seatNo ?? '').trim().isNotEmpty
            ? sorted[i].seatNo!.trim()
            : '${i + 1}',
        studentName: sorted[i].englishFullName.trim().isNotEmpty
            ? sorted[i].englishFullName.trim()
            : sorted[i].chineseName.trim(),
        studentCode: sorted[i].studentId,
        row: i ~/ 6,
        col: i % 6,
      ),
  ];
}

/// Builds the live URL embedded in the A4 handover QR code so the covering
/// teacher scans it and opens this exact cover lesson logged in as themselves.
String buildCoverLessonUrl(String requestKey) {
  final encoded = Uri.encodeComponent(requestKey);
  if (kIsWeb) {
    final origin = Uri.base.origin;
    if (origin.startsWith('http')) {
      return '$origin/cover/$encoded';
    }
  }
  return 'https://instructos.app/cover/$encoded';
}

/// Generates a clean, 1-page portrait A4 Cover Handover PDF:
/// - Lesson instructions & goals at top (no minute-by-minute script)
/// - Books, pages & materials
/// - Compact, readable A4 seating map with student names & seat numbers
/// - Essential notes
/// - Scannable QR code at the bottom linking to the interactive cover lesson
Future<pw.ThemeData?> _loadCoverPdfTheme() async {
  try {
    final base = await PdfGoogleFonts.notoSansTCRegular();
    final bold = await PdfGoogleFonts.notoSansTCBold();
    return pw.ThemeData.withFont(base: base, bold: bold);
  } catch (_) {
    try {
      final data = await rootBundle.load('assets/fonts/Roboto-Variable.ttf');
      final font = pw.Font.ttf(data);
      return pw.ThemeData.withFont(base: font, bold: font);
    } catch (_) {
      return null;
    }
  }
}

Future<Uint8List> generateCoverHandoverA4Pdf(
  CoverRequestRecord record, {
  String? coverUrl,
  bool zh = false,
}) async {
  String t(String en, String tc) => zh ? tc : en;
  final url = coverUrl ?? buildCoverLessonUrl(record.requestKey);
  final theme = await _loadCoverPdfTheme();
  final doc = pw.Document(theme: theme);

  final rowsByIndex = <int, List<CoverSeatEntry>>{};
  for (final seat in record.seatingSnapshot) {
    rowsByIndex.putIfAbsent(seat.row, () => []).add(seat);
  }
  final sortedRowKeys = rowsByIndex.keys.toList()..sort();
  var maxCols = 0;
  for (final list in rowsByIndex.values) {
    list.sort((a, b) => a.col.compareTo(b.col));
    if (list.length > maxCols) maxCols = list.length;
  }

  pw.Widget sectionTitle(String label) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 10, bottom: 4),
        child: pw.Text(
          label.toUpperCase(),
          style: pw.TextStyle(
            fontSize: 8.5,
            fontWeight: pw.FontWeight.bold,
            color: PdfColor.fromInt(0xFF0D6E6E),
            letterSpacing: 0.7,
          ),
        ),
      );

  pw.Widget infoBox(String text, {String emptyFallback = 'Not specified'}) =>
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          color: PdfColor.fromInt(0xFFF3F8F6),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          border: pw.Border.all(
            color: PdfColor.fromInt(0xFFD4E6E0),
            width: 0.7,
          ),
        ),
        child: pw.Text(
          text.trim().isEmpty ? emptyFallback : text.trim(),
          style: const pw.TextStyle(fontSize: 9.5, lineSpacing: 2.2),
        ),
      );

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 24, 28, 24),
      build: (ctx) {
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            // Header strip
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromInt(0xFF103244),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'INSTRUCTOS · ${t('COVER LESSON HANDOVER', '代課交接單')} (${record.shortCode})',
                          style: pw.TextStyle(
                            fontSize: 8,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromInt(0xFF9CECE2),
                            letterSpacing: 0.8,
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          '${record.className} · ${record.period}',
                          style: pw.TextStyle(
                            fontSize: 16,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.white,
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          '${record.dateIso}${record.roomLabel.isNotEmpty ? ' · ${record.roomLabel}' : ''}${record.lessonTimeLabel.isNotEmpty ? ' · ${record.lessonTimeLabel}' : ''}',
                          style: const pw.TextStyle(
                            fontSize: 9.5,
                            color: PdfColors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        '${t('Class teacher', '原任課教師')}: ${record.requestedByName}',
                        style: const pw.TextStyle(
                          fontSize: 9,
                          color: PdfColors.white,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        record.hasAssignedCover
                            ? '${t('Cover teacher', '代課教師')}: ${record.assignedCoverName}'
                            : t('Cover teacher: To be assigned', '代課教師：待指派'),
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromInt(0xFF9CECE2),
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        t(
                          'One-lesson cover · Recurring timetable unchanged',
                          '單節代課・既有週課表不變',
                        ),
                        style: const pw.TextStyle(
                          fontSize: 7.5,
                          color: PdfColors.grey300,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Lesson instructions & goals (top)
            sectionTitle(t('Lesson instructions & goals', '課程目標與教學說明')),
            infoBox(
              record.effectiveLessonGoal,
              emptyFallback: t(
                'Continue current unit work; keep pace steady and note any follow-up.',
                '請依目前單元進度進行教學，並於課後留下簡要回報。',
              ),
            ),

            // Books, pages & materials
            sectionTitle(t('Books, pages & materials', '課本、頁數與教材')),
            infoBox(
              record.booksAndMaterials,
              emptyFallback: t(
                'Standard class textbook / worksheet on front desk.',
                '請使用班級課本與講桌上之學習單。',
              ),
            ),

            // Compact readable seating map
            sectionTitle(
              t(
                'Classroom seating map (${record.seatingSnapshot.length} students)',
                '班級座位表（${record.seatingSnapshot.length} 位學生）',
              ),
            ),
            if (sortedRowKeys.isEmpty)
              infoBox(
                '',
                emptyFallback: t(
                  'No saved seating map attached yet. Use the interactive cover link below for live class roster & attendance.',
                  '尚未附加座位表，請掃描下方 QR Code 開啟互動交接頁面。',
                ),
              )
            else
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                  border: pw.Border.all(
                    color: PdfColor.fromInt(0xFFD4E6E0),
                    width: 0.7,
                  ),
                ),
                child: pw.Column(
                  children: [
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: pw.BoxDecoration(
                        color: PdfColor.fromInt(0xFFE1F3EE),
                        borderRadius:
                            const pw.BorderRadius.all(pw.Radius.circular(4)),
                      ),
                      child: pw.Text(
                        t('FRONT OF ROOM / BOARD', '教室前方 / 黑板'),
                        style: pw.TextStyle(
                          fontSize: 7.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromInt(0xFF0B5757),
                        ),
                      ),
                    ),
                    pw.SizedBox(height: 6),
                    for (final rowKey in sortedRowKeys) ...[
                      pw.Row(
                        children: [
                          for (var i = 0; i < maxCols; i++) ...[
                            if (i > 0) pw.SizedBox(width: 4),
                            pw.Expanded(
                              child: i < rowsByIndex[rowKey]!.length
                                  ? pw.Container(
                                      padding: const pw.EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 4,
                                      ),
                                      decoration: pw.BoxDecoration(
                                        color: PdfColor.fromInt(0xFFFAFDFC),
                                        borderRadius: const pw.BorderRadius.all(
                                          pw.Radius.circular(4),
                                        ),
                                        border: pw.Border.all(
                                          color: PdfColor.fromInt(0xFFBBD6CE),
                                          width: 0.6,
                                        ),
                                      ),
                                      child: pw.Column(
                                        crossAxisAlignment:
                                            pw.CrossAxisAlignment.start,
                                        children: [
                                          pw.Text(
                                            '#${rowsByIndex[rowKey]![i].seatNo}',
                                            style: pw.TextStyle(
                                              fontSize: 7,
                                              fontWeight: pw.FontWeight.bold,
                                              color:
                                                  PdfColor.fromInt(0xFF0D6E6E),
                                            ),
                                          ),
                                          pw.Text(
                                            rowsByIndex[rowKey]![i].studentName,
                                            maxLines: 1,
                                            style: const pw.TextStyle(
                                              fontSize: 8,
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  : pw.SizedBox(),
                            ),
                          ],
                        ],
                      ),
                      pw.SizedBox(height: 4),
                    ],
                  ],
                ),
              ),

            // Essential notes
            sectionTitle(t('Essential notes', '重要提醒')),
            infoBox(
              record.essentialNotes.isNotEmpty
                  ? record.essentialNotes
                  : record.reason,
              emptyFallback: t(
                'No special room or student notes.',
                '無特殊教室或學生提醒事項。',
              ),
            ),

            pw.Spacer(),

            // Bottom QR code strip
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromInt(0xFFF3F8F6),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                border: pw.Border.all(
                  color: PdfColor.fromInt(0xFFBBD6CE),
                  width: 0.8,
                ),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: url,
                    width: 58,
                    height: 58,
                  ),
                  pw.SizedBox(width: 12),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          t(
                            'Open interactive cover lesson (sign in with your own staff account)',
                            '開啟互動代課交接頁面（請以您自己的帳號登入）',
                          ),
                          style: pw.TextStyle(
                            fontSize: 9.5,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromInt(0xFF103244),
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          t(
                            'Record attendance/lateness, contact the office as yourself, and leave a brief handback note — never borrow the class teacher\'s login.',
                            '請記錄學生缺席或遲到、聯繫教務處並填寫課後回報，切勿借用原任課教師帳號。',
                          ),
                          style: const pw.TextStyle(
                            fontSize: 8,
                            color: PdfColor.fromInt(0xFF3E5B6B),
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          url,
                          style: const pw.TextStyle(
                            fontSize: 7.5,
                            color: PdfColor.fromInt(0xFF0D6E6E),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
  return doc.save();
}

/// Opens the interactive A4 Cover Handover + Cover Lesson workspace as a
/// focused modal sheet from Office Inbox, Academic Affairs, or Teacher views.
Future<void> showCoverHandoverWorkspaceSheet(
  BuildContext context, {
  required String requestKey,
  bool zh = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogCtx) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960, maxHeight: 760),
        child: CoverHandoverWorkspace(
          requestKey: requestKey,
          zh: zh,
          isDialog: true,
        ),
      ),
    ),
  );
}

/// Interactive Cover Handover & Lesson Workspace (also mounted at `/cover/:requestKey`).
///
/// Write once, use both:
/// - Displays the exact same structured handover, compact seating map, and QR
///   code that prints onto A4.
/// - Allows the covering teacher (logged in as themselves) to report
///   attendance/lateness to the shared queue and submit a brief handback note.
/// - Distinguishes reported attendance from officially submitted attendance so
///   Office or the original teacher never double-files.
class CoverHandoverWorkspace extends StatefulWidget {
  const CoverHandoverWorkspace({
    super.key,
    required this.requestKey,
    this.zh = false,
    this.isDialog = false,
  });

  final String requestKey;
  final bool zh;
  final bool isDialog;

  @override
  State<CoverHandoverWorkspace> createState() => _CoverHandoverWorkspaceState();
}

class _CoverHandoverWorkspaceState extends State<CoverHandoverWorkspace> {
  final TextEditingController _handbackCtrl = TextEditingController();
  final TextEditingController _studentNameCtrl = TextEditingController();
  LessonAttendanceStatus _reportStatus = LessonAttendanceStatus.absent;
  bool _savingHandback = false;
  bool _reportingAttendance = false;
  bool _busyPdf = false;
  String? _statusMessage;
  String? _seededKey;

  String _t(String en, String zh) => widget.zh ? zh : en;

  @override
  void dispose() {
    _handbackCtrl.dispose();
    _studentNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _printA4(CoverRequestRecord record) async {
    setState(() {
      _busyPdf = true;
      _statusMessage = null;
    });
    try {
      final bytes = await generateCoverHandoverA4Pdf(record, zh: widget.zh);
      final filename =
          '${record.className.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')}_${record.dateIso}_${record.period}_handover.pdf';
      if (kIsWeb) {
        await Printing.layoutPdf(name: filename, onLayout: (_) async => bytes);
      } else {
        await Printing.layoutPdf(name: filename, onLayout: (_) async => bytes);
      }
      if (!mounted) return;
      setState(() {
        _statusMessage = _t('A4 handover PDF ready.', 'A4 代課交接單已產生。');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = _t('Could not build PDF: $e', '無法產生 PDF：$e');
      });
    } finally {
      if (mounted) setState(() => _busyPdf = false);
    }
  }

  Future<void> _downloadA4(CoverRequestRecord record) async {
    setState(() {
      _busyPdf = true;
      _statusMessage = null;
    });
    try {
      final bytes = await generateCoverHandoverA4Pdf(record, zh: widget.zh);
      final filename =
          '${record.className.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')}_${record.dateIso}_${record.period}_handover.pdf';
      if (kIsWeb) {
        await downloadBrowserBytes(bytes, filename, 'application/pdf');
      } else {
        await Printing.sharePdf(bytes: bytes, filename: filename);
      }
      if (!mounted) return;
      setState(() {
        _statusMessage = _t('Downloaded $filename', '已下載 $filename');
      });
    } finally {
      if (mounted) setState(() => _busyPdf = false);
    }
  }

  Future<void> _saveHandback(
    CoverRequestService coverSvc,
    CoverRequestRecord record,
  ) async {
    final text = _handbackCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() => _savingHandback = true);
    final ok = await coverSvc.submitHandback(
      requestKey: record.requestKey,
      handbackNote: text,
    );
    if (!mounted) return;
    setState(() {
      _savingHandback = false;
      _statusMessage = ok
          ? _t(
              'Handback saved to the shared cover record.',
              '課後回報已儲存至共享代課紀錄。',
            )
          : coverSvc.error;
    });
  }

  Future<void> _reportCoverAttendance(
    AttendanceFollowUpService attSvc,
    CoverRequestRecord record, {
    String? presetStudentName,
    String? presetStudentCode,
  }) async {
    final name = (presetStudentName ?? _studentNameCtrl.text).trim();
    if (name.isEmpty) return;
    setState(() => _reportingAttendance = true);
    final code = (presetStudentCode ?? '').trim().isNotEmpty
        ? presetStudentCode!.trim()
        : name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    AttendanceFollowUpRecord? saved;
    Object? failure;
    try {
      saved = await attSvc.recordLessonAttendance(
        classId: record.classId,
        className: record.className,
        studentCode: code,
        studentDisplayName: name,
        dateIso: record.dateIso,
        period: record.period,
        status: _reportStatus,
        classTeacherUid: record.requestedByUid,
        coverRequestKey: record.requestKey,
      );
    } catch (err) {
      failure = err;
    }
    if (!mounted) return;
    if (saved == null || failure != null) {
      setState(() {
        _reportingAttendance = false;
        _statusMessage = failure != null
            ? _t(
                'Could not report attendance: $failure',
                '無法回報出缺席：$failure',
              )
            : _t(
                'Could not report attendance. Check your school access and try again.',
                '無法回報出缺席，請確認權限後再試一次。',
              );
      });
      return;
    }
    _studentNameCtrl.clear();
    setState(() {
      _reportingAttendance = false;
      _statusMessage = _t(
        'Reported $name (${_reportStatus.name}) to Office & Class Teacher.',
        '已回報 $name（${_reportStatus.name}）予教務處與原任課教師。',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminV2Palette.of(context);
    final osCtrl = Provider.of<GradeFlowOSController?>(context);
    if (osCtrl?.activeSurface == OSSurface.teach) {
      return Scaffold(
        backgroundColor: p.canvasBottom,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: CommRestrictedStateCard(
                key: const ValueKey('cover-teach-mode-redacted'),
                icon: Icons.visibility_off_outlined,
                title: _t(
                  'Cover handover is hidden in Teach Mode',
                  '教學模式中已隱藏代課交接單',
                ),
                subtitle: _t(
                  'Student seating maps, attendance reports, and handover notes are hidden while presenting.',
                  '簡報或課堂投影期間，座位表、點名紀錄與交接備註均已完全遮蔽。',
                ),
              ),
            ),
          ),
        ),
      );
    }
    final coverSvc = context.watch<CoverRequestService>();
    final attSvc = Provider.of<AttendanceFollowUpService?>(context);
    final record = coverSvc.findByKey(widget.requestKey);

    if (record != null && _seededKey != record.requestKey) {
      _seededKey = record.requestKey;
      _handbackCtrl.text = record.handbackNote;
    }

    final body = record == null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline_rounded, size: 36, color: p.inkMuted),
                  const SizedBox(height: 10),
                  Text(
                    coverSvc.isLoading
                        ? _t('Loading cover handover...', '正在載入代課交接單...')
                        : _t(
                            'Cover lesson not found or not assigned to your account.',
                            '找不到此代課紀錄，或您的帳號無權存取此堂課。',
                          ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                ],
              ),
            ),
          )
        : _buildLoadedContent(context, p, coverSvc, attSvc, record);

    if (widget.isDialog) {
      return Scaffold(
        backgroundColor: p.canvasBottom,
        body: body,
      );
    }

    return Scaffold(
      backgroundColor: p.canvasBottom,
      appBar: AppBar(
        backgroundColor: p.topBarBg,
        foregroundColor: p.ink,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (GoRouter.maybeOf(context) != null) {
              final isOffice = coverSvc.canAccessOfficeView;
              context.go(isOffice ? AppRoutes.admin : AppRoutes.osHome);
            } else {
              Navigator.of(context).maybePop();
            }
          },
        ),
        title: Text(
          record == null
              ? _t('Cover Handover', '代課交接單')
              : '${record.shortCode} · ${record.className} ${record.period}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: body,
        ),
      ),
    );
  }

  Widget _buildLoadedContent(
    BuildContext context,
    AdminV2Palette p,
    CoverRequestService coverSvc,
    AttendanceFollowUpService? attSvc,
    CoverRequestRecord record,
  ) {
    final coverUrl = buildCoverLessonUrl(record.requestKey);
    final isOfficeOrOwner = coverSvc.canAccessOfficeView ||
        coverSvc.grant?.uid == record.requestedByUid;
    final isInvitedCoverTeacher =
        coverSvc.grant?.uid == record.assignedCoverUid &&
            record.status == CoverRequestStatus.assigned;
    final lessonAttendance = (attSvc?.followUpRecords ?? const [])
        .where((r) =>
            r.classId == record.classId &&
            r.dateIso == record.dateIso &&
            r.period == record.period)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top header strip
        Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
          decoration: BoxDecoration(
            color: p.topBarBg,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${record.shortCode} / ${_t('A4 COVER HANDOVER & LESSON WORKSPACE', 'A4 代課交接與課堂工作區')}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: p.teal,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${record.className} · ${record.period} · ${record.dateIso}${record.roomLabel.isNotEmpty ? ' · ${record.roomLabel}' : ''}',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey('handover-print-a4-btn'),
                onPressed: _busyPdf ? null : () => _printA4(record),
                style: OutlinedButton.styleFrom(
                  backgroundColor: p.tealSoft,
                  foregroundColor: p.tealInk,
                  side: BorderSide(color: p.border),
                ),
                icon: const Icon(Icons.print_outlined, size: 16),
                label: Text(_t('Print A4', '列印 A4')),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                key: const ValueKey('handover-download-pdf-btn'),
                onPressed: _busyPdf ? null : () => _downloadA4(record),
                icon: const Icon(Icons.download_outlined, size: 16),
                label: Text(_t('PDF', '下載')),
              ),
              if (widget.isDialog) ...[
                const SizedBox(width: 4),
                IconButton(
                  key: const ValueKey('handover-close-btn'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ],
          ),
        ),
        if (_statusMessage != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
            color: p.tealSoft,
            child: Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: p.tealInk,
              ),
            ),
          ),
        if (isInvitedCoverTeacher)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: p.amberBg,
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _t(
                      '${record.requestedByName} asked if you can cover ${record.className} (${record.period} · ${record.dateIso}).',
                      '${record.requestedByName} 詢問您是否可協助代課 ${record.className}（${record.period}・${record.dateIso}）。',
                    ),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: p.amberInk,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  key: const ValueKey('handover-accept-cover-btn'),
                  onPressed: () => coverSvc.confirmCover(record.requestKey),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.teal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                  ),
                  child: Text(_t('Accept cover', '同意代課')),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  key: const ValueKey('handover-decline-cover-btn'),
                  onPressed: () => coverSvc.declineCover(record.requestKey),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.dangerInk,
                    side: BorderSide(color: p.danger),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  child: Text(_t('Decline', '婉拒')),
                ),
              ],
            ),
          ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 720;
                final leftPane = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHandoverSheetCard(p, record, coverUrl),
                    const SizedBox(height: 12),
                    _buildSeatingMapCard(p, record, attSvc),
                  ],
                );
                final rightPane = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildAttendanceAndOfficialCard(
                      p,
                      coverSvc,
                      attSvc,
                      record,
                      lessonAttendance,
                      isOfficeOrOwner: isOfficeOrOwner,
                    ),
                    const SizedBox(height: 12),
                    _buildHandbackCard(p, coverSvc, record),
                  ],
                );
                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 58, child: leftPane),
                      const SizedBox(width: 14),
                      Expanded(flex: 42, child: rightPane),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    leftPane,
                    const SizedBox(height: 12),
                    rightPane,
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHandoverSheetCard(
    AdminV2Palette p,
    CoverRequestRecord record,
    String coverUrl,
  ) {
    return AdminV2Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              AdminV2Pill(
                label: '${_t('Teacher', '原任課')}: ${record.requestedByName}',
                background: p.surfaceMuted,
                foreground: p.ink,
                borderColor: p.border,
              ),
              AdminV2Pill(
                label: record.hasAssignedCover
                    ? '${_t('Cover', '代課')}: ${record.assignedCoverName}'
                    : _t('Cover unassigned', '尚未指派代課'),
                background: record.hasAssignedCover ? p.greenBg : p.amberBg,
                foreground: record.hasAssignedCover ? p.greenInk : p.amberInk,
              ),
              AdminV2Pill(
                label: _t('One lesson only', '單節代課'),
                background: p.blueBg,
                foreground: p.blueInk,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _briefBlock(
            p,
            title: _t('Lesson instructions & goals', '課程目標與教學說明'),
            body: record.effectiveLessonGoal.isNotEmpty
                ? record.effectiveLessonGoal
                : _t(
                    'Continue scheduled unit work; no extra notes provided.',
                    '依既定進度進行課程。',
                  ),
          ),
          const SizedBox(height: 10),
          _briefBlock(
            p,
            title: _t('Books, pages & materials', '課本、頁數與教材'),
            body: record.booksAndMaterials.isNotEmpty
                ? record.booksAndMaterials
                : _t('Standard class materials on front desk.', '請使用講桌教材。'),
          ),
          const SizedBox(height: 10),
          _briefBlock(
            p,
            title: _t('Essential notes', '重要提醒'),
            body: record.essentialNotes.isNotEmpty
                ? record.essentialNotes
                : (record.reason.isNotEmpty
                    ? record.reason
                    : _t('No special notes.', '無特別備註。')),
          ),
        ],
      ),
    );
  }

  Widget _buildSeatingMapCard(
    AdminV2Palette p,
    CoverRequestRecord record,
    AttendanceFollowUpService? attSvc,
  ) {
    final rowsByIndex = <int, List<CoverSeatEntry>>{};
    for (final seat in record.seatingSnapshot) {
      rowsByIndex.putIfAbsent(seat.row, () => []).add(seat);
    }
    final sortedRows = rowsByIndex.keys.toList()..sort();
    for (final list in rowsByIndex.values) {
      list.sort((a, b) => a.col.compareTo(b.col));
    }

    return AdminV2Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _t(
                    'Classroom seating map (${record.seatingSnapshot.length})',
                    '教室座位表（${record.seatingSnapshot.length} 人）',
                  ),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                  ),
                ),
              ),
              AdminV2Pill(
                label: _t('A4 readable grid', 'A4 清晰版面'),
                background: p.tealSoft,
                foreground: p.tealInk,
                fontSize: 10.5,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (sortedRows.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: Text(
                _t(
                  'No classroom seating plan attached to this cover yet. Save cover from Planner with a seating plan to include student names & seat numbers automatically.',
                  '此代課單尚未附加座位表。從教師行事曆建立代課時將自動帶入班級座位表。',
                ),
                style: TextStyle(fontSize: 12, color: p.inkMuted, height: 1.4),
              ),
            )
          else ...[
            Center(
              child: AdminV2Pill(
                label: _t('FRONT OF ROOM / BOARD', '教室前方／黑板'),
                background: p.tealSoft,
                foreground: p.tealInk,
                fontSize: 10,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              ),
            ),
            const SizedBox(height: 8),
            for (final rowKey in sortedRows) ...[
              Row(
                children: [
                  for (var i = 0; i < rowsByIndex[rowKey]!.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: attSvc == null || !attSvc.hasAccess
                            ? null
                            : () => _reportCoverAttendance(
                                  attSvc,
                                  record,
                                  presetStudentName:
                                      rowsByIndex[rowKey]![i].studentName,
                                  presetStudentCode:
                                      rowsByIndex[rowKey]![i].studentCode,
                                ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: p.surfaceMuted,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '#${rowsByIndex[rowKey]![i].seatNo}',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: p.teal,
                                ),
                              ),
                              Text(
                                rowsByIndex[rowKey]![i].studentName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
            ],
            Text(
              _t(
                'Tip: tap any seated student to report late/absent directly as yourself.',
                '提示：點選座位上的學生即可直接以您的帳號回報遲到或缺席。',
              ),
              style: TextStyle(fontSize: 11, color: p.inkMuted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAttendanceAndOfficialCard(
    AdminV2Palette p,
    CoverRequestService coverSvc,
    AttendanceFollowUpService? attSvc,
    CoverRequestRecord record,
    List<AttendanceFollowUpRecord> lessonAttendance, {
    required bool isOfficeOrOwner,
  }) {
    return AdminV2Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _t('Cover attendance & register', '代課點名與官方登錄狀態'),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                  ),
                ),
              ),
              AdminV2Pill(
                label: record.officialAttendanceSubmitted
                    ? _t('Officially submitted', '已登錄官方系統')
                    : _t('Reported only', '僅課堂回報'),
                background: record.officialAttendanceSubmitted
                    ? p.greenBg
                    : p.amberBg,
                foreground: record.officialAttendanceSubmitted
                    ? p.greenInk
                    : p.amberInk,
                fontSize: 10.5,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _t(
              'Cover teachers report as themselves; Office or the original teacher submits to the separate official school register.',
              '代課教師以本人帳號回報；由教務處或原任課教師登錄校內官方系統，避免重複申報。',
            ),
            style: TextStyle(fontSize: 11.5, color: p.inkMuted, height: 1.35),
          ),
          if (attSvc != null && attSvc.hasAccess) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('handover-attendance-student-input'),
                    controller: _studentNameCtrl,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: _t('Student name...', '輸入學生姓名...'),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                DropdownButton<LessonAttendanceStatus>(
                  value: _reportStatus,
                  underline: const SizedBox.shrink(),
                  items: [
                    DropdownMenuItem(
                      value: LessonAttendanceStatus.absent,
                      child: Text(_t('Absent', '缺席')),
                    ),
                    DropdownMenuItem(
                      value: LessonAttendanceStatus.late,
                      child: Text(_t('Late', '遲到')),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _reportStatus = v);
                  },
                ),
                const SizedBox(width: 6),
                FilledButton(
                  key: const ValueKey('handover-report-attendance-btn'),
                  onPressed: _reportingAttendance
                      ? null
                      : () => _reportCoverAttendance(attSvc, record),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.teal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  child: Text(_t('Report', '回報')),
                ),
              ],
            ),
          ],
          if (lessonAttendance.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final rec in lessonAttendance)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 7, color: p.amber),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${rec.studentDisplayName} · ${rec.status.name.toUpperCase()} (${rec.reportedByName})',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (isOfficeOrOwner) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('handover-official-submitted-btn'),
              onPressed: () => coverSvc.setOfficialAttendanceSubmitted(
                requestKey: record.requestKey,
                submitted: !record.officialAttendanceSubmitted,
              ),
              style: OutlinedButton.styleFrom(
                backgroundColor: record.officialAttendanceSubmitted
                    ? p.greenBg
                    : p.surfaceMuted,
                foregroundColor: record.officialAttendanceSubmitted
                    ? p.greenInk
                    : p.ink,
                side: BorderSide(color: p.border),
              ),
              icon: Icon(
                record.officialAttendanceSubmitted
                    ? Icons.verified_rounded
                    : Icons.assignment_turned_in_outlined,
                size: 16,
              ),
              label: Text(
                record.officialAttendanceSubmitted
                    ? _t(
                        'Officially submitted by ${record.officialSubmittedByName ?? 'Staff'}',
                        '已由 ${record.officialSubmittedByName ?? '行政'} 登錄官方點名',
                      )
                    : _t(
                        'Mark officially submitted to school register',
                        '標記已登錄校內官方點名系統',
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHandbackCard(
    AdminV2Palette p,
    CoverRequestService coverSvc,
    CoverRequestRecord record,
  ) {
    return AdminV2Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _t('Post-lesson handback note', '代課後簡短回報'),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            _t(
              'Shared immediately with the original teacher and Academic Affairs.',
              '儲存後即時同步予原任課教師與教務處。',
            ),
            style: TextStyle(fontSize: 11.5, color: p.inkMuted),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('handover-handback-input'),
            controller: _handbackCtrl,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: _t(
                'e.g. Completed pp. 42–43; group 3 needs follow-up next lesson.',
                '例如：已完成第 42–43 頁習題，第三組下次課需再確認。',
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              FilledButton(
                key: const ValueKey('handover-save-handback-btn'),
                onPressed: _savingHandback
                    ? null
                    : () => _saveHandback(coverSvc, record),
                style: FilledButton.styleFrom(
                  backgroundColor: p.teal,
                  foregroundColor: Colors.white,
                ),
                child: Text(_t('Save handback', '儲存課後回報')),
              ),
              if (record.hasHandback) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _t(
                      'Last saved by ${record.handbackByName ?? 'Staff'}',
                      '最後回報：${record.handbackByName ?? '教職員'}',
                    ),
                    style: TextStyle(fontSize: 11, color: p.greenInk),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _briefBlock(
    AdminV2Palette p, {
    required String title,
    required String body,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: p.teal,
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.surfaceMuted,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: p.border),
          ),
          child: Text(
            body,
            style: TextStyle(fontSize: 12.5, color: p.ink, height: 1.4),
          ),
        ),
      ],
    );
  }
}
