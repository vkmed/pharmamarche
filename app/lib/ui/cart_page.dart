import 'package:flutter/material.dart';

import '../core/whatsapp.dart';
import '../data/cart.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import '../data/outbox.dart';
import 'offer_sheet.dart';
import 'send_page.dart';
import 'theme.dart';

/// The order: one panel per supplier, each line with its price and quantity.
class CartPage extends StatefulWidget {
  final Profile profile;
  final Catalog catalog;
  final Cart cart;
  final VoidCallback onSent;
  const CartPage({super.key, required this.profile, required this.catalog, required this.cart, required this.onSent});

  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  bool _busy = false;

  Future<void> _confirm() async {
    final cart = widget.cart;
    final groups = cart.bySupplier();
    setState(() => _busy = true);
    try {
      final rows = [
        for (final e in groups.entries)
          for (final l in e.value)
            (
              supplierId: e.key,
              productId: l.productId,
              name: cart.offerOf(l)?.rawName ?? widget.catalog.products[l.productId]?.name ?? '',
              qty: l.qty,
              price: cart.offerOf(l)?.price,
            ),
      ];
      // made on the phone: without the internet it is kept and saved later
      final id = Outbox.newId();
      final at = DateTime.now();
      final now = await Outbox.order(id, at, [
        for (final r in rows) {'supplier_id': r.supplierId, 'product_id': r.productId, 'name': r.name, 'qty': r.qty, 'price': r.price},
      ]);
      if (!now && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا إنترنت: حُفظت الطلبية على الهاتف وستُرفع وحدها عند عودة الاتصال')));
      }
      final send = [
        for (final e in groups.entries)
          SendGroup(e.key, [
            for (final r in rows)
              if (r.supplierId == e.key) SendLine(r.name, r.qty, r.price),
          ]),
      ]..sort((a, b) => a.supplierId == null ? 1 : (b.supplierId == null ? -1 : 0));
      cart.clear();
      widget.onSent();
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SendPage(profile: widget.profile, catalog: widget.catalog, orderId: id, at: at, groups: send),
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر الحفظ: $e')));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إفراغ الطلبية؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('لا')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('نعم')),
        ],
      ),
    );
    if (ok == true) widget.cart.clear();
  }

  @override
  Widget build(BuildContext context) {
    final cart = widget.cart;
    final catalog = widget.catalog;
    return Scaffold(
      appBar: AppBar(
        title: const Text('الطلبية'),
        actions: [
          ListenableBuilder(
            listenable: cart,
            builder: (context, _) =>
                cart.isEmpty ? const SizedBox() : IconButton(tooltip: 'إفراغ', icon: const Icon(Icons.delete_sweep_outlined), onPressed: _clear),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: cart,
        builder: (context, _) {
          if (cart.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.shopping_cart_outlined, size: 56, color: AppColors.muted),
                  SizedBox(height: 12),
                  Text('الطلبية فارغة: أضف أدوية من قائمة الأدوية.', style: TextStyle(color: AppColors.muted)),
                ],
              ),
            );
          }
          final groups = cart.bySupplier().entries.toList()
            ..sort(
              (a, b) => a.key == null ? 1 : (b.key == null ? -1 : (catalog.suppliers[a.key]?.label ?? '').compareTo(catalog.suppliers[b.key]?.label ?? '')),
            );
          final suppliers = groups.where((g) => g.key != null).length;
          final cheaper = cart.cheaper;
          return Column(
            children: [
              // suggestion 4: each medicine from its cheapest supplier
              if (cheaper.lines > 0)
                Container(
                  margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.success.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.savings_rounded, color: AppColors.success),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'أرخص توزيع يوفّر ${money(cheaper.saves)} أوقية\n(${cheaper.lines} دواء يتغيّر مورده)',
                          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.success),
                        ),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: AppColors.success),
                        onPressed: cart.applyCheapest,
                        child: const Text('تطبيق'),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  children: [
                    for (final g in groups)
                      Panel(
                        icon: g.key == null ? Icons.report_gmailerrorred_rounded : Icons.storefront_rounded,
                        title: g.key == null ? 'غير متوفر عند أي مورد' : (catalog.suppliers[g.key]?.label ?? '?'),
                        trailing: Text(
                          '${g.value.length} دواء · ${money(g.value.fold<double>(0, (t, l) => t + (cart.offerOf(l)?.price ?? 0) * l.qty))}',
                          style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700),
                        ),
                        children: [
                          for (final l in g.value) _line(l),
                          // the order's total under it (owner 2026-12-19)
                          Container(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.06),
                              border: const Border(top: BorderSide(color: AppColors.border)),
                            ),
                            child: Row(
                              children: [
                                Text('مجموع الطلبية (${g.value.length})', style: const TextStyle(fontWeight: FontWeight.w800)),
                                const Spacer(),
                                Text(
                                  '${money(g.value.fold<double>(0, (t, l) => t + (cart.offerOf(l)?.price ?? 0) * l.qty))} أوقية',
                                  style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.primary, fontSize: 16),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              Container(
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
                            '${cart.count} دواء · ${money(cart.total)}\n$suppliers موردين',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                        ),
                        FilledButton.icon(
                          onPressed: _busy ? null : _confirm,
                          icon: const Icon(Icons.send_rounded, size: 18),
                          label: const Text('تأكيد وإرسال'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _line(CartLine l) {
    final cart = widget.cart;
    final catalog = widget.catalog;
    final o = cart.offerOf(l);
    final p = catalog.products[l.productId];
    final others = (catalog.offersOf[l.productId]?.length ?? 1) - 1;
    return Dismissible(
      key: ValueKey(l.productId),
      onDismissed: (_) => cart.setQty(l.productId, 0),
      background: Container(color: AppColors.danger.withValues(alpha: 0.12)),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ltr(p?.name ?? '', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
            if (o != null && o.rawName != p?.name) ltr(o.rawName, style: const TextStyle(color: AppColors.muted, fontSize: 12.5), maxLines: 1),
            const SizedBox(height: 4),
            Wrap(
              spacing: 14,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('سعر المورد: ${money(o?.price)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                Text('= ${money((o?.price ?? 0) * l.qty)}', style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                if (others > 0)
                  InkWell(
                    onTap: () async {
                      final s = await pickSupplier(context, catalog, l.productId, current: o?.supplierId);
                      if (s != null) cart.setSupplier(l.productId, s);
                    },
                    child: Text(
                      'تغيير المورد ($others)',
                      style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: QtyStepper(value: l.qty, onChanged: (v) => cart.setQty(l.productId, v)),
            ),
          ],
        ),
      ),
    );
  }
}
