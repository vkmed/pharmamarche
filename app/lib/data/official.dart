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
  ///
  /// [cost]: what suppliers sell each medicine at. An entry of the list that
  /// does not say its form (owner 2026-12-25: «ليس لها تعريف … قارن») is taken
  /// for a medicine that says one only when the prices agree: PARACETAMOL CP at
  /// 50 is the list's PARACETAMOL at 50.
  static Map<String, OfficialPrice> link(List<OfficialPrice> list, Iterable<Product> products, {Map<String, double> cost = const {}}) {
    final m = NameMatcher<OfficialPrice>(list);
    final out = <String, OfficialPrice>{};
    final left = <Product>[];
    for (final p in products) {
      final (o, cands) = m.match(p.name);
      if (o != null && _fits(p, o, cost[p.id])) {
        out[p.id] = o;
        continue;
      }
      // the list's entries without a form, among those the matcher could not
      // decide: the one at the supplier's price
      final c = cost[p.id];
      final near = [
        for (final x in [?o, ...cands])
          if (c != null && NameMatcher.formOf(x.name) == null && _near(c, x.wholesale)) x,
      ];
      if (near.length == 1) {
        out[p.id] = near.single;
      } else {
        left.add(p);
      }
    }
    out.addAll(_byBrand(list, left, cost));
    return out;
  }

  /// Supplier's price and the list's wholesale price close enough (a supplier
  /// sells a little above or below it).
  static bool _near(double cost, double wholesale) => wholesale > 0 && cost / wholesale >= 0.85 && cost / wholesale <= 1.18;

  /// A medicine that says its form, an entry that does not: only at its price.
  static bool _fits(Product p, OfficialPrice o, double? cost) {
    if (NameMatcher.formOf(o.name) != null || NameMatcher.formOf(p.name) == null) return true;
    return cost == null || _near(cost, o.wholesale);
  }

  static String _key(String s) => s.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  static List<String> _words(String s) => RegExp('[A-Z0-9]+').allMatches(s.toUpperCase()).map((x) => x[0]!).toList();

  /// The names the matcher leaves (owner 2026-12-25: «ACARILBIAL SOLUTION» is
  /// «ACARIL BIAL»): the list's brand name, spaces aside, is how the supplier's
  /// name starts, ending at one of its words. Never a name the list has under
  /// several labs (AMLODIPINE, IBUPROFEN …), never another form, never two.
  static Map<String, OfficialPrice> _byBrand(List<OfficialPrice> list, List<Product> products, Map<String, double> cost) {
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
      if (found == null) continue;
      final ok = [
        for (final o in found)
          if (_formsAgree(p, o) && _fits(p, o, cost[p.id])) o,
      ];
      // several entries of one name (forms the list does not say): the price says which
      final c = cost[p.id];
      final pick = ok.length == 1 ? ok : [for (final o in ok) if (c != null && _near(c, o.wholesale)) o];
      if (pick.length == 1) out[p.id] = pick.single;
    }
    return out;
  }

  static bool _formsAgree(Product p, OfficialPrice o) {
    final (a, b) = (NameMatcher.formOf(p.name), NameMatcher.formOf(o.name));
    return a == null || b == null || a == b;
  }

  /// [link] away from the screen (5000 names).
  static Future<Map<String, OfficialPrice>> linkInBackground(List<OfficialPrice> list, List<Product> products, Map<String, double> cost) =>
      compute((a) => link(a.$1, a.$2, cost: a.$3), (list, products, cost));
}
