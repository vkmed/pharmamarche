import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'repo.dart';

/// The whole catalogue in memory (search is instant), and the pharmacy's
/// choices: which supplier each medicine is taken from.
class Catalog extends ChangeNotifier {
  Map<String, Supplier> suppliers = {};
  Map<String, Product> products = {};
  Map<String, List<Offer>> offersOf = {}; // product → its suppliers' offers
  Map<String, PriceList> lastLists = {};
  List<String> rank = []; // preferred suppliers, first is best
  Map<String, String> productPref = {}; // medicine → its supplier
  List<Product> sorted = [];

  /// What the pharmacy paid last for each medicine it ordered.
  Map<String, ({double price, String? supplierId})> lastBought = {};

  /// When the pharmacist last saw the suppliers' new lists (suggestion 7).
  DateTime? listsSeenAt;
  bool loading = false;
  Object? error;

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final r = await Future.wait([
        Repo.suppliers(),
        Repo.products(),
        Repo.offers(),
        Repo.lastLists(),
        Repo.supplierRank(),
        Repo.productPrefs(),
        Repo.orders(),
        SharedPreferences.getInstance(),
      ]);
      suppliers = {for (final s in r[0] as List<Supplier>) s.id: s};
      products = {for (final p in r[1] as List<Product>) p.id: p};
      offersOf = {};
      for (final o in r[2] as List<Offer>) {
        if (suppliers[o.supplierId]?.active ?? false) offersOf.putIfAbsent(o.productId, () => []).add(o);
      }
      lastLists = r[3] as Map<String, PriceList>;
      rank = r[4] as List<String>;
      productPref = r[5] as Map<String, String>;
      lastBought = {};
      for (final o in r[6] as List<Map<String, dynamic>>) {
        // newest order first: its price is the one kept
        for (final l in (o['order_lines'] as List).cast<Map<String, dynamic>>()) {
          final pid = l['product_id'] as String?;
          final price = (l['price'] as num?)?.toDouble();
          if (pid != null && price != null && price > 0) lastBought.putIfAbsent(pid, () => (price: price, supplierId: l['supplier_id'] as String?));
        }
      }
      final prefs = r[7] as SharedPreferences;
      final seen = prefs.getString('lists_seen_at');
      listsSeenAt = seen == null ? null : DateTime.tryParse(seen);
      if (listsSeenAt == null) {
        // the first time: nothing is «new» yet
        listsSeenAt = DateTime.now();
        await prefs.setString('lists_seen_at', listsSeenAt!.toIso8601String());
      }
      sorted = [
        for (final p in products.values)
          if (offersOf.containsKey(p.id)) p,
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } catch (e) {
      error = e;
    }
    loading = false;
    notifyListeners();
  }

  /// Medicines ordered before that a supplier now sells cheaper (suggestion 1).
  List<({Product product, double was, String? wasFrom, Offer now})> get priceDrops {
    final out = <({Product product, double was, String? wasFrom, Offer now})>[];
    for (final e in lastBought.entries) {
      final p = products[e.key];
      final c = cheapest(e.key);
      if (p == null || c?.price == null) continue;
      if (c!.price! < e.value.price * 0.98) out.add((product: p, was: e.value.price, wasFrom: e.value.supplierId, now: c));
    }
    out.sort((a, b) => (b.was - b.now.price!).compareTo(a.was - a.now.price!));
    return out;
  }

  /// The suppliers' lists put since the pharmacist last looked (suggestion 7).
  List<PriceList> get freshLists => [
    for (final l in lastLists.values)
      if ((suppliers[l.supplierId]?.active ?? false) && listsSeenAt != null && l.uploadedAt.isAfter(listsSeenAt!)) l,
  ]..sort((a, b) => b.uploadedAt.compareTo(a.uploadedAt));

  Future<void> markListsSeen() async {
    listsSeenAt = DateTime.now();
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString('lists_seen_at', listsSeenAt!.toIso8601String());
  }

  List<Supplier> get activeSuppliers => [
    for (final s in suppliers.values)
      if (s.active) s,
  ]..sort((a, b) => a.name.compareTo(b.name));

  /// The order of choice: this medicine's own supplier, then the preferred
  /// suppliers in their order, then the cheapest.
  Offer? choose(String productId) {
    final offers = offersOf[productId];
    if (offers == null || offers.isEmpty) return null;
    final own = productPref[productId];
    if (own != null) {
      for (final o in offers) {
        if (o.supplierId == own) return o;
      }
    }
    for (final s in rank) {
      for (final o in offers) {
        if (o.supplierId == s) return o;
      }
    }
    return cheapest(productId);
  }

  Offer? cheapest(String productId) {
    final offers = offersOf[productId];
    if (offers == null || offers.isEmpty) return null;
    return ([...offers]..sort((a, b) => (a.price ?? double.infinity).compareTo(b.price ?? double.infinity))).first;
  }

  /// A medicine's offers, the chosen one first, then by price.
  List<Offer> offersSorted(String productId) {
    final c = choose(productId);
    final rest = [
      for (final o in offersOf[productId] ?? const <Offer>[])
        if (o != c) o,
    ]..sort((a, b) => (a.price ?? double.infinity).compareTo(b.price ?? double.infinity));
    return [?c, ...rest];
  }

  /// The medicines on show: one supplier's only, and only the new ones
  /// (owner 2026-12-19: «اختيار شركة واحدة … الأدوية الجديدة»).
  List<Product> filter(List<Product> list, {String? supplierId, bool newOnly = false}) {
    if (supplierId == null && !newOnly) return list;
    bool keep(Product p) {
      if (supplierId == null) return (offersOf[p.id] ?? const <Offer>[]).any((o) => o.isNew);
      final o = offer(p.id, supplierId);
      return o != null && (!newOnly || o.isNew);
    }

    return list.where(keep).toList();
  }

  /// How many medicines [supplierId] has, and how many are new.
  (int, int) countOf(String supplierId) {
    var n = 0, fresh = 0;
    for (final offers in offersOf.values) {
      for (final o in offers) {
        if (o.supplierId == supplierId) {
          n++;
          if (o.isNew) fresh++;
        }
      }
    }
    return (n, fresh);
  }

  int get newCount => offersOf.values.where((os) => os.any((o) => o.isNew)).length;

  Offer? offer(String productId, String supplierId) {
    for (final o in offersOf[productId] ?? const <Offer>[]) {
      if (o.supplierId == supplierId) return o;
    }
    return null;
  }

  static String fold(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[àâä]'), 'a')
      .replaceAll(RegExp('[îï]'), 'i')
      .replaceAll(RegExp('[ôö]'), 'o')
      .replaceAll(RegExp('[ûüù]'), 'u')
      .replaceAll('ç', 'c');

  /// Every word typed is in the name («para 500» finds «PARACETAMOL 500MG»).
  List<Product> search(String q) {
    final words = fold(q).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return sorted;
    return [
      for (final p in sorted)
        if (words.every(fold(p.name).contains)) p,
    ];
  }

  Future<void> saveRank(List<String> ids) async {
    rank = ids;
    notifyListeners();
    await Repo.saveSupplierRank(ids);
  }

  Future<void> setProductPref(String productId, String? supplierId) async {
    if (supplierId == null) {
      productPref.remove(productId);
    } else {
      productPref[productId] = supplierId;
    }
    notifyListeners();
    await Repo.setProductPref(productId, supplierId);
  }
}
