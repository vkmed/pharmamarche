import 'package:flutter/material.dart';

import '../core/whatsapp.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import '../data/repo.dart';
import 'report_page.dart';
import 'send_page.dart';

class OrdersPage extends StatefulWidget {
  final Profile profile;
  final Catalog catalog;
  const OrdersPage({super.key, required this.profile, required this.catalog});

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  late Future<List<Map<String, dynamic>>> _orders = Repo.myOrders();

  void _reload() => setState(() => _orders = Repo.myOrders());

  List<SendGroup> _groups(Map<String, dynamic> o) {
    final by = <String?, SendGroup>{};
    for (final l in (o['order_lines'] as List).cast<Map<String, dynamic>>()) {
      final s = l['supplier_id'] as String?;
      final g = by.putIfAbsent(s, () => SendGroup(s, [], sent: true));
      g.lines.add(SendLine(l['name'] as String, (l['qty'] as num).toDouble(), (l['price'] as num?)?.toDouble()));
      if (l['sent_at'] == null) g.sent = false;
    }
    return by.values.toList()..sort((a, b) => a.supplierId == null ? 1 : (b.supplierId == null ? -1 : 0));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('طلبياتي'),
        actions: [
          IconButton(
            tooltip: 'التقرير الشهري',
            icon: const Icon(Icons.bar_chart_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReportPage(catalog: widget.catalog))),
          ),
          IconButton(onPressed: _reload, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: FutureBuilder(
        future: _orders,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return Center(child: Text('تعذّر التحميل: ${snap.error}'));
          final list = snap.data!;
          if (list.isEmpty) return const Center(child: Text('لا طلبيات بعد'));
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final o = list[i];
                final at = DateTime.parse(o['created_at'] as String).toLocal();
                final groups = _groups(o);
                final total = groups.fold<double>(0, (t, g) => t + g.total);
                final left = groups.where((g) => !g.sent && g.supplierId != null).length;
                // where each supplier's part is (owner 2026-12-20: suggestion 8)
                final status = <String?, String>{
                  for (final l in (o['order_lines'] as List).cast<Map<String, dynamic>>())
                    if (l['status'] != null) l['supplier_id'] as String?: l['status'] as String,
                };
                final names = [
                  for (final g in groups)
                    if (g.supplierId != null) '${widget.catalog.suppliers[g.supplierId]?.label ?? '?'}${statusLabel(status[g.supplierId])}',
                ];
                return ListTile(
                  leading: Icon(left == 0 ? Icons.check_circle : Icons.pending, color: left == 0 ? Colors.green : Colors.orange),
                  title: Text(
                    '${at.day}/${at.month}/${at.year}  ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}'
                    ' — ${money(total)} أوقية',
                  ),
                  subtitle: Text(
                    [if (o['pending'] == true) 'على الهاتف · تُرفع عند عودة الإنترنت', names.join('، ')].join('\n'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SendPage(profile: widget.profile, catalog: widget.catalog, orderId: o['id'] as String, at: at, groups: groups),
                      ),
                    );
                    _reload();
                  },
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// A supplier's word on an order (suggestion 8).
String statusLabel(String? s) => switch (s) {
  'received' => ' ✓ استلمها',
  'ready' => ' 📦 جاهزة',
  'delivered' => ' 🚚 سُلّمت',
  _ => '',
};
