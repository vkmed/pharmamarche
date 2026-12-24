import 'dart:async';

import 'package:flutter/material.dart';

import '../core/whatsapp.dart';
import '../data/cart.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import '../data/outbox.dart';
import '../data/repo.dart';
import 'offer_sheet.dart';
import 'theme.dart';

class CatalogPage extends StatefulWidget {
  final Catalog catalog;
  final Cart cart;
  final VoidCallback onDone; // «تم»: to the order
  const CatalogPage({super.key, required this.catalog, required this.cart, required this.onDone});

  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  final _q = TextEditingController();
  String? _supplier; // one company only (owner 2026-12-19)
  bool _newOnly = false;

  /// CAMEC's medicines (owner 2026-12-20: «ظاهرة الفوق جنب الموردين»).
  bool _camec = false;
  CamecShow _show = CamecShow.all;

  /// The shortages list on show (owner 2026-12-20: suggestion 2).
  bool _short = false;

  /// A search that finds nothing is told to the admin (suggestion 9), once.
  Timer? _missTimer;
  String? _missed;

  /// Back to the top of a long list (owner 2026-12-25).
  final _scroll = ScrollController();
  final _farDown = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _farDown.value = _scroll.hasClients && _scroll.offset > 900);
  }

  void _searched(String q) {
    setState(() {});
    _missTimer?.cancel();
    final t = q.trim();
    if (t.length < 3 || _camec || _short) return;
    _missTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted || _q.text.trim() != t || t == _missed) return;
      if (widget.catalog.search(t).isEmpty && widget.catalog.search(t, from: widget.catalog.camecSorted).isEmpty) {
        _missed = t;
        Repo.logMiss(t);
      }
    });
  }

  @override
  void dispose() {
    _missTimer?.cancel();
    _q.dispose();
    _scroll.dispose();
    _farDown.dispose();
    super.dispose();
  }

  /// The shortages available at a supplier go to the order, and off the list.
  void _shortagesToOrder() {
    final c = widget.catalog;
    var added = 0;
    for (final p in c.shortageList) {
      if (!c.available(p.id)) continue;
      if (widget.cart.qtyOf(p.id) == 0) widget.cart.setQty(p.id, c.shortages[p.id]!.clamp(1, 9999).toDouble());
      c.setShortage(p.id, null).catchError((_) {});
      added++;
    }
    final left = c.shortages.length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(added == 0 ? 'لا شيء من النواقص متوفر الآن' : 'أُضيف $added دواء للطلبية${left > 0 ? ' · بقي $left غير متوفر' : ''}')),
    );
  }

  /// On or off the shortages list.
  Widget _shortBtn(Product p) {
    final on = widget.catalog.shortages.containsKey(p.id);
    return IconButton(
      tooltip: on ? 'إزالة من النواقص' : 'أضف إلى النواقص',
      visualDensity: VisualDensity.compact,
      icon: Icon(on ? Icons.playlist_add_check_rounded : Icons.playlist_add_rounded, color: on ? AppColors.orange : AppColors.muted),
      onPressed: () async {
        try {
          await widget.catalog.setShortage(p.id, on ? null : 1);
          if (!mounted) return;
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(on ? 'أُزيل من النواقص' : 'أُضيف إلى النواقص')));
        } catch (_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر الحفظ: تحقق من الإنترنت')));
        }
      },
    );
  }

  /// Choose the company shown: all, or one (with its count and its new medicines).
  Future<void> _pickSupplier() async {
    final catalog = widget.catalog;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.apps_rounded),
              title: const Text('كل الموردين', style: TextStyle(fontWeight: FontWeight.w800)),
              trailing: _supplier == null ? const Icon(Icons.check_rounded, color: AppColors.primary) : null,
              onTap: () => Navigator.pop(context, ''),
            ),
            ListTile(
              leading: const Icon(Icons.account_balance_rounded, color: AppColors.success),
              title: const Text('أدوية كامك', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('${catalog.camecSorted.length} دواء · ${catalog.camecSorted.where((p) => catalog.available(p.id)).length} متوفر'),
              trailing: _camec ? const Icon(Icons.check_rounded, color: AppColors.primary) : null,
              onTap: () => Navigator.pop(context, 'camec'),
            ),
            for (final sup in catalog.activeSuppliers)
              Builder(
                builder: (context) {
                  final (n, fresh) = catalog.countOf(sup.id);
                  return ListTile(
                    leading: const Icon(Icons.storefront_rounded),
                    title: Text(sup.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('$n دواء${fresh > 0 ? ' · $fresh جديد' : ''}'),
                    trailing: _supplier == sup.id ? const Icon(Icons.check_rounded, color: AppColors.primary) : null,
                    onTap: () => Navigator.pop(context, sup.id),
                  );
                },
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    setState(() {
      _camec = picked == 'camec';
      _supplier = picked.isEmpty || _camec ? null : picked;
      if (_camec) _newOnly = false;
    });
  }

  /// New lists since the last look (suggestion 7) and cheaper prices for what
  /// was ordered before (suggestion 1).
  /// Without the internet: the phone's copy, and how old it is.
  Widget _offline() {
    final c = widget.catalog;
    if (!c.offline) return const SizedBox();
    final at = c.fetchedAt;
    final when = at == null ? '' : ' · آخر تحديث ${at.day}/${at.month} ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    return ValueListenableBuilder<int>(
      valueListenable: Outbox.waiting,
      builder: (context, n, _) => Container(
        margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: AppColors.orange.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_rounded, color: AppColors.orange),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'بدون إنترنت: الأسعار المحفوظة على الهاتف$when${n > 0 ? '\n$n عملية تنتظر الاتصال' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(onPressed: c.load, child: const Text('إعادة')),
          ],
        ),
      ),
    );
  }

  /// What is waiting to be seen (owner 2026-12-20: «تجتمع فوق في شبه جرس»):
  /// new lists, CAMEC medicines they brought, cheaper prices.
  int get _alertCount {
    final c = widget.catalog;
    final fresh = c.freshLists;
    final camecIn = fresh.isEmpty ? 0 : c.camecFilter(c.camecSorted, CamecShow.fresh).length;
    return fresh.length + (camecIn > 0 ? 1 : 0) + (c.priceDrops.isNotEmpty ? 1 : 0);
  }

  /// One supplier on show, and only what its last list brought.
  void _showSupplier(String id, {bool newOnly = true}) => setState(() {
    _supplier = id;
    _camec = false;
    _newOnly = newOnly && widget.catalog.countOf(id).$2 > 0;
  });

  Future<void> _openAlerts() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (context, scroll) => ListenableBuilder(
          listenable: widget.catalog,
          builder: (context, _) => ListView(controller: scroll, padding: const EdgeInsets.only(bottom: 24), children: _alerts(() => Navigator.pop(context))),
        ),
      ),
    );
  }

  List<Widget> _alerts(VoidCallback close) {
    final catalog = widget.catalog;
    final fresh = catalog.freshLists;
    final drops = catalog.priceDrops;
    // CAMEC's medicines a new list brought (owner 2026-12-20: «ياتي به اشعار ويظهر»)
    final camecIn = catalog.camecFilter(catalog.camecSorted, CamecShow.fresh).length;
    final lists = [
      for (final l in catalog.lastLists.values)
        if (catalog.suppliers[l.supplierId]?.active ?? false) l,
    ]..sort((a, b) => b.uploadedAt.compareTo(a.uploadedAt));
    Widget card({required Color color, required IconData icon, required String text, VoidCallback? onTap}) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
      child: Material(
        color: color.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: color.withValues(alpha: 0.35)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
            child: Row(
              children: [
                Icon(icon, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(fontWeight: FontWeight.w800, color: color),
                  ),
                ),
                if (onTap != null) const Icon(Icons.chevron_left_rounded),
              ],
            ),
          ),
        ),
      ),
    );
    String when(DateTime d) => '${d.day}/${d.month} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 10, 4),
        child: Row(
          children: [
            const Expanded(
              child: Text('التنبيهات', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            ),
            if (fresh.isNotEmpty)
              TextButton(
                onPressed: () {
                  catalog.markListsSeen();
                  close();
                },
                child: const Text('تمت المشاهدة'),
              ),
          ],
        ),
      ),
      if (camecIn > 0)
        card(
          color: AppColors.success,
          icon: Icons.account_balance_rounded,
          text: 'وصل $camecIn دواء من أدوية كامك',
          onTap: () {
            close();
            setState(() {
              _camec = true;
              _show = CamecShow.fresh;
              _supplier = null;
              _newOnly = false;
            });
          },
        ),
      if (drops.isNotEmpty)
        card(
          color: AppColors.success,
          icon: Icons.trending_down_rounded,
          text: 'انخفض سعر ${drops.length} دواء طلبته سابقًا',
          onTap: () {
            close();
            _showDrops();
          },
        ),
      const Padding(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 4),
        child: Text(
          'آخر قائمة لكل مورد',
          style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.muted),
        ),
      ),
      for (final l in lists)
        Builder(
          builder: (context) {
            final unseen = fresh.contains(l);
            final n = catalog.countOf(l.supplierId).$2;
            return ListTile(
              leading: Badge(
                isLabelVisible: unseen,
                smallSize: 10,
                child: Icon(Icons.description_rounded, color: unseen ? AppColors.primary : AppColors.muted),
              ),
              title: Text(catalog.suppliers[l.supplierId]?.label ?? '', style: TextStyle(fontWeight: unseen ? FontWeight.w800 : FontWeight.w600)),
              subtitle: Text('${when(l.uploadedAt)} · ${l.lineCount} دواء${n > 0 ? ' · $n جديد' : ''}'),
              trailing: const Icon(Icons.chevron_left_rounded),
              onTap: () {
                close();
                _showSupplier(l.supplierId);
              },
            );
          },
        ),
      if (lists.isEmpty) const ListTile(title: Text('لا قوائم بعد')),
    ];
  }

  Future<void> _showDrops() async {
    final catalog = widget.catalog;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (context, scroll) => ListenableBuilder(
          listenable: widget.cart,
          builder: (context, _) {
            final drops = catalog.priceDrops;
            return ListView(
              controller: scroll,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text('أرخص الآن مما دفعت آخر مرة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
                for (final d in drops)
                  ListTile(
                    title: Text(
                      d.product.name,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'كان ${money(d.was)}${d.wasFrom == null ? '' : ' عند ${catalog.suppliers[d.wasFrom]?.label ?? ''}'}'
                      ' ← الآن ${money(d.now.price)} عند ${catalog.suppliers[d.now.supplierId]?.label ?? ''}',
                    ),
                    trailing: widget.cart.qtyOf(d.product.id) > 0
                        ? const Icon(Icons.check_circle_rounded, color: AppColors.success)
                        : IconButton(
                            tooltip: 'أضف للطلبية',
                            icon: const Icon(Icons.add_shopping_cart_rounded, color: AppColors.primary),
                            onPressed: () {
                              widget.cart.setQty(d.product.id, 1);
                              widget.cart.setSupplier(d.product.id, d.now.supplierId);
                            },
                          ),
                  ),
                const SizedBox(height: 16),
              ],
            );
          },
        ),
      ),
    );
  }

  /// One supplier shown (owner 2026-12-20): its last list, and two choices:
  /// all its medicines, or the new ones (in its new file, not in the one before).
  Widget _supplierPanel() {
    final c = widget.catalog;
    final id = _supplier;
    if (id == null || _camec) return const SizedBox();
    final (n, fresh) = c.countOf(id);
    final l = c.lastLists[id];
    final camecNew = [
      for (final p in c.camecSorted)
        if (c.offer(p.id, id)?.isNew ?? false) p,
    ].length;
    Widget chip(String label, bool on, VoidCallback tap, Color color) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        labelStyle: const TextStyle(fontWeight: FontWeight.w800),
        selected: on,
        showCheckmark: false,
        selectedColor: color.withValues(alpha: 0.15),
        side: BorderSide(color: on ? color : AppColors.border),
        backgroundColor: AppColors.panel,
        onSelected: (_) => tap(),
      ),
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l == null ? 'لا قائمة بعد' : 'آخر قائمة: ${l.uploadedAt.day}/${l.uploadedAt.month}/${l.uploadedAt.year} · ${l.fileName}',
            style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                chip('كل أدويته ($n)', !_newOnly, () => setState(() => _newOnly = false), AppColors.primary),
                chip('الجديد في الملف الأخير ($fresh)', _newOnly, () => setState(() => _newOnly = true), AppColors.orange),
                if (camecNew > 0)
                  chip(
                    'منها كامك ($camecNew)',
                    false,
                    () => setState(() {
                      _camec = true;
                      _show = CamecShow.fresh;
                      _supplier = null;
                      _newOnly = false;
                    }),
                    AppColors.success,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filters() {
    final catalog = widget.catalog;
    final fresh = _supplier == null ? catalog.newCount : catalog.countOf(_supplier!).$2;
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        children: [
          ActionChip(
            avatar: Icon(Icons.storefront_rounded, size: 18, color: _supplier == null ? AppColors.muted : AppColors.primary),
            label: Text(_supplier == null ? 'كل الموردين ▾' : '${catalog.suppliers[_supplier]?.label ?? ''} ▾'),
            labelStyle: TextStyle(fontWeight: FontWeight.w800, color: _supplier == null ? null : AppColors.primary),
            side: BorderSide(color: _supplier == null ? AppColors.border : AppColors.primary),
            backgroundColor: AppColors.panel,
            onPressed: _pickSupplier,
          ),
          const SizedBox(width: 8),
          FilterChip(
            avatar: Icon(Icons.account_balance_rounded, size: 18, color: _camec ? Colors.white : AppColors.success),
            label: Text('كامك (${catalog.camecSorted.length})'),
            labelStyle: TextStyle(fontWeight: FontWeight.w800, color: _camec ? Colors.white : AppColors.success),
            selected: _camec,
            showCheckmark: false,
            selectedColor: AppColors.success,
            side: const BorderSide(color: AppColors.success),
            backgroundColor: AppColors.panel,
            onSelected: (v) => setState(() {
              _camec = v;
              if (v) {
                _supplier = null;
                _newOnly = false;
                _short = false;
              }
            }),
          ),
          const SizedBox(width: 8),
          FilterChip(
            avatar: Icon(Icons.playlist_add_check_rounded, size: 18, color: _short ? Colors.white : AppColors.orange),
            label: Text('النواقص (${catalog.shortages.length})'),
            labelStyle: TextStyle(fontWeight: FontWeight.w800, color: _short ? Colors.white : AppColors.orange),
            selected: _short,
            showCheckmark: false,
            selectedColor: AppColors.orange,
            side: const BorderSide(color: AppColors.orange),
            backgroundColor: AppColors.panel,
            onSelected: (v) => setState(() {
              _short = v;
              if (v) {
                _camec = false;
                _supplier = null;
                _newOnly = false;
              }
            }),
          ),
          if (!_camec && !_short && _supplier == null) ...[
            const SizedBox(width: 8),
            FilterChip(
              avatar: const Icon(Icons.fiber_new_rounded, size: 18, color: AppColors.orange),
              label: Text('الجديد ($fresh)'),
              labelStyle: const TextStyle(fontWeight: FontWeight.w800),
              selected: _newOnly,
              showCheckmark: false,
              selectedColor: AppColors.orange.withValues(alpha: 0.15),
              side: BorderSide(color: _newOnly ? AppColors.orange : AppColors.border),
              backgroundColor: AppColors.panel,
              onSelected: (v) => setState(() => _newOnly = v),
            ),
          ],
          if (_supplier != null || _newOnly || _camec || _short) ...[
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.close_rounded, size: 18),
              label: const Text('إلغاء'),
              backgroundColor: AppColors.panel,
              side: const BorderSide(color: AppColors.border),
              onPressed: () => setState(() {
                _supplier = null;
                _newOnly = false;
                _camec = false;
                _short = false;
              }),
            ),
          ],
        ],
      ),
    );
  }

  /// CAMEC's medicines: all, at a supplier, at none, the favourites.
  Widget _camecFilters() {
    if (!_camec) return const SizedBox();
    final c = widget.catalog;
    final all = c.camecSorted;
    final n = {for (final v in CamecShow.values) v: c.camecFilter(all, v).length};
    Widget chip(CamecShow v, String label, IconData icon, Color color) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        avatar: Icon(icon, size: 17, color: color),
        label: Text('$label (${n[v]})'),
        labelStyle: const TextStyle(fontWeight: FontWeight.w700),
        selected: _show == v,
        showCheckmark: false,
        selectedColor: color.withValues(alpha: 0.15),
        side: BorderSide(color: _show == v ? color : AppColors.border),
        backgroundColor: AppColors.panel,
        onSelected: (_) => setState(() => _show = v),
      ),
    );
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        children: [
          chip(CamecShow.all, 'الكل', Icons.apps_rounded, AppColors.primary),
          if (n[CamecShow.fresh]! > 0) chip(CamecShow.fresh, 'وصل جديدًا', Icons.fiber_new_rounded, AppColors.orange),
          chip(CamecShow.available, 'متوفر عند الموردين', Icons.check_circle_rounded, AppColors.success),
          chip(CamecShow.missing, 'غير متوفر', Icons.remove_circle_outline_rounded, AppColors.muted),
          chip(CamecShow.watched, 'المفضلة', Icons.notifications_active_rounded, Colors.amber.shade700),
        ],
      ),
    );
  }

  /// A CAMEC favourite: told when a supplier brings it (owner 2026-12-20: «أماريل أتى»).
  Widget _bell(Product p) {
    final on = widget.catalog.watches.contains(p.id);
    return IconButton(
      tooltip: on ? 'إزالة من المفضلة' : 'المفضلة: نبّهني عندما يأتي به مورد',
      visualDensity: VisualDensity.compact,
      icon: Icon(on ? Icons.notifications_active_rounded : Icons.notifications_none_rounded, color: on ? Colors.amber.shade700 : AppColors.muted),
      onPressed: () async {
        try {
          await widget.catalog.toggleWatch(p.id);
          if (!mounted) return;
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(on ? 'أُزيل من المفضلة' : 'في المفضلة: يصلك إشعار عندما يأتي به مورد')));
        } catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر الحفظ: تحقق من الإنترنت')));
        }
      },
    );
  }

  Widget _camecTag(Product p) {
    final lab = widget.catalog.camec[p.id];
    return Container(
      margin: const EdgeInsets.only(top: 3),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(color: AppColors.success.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
      child: Text(
        'كامك${lab == null || lab.isEmpty ? '' : ' · \u2068$lab\u2069'}',
        style: const TextStyle(color: AppColors.success, fontSize: 11.5, fontWeight: FontWeight.w800),
      ),
    );
  }

  /// What the pharmacy sells it at (owner 2026-12-25): the state's price when
  /// its list has it (blue), else CAPHA's rule (up to 200 + 25 %, above + 15 %).
  Widget _saleLine(Product p, double cost) {
    final official = widget.catalog.official[p.id] != null;
    return Text(
      'البيع ${money(widget.catalog.saleOf(p.id, cost))}',
      style: TextStyle(color: official ? AppColors.primary : AppColors.muted, fontSize: 11.5, fontWeight: FontWeight.w700),
    );
  }

  /// The Ministry's price, small under the name (owner 2026-12-24: «تطلع في
  /// خانة صغيرة»), and beside it the list's wholesale price, the price the
  /// pharmacy buys at («س.الشراء», not «الجملة»).
  Widget _officialTag(Product p) {
    final o = widget.catalog.official[p.id];
    if (o == null) return const SizedBox();
    return Container(
      margin: const EdgeInsets.only(top: 3),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(6)),
      child: Text(
        'السعر المعتمد ${money(o.public)} · س.الشراء ${money(o.wholesale)}',
        style: const TextStyle(color: AppColors.primary, fontSize: 11.5, fontWeight: FontWeight.w800),
      ),
    );
  }

  /// A CAMEC medicine no supplier has: its name, its lab, the favourite.
  Widget _missingRow(Product p) {
    final on = widget.catalog.watches.contains(p.id);
    return Container(
      key: ValueKey(p.id),
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          _shortBtn(p),
          Expanded(
            child: Column(
              children: [
                Text(
                  p.name,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.muted),
                ),
                _camecTag(p),
                _officialTag(p),
                const SizedBox(height: 3),
                Text(
                  on ? 'غير متوفر · يصلك إشعار عندما يأتي به مورد' : 'غير متوفر عند الموردين',
                  style: TextStyle(color: on ? Colors.amber.shade800 : AppColors.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          _bell(p),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    return Scaffold(
      appBar: AppBar(
        title: const Text('PharmaMarché'),
        actions: [
          IconButton(onPressed: catalog.load, icon: const Icon(Icons.refresh_rounded), tooltip: 'تحديث'),
          ListenableBuilder(
            listenable: catalog,
            builder: (context, _) {
              final n = _alertCount;
              return IconButton(
                tooltip: 'التنبيهات',
                onPressed: _openAlerts,
                icon: Badge(
                  isLabelVisible: n > 0,
                  label: Text('$n'),
                  backgroundColor: AppColors.danger,
                  child: Icon(n > 0 ? Icons.notifications_active_rounded : Icons.notifications_none_rounded, color: n > 0 ? AppColors.primary : null),
                ),
              );
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([catalog, widget.cart]),
        builder: (context, _) {
          if (catalog.loading && catalog.sorted.isEmpty) return const Center(child: CircularProgressIndicator());
          if (catalog.error != null && catalog.sorted.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('تعذّر التحميل: ${catalog.error}', textAlign: TextAlign.center),
              ),
            );
          }
          final list = _short
              ? catalog.search(_q.text, from: catalog.shortageList)
              : _camec
              ? catalog.camecFilter(catalog.search(_q.text, from: catalog.camecSorted), _show)
              : catalog.filter(catalog.search(_q.text), supplierId: _supplier, newOnly: _newOnly);
          return Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    RefreshIndicator(
                      onRefresh: catalog.load,
                      child: CustomScrollView(
                        controller: _scroll,
                        slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
                              child: TextField(
                                controller: _q,
                                onChanged: _searched,
                                decoration: InputDecoration(
                                  hintText: 'ابحث عن دواء… (مثال: para 500)',
                                  prefixIcon: const Icon(Icons.search_rounded),
                                  suffixIcon: _q.text.isEmpty ? null : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(_q.clear)),
                                ),
                              ),
                            ),
                          ),
                          SliverToBoxAdapter(child: _offline()),
                          SliverToBoxAdapter(child: _filters()),
                          SliverToBoxAdapter(child: _supplierPanel()),
                          SliverToBoxAdapter(child: _camecFilters()),
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                            sliver: DecoratedSliver(
                              decoration: BoxDecoration(
                                color: AppColors.panel,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: AppColors.border),
                              ),
                              sliver: SliverMainAxisGroup(
                                slivers: [
                                  SliverToBoxAdapter(
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                                      child: Row(
                                        children: [
                                          Icon(
                                            _camec ? Icons.account_balance_rounded : Icons.inventory_2_rounded,
                                            color: _camec ? AppColors.success : AppColors.primary,
                                            size: 24,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              '${_short ? 'النواقص' : (_camec ? 'أدوية كامك' : 'الأدوية')} (${list.length})',
                                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                                            ),
                                          ),
                                          if (_short && list.isNotEmpty)
                                            FilledButton.icon(
                                              onPressed: _shortagesToOrder,
                                              icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                                              label: const Text('المتوفر إلى الطلبية'),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (list.isEmpty)
                                    SliverToBoxAdapter(
                                      child: Padding(
                                        padding: const EdgeInsets.all(24),
                                        child: Text(
                                          _short
                                              ? 'لا نواقص: اضغط ✚ بجانب أي دواء نفد عندك لتضيفه هنا، ثم حوّلها كلها إلى طلبية.'
                                              : catalog.sorted.isEmpty
                                              ? 'لا توجد أدوية بعد: تُضاف من قوائم الموردين.'
                                              : 'لا نتيجة',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(color: AppColors.muted),
                                        ),
                                      ),
                                    )
                                  else
                                    SliverList.builder(itemCount: list.length, itemBuilder: (context, i) => _row(list[i])),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 16,
                      bottom: 16,
                      child: ValueListenableBuilder(
                        valueListenable: _farDown,
                        builder: (context, far, _) => AnimatedScale(
                          scale: far ? 1 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: FloatingActionButton.small(
                            heroTag: 'top',
                            tooltip: 'إلى الأعلى',
                            onPressed: () => _scroll.animateTo(0, duration: const Duration(milliseconds: 400), curve: Curves.easeOut),
                            child: const Icon(Icons.keyboard_arrow_up_rounded, size: 30),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _bottom(),
            ],
          );
        },
      ),
    );
  }

  /// One medicine: its name, the supplier chosen and its price, the quantity.
  Widget _row(Product p) {
    final catalog = widget.catalog;
    if (!catalog.available(p.id)) return _missingRow(p);
    final camec = catalog.isCamec(p.id);
    final cart = widget.cart;
    final line = cart.lines[p.id];
    // one company shown: its own offer; else the one the order takes
    final best = _supplier != null ? catalog.offer(p.id, _supplier!) : (line != null ? cart.offerOf(line) : catalog.choose(p.id));
    final n = catalog.offersOf[p.id]?.length ?? 0;
    final q = cart.qtyOf(p.id);
    final cheapest = catalog.cheapest(p.id)?.price;
    final isCheapest = n > 1 && best?.price != null && best!.price == cheapest;
    final pinned = catalog.productPref[p.id] != null;
    const small = TextStyle(color: AppColors.muted, fontSize: 13);
    return Container(
      key: ValueKey(p.id),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: q > 0 ? AppColors.primary.withValues(alpha: 0.05) : null,
        border: const Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _shortBtn(p),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      p.name,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                    ),
                    if (camec) _camecTag(p),
                    _officialTag(p),
                  ],
                ),
              ),
              if (camec) _bell(p) else const SizedBox(width: 40),
            ],
          ),
          if (best?.isNew ?? false)
            Container(
              margin: const EdgeInsets.only(top: 3),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              decoration: BoxDecoration(color: AppColors.orange.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
              child: Text(
                '${best!.manual ? 'وصل (مضاف يدويًا)' : 'جديد'} عند ${catalog.suppliers[best.supplierId]?.label ?? ''}',
                style: const TextStyle(color: AppColors.orange, fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
            ),
          const SizedBox(height: 2),
          InkWell(
            onTap: () => pickSupplier(context, catalog, p.id),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(pinned ? Icons.star_rounded : Icons.storefront_rounded, size: 16, color: pinned ? Colors.amber : AppColors.muted),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(catalog.suppliers[best?.supplierId]?.label ?? '', style: small, overflow: TextOverflow.ellipsis),
                  ),
                  if (n > 1) ...[
                    const SizedBox(width: 8),
                    Text(
                      n == 2 ? '+مورد آخر' : '+${n - 1} موردين',
                      style: const TextStyle(color: AppColors.primary, fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          // the price, the quantity, the total (owner's choice: design 3)
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    const Text('السعر', style: TextStyle(color: AppColors.muted, fontSize: 11.5)),
                    Text(money(best?.price), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    if (best?.price case final cost? when cost > 0) _saleLine(p, cost),
                    if (isCheapest)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: AppColors.success.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                        child: const Text(
                          'الأرخص',
                          style: TextStyle(color: AppColors.success, fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                  ],
                ),
              ),
              QtyStepper(
                value: q,
                onChanged: (v) {
                  cart.setQty(p.id, v);
                  // taken from the company shown
                  if (_supplier != null && v > 0 && best != null) cart.setSupplier(p.id, _supplier);
                },
              ),
              Expanded(
                child: Column(
                  children: [
                    const Text('المجموع', style: TextStyle(color: AppColors.muted, fontSize: 11.5)),
                    Text(
                      q > 0 && best?.price != null ? money(best!.price! * q) : '—',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: q > 0 ? AppColors.primary : AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bottom() {
    final cart = widget.cart;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.panel,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
          child: Row(
            children: [
              const Icon(Icons.shopping_cart_rounded, color: AppColors.primary, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'المختار: ${cart.count} دواء · ${money(cart.total)}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(
                width: 110,
                child: FilledButton(
                  onPressed: cart.isEmpty
                      ? null
                      : () {
                          FocusManager.instance.primaryFocus?.unfocus();
                          widget.onDone();
                        },
                  child: const Text('تم'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
