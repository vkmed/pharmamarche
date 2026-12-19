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
    if (kIsWeb || !Platform.isIOS) return;
    try {
      final token = await _channel.invokeMethod<String>('token');
      if (token == null || token.isEmpty) return;
      await Supabase.instance.client.rpc('save_push_token', params: {'p_token': token, 'p_platform': 'ios'});
    } catch (e) {
      debugPrint('push: $e');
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
