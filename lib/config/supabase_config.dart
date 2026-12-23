/// Supabase project credentials.
///
/// Replace these placeholder values with your own project's URL and Anon Key
/// from: Supabase Dashboard -> Settings -> API.
///
/// Or pass them at build/run time:
///   flutter run --dart-define=SUPABASE_URL=https://xxx.supabase.co \
///               --dart-define=SUPABASE_ANON_KEY=eyJ...
class SupabaseConfig {
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://edudafttbgzeijtcnmyu.supabase.co',
  );

  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_4AGDyKU3T6hvLbJPs9Pdkw_jBQJ5Q7b',
  );

  static const String mediaBucket = 'chat-media';

  static bool get isConfigured =>
      url.startsWith('http') &&
      !url.contains('YOUR_SUPABASE_URL') &&
      anonKey.isNotEmpty &&
      !anonKey.contains('YOUR_SUPABASE_ANON_KEY');
}
