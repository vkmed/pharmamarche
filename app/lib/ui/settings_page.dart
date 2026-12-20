import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/catalog.dart';
import '../data/models.dart';
import 'password_dialog.dart';

/// The preferred suppliers, in order, and the medicines with their own supplier.
class SettingsPage extends StatefulWidget {
  final Profile profile;
  final Catalog catalog;
  const SettingsPage({super.key, required this.profile, required this.catalog});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  Widget build(BuildContext context) {
    final c = widget.catalog;
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final ranked = [
            for (final id in c.rank)
              if (c.suppliers[id]?.active ?? false) c.suppliers[id]!,
          ];
          final others = [
            for (final s in c.activeSuppliers)
              if (!c.rank.contains(s.id)) s,
          ];
          final pins = c.productPref.entries.where((e) => c.products.containsKey(e.key)).toList()
            ..sort((a, b) => c.products[a.key]!.name.compareTo(c.products[b.key]!.name));
          return ListView(
            children: [
              Card(
                margin: const EdgeInsets.all(12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'كيف يُختار المورد لكل دواء؟\n'
                    '1. المورد الذي حددته لهذا الدواء بالذات (⭐).\n'
                    '2. ثم الموردون المفضلون بالترتيب أدناه: الأول المتوفر عنده الدواء.\n'
                    '3. وإن لم يتوفر عند أي مفضّل: الأرخص.',
                    style: t.textTheme.bodyMedium,
                  ),
                ),
              ),
              _title(context, 'الموردون المفضلون (اسحب لتغيير الترتيب)'),
              if (ranked.isEmpty) const ListTile(title: Text('لا يوجد: يُختار الأرخص دائمًا.')),
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: (a, b) {
                  final ids = [for (final s in ranked) s.id];
                  ids.insert(b, ids.removeAt(a));
                  c.saveRank(ids);
                },
                children: [
                  for (final (i, s) in ranked.indexed)
                    ListTile(
                      key: ValueKey(s.id),
                      leading: CircleAvatar(radius: 14, child: Text('${i + 1}')),
                      title: Text(s.label),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.star, color: Colors.amber),
                            tooltip: 'إزالة من المفضلين',
                            onPressed: () => c.saveRank([
                              for (final r in ranked)
                                if (r.id != s.id) r.id,
                            ]),
                          ),
                          ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                        ],
                      ),
                    ),
                ],
              ),
              if (others.isNotEmpty) _title(context, 'باقي الموردين'),
              for (final s in others)
                ListTile(
                  title: Text(s.label),
                  subtitle: Text(c.lastLists[s.id] == null ? 'لا قائمة بعد' : 'آخر قائمة: ${_d(c.lastLists[s.id]!.uploadedAt)}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.star_border),
                    tooltip: 'اجعله مفضلًا',
                    onPressed: () => c.saveRank([for (final r in ranked) r.id, s.id]),
                  ),
                ),
              _title(context, 'أدوية لها مورد خاص (⭐)'),
              if (pins.isEmpty) const ListTile(title: Text('لا يوجد'), subtitle: Text('من قائمة الأدوية: اضغط على دواء، ثم اضغط مطولًا على المورد.')),
              for (final e in pins)
                ListTile(
                  title: Text(c.products[e.key]!.name, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                  subtitle: Text(c.suppliers[e.value]?.label ?? '?'),
                  trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => c.setProductPref(e.key, null)),
                ),
              const Divider(height: 32),
              ListTile(
                leading: const Icon(Icons.local_pharmacy),
                title: Text(widget.profile.name),
                subtitle: Text('${widget.profile.phone}  ${widget.profile.city}', textDirection: TextDirection.ltr, textAlign: TextAlign.right),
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
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }

  static String _d(DateTime d) => '${d.day}/${d.month}/${d.year}';

  Widget _title(BuildContext context, String s) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(s, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
  );
}
