import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_environment.dart';
import '../config/app_locale.dart';
import '../l10n/app_strings.dart';

import '../utils/password_strength.dart';
import 'push_notification_service.dart';

class AuthService {
  final SupabaseClient _client = Supabase.instance.client;

  static const _authRedirectUrl = AppEnvironment.authRedirectUrl;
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

  Future<void> signInWithGoogle() async {
    await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: _authRedirectUrl,
    );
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
    await _client.auth.signOut();
  }
}
