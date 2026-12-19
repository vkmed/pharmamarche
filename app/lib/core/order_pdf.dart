import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'whatsapp.dart' show WhatsApp, money;

/// One supplier's part of an order, for the PDF.
class PdfPart {
  final String supplier;
  final List<(String name, double qty, double? price)> lines;
  const PdfPart(this.supplier, this.lines);
  double get total => lines.fold(0, (t, l) => t + (l.$3 ?? 0) * l.$2);
}

/// The order as a PDF to print or share (owner 2026-12-19, suggestion 10):
/// one table per supplier, its total under it, the whole total at the end.
Future<Uint8List> orderPdf({required ByteData font, required String pharmacy, required DateTime at, required List<PdfPart> parts}) {
  final f = pw.Font.ttf(font);
  final theme = pw.ThemeData.withFont(base: f, bold: f);
  const blue = PdfColor.fromInt(0xFF3B6CF6);
  const grey = PdfColor.fromInt(0xFF7A8194);
  const line = PdfColor.fromInt(0xFFE2E6F0);
  final date = '${at.day}/${at.month}/${at.year}  ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  final total = parts.fold<double>(0, (t, p) => t + p.total);

  pw.Widget cell(String s, {bool head = false, bool ltr = false, pw.TextAlign align = pw.TextAlign.right}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    child: pw.Text(
      s,
      textDirection: ltr ? pw.TextDirection.ltr : pw.TextDirection.rtl,
      textAlign: align,
      style: pw.TextStyle(fontSize: head ? 10 : 9.5, color: head ? PdfColors.white : PdfColors.black, fontWeight: head ? pw.FontWeight.bold : null),
    ),
  );

  final doc = pw.Document(theme: theme, title: 'طلبية $date');
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: pw.TextDirection.rtl,
      margin: const pw.EdgeInsets.all(28),
      header: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('طلبية — صيدلية $pharmacy', style: pw.TextStyle(fontSize: 16, color: blue)),
              pw.Text(
                date,
                textDirection: pw.TextDirection.ltr,
                style: const pw.TextStyle(fontSize: 10, color: grey),
              ),
            ],
          ),
          pw.Divider(color: line),
        ],
      ),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.center,
        child: pw.Text('PharmaMarché · ${ctx.pageNumber}/${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: grey)),
      ),
      build: (ctx) => [
        for (final p in parts) ...[
          pw.SizedBox(height: 8),
          pw.Text(p.supplier, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Table(
            border: pw.TableBorder.all(color: line, width: 0.6),
            // a table is not mirrored: the medicine written last stands on the right
            columnWidths: const {0: pw.FlexColumnWidth(2), 1: pw.FlexColumnWidth(1.8), 2: pw.FlexColumnWidth(1.3), 3: pw.FlexColumnWidth(6)},
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: blue),
                children: [cell('المجموع', head: true), cell('السعر', head: true), cell('الكمية', head: true), cell('الدواء', head: true)],
              ),
              for (final l in p.lines)
                pw.TableRow(
                  children: [
                    cell(money(l.$3 == null ? null : l.$3! * l.$2), ltr: true, align: pw.TextAlign.center),
                    cell(money(l.$3), ltr: true, align: pw.TextAlign.center),
                    cell('(${WhatsApp.qty(l.$2)})', ltr: true, align: pw.TextAlign.center),
                    cell(l.$1, ltr: true, align: pw.TextAlign.right),
                  ],
                ),
            ],
          ),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            color: const PdfColor.fromInt(0xFFEAF0FE),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('مجموع الطلبية (${p.lines.length} صنف)', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5)),
                pw.Text(
                  '${money(p.total)} أوقية',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5, color: blue),
                ),
              ],
            ),
          ),
        ],
        pw.SizedBox(height: 14),
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: blue),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('المجموع الكلي (${parts.length} موردين)', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
              pw.Text(
                '${money(total)} أوقية',
                style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: blue),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  return doc.save();
}
