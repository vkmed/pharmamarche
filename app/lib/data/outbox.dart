import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/push.dart';
import '../core/store.dart';
import 'repo.dart';

/// What was done without the internet, saved when it comes back (owner
/// 2026-12-19: «يعمل بدون النت»): orders made, and suppliers' parts sent.
class Outbox {
  static final waiting = ValueNotifier<int>(0);

  static String get _name => 'outbox-${Repo.uid}';

  static Future<Map<String, dynamic>> _read() async {
    final r = await Store.read(_name);
    return r is Map<String, dynamic> ? r : {'orders': <dynamic>[], 'sent': <dynamic>[]};
  }

  static Future<void> _write(Map<String, dynamic> box) async {
    waiting.value = (box['orders'] as List).length + (box['sent'] as List).length;
    await Store.write(_name, box);
  }

  /// An id made on the phone (a v4 UUID).
  static String newId() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// The order saved now, or kept to be saved later. True: saved now.
  static Future<bool> order(String id, DateTime at, List<Map<String, dynamic>> lines) async {
    try {
      await Repo.createOrder(id, at, lines);
      return true;
    } catch (e) {
      debugPrint('outbox order: $e');
      final box = await _read();
      (box['orders'] as List).add({'id': id, 'at': at.toUtc().toIso8601String(), 'lines': lines});
      await _write(box);
      return false;
    }
  }

  /// A supplier's part sent: written on the order kept, or on the server.
  static Future<void> sent(String orderId, String? supplierId) async {
    final at = DateTime.now().toUtc().toIso8601String();
    final box = await _read();
    for (final o in (box['orders'] as List).cast<Map<String, dynamic>>()) {
      if (o['id'] == orderId) {
        for (final l in (o['lines'] as List).cast<Map<String, dynamic>>()) {
          if (l['supplier_id'] == supplierId) l['sent_at'] = at;
        }
        await _write(box);
        return;
      }
    }
    try {
      await Repo.markSent(orderId, supplierId);
      if (supplierId != null) Push.notifySupplier(orderId, supplierId);
    } catch (_) {
      (box['sent'] as List).add({'order': orderId, 'supplier': supplierId, 'at': at});
      await _write(box);
    }
  }

  /// The orders not saved yet, as the server gives orders (for «طلبياتي»).
  static Future<List<Map<String, dynamic>>> pendingOrders() async => [
    for (final o in ((await _read())['orders'] as List).cast<Map<String, dynamic>>())
      {'id': o['id'], 'created_at': o['at'], 'pending': true, 'order_lines': o['lines']},
  ];

  static Future<void>? _flushing;

  /// Everything kept, sent to the server (what fails stays).
  static Future<void> flush() => _flushing ??= _flush().whenComplete(() => _flushing = null);

  static Future<void> _flush() async {
    if (Repo.uid == null) return;
    final box = await _read();
    final orders = (box['orders'] as List).cast<Map<String, dynamic>>();
    final sent = (box['sent'] as List).cast<Map<String, dynamic>>();
    if (orders.isEmpty && sent.isEmpty) return _write(box);
    final keepOrders = <Map<String, dynamic>>[];
    for (final o in orders) {
      try {
        await Repo.createOrder(o['id'] as String, DateTime.parse(o['at'] as String), (o['lines'] as List).cast<Map<String, dynamic>>());
      } catch (_) {
        keepOrders.add(o);
      }
    }
    final keepSent = <Map<String, dynamic>>[];
    for (final m in sent) {
      try {
        await Repo.markSent(m['order'] as String, m['supplier'] as String?, DateTime.parse(m['at'] as String));
        if (m['supplier'] != null) Push.notifySupplier(m['order'] as String, m['supplier'] as String);
      } catch (_) {
        keepSent.add(m);
      }
    }
    await _write({'orders': keepOrders, 'sent': keepSent});
  }
}
