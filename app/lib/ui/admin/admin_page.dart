import 'package:flutter/material.dart';

import '../../data/catalog.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../password_dialog.dart';
import '../manual_offers_page.dart';
import 'duplicates_page.dart';
import 'stats_page.dart';
import 'upload_page.dart';

/// The admin: suppliers (and their lists), accounts.
class AdminPage extends StatelessWidget {
  final Catalog catalog;
  const AdminPage({super.key, required this.catalog});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الإدارة'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'الموردون'),
              Tab(text: 'المستخدمون'),
              Tab(text: 'الإحصاءات'),
              Tab(text: 'المكررة'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _Suppliers(catalog: catalog),
            _Accounts(catalog: catalog),
            const StatsPage(),
            DuplicatesPage(catalog: catalog),
          ],
        ),
      ),
    );
  }
}

class _Suppliers extends StatelessWidget {
  final Catalog catalog;
  const _Suppliers({required this.catalog});

  Future<void> _edit(BuildContext context, [Supplier? s]) async {
    final name = TextEditingController(text: s?.name);
    final wa = TextEditingController(text: s?.whatsapp);
    final city = TextEditingController(text: s?.city);
    var active = s?.active ?? true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: Text(s == null ? 'مورد جديد' : 'تعديل المورد'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'الاسم'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: wa,
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(labelText: 'رقم واتساب (للطلبيات)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: city,
                decoration: const InputDecoration(labelText: 'المدينة'),
              ),
              SwitchListTile(value: active, onChanged: (v) => set(() => active = v), title: const Text('ظاهر للصيدليات')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      await Repo.saveSupplier(id: s?.id, name: name.text.trim(), whatsapp: wa.text.trim(), city: city.text.trim(), active: active);
      await catalog.load();
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر الحفظ: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(context), icon: const Icon(Icons.add), label: const Text('مورد')),
      body: ListenableBuilder(
        listenable: catalog,
        builder: (context, _) {
          final list = catalog.suppliers.values.toList()..sort((a, b) => a.name.compareTo(b.name));
          if (list.isEmpty) return const Center(child: Text('أضف أول مورد، ثم ارفع قائمته (PDF).'));
          return ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: [
              for (final s in list)
                Builder(
                  builder: (context) {
                    final last = catalog.lastLists[s.id];
                    return ListTile(
                      title: Text(s.label + (s.active ? '' : ' (مخفي)')),
                      subtitle: Text(
                        last == null
                            ? 'لا قائمة بعد'
                            : 'آخر قائمة: ${last.uploadedAt.day}/${last.uploadedAt.month}/${last.uploadedAt.year} — ${last.lineCount} صنف',
                      ),
                      onTap: () => _edit(context, s),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // medicines outside its PDF, by hand (owner 2026-12-25)
                          IconButton(
                            tooltip: 'أدوية يدوية',
                            icon: const Icon(Icons.edit_note_rounded),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ManualOffersPage(catalog: catalog, supplier: s),
                              ),
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () async {
                              final done = await Navigator.push<bool>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => UploadPage(catalog: catalog, supplier: s),
                                ),
                              );
                              if (done == true) await catalog.load();
                            },
                            icon: const Icon(Icons.upload_file),
                            label: const Text('قائمة PDF'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Accounts extends StatefulWidget {
  final Catalog catalog;
  const _Accounts({required this.catalog});

  @override
  State<_Accounts> createState() => _AccountsState();
}

class _AccountsState extends State<_Accounts> {
  late Future<List<Profile>> _list = Repo.accounts();

  /// Each account's orders (owner 2026-12-25: «معرفة كل المستخدمين»).
  late Future<Map<String, ({int count, DateTime last})>> _activity = Repo.orderActivity().catchError((_) => <String, ({int count, DateTime last})>{});
  final _q = TextEditingController();
  String _show = 'all'; // all, pharmacy, supplier, waiting, active

  void _reload() => setState(() {
    _list = Repo.accounts();
    _activity = Repo.orderActivity().catchError((_) => <String, ({int count, DateTime last})>{});
  });

  static String _day(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  static String _ago(DateTime d) {
    final days = DateTime.now().difference(d).inDays;
    return days == 0
        ? 'اليوم'
        : days == 1
        ? 'أمس'
        : 'قبل $days يومًا';
  }

  /// A new password, or the account made a pharmacy or a supplier's (suggestion 7).
  Future<void> _act(Profile p, String v) async {
    final m = ScaffoldMessenger.of(context);
    try {
      if (v == 'password') {
        final pw = await askNewPassword(context, title: 'كلمة سر جديدة: ${p.name}');
        if (pw == null) return;
        await Repo.setPassword(p.id, pw);
        m.showSnackBar(SnackBar(content: Text('كلمة السر الجديدة لـ ${p.name} محفوظة: أعطها له')));
      } else if (v == 'pharmacy') {
        await Repo.setRole(p.id, 'pharmacy', null);
        m.showSnackBar(SnackBar(content: Text('${p.name}: حساب صيدلية')));
      } else {
        final sups = widget.catalog.activeSuppliers;
        final s = await showModalBottomSheet<Supplier>(
          context: context,
          showDragHandle: true,
          builder: (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text('${p.name} يتكلم باسم أي مورد؟', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                ),
                for (final s in sups) ListTile(leading: const Icon(Icons.storefront_rounded), title: Text(s.label), onTap: () => Navigator.pop(context, s)),
              ],
            ),
          ),
        );
        if (s == null) return;
        await Repo.setRole(p.id, 'supplier', s.id);
        m.showSnackBar(SnackBar(content: Text('${p.name}: حساب المورد ${s.name} · يفتح التطبيق على طلباته الواردة')));
      }
      _reload();
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('تعذّر: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: Future.wait([_list, _activity]),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return Center(child: Text('${snap.error}'));
        final all = snap.data![0] as List<Profile>;
        final act = snap.data![1] as Map<String, ({int count, DateTime last})>;
        final weekAgo = DateTime.now().subtract(const Duration(days: 7));
        bool active(Profile p) => act[p.id]?.last.isAfter(weekAgo) ?? false;
        final n = {
          'all': all.length,
          'pharmacy': all.where((p) => p.role == 'pharmacy').length,
          'supplier': all.where((p) => p.role == 'supplier').length,
          'waiting': all.where((p) => !p.approved).length,
          'active': all.where(active).length,
        };
        final q = _q.text.trim().toLowerCase();
        final list = [
          for (final p in all)
            if ((_show == 'all' || (_show == 'waiting' && !p.approved) || (_show == 'active' && active(p)) || p.role == _show) &&
                (q.isEmpty || p.name.toLowerCase().contains(q) || p.phone.contains(q) || p.city.toLowerCase().contains(q)))
              p,
        ];
        Widget chip(String v, String label, Color color) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 6),
          child: ChoiceChip(
            label: Text('$label (${n[v]})'),
            labelStyle: TextStyle(fontWeight: FontWeight.w800, color: _show == v ? Colors.white : color),
            selected: _show == v,
            showCheckmark: false,
            selectedColor: color,
            side: BorderSide(color: color),
            onSelected: (_) => setState(() => _show = v),
          ),
        );
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                child: Text(
                  'المستخدمون: ${n['all']} · صيدليات ${n['pharmacy']} · موردون ${n['supplier']} · طلبوا هذا الأسبوع ${n['active']}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                child: TextField(
                  controller: _q,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(hintText: 'ابحث بالاسم أو الرقم أو المدينة', prefixIcon: Icon(Icons.search_rounded), isDense: true),
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: [
                    chip('all', 'الكل', Colors.blueGrey),
                    chip('pharmacy', 'صيدليات', Colors.blue),
                    chip('supplier', 'موردون', Colors.purple),
                    chip('waiting', 'بانتظار الموافقة', Colors.orange),
                    chip('active', 'نشطون (7 أيام)', Colors.green),
                  ],
                ),
              ),
              if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(child: Text('لا أحد')),
                ),
              for (final p in list)
                SwitchListTile(
                  value: p.approved,
                  isThreeLine: true,
                  title: Text(
                    '${p.name.isEmpty ? '—' : p.name}'
                    '${p.role == 'admin'
                        ? ' (مدير)'
                        : p.role == 'supplier'
                        ? ' (مورد: ${widget.catalog.suppliers[p.supplierId]?.label ?? '?'})'
                        : ''}',
                  ),
                  subtitle: Text(
                    '${p.approved ? '✓' : '⏳ ينتظر الموافقة'}  \u2066${p.phone}\u2069  ${p.city}\n'
                    '${p.createdAt == null ? '' : 'سجّل ${_day(p.createdAt!)} · '}'
                    '${act[p.id] == null ? 'لا طلبيات' : '${act[p.id]!.count} طلبية · آخرها ${_ago(act[p.id]!.last)}'}',
                  ),
                  secondary: PopupMenuButton<String>(
                    icon: Icon(Icons.more_vert_rounded, color: p.approved ? Colors.green : Colors.orange),
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'password', child: Text('🔑 كلمة سر جديدة')),
                      if (p.role != 'admin') ...[
                        const PopupMenuItem(value: 'pharmacy', child: Text('💊 حساب صيدلية')),
                        const PopupMenuItem(value: 'supplier', child: Text('🏬 حساب مورد…')),
                      ],
                    ],
                    onSelected: (v) => _act(p, v),
                  ),
                  onChanged: p.role == 'admin'
                      ? null
                      : (v) async {
                          await Repo.setApproved(p.id, v);
                          _reload();
                        },
                ),
            ],
          ),
        );
      },
    );
  }
}
