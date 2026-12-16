/// Build-time environment guard for the Kenza Flutter client.
abstract final class AppEnvironment {
  static const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0+2');

  static const name = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'prod',
  );

  static const authRedirectUrl = String.fromEnvironment(
    'AUTH_REDIRECT_URL',
    defaultValue: 'com.kenza.hub://login-callback/',
  );

  /// Cloudflare Turnstile *site* key (public identifier, safe to ship in
  /// the app; the matching secret key lives only in Supabase Auth
  /// settings and must never enter this repo). Passed at build time:
  /// --dart-define=TURNSTILE_SITE_KEY=0x...
  ///
  /// Empty by default: builds without the define render no challenge and
  /// send no captcha token, which keeps sign-in working exactly as
  /// before while CAPTCHA protection is still off in Supabase. Only
  /// enable CAPTCHA in Supabase after a build carrying the real site
  /// key is in users' hands — older builds send no token and would be
  /// refused (see docs/TURNSTILE.md).
  static const turnstileSiteKey = String.fromEnvironment(
    'TURNSTILE_SITE_KEY',
    defaultValue: '',
  );

  static bool get turnstileEnabled => turnstileSiteKey.trim().isNotEmpty;

  static bool isAllowedAuthRedirectUrl(
    String redirectUrl, {
    required String environment,
  }) {
    final expectedRedirect = switch (environment) {
      'test' => 'com.kenza.hub.test://login-callback/',
      'prod' => 'com.kenza.hub://login-callback/',
      _ => null,
    };
    return expectedRedirect != null && redirectUrl == expectedRedirect;
  }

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
