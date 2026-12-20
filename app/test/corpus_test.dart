// Reads every supplier PDF of the owner's corpus (CORPUS=files.json) with the
// app's own reader, and writes their lines (OUT): the material the matcher
// is studied and tested on. Without CORPUS it does nothing.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmamarche/core/supplier_file.dart';

void main() {
  test('corpus', () {
    final f = File(Platform.environment['CORPUS'] ?? '');
    if (!f.existsSync()) return;
    final files = (jsonDecode(f.readAsStringSync()) as List).cast<Map<String, dynamic>>();
    final out = <Map<String, dynamic>>[];
    for (final e in files) {
      final lines = SupplierFile.readPdf(File(e['file'] as String).readAsBytesSync());
      stdout.writeln('${e['supplier']} | ${e['name']} | ${lines.length}');
      out.add({
        ...e,
        'lines': [
          for (final l in lines) [l.name, l.price],
        ],
      });
    }
    File(Platform.environment['OUT']!).writeAsStringSync(jsonEncode(out));
  }, timeout: const Timeout(Duration(minutes: 10)));
}
