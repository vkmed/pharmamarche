import 'package:flutter/material.dart';

import '../../core/whatsapp.dart';
import '../../data/repo.dart';
import '../theme.dart';

/// The admin's figures (owner 2026-12-20: suggestion 9): orders and their
/// value, the medicines ordered most, the pharmacies and suppliers, and what
/// was searched and not found.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  int _days = 30;
  late Future<Map<String, dynamic>> _data = Repo.adminStats(_days);

  void _load(int days) => setState(() {
    _days = days;
    _data = Repo.adminStats(days);
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _data,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return Center(child: Text('تعذّر التحميل: ${snap.error}'));
        final d = snap.data!;
        List<Map<String, dynamic>> rows(String k) => (d[k] as List).cast<Map<String, dynamic>>();
        num n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
        return RefreshIndicator(
          onRefresh: () async => _load(_days),
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 7, label: Text('7 أيام')),
                  ButtonSegment(value: 30, label: Text('30 يومًا')),
                  ButtonSegment(value: 90, label: Text('90 يومًا')),
                ],
                selected: {_days},
                onSelectionChanged: (v) => _load(v.first),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _tile('الطلبيات', '${d['orders']}', Icons.receipt_long_rounded, AppColors.primary),
                  _tile('القيمة (أوقية)', money(n(d['value'])), Icons.payments_rounded, AppColors.success),
                ],
              ),
              Row(
                children: [
                  _tile('صيدليات طلبت', '${d['pharmacies']}', Icons.local_pharmacy_rounded, AppColors.orange),
                  _tile('صيدليات مسجلة', '${d['accounts']}', Icons.group_rounded, AppColors.muted),
                ],
              ),
              _section('الأدوية الأكثر طلبًا', Icons.trending_up_rounded, [
                for (final r in rows('products')) (r['name'] as String, '${r['orders']} طلبية · ${WhatsApp.qty(n(r['qty']).toDouble())} علبة', true),
              ]),
              _section('بحثوا عنه ولم يجدوه', Icons.search_off_rounded, [
                for (final r in rows('misses')) (r['q'] as String, '${r['n']} مرة · ${r['who']} صيدلية', true),
              ], empty: 'لا شيء بعد: كل بحث لا يجد نتيجة يُسجَّل هنا، فتعرف ما ينقص الموردين.'),
              _section('الصيدليات الأنشط', Icons.emoji_events_rounded, [
                for (final r in rows('buyers')) (r['name'] as String? ?? '—', '${r['orders']} طلبية · ${money(n(r['value']))}', false),
              ]),
              _section('الموردون الأكثر طلبًا', Icons.storefront_rounded, [
                for (final r in rows('suppliers')) (r['name'] as String, '${r['orders']} طلبية · ${money(n(r['value']))}', false),
              ]),
            ],
          ),
        );
      },
    );
  }

  Widget _tile(String label, String value, IconData icon, Color color) => Expanded(
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 6),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 22)),
            Text(label, style: const TextStyle(color: AppColors.muted)),
          ],
        ),
      ),
    ),
  );

  Widget _section(String title, IconData icon, List<(String, String, bool ltr)> items, {String empty = 'لا شيء بعد'}) => Card(
    margin: const EdgeInsets.only(top: 12),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: Icon(icon, color: AppColors.primary),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(empty, style: const TextStyle(color: AppColors.muted)),
            ),
          for (final (i, it) in items.indexed)
            ListTile(
              dense: true,
              leading: CircleAvatar(radius: 13, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))),
              title: Text(it.$1, textDirection: it.$3 ? TextDirection.ltr : null, textAlign: it.$3 ? TextAlign.right : null),
              subtitle: Text(it.$2),
            ),
        ],
      ),
    ),
  );
}
