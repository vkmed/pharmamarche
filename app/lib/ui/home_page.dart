import 'dart:io';

import 'package:flutter/material.dart';

import '../core/push.dart';
import '../core/shared_files.dart';
import '../data/cart.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import 'admin/admin_page.dart';
import 'admin/upload_page.dart';
import 'cart_page.dart';
import 'catalog_page.dart';
import 'orders_page.dart';
import 'settings_page.dart';

class HomePage extends StatefulWidget {
  final Profile profile;
  const HomePage({super.key, required this.profile});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final catalog = Catalog();
  late final cart = Cart(catalog);
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    catalog.load();
    Push.register();
    SharedFiles.pending.addListener(_shared);
    SharedFiles.look();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SharedFiles.pending.removeListener(_shared);
    cart.dispose();
    catalog.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // a file shared while the app was open in the background
    SharedFiles.look();
    Future<void>.delayed(const Duration(seconds: 1), SharedFiles.look);
    // back after a while, or the internet back: the prices brought up to date
    final at = catalog.fetchedAt;
    if (!catalog.loading && (catalog.offline || at == null || DateTime.now().difference(at) > const Duration(minutes: 3))) catalog.load();
  }

  bool _sharing = false;

  /// A supplier's PDF shared from WhatsApp (owner 2026-12-19): the admin
  /// says whose list it is, and the list is updated.
  Future<void> _shared() async {
    final f = SharedFiles.pending.value;
    if (f == null || _sharing || !mounted) return;
    _sharing = true;
    SharedFiles.pending.value = null;
    try {
      if (!widget.profile.isAdmin) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رفع قوائم الموردين للإدارة فقط')));
        return;
      }
      if (catalog.suppliers.isEmpty) await catalog.load();
      if (!mounted) return;
      final bytes = await File(f.path).readAsBytes();
      if (!mounted) return;
      final s = await pickSupplierFor(context, catalog, f.name);
      if (s == null || !mounted) return;
      final done = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => UploadPage(catalog: catalog, supplier: s, file: (bytes: bytes, name: f.name), auto: true),
        ),
      );
      if (done == true) await catalog.load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر فتح الملف: $e')));
    } finally {
      _sharing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = widget.profile.isAdmin;
    final pages = [
      CatalogPage(catalog: catalog, cart: cart, onDone: () => setState(() => _tab = 1)),
      CartPage(profile: widget.profile, catalog: catalog, cart: cart, onSent: () => setState(() => _tab = 2)),
      OrdersPage(profile: widget.profile, catalog: catalog, key: ValueKey(_tab == 2)),
      SettingsPage(profile: widget.profile, catalog: catalog),
      if (admin) AdminPage(catalog: catalog),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: ListenableBuilder(
        listenable: cart,
        builder: (context, _) => _NavBar(
          index: _tab,
          onTap: (i) => setState(() => _tab = i),
          items: [
            (Icons.medication_rounded, 'الأدوية', 0),
            (Icons.shopping_cart_rounded, 'الطلبية', cart.count),
            (Icons.receipt_long_rounded, 'طلبياتي', 0),
            (Icons.tune_rounded, 'الإعدادات', 0),
            if (admin) (Icons.admin_panel_settings_rounded, 'الإدارة', 0),
          ],
        ),
      ),
    );
  }
}

/// The bottom bar (owner's choice 2026-12-19: design 7): a floating blue to
/// violet bar, the page open white on a light square.
class _NavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  final List<(IconData, String, int badge)> items;
  const _NavBar({required this.index, required this.onTap, required this.items});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 8),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF3B6CF6), Color(0xFF6A5CF6)], begin: Alignment.centerLeft, end: Alignment.centerRight),
          borderRadius: BorderRadius.circular(26),
          boxShadow: [BoxShadow(color: const Color(0xFF3B6CF6).withValues(alpha: 0.30), blurRadius: 16, offset: const Offset(0, 6))],
        ),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => onTap(i),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutBack,
                        width: i == index ? 44 : 34,
                        height: i == index ? 38 : 32,
                        decoration: BoxDecoration(
                          color: i == index ? Colors.white.withValues(alpha: 0.22) : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Badge(
                          isLabelVisible: items[i].$3 > 0,
                          label: Text('${items[i].$3}'),
                          backgroundColor: const Color(0xFFE5484D),
                          child: Icon(items[i].$1, color: i == index ? Colors.white : Colors.white.withValues(alpha: 0.68), size: i == index ? 25 : 23),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        items[i].$2,
                        maxLines: 1,
                        style: TextStyle(
                          color: i == index ? Colors.white : Colors.white.withValues(alpha: 0.68),
                          fontSize: 11.5,
                          fontWeight: i == index ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Whose list a shared file is: the supplier whose name is in the file's
/// name first (marked), then the others.
Future<Supplier?> pickSupplierFor(BuildContext context, Catalog catalog, String fileName) {
  final f = Catalog.fold(fileName);
  bool named(Supplier s) {
    final words = Catalog.fold(s.name).split(RegExp(r'[^a-z0-9]+')).where((w) => w.length >= 3).toList();
    return words.isNotEmpty && words.every(f.contains);
  }

  final all = catalog.suppliers.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  final guess = [
    for (final s in all)
      if (named(s)) s,
  ];
  final rest = [
    for (final s in all)
      if (!guess.contains(s)) s,
  ];
  return showModalBottomSheet<Supplier>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text('قائمة أي مورد؟', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                fileName,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.right,
                style: const TextStyle(color: Colors.black54),
              ),
            ),
            for (final s in [...guess, ...rest])
              ListTile(
                leading: Icon(guess.contains(s) ? Icons.star_rounded : Icons.store_rounded, color: guess.contains(s) ? Colors.amber : null),
                title: Text(s.label, style: TextStyle(fontWeight: guess.contains(s) ? FontWeight.w800 : null)),
                subtitle: Text(
                  [
                    if (guess.contains(s)) 'اسمه في اسم الملف',
                    if (catalog.lastLists[s.id] case final l?) 'آخر قائمة ${l.uploadedAt.day}/${l.uploadedAt.month}',
                    if (!s.active) 'مخفي',
                  ].join(' · '),
                ),
                onTap: () => Navigator.pop(context, s),
              ),
          ],
        ),
      ),
    ),
  );
}
