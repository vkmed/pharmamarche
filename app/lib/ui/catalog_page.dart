import 'package:flutter/material.dart';

import '../core/whatsapp.dart';
import '../data/cart.dart';
import '../data/catalog.dart';
import 'offer_sheet.dart';

class CatalogPage extends StatefulWidget {
  final Catalog catalog;
  final Cart cart;
  const CatalogPage({super.key, required this.catalog, required this.cart});

  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  final _q = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    return Scaffold(
      appBar: AppBar(
        title: const Text('الأدوية'),
        actions: [IconButton(onPressed: catalog.load, icon: const Icon(Icons.refresh), tooltip: 'تحديث')],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              controller: _q,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'ابحث عن دواء…',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                suffixIcon: _q.text.isEmpty ? null : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(_q.clear)),
              ),
            ),
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([catalog, widget.cart]),
        builder: (context, _) {
          if (catalog.loading && catalog.sorted.isEmpty) return const Center(child: CircularProgressIndicator());
          if (catalog.error != null && catalog.sorted.isEmpty) {
            return Center(child: Text('تعذّر التحميل: ${catalog.error}', textAlign: TextAlign.center));
          }
          final list = catalog.search(_q.text);
          if (list.isEmpty) {
            return Center(child: Text(catalog.sorted.isEmpty ? 'لا توجد أدوية بعد: تُضاف من قوائم الموردين.' : 'لا نتيجة'));
          }
          return RefreshIndicator(
            onRefresh: catalog.load,
            child: ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final p = list[i];
                final best = catalog.choose(p.id);
                final n = catalog.offersOf[p.id]?.length ?? 0;
                final q = widget.cart.qtyOf(p.id);
                return ListTile(
                  title: Text(p.name, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                  subtitle: Text('${catalog.suppliers[best?.supplierId]?.name ?? ''} · ${money(best?.price)}${n > 1 ? '  (+${n - 1} موردين)' : ''}'),
                  onTap: () => pickSupplier(context, catalog, p.id),
                  trailing: q == 0
                      ? IconButton.filledTonal(onPressed: () => widget.cart.add(p.id), icon: const Icon(Icons.add))
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(onPressed: () => widget.cart.add(p.id, -1), icon: const Icon(Icons.remove_circle_outline)),
                            Text(WhatsApp.qty(q), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                            IconButton(onPressed: () => widget.cart.add(p.id), icon: const Icon(Icons.add_circle)),
                          ],
                        ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
