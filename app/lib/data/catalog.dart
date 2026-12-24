import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/store.dart';
import 'models.dart';
import 'official.dart';
import 'outbox.dart';
import 'repo.dart';

/// The whole catalogue in memory (search is instant), and the pharmacy's
/// choices: which supplier each medicine is taken from.
class Catalog extends ChangeNotifier {
  Map<String, Supplier> suppliers = {};
  Map<String, Product> products = {};
  Map<String, List<Offer>> offersOf = {}; // product → its suppliers' offers
  Map<String, PriceList> lastLists = {};
  List<String> rank = []; // preferred suppliers, first is best

  /// CAMEC's medicines (owner 2026-12-20: the state's, «Monopole»), each with
  /// its lab; all of them, those no supplier has too.
  Map<String, String?> camec = {};
  List<Product> camecSorted = [];

  /// The Ministry's price of each medicine its list surely has (owner
  /// 2026-12-24: «السعر المعتمد»), linked once the catalogue is in.
  Map<String, OfficialPrice> official = {};
  static List<OfficialPrice>? _officialList;
  int _officialFor = -1;

  /// The pharmacy's favourites: told when a supplier brings one.
  Set<String> watches = {};

  /// The shortages list (owner 2026-12-20: suggestion 2): medicine → quantity.
  Map<String, double> shortages = {};
  Map<String, String> productPref = {}; // medicine → its supplier
  List<Product> sorted = [];

  /// What the pharmacy paid last for each medicine it ordered.
  Map<String, ({double price, String? supplierId})> lastBought = {};

  /// When the pharmacist last saw the suppliers' new lists (suggestion 7).
  DateTime? listsSeenAt;
  bool loading = false;
  Object? error;

  /// Shown from the phone's copy: the server could not be reached (owner
  /// 2026-12-19: «يعمل بدون النت»).
  bool offline = false;

  /// When the copy shown came from the server.
  DateTime? fetchedAt;

  /// The medicines' names folded once (search ran fold() on 4000 names at
  /// each letter typed).
  final Map<String, String> _folded = {};

  String get _storeName => 'catalog-${Repo.uid}';

