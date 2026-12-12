import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../core/app_config.dart';

class ReportExportTable {
  const ReportExportTable({
    required this.title,
    required this.dateRangeLabel,
    required this.summaryPairs,
    required this.headers,
    required this.rows,
  });

  final String title;
  final String dateRangeLabel;
  final List<(String, String)> summaryPairs;
  final List<String> headers;
  final List<List<String>> rows;
}

class ReportExportService {
  const ReportExportService();

  static String _escapeCsv(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  String buildCsv(ReportExportTable table, {DateTime? generatedAt}) {
    final ts = DateFormat('yyyy-MM-dd HH:mm:ss')
        .format((generatedAt ?? DateTime.now()).toLocal());
    final buf = StringBuffer();

    buf.writeln(_escapeCsv('${AppConfig.appName} — ${AppConfig.tagline}'));
    buf.writeln('${_escapeCsv('Report')},${_escapeCsv(table.title)}');
    buf.writeln('${_escapeCsv('Date Range')},${_escapeCsv(table.dateRangeLabel)}');
    buf.writeln('${_escapeCsv('Generated At')},${_escapeCsv(ts)}');
    buf.writeln();

    if (table.summaryPairs.isNotEmpty) {
      buf.writeln('${_escapeCsv('Summary Metric')},${_escapeCsv('Value')}');
      for (final pair in table.summaryPairs) {
        buf.writeln('${_escapeCsv(pair.$1)},${_escapeCsv(pair.$2)}');
      }
      buf.writeln();
    }

    buf.writeln(table.headers.map(_escapeCsv).join(','));
    if (table.rows.isEmpty) {
      buf.writeln(_escapeCsv('No records for selected period'));
    } else {
      for (final row in table.rows) {
        buf.writeln(row.map(_escapeCsv).join(','));
      }
    }
    return buf.toString();
  }

  Future<Uint8List> buildPdf(
    ReportExportTable table, {
    DateTime? generatedAt,
  }) async {
    final ts = DateFormat('yyyy-MM-dd HH:mm')
        .format((generatedAt ?? DateTime.now()).toLocal());
    final doc = pw.Document();

    String pdfSafe(String input) => input.replaceAll('₹', 'INR ');

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    AppConfig.appName,
                    style: pw.TextStyle(
                      fontSize: 20,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromInt(0xFF0F2744),
                    ),
                  ),
                  pw.Text(
                    AppConfig.tagline,
                    style: const pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    pdfSafe(table.title),
                    style: pw.TextStyle(
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    'Range: ${pdfSafe(table.dateRangeLabel)}',
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                  ),
                  pw.Text(
                    'Generated: $ts',
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                  ),
                ],
              ),
            ],
          ),
          pw.Divider(height: 20),
          if (table.summaryPairs.isNotEmpty) ...[
            pw.Wrap(
              spacing: 12,
              runSpacing: 8,
              children: table.summaryPairs
                  .map(
                    (pair) => pw.Container(
                      padding: const pw.EdgeInsets.all(8),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: PdfColors.grey300),
                        borderRadius: pw.BorderRadius.circular(4),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            pdfSafe(pair.$1),
                            style: const pw.TextStyle(
                              fontSize: 8,
                              color: PdfColors.grey700,
                            ),
                          ),
                          pw.Text(
                            pdfSafe(pair.$2),
                            style: pw.TextStyle(
                              fontSize: 11,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
            pw.SizedBox(height: 16),
          ],
          if (table.rows.isEmpty)
            pw.Container(
              padding: const pw.EdgeInsets.all(16),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300),
              ),
              child: pw.Text('No records available for the selected date range.'),
            )
          else
            pw.TableHelper.fromTextArray(
              headers: table.headers.map(pdfSafe).toList(),
              data: table.rows
                  .map((r) => r.map(pdfSafe).toList())
                  .toList(),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 9,
              ),
              headerDecoration: pw.BoxDecoration(
                color: PdfColor.fromInt(0xFF0F2744),
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 5,
              ),
            ),
        ],
      ),
    );

    return doc.save();
  }

  Future<void> shareCsv(ReportExportTable table, String fileName) async {
    final csv = buildCsv(table);
    final bytes = Uint8List.fromList(utf8.encode(csv));
    final file = XFile.fromData(
      bytes,
      mimeType: 'text/csv',
      name: fileName,
    );
    await Share.shareXFiles([file], subject: '${AppConfig.appName} - ${table.title}');
  }

  Future<void> sharePdf(ReportExportTable table, String fileName) async {
    final bytes = await buildPdf(table);
    final file = XFile.fromData(
      bytes,
      mimeType: 'application/pdf',
      name: fileName,
    );
    await Share.shareXFiles([file], subject: '${AppConfig.appName} - ${table.title}');
  }
}

