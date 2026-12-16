import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config/app_environment.dart';
import '../l10n/app_strings.dart';

/// Cloudflare Turnstile challenge for the auth screens, rendered with
/// the official Flutter WebView (`webview_flutter`) loading Cloudflare's
/// own script — no unofficial Turnstile package in between.
///
/// Behaviour contract (see docs/TURNSTILE.md):
/// * No site key in the build (`TURNSTILE_SITE_KEY` define empty) or an
///   unsupported platform: renders nothing and never produces a token.
///   Sign-in keeps working exactly as before while CAPTCHA protection
///   is still off in Supabase.
/// * With a site key: solves the managed challenge and exposes the
///   single-use token via [TurnstileChallengeState.token]. The caller
///   sends it as `captchaToken` with the auth request and then calls
///   [TurnstileChallengeState.reset] — tokens are single-use and live
///   five minutes, so every attempt needs a fresh one.
/// * Load failure or a long stall: [TurnstileChallengeState.hasFailed]
///   turns true, a clear retry row is shown, and the caller may still
///   submit without a token (fail-open). While Supabase CAPTCHA is off
///   that succeeds as today; once it is on, Supabase refuses with
///   `captcha_failed`, which the screens map to a clear Arabic message
///   instead of locking the user out silently here.
class TurnstileChallenge extends StatefulWidget {
  const TurnstileChallenge({
    super.key,
    this.action = 'auth',
    this.onTokenChanged,
  });

  /// Turnstile `action` label shown in the Cloudflare dashboard
  /// (e.g. `email_otp`, `password_login`). Keep it a plain identifier.
  final String action;

  final ValueChanged<String?>? onTokenChanged;

  @override
  State<TurnstileChallenge> createState() => TurnstileChallengeState();
}

/// Shared wiring for a screen that hosts one [TurnstileChallenge]:
/// read [captchaToken] at submit time, gate on [ensureCaptchaReady],
/// and [resetCaptcha] after every attempt (tokens are single-use).
mixin TurnstileGate<T extends StatefulWidget> on State<T> {
  final GlobalKey<TurnstileChallengeState> turnstileKey =
      GlobalKey<TurnstileChallengeState>();

  Widget turnstileChallenge(String action) =>
      TurnstileChallenge(key: turnstileKey, action: action);

  String? get captchaToken => turnstileKey.currentState?.token;

  /// False (with a clear message) while the challenge is still
  /// solving. True when a token is ready, when Turnstile is disabled
  /// in this build, or when it failed to load — submitting without a
  /// token then keeps sign-in working while Supabase CAPTCHA is off.
  bool ensureCaptchaReady() {
    final challenge = turnstileKey.currentState;
    if (challenge != null && challenge.isPending) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.captchaPending)),
      );
      return false;
    }
    return true;
  }

  Future<void> resetCaptcha() =>
      turnstileKey.currentState?.reset() ?? Future<void>.value();
}

class TurnstileChallengeState extends State<TurnstileChallenge> {
  /// The page origin presented to Cloudflare. The Turnstile widget
  /// created in the Cloudflare dashboard must allowlist this hostname
  /// (`kenzahub.com`), otherwise Cloudflare refuses to issue tokens
  /// (error 110200). No page is actually fetched from it: the HTML is
  /// loaded locally with this as its base URL.
  static const _baseUrl = 'https://kenzahub.com/';

  /// If neither a token nor an error arrives within this window the
  /// challenge is treated as failed (fail-open) instead of leaving the
  /// sign-in button waiting forever on a hung WebView.
  static const _stallTimeout = Duration(seconds: 20);

  WebViewController? _controller;
  Timer? _stallTimer;
  String? _token;
  bool _failed = false;
  double _height = 72;

  /// True only when this build carries a site key and the platform can
  /// render the challenge. When false the widget is invisible and the
  /// caller should submit without a token, as before Turnstile.
  bool get isEnabled =>
      AppEnvironment.turnstileEnabled &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// The fresh single-use token, or null while solving / after reset /
  /// when disabled or failed.
  String? get token => _token;

  /// The challenge could not load or stalled; submitting without a
  /// token is allowed (see the class doc) and a retry row is shown.
  bool get hasFailed => _failed;

  /// Enabled, still solving, not failed: the caller should ask the
  /// user to wait a moment instead of submitting token-less.
  bool get isPending => isEnabled && _token == null && !_failed;

