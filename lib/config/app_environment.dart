/// Build-time environment guard for the Kenza Flutter client.
abstract final class AppEnvironment {
  static const name = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'prod',
  );

  static const authRedirectUrl = String.fromEnvironment(
    'AUTH_REDIRECT_URL',
    defaultValue: 'com.kenza.hub://login-callback/',
  );

  /// Only the two explicitly provisioned Supabase projects may be used.
  /// This prevents a TEST build from silently connecting to production and
  /// prevents a PROD build from accidentally targeting the test database.
  static bool isAllowedSupabaseUrl(
    String rawUrl, {
    required String environment,
  }) {
    final expectedHost = switch (environment) {
      'test' => 'zmsqdmctgmquxfnyzzvl.supabase.co',
      'prod' => 'mxdcfewkajwvtwtjoeia.supabase.co',
      _ => null,
    };
    if (expectedHost == null) return false;

    final uri = Uri.tryParse(rawUrl);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host == expectedHost &&
        uri.path.isEmpty;
  }
}
