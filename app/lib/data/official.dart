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
    return {
      for (final p in products)
        if (m.match(p.name).$1 case final o?) p.id: o, // ignore: use_null_aware_elements
    };
  }

  /// [link] away from the screen (5000 names).
  static Future<Map<String, OfficialPrice>> linkInBackground(List<OfficialPrice> list, List<Product> products) =>
      compute((a) => link(a.$1, a.$2), (list, products));
}
