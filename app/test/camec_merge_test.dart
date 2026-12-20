// CAMEC's medicines against the other products, those no supplier has too
// (CAMEC=dir with db.json): merge.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmamarche/core/supplier_file.dart';
import 'package:pharmamarche/data/models.dart';

void main() {
  test('camec merge', () {
    final dir = Platform.environment['CAMEC'];
    if (dir == null) return;
    final all = (jsonDecode(File('$dir/db.json').readAsStringSync())['products'] as List).cast<List>();
    final others = [
      for (final p in all)
        if (p[3] != true) Product(p[0] as String, p[1] as String),
    ];
    final m = NameMatcher<Product>(others);
    final out = [];
    for (final p in all) {
      if (p[3] != true || p[2] == true) continue; // a CAMEC one no supplier has
      final (hit, cands) = m.match(p[1] as String);
      out.add({'id': p[0], 'n': p[1], 'p': hit == null ? null : [hit.id, hit.name], 'c': [for (final c in cands.take(3)) [c.id, c.name]]});
    }
    File('$dir/merge.json').writeAsStringSync(jsonEncode(out));
  });
}