  /// At once from the phone's copy, then from the server; without the
  /// internet the copy stays (and says so).
  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    if (products.isEmpty) {
      final kept = await Store.read(_storeName);
      if (kept is Map<String, dynamic> && kept['raw'] is Map<String, dynamic>) {
        try {
          await _apply(kept['raw'] as Map<String, dynamic>);
          fetchedAt = DateTime.tryParse(kept['at'] as String? ?? '');
          notifyListeners();
        } catch (e) {
          debugPrint('catalog copy: $e');
        }
      }
    }
    try {
      await Outbox.flush();
      final raw = await Repo.catalogRaw();
      await _apply(raw);
      offline = false;
      fetchedAt = DateTime.now();
      unawaited(Store.write(_storeName, {'at': fetchedAt!.toIso8601String(), 'raw': raw}));
    } catch (e) {
      debugPrint('catalog: $e');
      if (products.isEmpty) {
        error = e;
      } else {
        offline = true;
      }
    }
    loading = false;
    notifyListeners();
  }

  Future<void> _apply(Map<String, dynamic> raw) async {
    List<Map<String, dynamic>> rows(String k) => (raw[k] as List).cast<Map<String, dynamic>>();
    suppliers = {for (final r in rows('suppliers')) r['id'] as String: Supplier.fromJson(r)};
    final data = raw['data'] as Map<String, dynamic>;
    products = {for (final p in (data['products'] as List).cast<List>()) p[0] as String: Product(p[0] as String, p[1] as String)};
    offersOf = {};
    for (final o in (data['offers'] as List).cast<List>()) {
      final sid = o[0] as String;
      if (!(suppliers[sid]?.active ?? false)) continue;
      offersOf.putIfAbsent(o[1] as String, () => []).add(Offer(sid, o[1] as String, o[2] as String, (o[3] as num?)?.toDouble(), isNew: o[4] as bool? ?? false, manual: o.length > 5 && o[5] == true));
    }
    camec = {for (final c in ((data['camec'] as List?) ?? const []).cast<List>()) c[0] as String: c[1] as String?};
    watches = {for (final r in (raw['watches'] as List? ?? const []).cast<Map<String, dynamic>>()) r['product_id'] as String};
    shortages = {for (final r in (raw['shortages'] as List? ?? const []).cast<Map<String, dynamic>>()) r['product_id'] as String: (r['qty'] as num).toDouble()};
    lastLists = {};
    for (final r in rows('lists')) {
      lastLists.putIfAbsent(
        r['supplier_id'] as String,
        () => PriceList(
          r['supplier_id'] as String,
          r['file_name'] as String? ?? '',
          r['line_count'] as int? ?? 0,
          DateTime.parse(r['uploaded_at'] as String).toLocal(),
        ),
      );
    }
    rank = [for (final r in rows('rank')) r['supplier_id'] as String];
    productPref = {for (final r in rows('prefs')) r['product_id'] as String: r['supplier_id'] as String};
    lastBought = {};
    for (final o in [...await Outbox.pendingOrders(), ...rows('orders')]) {
      // newest order first: its price is the one kept
      for (final l in (o['order_lines'] as List).cast<Map<String, dynamic>>()) {
        final pid = l['product_id'] as String?;
        final price = (l['price'] as num?)?.toDouble();
        if (pid != null && price != null && price > 0) lastBought.putIfAbsent(pid, () => (price: price, supplierId: l['supplier_id'] as String?));
      }
    }
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getString('lists_seen_at');
    listsSeenAt = seen == null ? null : DateTime.tryParse(seen);
    if (listsSeenAt == null) {
      // the first time: nothing is «new» yet
      listsSeenAt = DateTime.now();
      await prefs.setString('lists_seen_at', listsSeenAt!.toIso8601String());
    }
    _folded.clear();
    for (final p in products.values) {
      _folded[p.id] = fold(p.name);
    }
    sorted = [
      for (final p in products.values)
        if (offersOf.containsKey(p.id)) p,
    ]..sort((a, b) => _folded[a.id]!.compareTo(_folded[b.id]!));
    camecSorted = [
      for (final id in camec.keys)
        if (products[id] != null) products[id]!,
    ]..sort((a, b) => _folded[a.id]!.compareTo(_folded[b.id]!));
    unawaited(_linkOfficial());
  }

  /// What the pharmacy sells [productId] at (owner 2026-12-25: «يجب أن يظهر
  /// سعره … في لائحة الدولة»): the Ministry's public price when its list has
  /// it; only otherwise [saleFromCost] of the supplier's [cost].
  double saleOf(String productId, double cost) => official[productId]?.public ?? saleFromCost(cost);

  /// The Ministry's prices beside the catalogue's medicines (in the
  /// background: the screen does not wait for them).
  Future<void> _linkOfficial() async {
    final mark = products.length ^ offersOf.length;
    if (mark == _officialFor) return;
    _officialFor = mark;
    try {
      final list = _officialList ??= await Officials.load();
      final links = await Officials.linkInBackground(list, products.values.toList());
      // a cost far from the list's price is another box or strength (owner
      // 2026-12-25: CELESTENE INJ B/10 at 369 is not the list's 215 box)
      links.removeWhere((id, o) {
        final costs = [for (final f in offersOf[id] ?? const <Offer>[]) ?f.price];
        if (costs.isEmpty) return false;
        final low = costs.reduce(min);
        return low > o.public * 1.4 || low < o.wholesale * 0.5;
      });
      official = links;
      notifyListeners();
    } catch (e) {
      debugPrint('official prices: $e');
    }
  }

  bool isCamec(String productId) => camec.containsKey(productId);
  bool available(String productId) => offersOf[productId]?.isNotEmpty ?? false;

  /// CAMEC's medicines on show: all, those a supplier has, those none has,
  /// the favourites.
  List<Product> camecFilter(List<Product> list, CamecShow show) => switch (show) {
    CamecShow.all => list,
    CamecShow.fresh => [
      for (final p in list)
        if ((offersOf[p.id] ?? const <Offer>[]).any((o) => o.isNew)) p,
    ],
    CamecShow.available => [
      for (final p in list)
        if (available(p.id)) p,
    ],
    CamecShow.missing => [
      for (final p in list)
        if (!available(p.id)) p,
    ],
    CamecShow.watched => [
      for (final p in list)
        if (watches.contains(p.id)) p,
    ],
  };

  List<Product> get shortageList => [
    for (final id in shortages.keys)
      if (products[id] != null) products[id]!,
  ]..sort((a, b) => (_folded[a.id] ?? '').compareTo(_folded[b.id] ?? ''));

  /// A medicine put on the shortages list, its quantity changed, or taken off (null).
  Future<void> setShortage(String productId, double? qty) async {
    final was = shortages[productId];
    qty == null ? shortages.remove(productId) : shortages[productId] = qty;
    notifyListeners();
    try {
      await Repo.setShortage(productId, qty);
    } catch (e) {
      was == null ? shortages.remove(productId) : shortages[productId] = was;
      notifyListeners();
      rethrow;
    }
  }

  /// A favourite kept or let go (told when it arrives).
  Future<void> toggleWatch(String productId) async {
    final on = !watches.contains(productId);
    on ? watches.add(productId) : watches.remove(productId);
    notifyListeners();
    try {
      await Repo.setWatch(productId, on);
    } catch (e) {
      on ? watches.remove(productId) : watches.add(productId);
      notifyListeners();
      rethrow;
    }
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
    Offer? best;
    for (final o in offersOf[productId] ?? const <Offer>[]) {
      if (best == null || (o.price ?? double.infinity) < (best.price ?? double.infinity)) best = o;
    }
    return best;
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
  List<Product> search(String q, {List<Product>? from}) {
    final all = from ?? sorted;
    final words = fold(q).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return all;
    return [
      for (final p in all)
        if (words.every((_folded[p.id] ?? fold(p.name)).contains)) p,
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

enum CamecShow { all, fresh, available, missing, watched }
