import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:printing/printing.dart';

import '../core/order_pdf.dart';

import '../core/whatsapp.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import '../data/repo.dart';

class SendLine {
  final String name;
  final double qty;
  final double? price;
  const SendLine(this.name, this.qty, this.price);
}

class SendGroup {
  final String? supplierId;
  final List<SendLine> lines;
  bool sent;
  SendGroup(this.supplierId, this.lines, {this.sent = false});
  double get total => lines.fold(0, (t, l) => t + (l.price ?? 0) * l.qty);
}

/// A saved order: each supplier's part sent to it by WhatsApp, one by one.
class SendPage extends StatefulWidget {
  final Profile profile;
  final Catalog catalog;
  final String orderId;
  final DateTime at;
  final List<SendGroup> groups;
  const SendPage({super.key, required this.profile, required this.catalog, required this.orderId, required this.at, required this.groups});

  @override
  State<SendPage> createState() => _SendPageState();
}

class _SendPageState extends State<SendPage> with WidgetsBindingObserver {
  /// «إرسال الكل» (owner 2026-12-19): WhatsApp opens for each supplier in
  /// turn; back in the app, the next one opens.
  final List<SendGroup> _queue = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _queue.isNotEmpty) {
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted && _queue.isNotEmpty) _send(_queue.removeAt(0));
      });
    }
  }

  void _sendAll() {
    _queue
      ..clear()
      ..addAll(widget.groups.where((g) => !g.sent && g.supplierId != null));
    if (_queue.isNotEmpty) _send(_queue.removeAt(0));
  }

  /// The whole order as a PDF, to share or print (suggestion 10).
  Future<void> _pdf() async {
    try {
      final font = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
      final bytes = await orderPdf(
        font: font,
        pharmacy: widget.profile.name,
        at: widget.at,
        parts: [
          for (final g in widget.groups)
            PdfPart(g.supplierId == null ? 'غير متوفر عند أي مورد' : (widget.catalog.suppliers[g.supplierId]?.name ?? 'مورد محذوف'), [
              for (final l in g.lines) (l.name, l.qty, l.price),
            ]),
        ],
      );
      final d = widget.at;
      await Printing.sharePdf(bytes: bytes, filename: 'طلبية ${d.year}-${d.month}-${d.day}.pdf');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر إنشاء PDF: $e')));
    }
  }

  Future<void> _send(SendGroup g) async {
    final s = widget.catalog.suppliers[g.supplierId];
    final text = WhatsApp.order([for (final l in g.lines) (l.name, l.qty, l.price)], widget.profile.name);
    final ok = await WhatsApp.open(s?.whatsapp, text);
    if (!ok) {
      _queue.clear();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر فتح واتساب')));
      return;
    }
    setState(() => g.sent = true);
    try {
      await Repo.markSent(widget.orderId, g.supplierId);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final left = widget.groups.where((g) => !g.sent && g.supplierId != null).length;
    return Scaffold(
      appBar: AppBar(
        title: Text('طلبية ${widget.at.day}/${widget.at.month}/${widget.at.year}'),
        actions: [IconButton(tooltip: 'PDF', onPressed: _pdf, icon: const Icon(Icons.picture_as_pdf_rounded))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            color: left == 0 ? Colors.green.shade50 : t.colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(left == 0 ? '✅ أُرسلت لكل الموردين' : 'أرسل لكل مورد جزأه: بقي $left', style: t.textTheme.titleMedium),
            ),
          ),
          if (left > 1)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366), minimumSize: const Size.fromHeight(52)),
                onPressed: _sendAll,
                icon: const Icon(Icons.send_rounded),
                label: Text('إرسال الكل ($left)', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ),
          for (final g in widget.groups)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            g.supplierId == null ? 'غير متوفر عند أي مورد' : (widget.catalog.suppliers[g.supplierId]?.label ?? 'مورد محذوف'),
                            style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (g.sent) const Chip(label: Text('أُرسلت'), avatar: Icon(Icons.check, size: 18)),
                      ],
                    ),
                    const Divider(),
                    for (final l in g.lines)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(l.name, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                            ),
                            const SizedBox(width: 8),
                            Text('(${WhatsApp.qty(l.qty)})', style: const TextStyle(fontWeight: FontWeight.bold)),
                            SizedBox(width: 80, child: Text(money(l.price == null ? null : l.price! * l.qty), textAlign: TextAlign.left)),
                          ],
                        ),
                      ),
                    const Divider(),
                    Text('مجموع الطلبية (${g.lines.length} صنف): ${money(g.total)} أوقية', style: const TextStyle(fontWeight: FontWeight.bold)),
                    if (g.supplierId != null) ...[
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: g.sent ? Colors.grey : const Color(0xFF25D366)),
                        onPressed: () => _send(g),
                        icon: const Icon(Icons.send),
                        label: Text(g.sent ? 'إرسال مرة أخرى' : 'إرسال عبر واتساب'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
