import 'package:flutter/material.dart';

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
        builder: (context, _) => NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            const NavigationDestination(icon: Icon(Icons.medication_outlined), selectedIcon: Icon(Icons.medication), label: 'الأدوية'),
            NavigationDestination(
              icon: Badge(isLabelVisible: !cart.isEmpty, label: Text('${cart.count}'), child: const Icon(Icons.shopping_cart_outlined)),
              selectedIcon: Badge(isLabelVisible: !cart.isEmpty, label: Text('${cart.count}'), child: const Icon(Icons.shopping_cart)),
              label: 'الطلبية',
            ),
            const NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: 'طلبياتي'),
            const NavigationDestination(icon: Icon(Icons.tune), label: 'الإعدادات'),
            if (admin) const NavigationDestination(icon: Icon(Icons.admin_panel_settings_outlined), label: 'الإدارة'),
          ],
        ),
      ),
    );
  }
}
