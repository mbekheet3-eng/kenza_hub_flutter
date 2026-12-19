import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_environment.dart';
import '../config/app_locale.dart';
import '../l10n/app_strings.dart';

import '../utils/password_strength.dart';
import 'push_notification_service.dart';

class AuthService {
  final SupabaseClient _client = Supabase.instance.client;

  static const _authRedirectUrl = AppEnvironment.authRedirectUrl;

  /// Web OAuth client ID (public identifier, also in google-services.json).
  /// TEST builds may override it with --dart-define=GOOGLE_WEB_CLIENT_ID=...
  static const _googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue:
        '882976395340-nd8a0ocj955doo8oi8nf8184nqmkh8m7.apps.googleusercontent.com',
  );
  static Future<void>? _googleInitialize;
  static StreamSubscription<AuthState>? _recoverySubscription;
  static bool _passwordRecoveryPending = false;

  /// Persisted so a recovery session survives an app restart: without it,
  /// reopening the app turned the recovery session into a normal login
  /// and the password was never changed. Cleared after the password is
  /// updated or on sign-out.
  static const _recoveryPendingKey = 'kenza_password_recovery_pending';

  static bool get isPasswordRecoveryPending => _passwordRecoveryPending;

  /// Capture recovery events as soon as Supabase is initialized.
  static void initializeRecoveryListener() {
    _recoverySubscription ??=
        Supabase.instance.client.auth.onAuthStateChange.listen((state) {
      if (state.event == AuthChangeEvent.passwordRecovery) {
        unawaited(_setPasswordRecoveryPending());
      } else if (state.event == AuthChangeEvent.signedOut) {
        unawaited(clearPasswordRecovery());
      }
    });
  }

  static Future<void> _setPasswordRecoveryPending() async {
    _passwordRecoveryPending = true;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_recoveryPendingKey, true);
  }

  /// Reads the persisted recovery flag (e.g. after an app restart).
  /// A flag with no live session is stale (session expired/was cleared),
  /// so it is dropped instead of trapping the user on the recovery screen.
  static Future<bool> loadPasswordRecoveryPending() async {
    final preferences = await SharedPreferences.getInstance();
    final pending = preferences.getBool(_recoveryPendingKey) ?? false;
    if (pending && Supabase.instance.client.auth.currentUser == null) {
      await clearPasswordRecovery();
      return false;
    }
    if (pending) _passwordRecoveryPending = true;
    return _passwordRecoveryPending;
  }

  static Future<void> clearPasswordRecovery() async {
    _passwordRecoveryPending = false;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_recoveryPendingKey);
  }

  User? get currentUser => _client.auth.currentUser;

  Stream<AuthState> get authChanges => _client.auth.onAuthStateChange;

  Future<void> signUp({
    required String displayName,
    required String email,
    required String password,
    required String gender,
    required bool marketingConsent,
    required String appVersion,
    required String privacyPolicyVersion,
  }) async {
    if (!PasswordStrength.isStrong(password)) {
      final strings = await AppStrings.delegate.load(AppLocale.notifier.value);
      throw ArgumentError(strings.passwordTooWeak);
    }
    if (gender != 'male' && gender != 'female') {
      final strings = await AppStrings.delegate.load(AppLocale.notifier.value);
      throw ArgumentError(strings.genderSelectionRequired);
    }
    final response = await _client.auth.signUp(
      email: email.trim(),
      password: password,
      data: {
        'display_name': displayName.trim(),
        'gender': gender,
        'privacy_consent': true,
        'marketing_consent': marketingConsent,
        'adult_confirmed': true,
        'app_version': appVersion,
        'privacy_policy_version': privacyPolicyVersion,
      },
    );

    // Supabase hides whether an email is taken: signing up again with a
    // confirmed email returns a user with NO identities and sends no
    // code. Say so precisely instead of opening an OTP screen that can
    // never succeed.
    final identities = response.user?.identities;
    if (identities != null && identities.isEmpty) {
      throw const AuthException(
        'User already registered',
        code: 'user_already_exists',
      );
    }

    // Email confirmation must remain enabled in Supabase. A returned session
    // means the project is auto-confirming new email accounts instead of
    // requiring the signup OTP.
    if (response.session != null) {
      await _client.auth.signOut();
      throw StateError(
        'Email confirmation is disabled. Enable Confirm email in Supabase Auth.',
      );
    }
  }

  Future<void> verifySignupEmailOtp({
    required String email,
    required String token,
  }) async {
    final response = await _client.auth.verifyOTP(
      type: OtpType.signup,
      email: email.trim(),
      token: token.trim(),
    );
    if (response.session == null) {
      throw StateError('Email verification did not create a session.');
    }
  }

  Future<void> resendSignupEmailOtp(String email) async {
    await _client.auth.resend(
      type: OtpType.signup,
      email: email.trim(),
    );
  }

  /// Simplified entry: email + one-time code only. Creates the account on
  /// first use; profile/verification data is deferred until first buy/sell.
  Future<void> sendEmailOtp(String email) async {
    await _client.auth.signInWithOtp(
      email: email.trim(),
      shouldCreateUser: true,
    );
  }

  Future<void> verifyEmailOtp({
    required String email,
    required String token,
  }) async {
    final response = await _client.auth.verifyOTP(
      type: OtpType.email,
      email: email.trim(),
      token: token.trim(),
    );
    if (response.session == null) {
      throw StateError('Email verification did not create a session.');
    }
  }

  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  /// Native in-app Google sign-in: the system account picker appears inside
  /// the app, with no browser tab and no Supabase domain shown to the user.
  /// Returns false when the user cancels the picker.
  Future<bool> signInWithGoogle() async {
    final googleSignIn = GoogleSignIn.instance;
    try {
      _googleInitialize ??=
          googleSignIn.initialize(serverClientId: _googleWebClientId);
      await _googleInitialize;
    } catch (_) {
      // Do not cache a failed initialization forever: the next attempt
      // (e.g. after the network returns) must retry initialize().
      _googleInitialize = null;
      rethrow;
    }

    final GoogleSignInAccount account;
    try {
      account = await googleSignIn.authenticate(
        scopeHint: const ['email', 'profile'],
      );
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return false;
      rethrow;
    }

    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw StateError('Google sign-in did not return an ID token.');
    }
    // No authorizeScopes() here: with an ID token present, Supabase
    // creates the session from the token alone (email/profile are in its
    // claims), so a second consent prompt would be unnecessary — and
    // cancelling it used to fail an otherwise valid sign-in.
    final response = await _client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
    );
    if (response.session == null) {
      throw StateError('Google sign-in did not create a session.');
    }
    return true;
  }

  /// Native in-app Facebook sign-in, like Google: the Facebook SDK runs
  /// inside the app and returns an OIDC ID token that Supabase exchanges
  /// for a session (owner decision 2026-12-19, replacing the browser OAuth
  /// page). Android needs LoginBehavior.webOnly plus the openid permission
  /// to receive the ID token in ClassicToken.authenticationToken; iOS
  /// Limited Login returns it as LimitedToken.tokenString.
  ///
  /// A nonce is mandatory: without it the Facebook SDK performs a plain
  /// login and authenticationToken comes back null (confirmed on device
  /// 2026-12-19, repeat login on an existing grant). The hashed nonce goes
  /// to Facebook, the raw nonce to Supabase, which hashes it again and
  /// compares it with the nonce claim inside the ID token.
  ///
  /// If Facebook still returns no ID token (it only issues one on the
  /// first authorization in some flows), fall back to the browser OAuth
  /// flow that worked before; the session then arrives via deep link, so
  /// this returns false and the login screen stays put.
  /// Returns false when the user cancels, silently like Google.
  Future<bool> signInWithFacebook() async {
    final rawNonce = _client.auth.generateRawNonce();
    final hashedNonce = sha256.convert(utf8.encode(rawNonce)).toString();
    final result = await FacebookAuth.instance.login(
      permissions: const ['public_profile', 'email', 'openid'],
      loginBehavior: LoginBehavior.webOnly,
      nonce: hashedNonce,
    );
    debugPrint(
      'Facebook login status: ${result.status}, message: ${result.message}',
    );
    if (result.status == LoginStatus.cancelled) return false;
    if (result.status != LoginStatus.success) {
      throw const AuthException(
        'Facebook login failed',
        code: 'facebook_login_failed',
      );
    }
    final accessToken = result.accessToken;
    final String? idToken = switch (accessToken) {
      LimitedToken(:final tokenString) => tokenString,
      ClassicToken(:final authenticationToken) => authenticationToken,
      _ => null,
    };
    if (idToken == null || idToken.isEmpty) {
      debugPrint('Facebook returned no ID token; using OAuth fallback.');
      try {
        await _client.auth.signInWithOAuth(
          OAuthProvider.facebook,
          redirectTo: _authRedirectUrl,
        );
      } catch (_) {
        throw const AuthException(
          'Facebook returned no ID token and OAuth fallback failed',
          code: 'facebook_no_id_token_fallback_failed',
        );
      }
      return false;
    }
    final AuthResponse response;
    try {
      response = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.facebook,
        idToken: idToken,
        accessToken:
            accessToken is ClassicToken ? accessToken.tokenString : null,
        nonce: rawNonce,
      );
    } on AuthException {
      throw const AuthException(
        'Supabase rejected the Facebook ID token',
        code: 'facebook_supabase_rejected',
      );
    }
    if (response.session == null) {
      throw const AuthException(
        'Facebook sign-in did not create a session',
        code: 'facebook_supabase_rejected',
      );
    }
    return true;
  }

  Future<void> signInWithApple() async {
    await _client.auth.signInWithOAuth(
      OAuthProvider.apple,
      redirectTo: _authRedirectUrl,
    );
  }

  /// Sends the recovery email. The Supabase Reset Password template must use
  /// {{ .Token }} so the email contains a six-digit code instead of a link.
  Future<void> resetPassword(String email) async {
    await _client.auth.resetPasswordForEmail(email.trim());
  }

  Future<void> verifyPasswordRecoveryEmailOtp({
    required String email,
    required String token,
  }) async {
    final response = await _client.auth.verifyOTP(
      type: OtpType.recovery,
      email: email.trim(),
      token: token.trim(),
    );
    if (response.session == null) {
      throw StateError('Password recovery verification did not create a session.');
    }
    // Persist before returning: if the app is closed now, the next launch
    // must return to the set-new-password screen, not a normal login.
    await _setPasswordRecoveryPending();
  }

  /// Requests a fresh recovery code using the same recovery email endpoint.
  Future<void> resendPasswordRecoveryEmailOtp(String email) async {
    await _client.auth.resetPasswordForEmail(email.trim());
  }

  Future<void> dismissEmailConfirmationNotice() async {
    await _client.auth.updateUser(
      UserAttributes(data: {'signup_confirmation_pending': false}),
    );
  }

  Future<void> updatePassword(String password) async {
    if (!PasswordStrength.isStrong(password)) {
      final strings = await AppStrings.delegate.load(AppLocale.notifier.value);
      throw ArgumentError(strings.passwordTooWeak);
    }
    await _client.auth.updateUser(UserAttributes(password: password));
    await clearPasswordRecovery();
  }

  Future<void> updateDisplayName(String displayName) async {
    await _client.auth.updateUser(
      UserAttributes(data: {'display_name': displayName.trim()}),
    );
  }

  Future<void> signOut() async {
    await PushNotificationService.instance.deactivateCurrentDevice();
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Google may not be initialized in this session; Supabase sign-out
      // below is the one that must succeed.
    }
    try {
      await FacebookAuth.instance.logOut();
    } catch (_) {
      // Same as Google above: never block the Supabase sign-out.
    }
    await _client.auth.signOut();
    await clearPasswordRecovery();
  }
}
