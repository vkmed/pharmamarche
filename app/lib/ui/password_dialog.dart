import 'package:flutter/material.dart';

/// A new password, typed twice (owner 2026-12-20: «نسيت كلمة سري»).
Future<String?> askNewPassword(BuildContext context, {String title = 'كلمة سر جديدة'}) async {
  final a = TextEditingController(), b = TextEditingController();
  String? err;
  final r = await showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, set) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: a,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'كلمة السر الجديدة (6 أحرف على الأقل)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: b,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'أعد كتابتها'),
            ),
            if (err != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(err!, style: const TextStyle(color: Colors.red)),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              if (a.text.length < 6) return set(() => err = '6 أحرف على الأقل');
              if (a.text != b.text) return set(() => err = 'الكلمتان غير متطابقتين');
              Navigator.pop(context, a.text);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    ),
  );
  return r;
}
