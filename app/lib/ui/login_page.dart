import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../core/whatsapp.dart';

/// Sign in, or open an account (a pharmacy), with a phone number and a password.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _phone = TextEditingController();
  final _pass = TextEditingController();
  final _name = TextEditingController();
  final _city = TextEditingController();
  bool _signUp = false, _busy = false;
  String? _err;

  String? get _number {
    final n = WhatsApp.number(_phone.text);
    return n;
  }

  Future<void> _go() async {
    final n = _number;
    if (n == null) return setState(() => _err = 'رقم الهاتف غير صحيح');
    if (_pass.text.length < 6) return setState(() => _err = 'كلمة السر 6 أحرف على الأقل');
    if (_signUp && _name.text.trim().isEmpty) return setState(() => _err = 'اكتب اسم الصيدلية');
    setState(() {
      _busy = true;
      _err = null;
    });
    final auth = Supabase.instance.client.auth;
    try {
      if (_signUp) {
        await auth.signUp(email: Config.emailOf(n), password: _pass.text, data: {'name': _name.text.trim(), 'phone': n, 'city': _city.text.trim()});
      } else {
        await auth.signInWithPassword(email: Config.emailOf(n), password: _pass.text);
      }
    } on AuthException catch (e) {
      setState(() => _err = e.message.contains('Invalid login') ? 'الرقم أو كلمة السر غير صحيحة' : e.message);
    } catch (e) {
      setState(() => _err = '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(borderRadius: BorderRadius.circular(22), child: Image.asset('assets/logo.png', width: 96, height: 96)),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'PharmaMarché',
                    textAlign: TextAlign.center,
                    style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  Text('كل أدوية الموردين في مكان واحد', textAlign: TextAlign.center, style: t.textTheme.bodyMedium),
                  const SizedBox(height: 32),
                  if (_signUp) ...[
                    TextField(
                      controller: _name,
                      decoration: const InputDecoration(labelText: 'اسم الصيدلية'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _city,
                      decoration: const InputDecoration(labelText: 'المدينة'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'رقم الهاتف', hintText: '22 22 22 22'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pass,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'كلمة السر'),
                    onSubmitted: (_) => _go(),
                  ),
                  if (_err != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_err!, style: TextStyle(color: t.colorScheme.error)),
                    ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _go,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: _busy
                          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_signUp ? 'إنشاء الحساب' : 'دخول'),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _signUp = !_signUp;
                      _err = null;
                    }),
                    child: Text(_signUp ? 'لديك حساب؟ دخول' : 'صيدلية جديدة؟ أنشئ حسابًا'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
