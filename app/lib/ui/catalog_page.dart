import 'package:flutter/material.dart';

import '../core/whatsapp.dart';
import '../data/cart.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import 'offer_sheet.dart';
import 'theme.dart';

class CatalogPage extends StatefulWidget {
  final Catalog catalog;
  final Cart cart;
  final VoidCallback onDone; // «تم»: to the order
  const CatalogPage({super.key, required this.catalog, required this.cart, required this.onDone});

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
        title: const Text('PharmaMarché'),
        actions: [IconButton(onPressed: catalog.load, icon: const Icon(Icons.refresh_rounded), tooltip: 'تحديث')],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([catalog, widget.cart]),
        builder: (context, _) {
          if (catalog.loading && catalog.sorted.isEmpty) return const Center(child: CircularProgressIndicator());
          if (catalog.error != null && catalog.sorted.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('تعذّر التحميل: ${catalog.error}', textAlign: TextAlign.center),
              ),
            );
          }
          final list = catalog.search(_q.text);
          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: catalog.load,
                  child: CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
                          child: TextField(
                            controller: _q,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              hintText: 'ابحث عن دواء… (مثال: para 500)',
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: _q.text.isEmpty ? null : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(_q.clear)),
                            ),
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                        sliver: DecoratedSliver(
                          decoration: BoxDecoration(
                            color: AppColors.panel,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.border),
                          ),
                          sliver: SliverMainAxisGroup(
                            slivers: [
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.inventory_2_rounded, color: AppColors.primary, size: 24),
                                      const SizedBox(width: 10),
                                      Text('الأدوية (${list.length})', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                                    ],
                                  ),
                                ),
                              ),
                              if (list.isEmpty)
                                SliverToBoxAdapter(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Text(
                                      catalog.sorted.isEmpty ? 'لا توجد أدوية بعد: تُضاف من قوائم الموردين.' : 'لا نتيجة',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(color: AppColors.muted),
                                    ),
                                  ),
                                )
                              else
                                SliverList.builder(itemCount: list.length, itemBuilder: (context, i) => _row(list[i])),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _bottom(),
            ],
          );
        },
      ),
    );
  }

  /// One medicine: its name, the supplier chosen and its price, the quantity.
  Widget _row(Product p) {
    final catalog = widget.catalog;
    final best = catalog.choose(p.id);
    final n = catalog.offersOf[p.id]?.length ?? 0;
    final q = widget.cart.qtyOf(p.id);
    final cheapest = catalog.cheapest(p.id)?.price;
    final isCheapest = n > 1 && best?.price != null && best!.price == cheapest;
    final pinned = catalog.productPref[p.id] != null;
    const small = TextStyle(color: AppColors.muted, fontSize: 13);
    return Container(
      key: ValueKey(p.id),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: q > 0 ? AppColors.primary.withValues(alpha: 0.05) : null,
        border: const Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          Text(
            p.name,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
          ),
          const SizedBox(height: 2),
          InkWell(
            onTap: () => pickSupplier(context, catalog, p.id),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(pinned ? Icons.star_rounded : Icons.storefront_rounded, size: 16, color: pinned ? Colors.amber : AppColors.muted),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(catalog.suppliers[best?.supplierId]?.label ?? '', style: small, overflow: TextOverflow.ellipsis),
                  ),
                  if (n > 1) ...[
                    const SizedBox(width: 8),
                    Text(
                      n == 2 ? '+مورد آخر' : '+${n - 1} موردين',
                      style: const TextStyle(color: AppColors.primary, fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          // the price, the quantity, the total (owner's choice: design 3)
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    const Text('السعر', style: TextStyle(color: AppColors.muted, fontSize: 11.5)),
                    Text(money(best?.price), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    if (isCheapest)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: AppColors.success.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                        child: const Text(
                          'الأرخص',
                          style: TextStyle(color: AppColors.success, fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                  ],
                ),
              ),
              QtyStepper(value: q, onChanged: (v) => widget.cart.setQty(p.id, v)),
              Expanded(
                child: Column(
                  children: [
                    const Text('المجموع', style: TextStyle(color: AppColors.muted, fontSize: 11.5)),
                    Text(
                      q > 0 && best?.price != null ? money(best!.price! * q) : '—',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: q > 0 ? AppColors.primary : AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bottom() {
    final cart = widget.cart;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.panel,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
          child: Row(
            children: [
              const Icon(Icons.shopping_cart_rounded, color: AppColors.primary, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'المختار: ${cart.count} دواء · ${money(cart.total)}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(
                width: 110,
                child: FilledButton(
                  onPressed: cart.isEmpty
                      ? null
                      : () {
                          FocusManager.instance.primaryFocus?.unfocus();
                          widget.onDone();
                        },
                  child: const Text('تم'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
