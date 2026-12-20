import 'package:flutter/material.dart';

import '../../data/catalog.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../password_dialog.dart';
import 'stats_page.dart';
import 'upload_page.dart';

/// The admin: suppliers (and their lists), accounts.
class AdminPage extends StatelessWidget {
  final Catalog catalog;
  const AdminPage({super.key, required this.catalog});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الإدارة'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'الموردون'),
              Tab(text: 'الحسابات'),
              Tab(text: 'الإحصاءات'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _Suppliers(catalog: catalog),
            _Accounts(catalog: catalog),
            const StatsPage(),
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
                      trailing: FilledButton.tonalIcon(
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
      setState(() => _list = Repo.accounts());
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('تعذّر: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _list,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return Center(child: Text('${snap.error}'));
        final list = snap.data!;
        return RefreshIndicator(
          onRefresh: () async => setState(() => _list = Repo.accounts()),
          child: ListView(
            children: [
              for (final p in list)
                SwitchListTile(
                  value: p.approved,
                  title: Text(
                    '${p.name.isEmpty ? '—' : p.name}'
                    '${p.role == 'admin'
                        ? ' (مدير)'
                        : p.role == 'supplier'
                        ? ' (مورد: ${widget.catalog.suppliers[p.supplierId]?.label ?? '?'})'
                        : ''}',
                  ),
                  subtitle: Text('${p.approved ? '✓' : '⏳'}  ${p.phone}  ${p.city}', textDirection: TextDirection.ltr, textAlign: TextAlign.right),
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
                          setState(() => _list = Repo.accounts());
                        },
                ),
            ],
          ),
        );
      },
    );
  }
}
