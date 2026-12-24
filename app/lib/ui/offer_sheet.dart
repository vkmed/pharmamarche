import 'package:flutter/material.dart';

import '../core/whatsapp.dart';
import '../data/catalog.dart';
import '../data/official.dart';

/// A medicine's suppliers and prices; picks one (and can remember it).
/// Returns the supplier chosen, or null.
Future<String?> pickSupplier(BuildContext context, Catalog catalog, String productId, {String? current}) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => ListenableBuilder(
      listenable: catalog,
      builder: (context, _) {
        final p = catalog.products[productId];
        final offers = catalog.offersSorted(productId);
        final chosen = current ?? catalog.choose(productId)?.supplierId;
        final pinned = catalog.productPref[productId];
        final cheapest = catalog.cheapest(productId)?.price;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(p?.name ?? '', style: Theme.of(context).textTheme.titleMedium, textDirection: TextDirection.ltr),
                ),
                if (catalog.official[productId] case final o?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      'السعر المعتمد (وزارة الصحة): ${money(o.public)} · الجملة ${money(o.wholesale)}',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary),
                    ),
                  ),
                for (final o in offers)
                  ListTile(
                    leading: Icon(
                      o.supplierId == chosen ? Icons.radio_button_checked : Icons.radio_button_off,
                      color: o.supplierId == chosen ? Theme.of(context).colorScheme.primary : null,
                    ),
                    title: Text(catalog.suppliers[o.supplierId]?.label ?? '?'),
                    subtitle: Text(o.rawName, textDirection: TextDirection.ltr, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(money(o.price), style: const TextStyle(fontWeight: FontWeight.bold)),
                        // what it is sold at (owner 2026-12-24: «طبق عليها» the + 25 % / + 15 % rule)
                        if (o.price case final cost? when cost > 0)
                          Text(
                            'البيع ${money(saleFromCost(cost))}',
                            style: TextStyle(
                              fontSize: 11,
                              color: (catalog.official[productId]?.public ?? double.infinity) < saleFromCost(cost) ? Colors.orange.shade800 : Colors.black54,
                            ),
                          ),
                        if (o.price != null && o.price == cheapest && offers.length > 1)
                          Text('الأرخص', style: TextStyle(fontSize: 11, color: Colors.green.shade700)),
                        if (pinned == o.supplierId) const Text('⭐ مفضّل لهذا الدواء', style: TextStyle(fontSize: 11)),
                      ],
                    ),
                    onTap: () => Navigator.pop(context, o.supplierId),
                    onLongPress: () => catalog.setProductPref(productId, pinned == o.supplierId ? null : o.supplierId),
                  ),
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('اضغط مطولًا على مورد لتجعله المفضّل لهذا الدواء دائمًا (أو لإلغاء ذلك).', style: TextStyle(fontSize: 12, color: Colors.black54)),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
