import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmamarche/data/catalog.dart';
import 'package:pharmamarche/data/models.dart';
import 'package:pharmamarche/data/official.dart';

void main() {
  test('the sale price: + 25 % up to 200, + 15 % above', () {
    expect(saleFromCost(50.8), 64);
    expect(saleFromCost(60.8), 76);
    expect(saleFromCost(200), 250);
    expect(saleFromCost(400), 460);
  });

  test('the list reads, with no medicine twice', () {
    final list = Officials.parse(File(Officials.asset).readAsStringSync());
    expect(list.length, greaterThan(3000));
    expect(list.map((o) => o.label.toUpperCase()).toSet().length, list.length);
  });

  test('catalogue names find their entry', () {
    final list = Officials.parse(File(Officials.asset).readAsStringSync());
    final links = Officials.link(list, const [Product('a', 'AMEP 10 CP B/28'), Product('b', 'ACARILBIAL SOLUTION'), Product('c', 'DOLIMEX MIGRAINE CP')]);
    expect(links['a']?.public, 389);
    expect(links['b']?.public, 196);
    expect(links['c'], isNull);
  });

  test('an entry without its form: taken at its price only', () {
    const list = [OfficialPrice('1', 'PARAX 500', 'PARAX 500', 50, 63), OfficialPrice('2', 'BRANDY Sirop', 'BRANDY Sirop', 100, 125), OfficialPrice('3', 'BRANDY', 'BRANDY', 300, 345)];
    const ps = [Product('cp', 'PARAX 500 CP B/20'), Product('cp2', 'PARAX 500MG COMPRIME'), Product('b', 'BRANDY CP B/30')];
    final l = Officials.link(list, ps, cost: {'cp': 52, 'cp2': 160, 'b': 290});
    expect(l['cp']?.id, '1'); // 52 ≈ 50
    expect(l['cp2'], isNull); // 160 is another pack, not this entry
    expect(l['b']?.id, '3'); // the tablets are not the syrup; 290 ≈ 300
  });

  test('the state price is the sale price; else the rule', () {
    final c = Catalog()..official = {'a': const OfficialPrice('1', 'X', 'X', 217.56, 272)};
    expect(c.saleOf('a', 217.56), 272);
    expect(c.saleOf('b', 50.8), 64);
  });

  // CATALOG=db.json (products [id, name, …]): how many find an entry
  test('the whole catalogue', () {
    final f = Platform.environment['CATALOG'];
    if (f == null) return;
    final list = Officials.parse(File(Officials.asset).readAsStringSync());
    final ps = [for (final p in (jsonDecode(File(f).readAsStringSync())['products'] as List).cast<List>()) Product(p[0] as String, p[1] as String)];
    final t = DateTime.now();
    final links = Officials.link(list, ps);
    final out = [for (final p in ps) if (links[p.id] case final o?) [p.name, o.label, o.wholesale, o.public]];
    File('${File(f).parent.path}/official_links.json').writeAsStringSync(jsonEncode(out));
    // ignore: avoid_print
    print('${links.length} / ${ps.length} in ${DateTime.now().difference(t).inMilliseconds} ms');
  });
}