  @override
  void initState() {
    super.initState();
    if (!isEnabled) {
      debugPrint(
        'Turnstile disabled (site key '
        '${AppEnvironment.turnstileEnabled ? 'present' : 'absent'}, '
        'platform $defaultTargetPlatform); auth proceeds without a '
        'captcha token.',
      );
      return;
    }
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'KenzaTurnstile',
        onMessageReceived: _onJsMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final host = Uri.tryParse(request.url)?.host ?? '';
            final allowed = request.url == 'about:blank' ||
                host == 'challenges.cloudflare.com' ||
                host == 'kenzahub.com';
            return allowed
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onWebResourceError: (error) {
            // Only the challenge script/frame failing matters; ignore
            // e.g. a favicon 404 against the base URL.
            final url = error.url ?? '';
            if (url.contains('challenges.cloudflare.com') ||
                (error.isForMainFrame ?? false)) {
              _markFailed('web resource error ${error.errorCode}: '
                  '${error.description} ($url)');
            }
          },
        ),
      );
    // The HTML needs the UI language, which is only known with a
    // context; load after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _stallTimer?.cancel();
    super.dispose();
  }

  /// Discards the current token and solves a fresh challenge. Call
  /// after every auth attempt, success or failure: a token can be
  /// redeemed only once.
  Future<void> reset() async {
    if (!isEnabled) return;
    _setToken(null);
    if (mounted && _failed) setState(() => _failed = false);
    _armStallTimer();
    try {
      await _controller?.runJavaScript(
        'window.kenzaTurnstileReset && window.kenzaTurnstileReset();',
      );
    } catch (error) {
      debugPrint('Turnstile reset failed, reloading challenge: $error');
      _load();
    }
  }

  void _load() {
    if (!mounted || _controller == null) return;
    final language = Localizations.localeOf(context).languageCode;
    final safeLanguage = const {'ar', 'en', 'fr'}.contains(language)
        ? language
        : 'en';
    _armStallTimer();
    unawaited(
      _controller!.loadHtmlString(
        _challengeHtml(
          siteKey: AppEnvironment.turnstileSiteKey.trim(),
          action: widget.action,
          language: safeLanguage,
        ),
        baseUrl: _baseUrl,
      ),
    );
  }

  void _armStallTimer() {
    _stallTimer?.cancel();
    _stallTimer = Timer(_stallTimeout, () {
      if (_token == null && !_failed) {
        _markFailed('no token within ${_stallTimeout.inSeconds}s');
      }
    });
  }

  void _setToken(String? token) {
    _token = token;
    widget.onTokenChanged?.call(token);
  }

  void _markFailed(String reason) {
    debugPrint('Turnstile challenge failed ($reason); sign-in stays '
        'available without a captcha token.');
    _stallTimer?.cancel();
    _setToken(null);
    if (mounted && !_failed) setState(() => _failed = true);
  }

  void _onJsMessage(JavaScriptMessage message) {
    final raw = message.message;
    if (raw.startsWith('token:')) {
      final token = raw.substring('token:'.length).trim();
      if (token.isEmpty) return;
      _stallTimer?.cancel();
      if (mounted && _failed) setState(() => _failed = false);
      _setToken(token);
    } else if (raw.startsWith('error:')) {
      _markFailed('challenge error ${raw.substring('error:'.length)}');
    } else if (raw == 'expired' || raw == 'timeout') {
      // Token aged out before use; solve again quietly.
      _setToken(null);
      unawaited(reset());
    } else if (raw.startsWith('height:')) {
      final height = double.tryParse(raw.substring('height:'.length));
      if (height != null && mounted) {
        final clamped = height.clamp(65.0, 600.0);
        if ((clamped - _height).abs() > 1) {
          setState(() => _height = clamped + 7);
        }
      }
    }
  }

  String _challengeHtml({
    required String siteKey,
    required String action,
    required String language,
  }) {
    // Site key / action / language are build-time or code constants,
    // never user input; still strip anything that could break out of
    // the JS string literals below.
    String safe(String value) =>
        value.replaceAll(RegExp(r"[^A-Za-z0-9_-]"), '');
    return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
  html, body { margin: 0; padding: 0; background: transparent; }
  #cf { display: flex; justify-content: center; }
</style>
<script>
  var kenzaWidgetId = null;
  function kenzaPost(message) {
    if (window.KenzaTurnstile) { window.KenzaTurnstile.postMessage(message); }
  }
  window.kenzaTurnstileOnload = function () {
    kenzaWidgetId = turnstile.render('#cf', {
      sitekey: '${safe(siteKey)}',
      action: '${safe(action)}',
      language: '${safe(language)}',
      theme: 'light',
      callback: function (token) { kenzaPost('token:' + token); },
      'error-callback': function (code) { kenzaPost('error:' + code); return true; },
      'expired-callback': function () { kenzaPost('expired'); },
      'timeout-callback': function () { kenzaPost('timeout'); },
      'unsupported-callback': function () { kenzaPost('error:unsupported'); }
    });
  };
  window.kenzaTurnstileReset = function () {
    if (window.turnstile && kenzaWidgetId !== null) {
      turnstile.reset(kenzaWidgetId);
    } else {
      kenzaPost('error:reset-unavailable');
    }
  };
  // Report height so an expanded interactive challenge is not clipped
  // by the fixed-size WebView.
  var kenzaLastHeight = 0;
  setInterval(function () {
    var height = Math.max(document.body.scrollHeight,
        document.documentElement.scrollHeight);
    if (height !== kenzaLastHeight) {
      kenzaLastHeight = height;
      kenzaPost('height:' + height);
    }
  }, 400);
</script>
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit&onload=kenzaTurnstileOnload" async defer></script>
</head>
<body><div id="cf"></div></body>
</html>
''';
  }

  @override
  Widget build(BuildContext context) {
    if (!isEnabled || _controller == null) return const SizedBox.shrink();
    final strings = AppStrings.of(context)!;
    return Semantics(
      label: strings.captchaVerificationLabel,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: _height,
            child: WebViewWidget(controller: _controller!),
          ),
          if (_failed)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.shield_outlined, size: 18),
                const SizedBox(width: 6),
                Flexible(child: Text(strings.captchaLoadFailed)),
                TextButton(
                  onPressed: () {
                    setState(() => _failed = false);
                    _load();
                  },
                  child: Text(strings.retry),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
