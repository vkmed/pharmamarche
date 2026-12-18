import 'package:flutter/material.dart';

import '../core/whatsapp.dart';
import '../data/cart.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import '../data/repo.dart';
import 'offer_sheet.dart';
import 'send_page.dart';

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
      final id = await Repo.createOrder(rows);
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
          builder: (_) => SendPage(profile: widget.profile, catalog: widget.catalog, orderId: id, at: DateTime.now(), groups: send),
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر الحفظ: $e')));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _qty(CartLine l) async {
    final c = TextEditingController(text: WhatsApp.qty(l.qty));
    final v = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('الكمية'),
        content: TextField(controller: c, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.pop(context, double.tryParse(WhatsApp.westernDigits(c.text).replaceAll(',', '.'))),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (v != null) widget.cart.setQty(l.productId, v);
  }

  @override
  Widget build(BuildContext context) {
    final cart = widget.cart;
    final catalog = widget.catalog;
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('الطلبية'),
        actions: [
          ListenableBuilder(
            listenable: cart,
            builder: (context, _) => cart.isEmpty
                ? const SizedBox()
                : IconButton(
                    tooltip: 'إفراغ',
                    icon: const Icon(Icons.delete_sweep_outlined),
                    onPressed: () async {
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
                      if (ok == true) cart.clear();
                    },
                  ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: cart,
        builder: (context, _) {
          if (cart.isEmpty) return const Center(child: Text('الطلبية فارغة: أضف أدوية من قائمة الأدوية.'));
          final groups = cart.bySupplier().entries.toList()
            ..sort(
              (a, b) =>
                  a.key == null ? 1 : (b.key == null ? -1 : (catalog.suppliers[a.key]?.name ?? '').compareTo(catalog.suppliers[b.key]?.name ?? '')),
            );
          return Column(
            children: [
              Expanded(
                child: ListView(
                  children: [
                    for (final g in groups) ...[
                      Container(
                        color: t.colorScheme.surfaceContainerHighest,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: Row(
                          children: [
                            const Icon(Icons.store, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                g.key == null ? 'غير متوفر' : (catalog.suppliers[g.key]?.name ?? '?'),
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                            Text('${g.value.length} صنف'),
                          ],
                        ),
                      ),
                      for (final l in g.value)
                        Builder(
                          builder: (context) {
                            final o = cart.offerOf(l);
                            final p = catalog.products[l.productId];
                            final others = (catalog.offersOf[l.productId]?.length ?? 1) - 1;
                            return Dismissible(
                              key: ValueKey(l.productId),
                              onDismissed: (_) => cart.setQty(l.productId, 0),
                              background: Container(color: Colors.red.shade100),
                              child: ListTile(
                                title: Text(p?.name ?? '', textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                                subtitle: Text(
                                  '${money(o?.price)} × ${WhatsApp.qty(l.qty)} = ${money((o?.price ?? 0) * l.qty)}'
                                  '${others > 0 ? '  · تغيير المورد ($others)' : ''}',
                                ),
                                onTap: others > 0
                                    ? () async {
                                        final s = await pickSupplier(context, catalog, l.productId, current: o?.supplierId);
                                        if (s != null) cart.setSupplier(l.productId, s);
                                      }
                                    : null,
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(onPressed: () => cart.add(l.productId, -1), icon: const Icon(Icons.remove_circle_outline)),
                                    InkWell(
                                      onTap: () => _qty(l),
                                      child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Text(WhatsApp.qty(l.qty), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                      ),
                                    ),
                                    IconButton(onPressed: () => cart.add(l.productId), icon: const Icon(Icons.add_circle)),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'المجموع: ${money(cart.total)} أوقية\n${groups.where((g) => g.key != null).length} موردين',
                          style: t.textTheme.titleMedium,
                        ),
                      ),
                      FilledButton.icon(onPressed: _busy ? null : _confirm, icon: const Icon(Icons.check), label: const Text('تأكيد وإرسال')),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
