import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/push.dart';
import '../core/whatsapp.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import '../data/repo.dart';
import 'admin/upload_page.dart';
import 'orders_page.dart' show statusLabel;
import 'password_dialog.dart';
import 'manual_offers_page.dart';
import 'theme.dart';

/// A supplier's own account (owner 2026-12-20: suggestion 7): the orders the
/// pharmacies sent it, where each one is (suggestion 8), and its list, put
/// by itself.
class SupplierHome extends StatefulWidget {
  final Profile profile;
  const SupplierHome({super.key, required this.profile});

  @override
  State<SupplierHome> createState() => _SupplierHomeState();
}

class _SupplierHomeState extends State<SupplierHome> {
  final catalog = Catalog();
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    catalog.load();
    Push.register();
  }

  @override
  void dispose() {
    catalog.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_Inbox(profile: widget.profile), _MyList(profile: widget.profile, catalog: catalog), _Account(profile: widget.profile)];
    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.inbox_rounded), label: 'الطلبات الواردة'),
          NavigationDestination(icon: Icon(Icons.description_rounded), label: 'قائمتي'),
          NavigationDestination(icon: Icon(Icons.person_rounded), label: 'الحساب'),
        ],
      ),
    );
  }
}

/// The orders sent to this supplier, newest first, each with its status.
class _Inbox extends StatefulWidget {
  final Profile profile;
  const _Inbox({required this.profile});

  @override
  State<_Inbox> createState() => _InboxState();
}

class _InboxState extends State<_Inbox> {
  late Future<List<Map<String, dynamic>>> _list = Repo.supplierInbox();
  final _busy = <String>{};

  void _reload() => setState(() => _list = Repo.supplierInbox());

  Future<void> _set(String orderId, String status) async {
    setState(() => _busy.add(orderId));
    try {
      await Repo.setOrderStatus(orderId, status);
      await Push.notifyOrder(orderId);
      _reload();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر: $e')));
    } finally {
      if (mounted) setState(() => _busy.remove(orderId));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الطلبات الواردة'),
        actions: [IconButton(onPressed: _reload, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: FutureBuilder(
        future: _list,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return Center(child: Text('تعذّر التحميل: ${snap.error}'));
          final list = snap.data!;
          if (list.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('لا طلبات بعد في آخر 30 يومًا.\nتظهر هنا كل طلبية ترسلها لك صيدلية من التطبيق.', textAlign: TextAlign.center),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView.builder(padding: const EdgeInsets.all(12), itemCount: list.length, itemBuilder: (context, i) => _card(list[i])),
          );
        },
      ),
    );
  }

  Widget _card(Map<String, dynamic> o) {
    final id = o['id'] as String;
    final at = DateTime.parse(o['at'] as String).toLocal();
    final lines = (o['lines'] as List).cast<Map<String, dynamic>>();
    final total = lines.fold<double>(0, (t, l) => t + ((l['price'] as num?) ?? 0) * (l['qty'] as num));
    final status = o['status'] as String?;
    Widget step(String s, String label, IconData icon) {
      final done = switch (status) {
        'delivered' => true,
        'ready' => s != 'delivered',
        'received' => s == 'received',
        _ => false,
      };
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: done
              ? FilledButton.tonalIcon(onPressed: null, icon: Icon(icon, size: 18), label: Text(label))
              : FilledButton.icon(onPressed: _busy.contains(id) ? null : () => _set(id, s), icon: Icon(icon, size: 18), label: Text(label)),
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.local_pharmacy_rounded, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(o['pharmacy'] as String? ?? '—', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
                Text(
                  statusLabel(status),
                  style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            Text(
              '${at.day}/${at.month} ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}'
              ' · ${o['city'] ?? ''}',
              style: const TextStyle(color: AppColors.muted),
            ),
            const Divider(),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Text('×${WhatsApp.qty((l['qty'] as num).toDouble())}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(l['name'] as String, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                    ),
                  ],
                ),
              ),
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: Text('المجموع: ${money(total)} أوقية', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                if ((o['phone'] as String?)?.isNotEmpty ?? false)
                  TextButton.icon(
                    onPressed: () => WhatsApp.open(o['phone'] as String, 'السلام عليكم، بخصوص طلبيتكم من ${at.day}/${at.month}'),
                    icon: const Icon(Icons.chat_rounded, color: AppColors.whatsapp),
                    label: const Text('واتساب'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                step('received', 'استلمت', Icons.check_rounded),
                step('ready', 'جاهزة', Icons.inventory_2_rounded),
                step('delivered', 'سُلّمت', Icons.local_shipping_rounded),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The supplier's list: its last one, and a new one put by itself.
class _MyList extends StatelessWidget {
  final Profile profile;
  final Catalog catalog;
  const _MyList({required this.profile, required this.catalog});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('قائمتي')),
      body: ListenableBuilder(
        listenable: catalog,
        builder: (context, _) {
          final s = catalog.suppliers[profile.supplierId];
          if (catalog.loading && s == null) return const Center(child: CircularProgressIndicator());
          if (s == null) return const Center(child: Text('حسابك غير مربوط بمورد: راجع الإدارة'));
          final l = catalog.lastLists[s.id];
          final (n, fresh) = catalog.countOf(s.id);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(s.label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22)),
              const SizedBox(height: 8),
              Text(
                l == null
                    ? 'لم تُرفع قائمة بعد'
                    : 'آخر قائمة: ${l.uploadedAt.day}/${l.uploadedAt.month}/${l.uploadedAt.year}\n${l.fileName}\n$n دواء · $fresh جديد',
                style: const TextStyle(color: AppColors.muted, height: 1.6),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () async {
                  final done = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => UploadPage(catalog: catalog, supplier: s),
                    ),
                  );
                  if (done == true) await catalog.load();
                },
                icon: const Icon(Icons.upload_file_rounded),
                label: const Text('رفع قائمة جديدة (PDF)'),
              ),
              const SizedBox(height: 12),
              const Text('يقارن التطبيق قائمتك الجديدة بالسابقة، ويُعلم الصيدليات بما فيها من أدوية جديدة.', style: TextStyle(color: AppColors.muted)),
              const SizedBox(height: 24),
              // what came outside the PDF (owner 2026-12-25: «يكتبه في المجموعة وحده»)
              OutlinedButton.icon(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ManualOffersPage(catalog: catalog, supplier: s))),
                icon: const Icon(Icons.edit_note_rounded),
                label: const Text('إضافة دواء يدويًا (بدون ملف)'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Account extends StatelessWidget {
  final Profile profile;
  const _Account({required this.profile});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الحساب')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.storefront_rounded),
            title: Text(profile.name),
            subtitle: Text(profile.phone, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
          ),
          ListTile(
            leading: const Icon(Icons.key_rounded),
            title: const Text('تغيير كلمة السر'),
            onTap: () async {
              final pw = await askNewPassword(context);
              if (pw == null || !context.mounted) return;
              final m = ScaffoldMessenger.of(context);
              try {
                await Supabase.instance.client.auth.updateUser(UserAttributes(password: pw));
                m.showSnackBar(const SnackBar(content: Text('تم تغيير كلمة السر')));
              } catch (e) {
                m.showSnackBar(SnackBar(content: Text('تعذّر التغيير: $e')));
              }
            },
          ),
          ListTile(leading: const Icon(Icons.logout), title: const Text('تسجيل الخروج'), onTap: () => Supabase.instance.client.auth.signOut()),
        ],
      ),
    );
  }
}
