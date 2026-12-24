import 'package:flutter/material.dart';

import '../../core/supplier_file.dart';
import '../../core/whatsapp.dart';
import '../../data/catalog.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../theme.dart';

/// One medicine under several names (owner 2026-12-25: «CELESTENE GOUTTE …
/// CELESTENE GTTES BUV … واحد»): the names the Ministry's list gives one
/// entry, offered to be joined; and any two joined by hand.
class DuplicatesPage extends StatefulWidget {
  final Catalog catalog;
  const DuplicatesPage({super.key, required this.catalog});

  @override
  State<DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends State<DuplicatesPage> {
  /// The groups set aside («ليست واحدًا»), for this session.
  static final _notSame = <String>{};

  Catalog get c => widget.catalog;

  /// The medicines that suppliers have, grouped by their entry in the list.
  List<(String, List<Product>)> get _groups {
    final by = <String, List<Product>>{};
    for (final e in c.official.entries) {
      final p = c.products[e.key];
      if (p == null || !c.available(p.id)) continue;
      by.putIfAbsent(e.value.id, () => []).add(p);
    }
    // one entry, several boxes or strengths (B/10 and B/20, 10MG and 20MG): each its own group
    final groups = <(String, List<Product>)>[];
    for (final e in by.entries) {
      final parts = <List<Product>>[];
      for (final p in e.value) {
        final fit = parts.where((g) => g.every((q) => !NameMatcher.clash(p.name, q.name))).firstOrNull;
        fit == null ? parts.add([p]) : fit.add(p);
      }
      for (final (i, g) in parts.indexed) {
        final key = '${e.key}#$i';
        if (g.length > 1 && !_notSame.contains(key)) groups.add((key, g..sort((a, b) => _n(b).compareTo(_n(a)))));
      }
    }
    return groups..sort((a, b) => c.official[a.$2.first.id]!.label.compareTo(c.official[b.$2.first.id]!.label));
  }

  int _n(Product p) => c.offersOf[p.id]?.length ?? 0;

  Future<void> _merge(Product keep, List<Product> dups) async {
    final m = ScaffoldMessenger.of(context);
    try {
      for (final d in dups) {
        if (d.id != keep.id) await Repo.mergeProducts(keep.id, d.id);
      }
      await c.load();
      m.showSnackBar(SnackBar(content: Text('صار دواءً واحدًا: ${keep.name}')));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('تعذّر الدمج: $e')));
    }
  }

  /// Which name stays.
  Future<void> _ask(List<Product> group) async {
    final keep = await showModalBottomSheet<Product>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('أي اسم يبقى؟', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            ),
            for (final p in group)
              ListTile(
                title: Text(p.name, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                subtitle: Text('${_n(p)} مورد'),
                onTap: () => Navigator.pop(context, p),
              ),
          ],
        ),
      ),
    );
    if (keep != null) await _merge(keep, group);
  }

  /// Two medicines picked by hand.
  Future<void> _byHand() async {
    final a = await _pick('الدواء الذي يبقى');
    if (a == null || !mounted) return;
    final b = await _pick('والذي يُدمج فيه (يختفي اسمه)');
    if (b == null || b.id == a.id || !mounted) return;
    if (NameMatcher.clash(a.name, b.name)) {
      final go = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('ليسا نفس الدواء؟'),
          content: Text('${a.name}\n${b.name}\n\nيختلفان في عدد العلبة (B/) أو في الجرعة أو في الشكل.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('رجوع')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('دمج رغم ذلك')),
          ],
        ),
      );
      if (go != true) return;
    }
    await _merge(a, [b]);
  }

  Future<Product?> _pick(String title) => showModalBottomSheet<Product>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      var q = '';
      return StatefulBuilder(
        builder: (context, set) {
          final list = q.trim().length < 2 ? const <Product>[] : c.search(q, from: c.products.values.toList()).take(30).toList();
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.7,
              child: Column(
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      autofocus: true,
                      decoration: const InputDecoration(hintText: 'ابحث عن دواء', prefixIcon: Icon(Icons.search_rounded)),
                      onChanged: (v) => set(() => q = v),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final p in list)
                          ListTile(
                            title: Text(p.name, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                            subtitle: Text('${_n(p)} مورد'),
                            onTap: () => Navigator.pop(context, p),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: _byHand, icon: const Icon(Icons.merge_rounded), label: const Text('دمج يدوي')),
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final groups = _groups;
          return ListView(
            padding: const EdgeInsets.only(bottom: 90),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'أسماء عند الموردين لدواء واحد في لائحة الوزارة: ${groups.length} مجموعة. اضغط «دمج» فتصير دواءً واحدًا بكل موردينه، ويتذكّر التطبيق ذلك في قوائمهم القادمة.',
                  style: const TextStyle(color: AppColors.muted, height: 1.5),
                ),
              ),
              for (final (id, g) in groups)
                Card(
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'في اللائحة: ${c.official[g.first.id]!.label} · ${money(c.official[g.first.id]!.public)}',
                          style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800),
                        ),
                        for (final p in g)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('• ${p.name}  (${_n(p)} مورد)', textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                          ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            FilledButton.icon(onPressed: () => _ask(g), icon: const Icon(Icons.merge_rounded), label: const Text('دمج')),
                            const SizedBox(width: 8),
                            TextButton(onPressed: () => setState(() => _notSame.add(id)), child: const Text('ليست واحدًا')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
