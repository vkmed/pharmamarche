import 'package:flutter/material.dart';

import '../core/push.dart';
import '../data/cart.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import 'admin/admin_page.dart';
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

class _HomePageState extends State<HomePage> {
  final catalog = Catalog();
  late final cart = Cart(catalog);
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    catalog.load();
    Push.register();
  }

  @override
  void dispose() {
    cart.dispose();
    catalog.dispose();
    super.dispose();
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
