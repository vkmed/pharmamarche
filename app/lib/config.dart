/// The PharmaMarché Supabase project. The publishable (anon) key is public by
/// design: what each account may read or write is decided by the database
/// (RLS), not by this key. Given at build time:
///   --dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…
class Config {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static bool get ready => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// Accounts sign in with a phone number and a password; Supabase needs an
  /// email, so the number makes one (never shown, never mailed).
  static String emailOf(String phone) => '$phone@pharmamarche.app';
}
