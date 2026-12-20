// The national register (REGISTRY=dir with db.json, reg.json): each entry
// against the catalogue, as match.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmamarche/core/supplier_file.dart';
import 'package:pharmamarche/data/models.dart';

void main() {
  test('registry', () {
    final dir = Platform.environment['REGISTRY'];
    if (dir == null) return;
    final db = jsonDecode(File('$dir/db.json').readAsStringSync()) as Map<String, dynamic>;
    final reg = (jsonDecode(File('$dir/reg.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
    final products = [
      for (final p in db['products'] as List)
        if (p[2] == true) Product(p[0] as String, p[1] as String),
    ];
    final m = NameMatcher<Product>(products);
    final out = [];
    for (final r in reg) {
      final name = '${r['n']} ${r['f']}';
      final (p, cands) = m.match(name);
      out.add({
        'q': name,
        'p': p == null ? null : [p.id, p.name],
        'c': [
          for (final c in cands.take(3)) [c.id, c.name],
        ],
      });
    }
    File('$dir/match.json').writeAsStringSync(jsonEncode(out));
  });
}
