import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Real notifications (owner 2026-12-19: «اشعار طبيعي»): the phone's token
/// is kept for its account; the «notify-list» function uses it.
class Push {
  static const _channel = MethodChannel('pharmamarche/push');

  /// Asks the permission once (iOS shows its own question) and keeps the token.
  static Future<void> register() async {
    if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return;
    final db = Supabase.instance.client;
    try {
      final token = await _channel.invokeMethod<String>('token');
      if (token == null || token.isEmpty) throw 'no token';
      await db.rpc('save_push_token', params: {'p_token': token, 'p_platform': Platform.isIOS ? 'ios' : 'android'});
    } catch (e) {
      // kept on the server, so a phone that is not told can be understood
      debugPrint('push: $e');
      final me = db.auth.currentUser?.id;
      if (me == null) return;
      final why = e is PlatformException ? '${e.code}: ${e.message}' : '$e';
      try {
        await db.rpc('save_push_token', params: {'p_token': 'error:$me', 'p_platform': 'error ${why.length > 200 ? why.substring(0, 200) : why}'});
      } catch (_) {}
    }
  }

  /// A pharmacy sent its order to a supplier (owner 2026-12-20): the supplier's accounts are told.
  static Future<void> notifySupplier(String orderId, String supplierId) async {
    try {
      await Supabase.instance.client.functions.invoke('notify-list', body: {'kind': 'new_order', 'order_id': orderId, 'supplier_id': supplierId});
    } catch (e) {
      debugPrint('notify supplier: $e');
    }
  }

  /// A supplier said where the order is: the pharmacy is told.
  static Future<void> notifyOrder(String orderId) async {
    try {
      await Supabase.instance.client.functions.invoke('notify-list', body: {'kind': 'order', 'order_id': orderId});
    } catch (e) {
      debugPrint('notify order: $e');
    }
  }

  /// After a list is published: every pharmacy told. The number told, or why not.
  static Future<String> notifyList(String supplierId) async {
    try {
      final r = await Supabase.instance.client.functions.invoke('notify-list', body: {'supplier_id': supplierId});
      final d = r.data as Map<String, dynamic>;
      return 'أُرسل إشعار إلى ${d['sent']} هاتف';
    } on FunctionException catch (e) {
      final d = e.details;
      return 'لم يُرسل الإشعار: ${d is Map ? d['error'] : d}';
    } catch (e) {
      return 'لم يُرسل الإشعار: $e';
    }
  }
}
