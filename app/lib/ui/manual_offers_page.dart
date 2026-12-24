import 'package:flutter/material.dart';

import '../core/whatsapp.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import '../data/repo.dart';
import 'theme.dart';

/// A supplier's medicines written by hand (owner 2026-12-25: what it announces
/// in the WhatsApp group, outside its PDF). The admin's and the supplier's own;
/// the next PDF takes them away (it is all the supplier has).
class ManualOffersPage extends StatelessWidget {
  final Catalog catalog;
  final Supplier supplier;
  const ManualOffersPage({super.key, required this.catalog, required this.supplier});

  List<Offer> get _offers => [
    for (final l in catalog.offersOf.values)
      for (final o in l)
        if (o.supplierId == supplier.id && o.manual) o,
  ]..sort((a, b) => a.rawName.compareTo(b.rawName));

  Future<void> _add(BuildContext context) async {
    final r = await showDialog<(Product?, String, double?)>(
      context: context,
      builder: (_) => _AddDialog(catalog: catalog),
    );
    if (r == null || !context.mounted) return;
    final m = ScaffoldMessenger.of(context);
    try {
      await Repo.addManualOffer(supplier.id, productId: r.$1?.id, name: r.$2, price: r.$3);
      await catalog.load();
      m.showSnackBar(SnackBar(content: Text('أُضيف ${r.$2} عند ${supplier.name}')));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('تعذّر: $e')));
    }
  }

  Future<void> _remove(BuildContext context, Offer o) async {
    final m = ScaffoldMessenger.of(context);
    try {
      await Repo.removeManualOffer(supplier.id, o.productId);
      await catalog.load();
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('تعذّر: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('أدوية يدوية · ${supplier.name}')),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _add(context), icon: const Icon(Icons.add), label: const Text('دواء')),
      body: ListenableBuilder(
        listenable: catalog,
        builder: (context, _) {
          final list = _offers;
          return ListView(
            padding: const EdgeInsets.only(bottom: 90),
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'أدوية وصلت ولم تُكتب في ملف PDF (مثلاً أُعلن عنها في المجموعة). تظهر للصيدليات عند هذا المورد بعلامة «جديد». عند رفع ملف PDF جديد للمورد تُحذف كلها، لأن الملف يشمل كل ما عنده.',
                  style: TextStyle(color: AppColors.muted, height: 1.5),
                ),
              ),
              if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('لا أدوية يدوية بعد')),
                ),
              for (final o in list)
                ListTile(
                  leading: const Icon(Icons.edit_note_rounded, color: AppColors.primary),
                  title: Text(catalog.products[o.productId]?.name ?? o.rawName, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                  subtitle: Text(money(o.price)),
                  trailing: IconButton(
                    tooltip: 'حذف',
                    icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                    onPressed: () => _remove(context, o),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The medicine (one the catalogue knows, or a new name) and its price.
class _AddDialog extends StatefulWidget {
  final Catalog catalog;
  const _AddDialog({required this.catalog});

  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  Product? _picked;
  String _name = '';
  final _price = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final price = double.tryParse(_price.text.replaceAll(',', '.').replaceAll(' ', ''));
    return AlertDialog(
      title: const Text('دواء يدوي'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Autocomplete<Product>(
            displayStringForOption: (p) => p.name,
            optionsBuilder: (v) => v.text.trim().length < 2 ? const [] : widget.catalog.search(v.text, from: widget.catalog.products.values.toList()).take(20),
            onSelected: (p) => setState(() {
              _picked = p;
              _name = p.name;
            }),
            fieldViewBuilder: (context, c, focus, done) => TextField(
              controller: c,
              focusNode: focus,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'اسم الدواء', hintText: 'مثال: EMPACOZA 25'),
              onChanged: (v) => setState(() {
                _name = v;
                if (_picked?.name != v) _picked = null;
              }),
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              _name.trim().isEmpty ? '' : (_picked != null ? '✓ موجود في الكتالوج' : 'اسم جديد: يُضاف إلى الكتالوج'),
              style: TextStyle(fontSize: 12, color: _picked != null ? AppColors.success : AppColors.orange),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'السعر (اختياري)'),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: _name.trim().isEmpty ? null : () => Navigator.pop(context, (_picked, _name.trim(), price)), child: const Text('إضافة')),
      ],
    );
  }
}
