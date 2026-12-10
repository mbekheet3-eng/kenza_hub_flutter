import 'dart:async';

import 'package:google_sign_in/google_sign_in.dart';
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

  static bool get isPasswordRecoveryPending => _passwordRecoveryPending;

  /// Capture recovery events as soon as Supabase is initialized.
  static void initializeRecoveryListener() {
    _recoverySubscription ??=
        Supabase.instance.client.auth.onAuthStateChange.listen((state) {
      if (state.event == AuthChangeEvent.passwordRecovery) {
        _passwordRecoveryPending = true;
      }
    });
  }

  static void clearPasswordRecovery() {
    _passwordRecoveryPending = false;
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
    _googleInitialize ??=
        googleSignIn.initialize(serverClientId: _googleWebClientId);
    await _googleInitialize;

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
    final authorization = await account.authorizationClient.authorizeScopes(
      const ['email', 'profile'],
    );
    final response = await _client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
      accessToken: authorization.accessToken,
    );
    if (response.session == null) {
      throw StateError('Google sign-in did not create a session.');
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
    await _client.auth.signOut();
  }
}
