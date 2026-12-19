import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/store.dart';
import 'catalog.dart';
import 'models.dart';
import 'repo.dart';

class CartLine {
  final String productId;
  double qty;
  String? supplierId; // chosen by hand for this order only (null: the rule)
  CartLine(this.productId, this.qty);
}

/// The order being made: medicines and quantities; each goes to the supplier
/// the rule (or the pharmacist) chose.
class Cart extends ChangeNotifier {
  final Catalog catalog;
  final Map<String, CartLine> lines = {};
  Cart(this.catalog) {
    catalog.addListener(notifyListeners);
    _restore();
  }

  // the order being made stays on the phone (closed app, no internet)
  String get _storeName => 'cart-${Repo.uid}';
  Timer? _saving;
  bool _restored = false;

  Future<void> _restore() async {
    final kept = await Store.read(_storeName);
    if (kept is List && lines.isEmpty) {
      for (final l in kept.cast<Map<String, dynamic>>()) {
        lines[l['p'] as String] = CartLine(l['p'] as String, (l['q'] as num).toDouble())..supplierId = l['s'] as String?;
      }
    }
    _restored = true;
    addListener(_save);
    if (lines.isNotEmpty) notifyListeners();
  }

  void _save() {
    if (!_restored) return;
    _saving?.cancel();
    _saving = Timer(const Duration(milliseconds: 400), () {
      Store.write(_storeName, [
        for (final l in lines.values) {'p': l.productId, 'q': l.qty, 's': l.supplierId},
      ]);
    });
  }

  @override
  void dispose() {
    _saving?.cancel();
    super.dispose();
  }

  double qtyOf(String productId) => lines[productId]?.qty ?? 0;
  int get count => lines.length;
  bool get isEmpty => lines.isEmpty;

  void add(String productId, [double by = 1]) {
    final l = lines.putIfAbsent(productId, () => CartLine(productId, 0));
    l.qty += by;
    if (l.qty <= 0) lines.remove(productId);
    notifyListeners();
  }

  void setQty(String productId, double qty) {
    if (qty <= 0) {
      lines.remove(productId);
    } else {
      lines.putIfAbsent(productId, () => CartLine(productId, 0)).qty = qty;
    }
    notifyListeners();
  }

  void setSupplier(String productId, String? supplierId) {
    lines[productId]?.supplierId = supplierId;
    notifyListeners();
  }

  void clear() {
    lines.clear();
    notifyListeners();
  }

  Offer? offerOf(CartLine l) => (l.supplierId == null ? null : catalog.offer(l.productId, l.supplierId!)) ?? catalog.choose(l.productId);

  /// The lines by supplier (null: no supplier has it any more).
  Map<String?, List<CartLine>> bySupplier() {
    final out = <String?, List<CartLine>>{};
    for (final l in lines.values) {
      out.putIfAbsent(offerOf(l)?.supplierId, () => []).add(l);
    }
    for (final v in out.values) {
      v.sort((a, b) => (catalog.products[a.productId]?.name ?? '').compareTo(catalog.products[b.productId]?.name ?? ''));
    }
    return out;
  }

  /// Each medicine from its cheapest supplier (suggestion 4): the lines that
  /// would change, and what it saves.
  ({int lines, double saves}) get cheaper {
    var n = 0;
    var saves = 0.0;
    for (final l in lines.values) {
      final now = offerOf(l)?.price;
      final best = catalog.cheapest(l.productId);
      if (now != null && best?.price != null && best!.price! < now) {
        n++;
        saves += (now - best.price!) * l.qty;
      }
    }
    return (lines: n, saves: saves);
  }

  void applyCheapest() {
    for (final l in lines.values) {
      final now = offerOf(l)?.price;
      final best = catalog.cheapest(l.productId);
      if (now != null && best?.price != null && best!.price! < now) l.supplierId = best.supplierId;
    }
    notifyListeners();
  }

  double get total {
    var t = 0.0;
    for (final l in lines.values) {
      t += (offerOf(l)?.price ?? 0) * l.qty;
    }
    return t;
  }
}
