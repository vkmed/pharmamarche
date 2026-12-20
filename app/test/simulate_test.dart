// Publishes the owner's corpus (LINES=lines.json, newest list of each
// supplier) into an empty catalogue, as the admin would without deciding
// anything, and counts what each line becomes: the measure of the matcher.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmamarche/core/supplier_file.dart';
import 'package:pharmamarche/data/models.dart';

void main() {
  test('simulate', () {
    final f = File(Platform.environment['LINES'] ?? '');
    if (!f.existsSync()) return;
    final all = (jsonDecode(f.readAsStringSync()) as List).cast<Map<String, dynamic>>();
    // the newest list of each supplier: the last of its files in the corpus order
    final newest = <String, Map<String, dynamic>>{};
    for (final e in all) {
      final s = e['supplier'] as String;
      if ((e['lines'] as List).length > ((newest[s]?['lines'] as List?)?.length ?? -1) || !newest.containsKey(s)) newest[s] = e;
    }
    final products = <Product>[];
    final byKey = <String, Product>{};
    final out = StringBuffer();
    final choose = StringBuffer();
    final freshOut = StringBuffer();
    var id = 0;
    for (final e in newest.values) {
      final m = NameMatcher<Product>(products);
      var exact = 0, guessed = 0, ask = 0, fresh = 0;
      final seen = <String>{};
      final added = <Product>[];
      for (final l in (e['lines'] as List).cast<List>()) {
        final name = l[0] as String;
        final k = SupplierFile.key(name);
        if (!seen.add(k)) continue;
        if (byKey.containsKey(k)) {
          exact++;
          continue;
        }
        final (p, cands) = m.match(name);
        if (p != null) {
          guessed++;
          out.writeln('${e['supplier']}\t$name\t=>\t${p.name}');
        } else if (cands.isNotEmpty) {
          ask++;
          choose.writeln('${e['supplier']}\t$name\t??\t${cands.map((c) => c.name).join(' | ')}');
        } else {
          fresh++;
          final w = SupplierFile.key(name).split(' ').first;
          final near = [
            for (final q in products)
              if (SupplierFile.key(q.name).split(' ').first == w) q.name,
          ].take(3);
          if (near.isNotEmpty) freshOut.writeln('${e['supplier']}\t$name\t!=\t${near.join(' | ')}');
          final np = Product('${id++}', name);
          added.add(np);
          byKey[k] = np;
        }
      }
      products.addAll(added);
      stdout.writeln('${e['supplier']}: ${seen.length} lines — same name $exact, matched $guessed, asked $ask, new $fresh');
    }
    stdout.writeln('catalogue: ${products.length} medicines');
    final dir = Platform.environment['OUTDIR']!;
    File('$dir/guessed.tsv').writeAsStringSync(out.toString());
    File('$dir/asked.tsv').writeAsStringSync(choose.toString());
    File('$dir/fresh.tsv').writeAsStringSync(freshOut.toString());
  }, timeout: const Timeout(Duration(minutes: 10)));
}
