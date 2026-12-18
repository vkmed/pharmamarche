import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'data/models.dart';
import 'data/repo.dart';
import 'ui/home_page.dart';
import 'ui/login_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Config.ready) {
    await Supabase.initialize(url: Config.supabaseUrl, publishableKey: Config.supabaseAnonKey);
  }
  runApp(const PharmaMarcheApp());
}

const brand = Color(0xFF0E7C66);

class PharmaMarcheApp extends StatelessWidget {
  const PharmaMarcheApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PharmaMarché',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorSchemeSeed: brand,
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      ),
      home: Config.ready ? const AuthGate() : const Scaffold(body: Center(child: Text('لم تُضبط قاعدة البيانات بعد (SUPABASE_URL)'))),
    );
  }
}

/// Signed out → login; signed in → the account (waiting, or the app).
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: Supabase.instance.client.auth.onAuthStateChange,
      builder: (context, _) {
        final user = Supabase.instance.client.auth.currentUser;
        if (user == null) return const LoginPage();
        return _Account(key: ValueKey(user.id));
      },
    );
  }
}

class _Account extends StatefulWidget {
  const _Account({super.key});

  @override
  State<_Account> createState() => _AccountState();
}

class _AccountState extends State<_Account> {
  late Future<Profile?> _profile = Repo.profile();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Profile?>(
      future: _profile,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final p = snap.data;
        if (p == null || !p.approved) {
          return Scaffold(
            appBar: AppBar(title: const Text('PharmaMarché')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.hourglass_top, size: 56, color: brand),
                    const SizedBox(height: 16),
                    Text(
                      snap.hasError ? 'تعذّر الاتصال: ${snap.error}' : 'حسابك في انتظار التفعيل من الإدارة.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: () => setState(() => _profile = Repo.profile()),
                      icon: const Icon(Icons.refresh),
                      label: const Text('تحديث'),
                    ),
                    TextButton(onPressed: () => Supabase.instance.client.auth.signOut(), child: const Text('تسجيل الخروج')),
                  ],
                ),
              ),
            ),
          );
        }
        return HomePage(profile: p);
      },
    );
  }
}
