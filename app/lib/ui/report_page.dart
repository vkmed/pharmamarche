import 'package:flutter/material.dart';

import '../core/whatsapp.dart';
import '../data/catalog.dart';
import '../data/repo.dart';
import 'theme.dart';

/// The month's report (suggestion 8): what was ordered from each supplier and
/// the medicines ordered most.
class ReportPage extends StatefulWidget {
  final Catalog catalog;
  const ReportPage({super.key, required this.catalog});

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  static const _months = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  late Future<List<Map<String, dynamic>>> _orders = _load();

  Future<List<Map<String, dynamic>>> _load() => Repo.ordersBetween(_month, DateTime(_month.year, _month.month + 1));

  void _go(int by) => setState(() {
    _month = DateTime(_month.year, _month.month + by);
    _orders = _load();
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isThisMonth = _month.year == now.year && _month.month == now.month;
    return Scaffold(
      appBar: AppBar(title: const Text('التقرير الشهري')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(
              children: [
                IconButton(onPressed: () => _go(-1), icon: const Icon(Icons.chevron_right_rounded), tooltip: 'الشهر السابق'),
                Expanded(
                  child: Text(
                    '${_months[_month.month - 1]} ${_month.year}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                ),
                IconButton(onPressed: isThisMonth ? null : () => _go(1), icon: const Icon(Icons.chevron_left_rounded), tooltip: 'الشهر التالي'),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder(
              future: _orders,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
                if (snap.hasError) return Center(child: Text('تعذّر التحميل: ${snap.error}'));
                return _report(snap.data!);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _report(List<Map<String, dynamic>> orders) {
    final catalog = widget.catalog;
    final bySupplier = <String?, ({double amount, int lines})>{};
    final byMed = <String, ({double qty, double amount})>{};
    var total = 0.0;
    var lines = 0;
    for (final o in orders) {
      for (final l in (o['order_lines'] as List).cast<Map<String, dynamic>>()) {
        final qty = (l['qty'] as num).toDouble();
        final amount = ((l['price'] as num?)?.toDouble() ?? 0) * qty;
        final s = l['supplier_id'] as String?;
        final b = bySupplier[s] ?? (amount: 0.0, lines: 0);
        bySupplier[s] = (amount: b.amount + amount, lines: b.lines + 1);
        final name = (l['product_id'] == null ? null : catalog.products[l['product_id']]?.name) ?? l['name'] as String;
        final m = byMed[name] ?? (qty: 0.0, amount: 0.0);
        byMed[name] = (qty: m.qty + qty, amount: m.amount + amount);
        total += amount;
        lines++;
      }
    }
    if (orders.isEmpty) {
      return const Center(
        child: Text('لا طلبيات في هذا الشهر', style: TextStyle(color: AppColors.muted)),
      );
    }
    final sups = bySupplier.entries.toList()..sort((a, b) => b.value.amount.compareTo(a.value.amount));
    final meds = byMed.entries.toList()..sort((a, b) => b.value.amount.compareTo(a.value.amount));
    Widget stat(String label, String value) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: AppColors.primary),
          ),
          Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Panel(
          icon: Icons.summarize_rounded,
          title: 'الملخص',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(children: [stat('المجموع (أوقية)', money(total)), stat('طلبيات', '${orders.length}'), stat('أصناف', '$lines')]),
            ),
          ],
        ),
        Panel(
          icon: Icons.storefront_rounded,
          title: 'حسب المورد',
          children: [
            for (final e in sups)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            e.key == null ? 'غير متوفر عند أي مورد' : (catalog.suppliers[e.key]?.label ?? 'مورد محذوف'),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        Text('${money(e.value.amount)} أوقية', style: const TextStyle(fontWeight: FontWeight.w800)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: total == 0 ? 0 : e.value.amount / total,
                        minHeight: 7,
                        backgroundColor: AppColors.border,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${e.value.lines} صنف · ${total == 0 ? 0 : (e.value.amount * 100 / total).round()}%',
                      style: const TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
          ],
        ),
        Panel(
          icon: Icons.local_fire_department_rounded,
          title: 'أكثر الأدوية طلبًا',
          children: [
            for (final (i, e) in meds.take(10).indexed)
              ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 13,
                  backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                  child: Text(
                    '${i + 1}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary),
                  ),
                ),
                title: Text(
                  e.key,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('الكمية (${WhatsApp.qty(e.value.qty)}) · ${money(e.value.amount)} أوقية'),
              ),
          ],
        ),
      ],
    );
  }
}
