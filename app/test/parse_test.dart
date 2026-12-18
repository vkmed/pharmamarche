import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmamarche/core/supplier_file.dart';
import 'package:pharmamarche/data/models.dart';

void main() {
  test('a supplier PDF reads into priced lines', () {
    final f = File(Platform.environment['PDF'] ?? '');
    if (!f.existsSync()) return;
    final lines = SupplierFile.readPdf(f.readAsBytesSync());
    stdout.writeln('${lines.length} lines');
    for (final l in lines.take(8)) {
      stdout.writeln('${l.name} | ${l.price}');
    }
    expect(lines, isNotEmpty);
  });

  test('two suppliers\' names for one medicine match', () {
    final m = NameMatcher<Product>(const [
      Product('1', 'PARACETAMOL 500MG CP B/20'),
      Product('2', 'PARACETAMOL 120MG/5ML SIROP'),
      Product('3', 'AMOXICILLINE 500MG GELULE B/12'),
    ]);
    expect(m.match('PARACETAMOL 500 MG COMPRIME BT 20').$1?.id, '1');
    expect(m.match('Paracetamol sirop 120mg/5ml').$1?.id, '2');
    expect(m.match('IBUPROFENE 400MG').$1, isNull);
  });
}
