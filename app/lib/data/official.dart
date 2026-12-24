import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../core/supplier_file.dart' show Named, NameMatcher;
import 'models.dart';

/// A medicine of the Ministry of Health's price list (owner 2026-12-24: the
/// national register of 01-10-2026, «السعر المعتمد»): its wholesale and
/// public prices.
class OfficialPrice implements Named {
  /// Its number in the list.
  @override
  final String id;

  /// Its name and form, as the matcher reads them.
  @override
  final String name;

  /// Its name as shown.
  final String label;
  final double wholesale, public;
  const OfficialPrice(this.id, this.name, this.label, this.wholesale, this.public);
}

/// The sale price a pharmacy puts on what it buys (owner 2026-12-24, CAPHA's
/// rule): up to 200 the cost + 25 %, above it + 15 %, a whole ouguiya.
double saleFromCost(double cost) => (cost * (cost <= 200 ? 1.25 : 1.15)).roundToDouble();

class Officials {
  static const asset = 'assets/official_prices.json';

  /// The list, from the app itself (no server asked).
  static Future<List<OfficialPrice>> load() async => parse(await rootBundle.loadString(asset));

  static List<OfficialPrice> parse(String json) => [
    for (final r in (jsonDecode(json) as List).cast<List>())
      OfficialPrice('${r[0]}', r[1] as String, r[2] as String, (r[3] as num).toDouble(), (r[4] as num).toDouble()),
  ];

  /// Each medicine of the catalogue the list surely has: medicine → its entry.
  /// One the matcher is not sure of has none (a wrong price is worse than none).
  static Map<String, OfficialPrice> link(List<OfficialPrice> list, Iterable<Product> products) {
    final m = NameMatcher<OfficialPrice>(list);
    final out = <String, OfficialPrice>{};
    final left = <Product>[];
    for (final p in products) {
      final (o, _) = m.match(p.name);
      o == null ? left.add(p) : out[p.id] = o;
    }
    out.addAll(_byBrand(list, left));
    return out;
  }

  static String _key(String s) => s.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  static List<String> _words(String s) => RegExp('[A-Z0-9]+').allMatches(s.toUpperCase()).map((x) => x[0]!).toList();

  /// The names the matcher leaves (owner 2026-12-25: «ACARILBIAL SOLUTION» is
  /// «ACARIL BIAL»): the list's brand name, spaces aside, is how the supplier's
  /// name starts, ending at one of its words. Never a name the list has under
  /// several labs (AMLODIPINE, IBUPROFEN …), never another form, never two.
  static Map<String, OfficialPrice> _byBrand(List<OfficialPrice> list, List<Product> products) {
    final family = <String, int>{};
    for (final o in list) {
      final w = _words(o.label);
      if (w.isNotEmpty) family[w.first] = (family[w.first] ?? 0) + 1;
    }
    final byKey = <String, List<OfficialPrice>>{};
    for (final o in list) {
      final w = _words(o.label);
      if (w.isEmpty || family[w.first]! >= 3) continue;
      final k = _key(o.label.replaceFirst(RegExp(r'\s+(B|FL|F|T)/\s?\S+.*$'), ''));
      if (k.length >= 5) byKey.putIfAbsent(k, () => []).add(o);
    }
    final out = <String, OfficialPrice>{};
    for (final p in products) {
      // the name's ends of words, spaces aside: the longest brand there wins
      final ws = _words(p.name);
      var at = 0;
      List<OfficialPrice>? found;
      final whole = ws.join();
      for (final w in ws) {
        at += w.length;
        if (byKey[whole.substring(0, at)] case final c?) found = c;
      }
      if (found == null || found.length != 1) continue;
      final o = found.single;
      final (a, b) = (NameMatcher.formOf(p.name), NameMatcher.formOf(o.name));
      if (a != null && b != null && a != b) continue;
      if (NameMatcher.clash(p.name, o.name)) continue; // another box or strength
      out[p.id] = o;
    }
    return out;
  }

  /// [link] away from the screen (5000 names).
  static Future<Map<String, OfficialPrice>> linkInBackground(List<OfficialPrice> list, List<Product> products) =>
      compute((a) => link(a.$1, a.$2), (list, products));
}
