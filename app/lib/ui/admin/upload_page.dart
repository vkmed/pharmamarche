import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/push.dart';
import '../../core/supplier_file.dart';
import '../../core/whatsapp.dart';
import '../../data/catalog.dart';
import '../../data/models.dart';
import '../../data/repo.dart';
import '../theme.dart';

enum _How { linked, guessed, choose, fresh }

/// One line of the list and the medicine it is (or a new one).
class _Line {
  final SupplierLine line;
  final String key;
  Product? product;
  List<Product> choices;
  _How how;
  bool keep = true;
  _Line(this.line, this.key, this.product, this.choices, this.how);
}

List<SupplierLine> _read(Uint8List bytes) => SupplierFile.readPdf(bytes);

/// A supplier's list (PDF): read, each line matched to the catalogue's
/// medicine (its name remembered from the last lists, or guessed), checked by
/// the admin, then published: the supplier's offers become this list.
class UploadPage extends StatefulWidget {
  final Catalog catalog;
  final Supplier supplier;

  /// A file shared from WhatsApp (owner 2026-12-19): read at once, and with
  /// [auto] published by itself when no line needs the admin.
  final ({Uint8List bytes, String name})? file;
  final bool auto;
  const UploadPage({super.key, required this.catalog, required this.supplier, this.file, this.auto = false});

  @override
  State<UploadPage> createState() => _UploadPageState();
}

class _UploadPageState extends State<UploadPage> {
  String? _file, _err;
  List<_Line>? _lines;
  bool _busy = false;
  _How? _filter;

  /// Lines the admin must decide before a shared file is published.
  int _toDecide = 0;

  @override
  void initState() {
    super.initState();
    final f = widget.file;
    WidgetsBinding.instance.addPostFrameCallback((_) => f == null ? _pick() : _open(f.name, f.bytes, auto: widget.auto));
  }

  Future<void> _pick() async {
    final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    if (r.isEmpty) return;
    final f = r.single;
    await _open(f.name, await f.readAsBytes());
  }

  Future<void> _open(String name, Uint8List bytes, {bool auto = false}) async {
    setState(() {
      _busy = true;
      _err = null;
      _file = name;
      _toDecide = 0;
    });
    try {
      final lines = await compute(_read, bytes);
      if (lines.isEmpty) throw 'لم أجد أسطرًا بأسعار في هذا الملف (هل هو صورة ممسوحة؟)';
      final links = await Repo.nameLinks(widget.supplier.id);
      final products = widget.catalog.products;
      final matcher = NameMatcher<Product>(products.values.toList());
      final out = <_Line>[];
      final seen = <String>{};
      for (final l in lines) {
        final k = SupplierFile.key(l.name);
        if (!seen.add(k)) continue; // the same line twice
        final linked = products[links[k]];
        if (linked != null) {
          out.add(_Line(l, k, linked, const [], _How.linked));
          continue;
        }
        final (m, choices) = matcher.match(l.name);
        // the very same name: that medicine, whatever its price (owner
        // 2026-12-19: «VIT B DENK PLQ/10» sold by the strip here, by the box there)
        if (m != null && SupplierFile.key(m.name) == k) {
          out.add(_Line(l, k, m, const [], _How.linked));
          continue;
        }
        // a price far from the others' for it: maybe another product (a substitute): the admin says
        if (m != null && _farFromAll(l.price, m)) {
          out.add(_Line(l, k, null, [m], _How.choose));
          continue;
        }
        out.add(_Line(l, k, m, choices, m != null ? _How.guessed : (choices.isNotEmpty ? _How.choose : _How.fresh)));
      }
      // two lines of one list on one medicine: the second was a guess, the
      // admin says (owner 2026-12-19: a 50/1000 had gone into the 50/500)
      final taken = {
        for (final l in out)
          if (l.how == _How.linked) l.product!.id,
      };
      for (final l in out.where((l) => l.how == _How.guessed)) {
        if (!taken.add(l.product!.id)) {
          l.choices = [l.product!];
          l.product = null;
          l.how = _How.choose;
        }
      }
      setState(() => _lines = out);
      if (auto) {
        _toDecide = out.where((l) => l.how == _How.choose).length;
        // nothing to decide: the list is updated by itself
        if (_toDecide == 0) return await _publish();
      }
    } catch (e) {
      setState(() => _err = '$e');
    }
    setState(() => _busy = false);
  }

