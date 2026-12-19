import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmamarche/core/order_pdf.dart';

void main() {
  test('an order as a PDF, Arabic included', () async {
    final font = ByteData.sublistView(File('assets/fonts/Cairo-Variable.ttf').readAsBytesSync());
    final bytes = await orderPdf(
      font: font,
      pharmacy: 'النور',
      at: DateTime(2026, 12, 19, 21, 5),
      parts: const [
        PdfPart('ESMV', [('PARACETAMOL 500MG CP B/20', 3, 25), ('AMOXICILLINE 500MG GEL B/12', 2, 61.5)]),
        PdfPart('CHIVA MEDICAL', [('LITACOLD SIROP', 1, 61)]),
      ],
    );
    expect(bytes.length, greaterThan(1000));
    final out = Platform.environment['PDF_OUT'];
    if (out != null) File(out).writeAsBytesSync(bytes);
  });
}
