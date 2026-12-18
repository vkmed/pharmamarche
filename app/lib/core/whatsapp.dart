import 'package:url_launcher/url_launcher.dart';

/// WhatsApp links with a ready message (each supplier's part of an order).
class WhatsApp {
  /// Arabic-Indic digits written as 0-9.
  static String westernDigits(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      if (r >= 0x0660 && r <= 0x0669) {
        b.writeCharCode(0x30 + r - 0x0660);
      } else if (r >= 0x06F0 && r <= 0x06F9) {
        b.writeCharCode(0x30 + r - 0x06F0);
      } else {
        b.writeCharCode(r);
      }
    }
    return b.toString();
  }

  /// International number for wa.me: Mauritanian 8-digit numbers get 222.
  static String? number(String? phone) {
    if (phone == null) return null;
    var d = westernDigits(phone).replaceAll(RegExp(r'[^0-9]'), '');
    if (d.startsWith('00')) d = d.substring(2);
    if (d.length == 8) d = '222$d';
    return d.length >= 8 ? d : null;
  }

  /// Opens WhatsApp on [phone] (or the contact picker when unknown) with [text].
  static Future<bool> open(String? phone, String text) {
    final n = number(phone);
    final uri = Uri.parse('https://wa.me/${n ?? ''}?text=${Uri.encodeComponent(text)}');
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static String qty(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toString();

  static String order(List<(String name, double qty)> lines, String pharmacy) {
    final b = StringBuffer('السلام عليكم،\nطلبية من صيدلية $pharmacy:\n');
    for (final l in lines) {
      b.writeln('${l.$1} × ${qty(l.$2)}');
    }
    b.write('شكراً لكم');
    return b.toString();
  }
}

String money(num? v) {
  if (v == null) return '—';
  final s = v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2);
  final parts = s.split('.');
  final b = StringBuffer();
  for (var i = 0; i < parts[0].length; i++) {
    if (i > 0 && (parts[0].length - i) % 3 == 0) b.write(',');
    b.write(parts[0][i]);
  }
  return parts.length > 1 ? '$b.${parts[1]}' : '$b';
}
