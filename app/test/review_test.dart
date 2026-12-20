// The owner's review (REVIEW=dir with db.json, lines.json): each supplier's
// lines against the real catalogue, as the app would publish them, and the
// lines the matcher cannot decide: review.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmamarche/core/supplier_file.dart';
import 'package:pharmamarche/data/models.dart';

void main() {
  test('review', () {
    final dir = Platform.environment['REVIEW'];
    if (dir == null) return;
    final db = jsonDecode(File('$dir/db.json').readAsStringSync()) as Map<String, dynamic>;
    final files = (jsonDecode(File('$dir/lines.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
    final products = [for (final p in db['products'] as List) Product(p[0] as String, p[1] as String)];
    final byKey = {for (final p in products) SupplierFile.key(p.name): p};
    final links = <String, Set<String>>{};
    for (final l in db['links'] as List) {
      links.putIfAbsent(l[0] as String, () => {}).add(l[1] as String);
    }
    // the published suppliers first: their names are in the catalogue already
    final order = <String>[];
    for (final s in ['ESMV', 'SOMAPHAR', 'CHIVA MEDICAL', 'ORIGIN PH', for (final f in files) f['supplier'] as String]) {
      if (!order.contains(s)) order.add(s);
    }
    final items = <Map<String, dynamic>>[];
    var v = 0;
    for (final s in order) {
      final m = NameMatcher<Product>(products);
      final seen = <String>{};
      final added = <Product>[];
      var auto = 0, fresh = 0, ask = 0;
      for (final f in files.reversed.where((f) => f['supplier'] == s)) {
        for (final l in (f['lines'] as List).cast<List>()) {
          final name = l[0] as String;
          final k = SupplierFile.key(name);
          if (!seen.add(k) || (links[s]?.contains(k) ?? false) || byKey.containsKey(k)) continue;
          final (p, cands) = m.match(name);
          if (p != null) {
            auto++;
          } else if (cands.isNotEmpty) {
            ask++;
            items.add({
              'i': items.length,
              's': s,
              'n': name,
              'pr': l[1],
              'c': [
                for (final c in cands) {'id': c.id, 'n': c.name},
              ],
            });
          } else {
            fresh++;
            final np = Product('v${v++}', name);
            added.add(np);
            byKey[k] = np;
          }
        }
      }
      products.addAll(added);
      stdout.writeln('$s: auto $auto, ask $ask, new $fresh');
    }
    File('$dir/review.json').writeAsStringSync(jsonEncode(items));
    stdout.writeln('items: ${items.length}');
  });
}