  /// The other suppliers' middle price for [p].
  double? _refPrice(Product p) {
    final ps = [
      for (final o in widget.catalog.offersOf[p.id] ?? const <Offer>[])
        if (o.supplierId != widget.supplier.id && (o.price ?? 0) > 0) o.price!,
    ]..sort();
    return ps.isEmpty ? null : ps[ps.length ~/ 2];
  }

  /// [price] far from every other supplier's price for [p] (one wrong offer does not decide).
  bool _farFromAll(double? price, Product p) {
    final ps = [
      for (final o in widget.catalog.offersOf[p.id] ?? const <Offer>[])
        if (o.supplierId != widget.supplier.id && (o.price ?? 0) > 0) o.price!,
    ];
    return ps.isNotEmpty && ps.every((x) => _farPrice(price, x));
  }

  /// One price half again the other (owner 2026-12-19: a substitute is always far cheaper or dearer).
  static bool _farPrice(double? a, double? b) => a != null && b != null && a > 0 && b > 0 && (a > b ? a / b : b / a) > 1.5;

  Future<void> _change(_Line l) async {
    final q = TextEditingController(text: l.line.name.split(' ').first);
    final matcher = NameMatcher<Product>(widget.catalog.products.values.toList());
    final picked = await showDialog<Object>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) {
          // what can be this line (same form, same doses) first, then the rest
          final words = Catalog.fold(q.text).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
          final hits = words.isEmpty
              ? const <Product>[]
              : [
                  for (final p in widget.catalog.products.values)
                    if (words.every(Catalog.fold(p.name).contains)) p,
                ];
          final all = {...l.choices, ?l.product, ...hits}.toList();
          final fit = [
            for (final p in all)
              if (matcher.fits(l.line.name, p)) p,
          ];
          final other = [
            for (final p in all)
              if (!fit.contains(p)) p,
          ]..sort((a, b) => a.name.compareTo(b.name));
          final lineForm = NameMatcher.formOf(l.line.name);
          Widget tile(Product p, bool ok) {
            final n = widget.catalog.offersOf[p.id]?.length ?? 0;
            final form = NameMatcher.formOf(p.name);
            final ref = _refPrice(p);
            final far = _farFromAll(l.line.price, p);
            return ListTile(
              dense: true,
              title: Text(
                p.name,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.right,
                style: TextStyle(color: ok ? null : AppColors.muted, fontWeight: p == l.product ? FontWeight.w800 : null),
              ),
              subtitle: Text(
                [
                  ?form,
                  n == 0 ? 'لا مورد' : (n == 1 ? 'مورد واحد' : (n == 2 ? 'موردان' : '$n موردين')),
                  if (ref != null) money(ref),
                  if (!ok) 'اسم أو شكل أو جرعة مختلفة',
                  if (far) 'فرق سعر كبير',
                ].join(' · '),
                style: TextStyle(color: ok && !far ? null : AppColors.orange),
              ),
              onTap: () => Navigator.pop(context, p),
            );
          }

          return AlertDialog(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.line.name, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 16)),
                if (lineForm != null) Text('الشكل: $lineForm', style: const TextStyle(fontSize: 13, color: AppColors.primary)),
              ],
            ),
            content: SizedBox(
              width: 420,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    controller: q,
                    onChanged: (_) => set(() {}),
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), isDense: true),
                  ),
                  ListTile(
                    leading: const Icon(Icons.fiber_new),
                    title: const Text('دواء جديد (غير موجود في الكتالوج)'),
                    onTap: () => Navigator.pop(context, 'new'),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final p in fit) tile(p, true),
                        if (other.isNotEmpty && fit.isNotEmpty) const Divider(),
                        for (final p in other) tile(p, false),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (picked == null) return;
    setState(() {
      if (picked is Product) {
        l.product = picked;
        l.how = _How.linked;
      } else {
        l.product = null;
        l.how = _How.fresh;
        l.choices = const [];
      }
    });
  }

  Future<void> _publish() async {
    final lines = _lines!;
    final undecided = lines.where((l) => l.keep && l.how == _How.choose).length;
    if (undecided > 0) {
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('أسطر لم تُحسم'),
          content: Text('$undecided سطرًا لها عدة احتمالات. ستُضاف كأدوية جديدة إن نشرت الآن، ولن يُسأل عنها مرة أخرى.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('رجوع')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('نشر')),
          ],
        ),
      );
      if (go != true) return;
    }
    setState(() => _busy = true);
    try {
      await Repo.publish(widget.supplier.id, _file ?? '', [
        for (final l in lines)
          if (l.keep)
            {
              'raw_key': l.key,
              'raw_name': l.line.name,
              'price': l.line.price,
              'product_id': l.product?.id,
              // only what is sure is remembered for the next lists: not a guess
              // every line published is remembered (owner 2026-12-19: «لماذا لم يحفظه
              // البرنامج»): the next list asks nothing already answered; a line left
              // undecided becomes its own medicine
              'remember': true,
              if (l.product == null) 'new_name': l.line.name,
            },
      ]);
      // the pharmacies' phones told (owner 2026-12-19: «اشعار طبيعي»)
      final told = await Push.notifyList(widget.supplier.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('نُشرت القائمة · $told')));
        Navigator.pop(context, true);
      }
    } catch (e) {
      setState(() {
        _busy = false;
        _err = 'تعذّر النشر: $e';
      });
    }
  }

  static const _label = {
    _How.linked: ('مربوط', Colors.green),
    _How.guessed: ('مطابقة تلقائية', Colors.blue),
    _How.choose: ('عدة احتمالات', Colors.orange),
    _How.fresh: ('دواء جديد', Colors.purple),
  };

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    final shown = lines == null
        ? const <_Line>[]
        : [
            for (final l in lines)
              if (_filter == null || l.how == _filter) l,
          ];
    return Scaffold(
      appBar: AppBar(title: Text('قائمة ${widget.supplier.label}')),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : lines == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_err != null)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(_err!, textAlign: TextAlign.center),
                    ),
                  FilledButton.icon(onPressed: _pick, icon: const Icon(Icons.picture_as_pdf), label: const Text('اختر ملف PDF')),
                ],
              ),
            )
          : Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      ChoiceChip(label: Text('الكل ${lines.length}'), selected: _filter == null, onSelected: (_) => setState(() => _filter = null)),
                      for (final h in _How.values)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 6),
                          child: ChoiceChip(
                            label: Text('${_label[h]!.$1} ${lines.where((l) => l.how == h).length}'),
                            selected: _filter == h,
                            onSelected: (_) => setState(() => _filter = h),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_toDecide > 0)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                    child: Text('$_toDecide سطرًا لها عدة احتمالات: اخترها (عدة احتمالات) ثم اضغط «نشر».', textAlign: TextAlign.center),
                  ),
                if (_err != null) Text(_err!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                Expanded(
                  child: ListView.separated(
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final l = shown[i];
                      final (label, color) = _label[l.how]!;
                      return ListTile(
                        leading: Checkbox(value: l.keep, onChanged: (v) => setState(() => l.keep = v ?? true)),
                        title: Text(
                          l.line.name,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                          style: TextStyle(decoration: l.keep ? null : TextDecoration.lineThrough),
                        ),
                        subtitle: Text(
                          l.product != null
                              ? '→ ${l.product!.name}'
                              : (l.how == _How.choose ? '${l.choices.length} احتمالات: اضغط للاختيار' : 'سيُضاف للكتالوج'),
                          textDirection: l.product != null ? TextDirection.ltr : null,
                          textAlign: TextAlign.right,
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(money(l.line.price), style: const TextStyle(fontWeight: FontWeight.bold)),
                            Text(label, style: TextStyle(fontSize: 11, color: color)),
                          ],
                        ),
                        onTap: () => _change(l),
                      );
                    },
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(child: Text('${lines.where((l) => l.keep).length} صنف — $_file', maxLines: 2, overflow: TextOverflow.ellipsis)),
                        OutlinedButton(onPressed: _pick, child: const Text('ملف آخر')),
                        const SizedBox(width: 8),
                        FilledButton.icon(onPressed: _publish, icon: const Icon(Icons.publish), label: const Text('نشر')),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
