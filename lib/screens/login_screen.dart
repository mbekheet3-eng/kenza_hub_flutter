import 'package:material_ui/material_ui.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../config/feature_flags.dart';
import '../l10n/app_strings.dart';
import '../services/auth_service.dart';
import '../utils/friendly_error.dart';
import 'email_otp_screen.dart';
import 'signup_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _auth = AuthService();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  String? _emailError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      // Close only the login route. Callers (e.g. the sell flow) must remain
      // mounted so they can continue after authentication succeeds.
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        final strings = AppStrings.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode, fallback: strings.loginFailedPrefix))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() async {
    final email = _email.text.trim();
    setState(() => _busy = true);
    try {
      await _auth.signIn(email: email, password: _password.text);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      if (isEmailNotConfirmedError(error) && email.isNotEmpty) {
        setState(() => _busy = false);
        await _offerSignupCode(email);
        return;
      }
      final strings = AppStrings.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode, fallback: strings.loginFailedPrefix))),
      );
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  /// The account exists but its email was never confirmed. Offer entering
  /// the signup code already sent, or resending a fresh one — never a
  /// dead-end "check your email" message.
  Future<void> _offerSignupCode(String email) async {
    final strings = AppStrings.of(context)!;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.emailNotConfirmedTitle),
        content: Text(strings.emailNotConfirmedMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('resend'),
            child: Text(strings.resendEmailCode),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('enter'),
            child: Text(strings.enterConfirmationCode),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'enter') {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EmailOtpScreen(
            email: email,
            startWithResendCooldown: false,
          ),
        ),
      );
      return;
    }
    // Resend a fresh signup code, then open the code screen either way:
    // on rate-limit the earlier code is still usable (countdown on), and
    // on network failure resend stays available inside the screen.
    setState(() => _busy = true);
    var cooldown = true;
    try {
      await _auth.resendSignupEmailOtp(email);
    } catch (error) {
      cooldown = isRateLimitError(error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode, fallback: strings.emailOtpResendFailed))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EmailOtpScreen(
          email: email,
          startWithResendCooldown: cooldown,
        ),
      ),
    );
  }

  Future<void> _runGoogle() async {
    setState(() => _busy = true);
    try {
      final signedIn = await _auth.signInWithGoogle();
      // Cancelling the account picker keeps the user on this screen with
      // no error message.
      if (signedIn && mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        final strings = AppStrings.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode, fallback: strings.loginFailedPrefix))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runFacebook() async {
    setState(() => _busy = true);
    try {
      final signedIn = await _auth.signInWithFacebook();
      // Cancelling Facebook login keeps the user on this screen with
      // no error message, like Google.
      if (signedIn && mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        final strings = AppStrings.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode, fallback: strings.loginFailedPrefix))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgotPassword() async {
    final strings = AppStrings.of(context)!;
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() => _emailError = strings.emailFirst);
      return;
    }
    if (_emailError != null) setState(() => _emailError = null);

    setState(() => _busy = true);
    try {
      await _auth.resetPassword(email);
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => EmailOtpScreen(
              email: email,
              isPasswordRecovery: true,
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode, fallback: strings.resetLinkFailedPrefix))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(strings.loginTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SizedBox(height: 20),
            Text(strings.welcomeBack,
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text(strings.loginSubtitle),
            const SizedBox(height: 28),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              onChanged: (_) {
                if (_emailError != null) setState(() => _emailError = null);
              },
              decoration: InputDecoration(
                labelText: strings.email,
                errorText: _emailError,
                prefixIcon: const Icon(Icons.email_outlined),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _password,
              obscureText: _hidePassword,
              decoration: InputDecoration(
                labelText: strings.password,
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _hidePassword = !_hidePassword),
                  icon: Icon(
                    _hidePassword ? Icons.visibility : Icons.visibility_off,
                  ),
                ),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: _busy ? null : _forgotPassword,
                child: Text(strings.forgotPassword),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : _login,
              icon: const Icon(Icons.email_outlined),
              label: _busy
                  ? const CircularProgressIndicator()
                  : Text(strings.login),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(strings.orContinueWith),
                ),
                const Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _busy ? null : _runGoogle,
              icon: const FaIcon(
                FontAwesomeIcons.google,
                size: 18,
                color: Color(0xFF4285F4),
              ),
              label: Text(strings.continueWithGoogle),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: const Color(0xFF0F172A),
                side: const BorderSide(color: Color(0xFFCBD5E1)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _busy ? null : _runFacebook,
              icon: const FaIcon(
                FontAwesomeIcons.facebook,
                size: 18,
                color: Color(0xFF1877F2),
              ),
              label: Text(strings.continueWithFacebook),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: const Color(0xFF0F172A),
                side: const BorderSide(color: Color(0xFFCBD5E1)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            // Hidden until Apple sign-in is configured (Developer
            // account + Supabase provider); see FeatureFlags.
            if (FeatureFlags.appleSignInEnabled) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _run(_auth.signInWithApple),
              icon: const FaIcon(
                FontAwesomeIcons.apple,
                size: 20,
                color: Colors.black,
              ),
              label: Text(strings.continueWithApple),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: const Color(0xFF0F172A),
                side: const BorderSide(color: Color(0xFFCBD5E1)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            ],
            const SizedBox(height: 24),
            TextButton(
              onPressed: _busy ? null : () => SignupScreen.showSheet(context),
              child: Text('${strings.noAccount}${strings.signUp}'),
            ),
          ],
        ),
      ),
    );
  }
}
