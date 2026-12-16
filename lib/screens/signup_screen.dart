import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../services/auth_service.dart';
import '../utils/friendly_error.dart';
import '../widgets/turnstile_challenge.dart';
import 'email_otp_screen.dart';
import 'privacy_policy_screen.dart';

/// Simplified entry: email + one-time code only. Name, gender, date of
/// birth and consents are deferred until the first buy/sell/offer
/// (see ensureProfileComplete).
class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  /// Same bottom-sheet presentation as sign-in.
  static Future<void> showSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const FractionallySizedBox(
        heightFactor: 0.94,
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          child: SignupScreen(),
        ),
      ),
    );
  }

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> with TurnstileGate {
  final _auth = AuthService();
  final _email = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.signupIncomplete)),
      );
      return;
    }
    if (!ensureCaptchaReady()) return;
    setState(() => _busy = true);
    try {
      await _auth.sendEmailOtp(email, captchaToken: captchaToken);
      await resetCaptcha();
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => EmailOtpScreen(email: email, isEmailLogin: true),
          ),
        );
      }
    } catch (error) {
      await resetCaptcha();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyError(
              error,
              Localizations.localeOf(context).languageCode,
              fallback: AppStrings.of(context)!.signupFailed,
            )),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(title: Text(strings.signupTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(strings.signupJoinTitle,
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text(isArabic
                ? 'اكتب إيميلك وهنبعتلك كود دخول. من غير كلمة سر، ومن غير بيانات كتير دلوقتي.'
                : strings.signupIntro),
            const SizedBox(height: 24),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              autofocus: true,
              decoration: InputDecoration(
                labelText: strings.email,
                prefixIcon: const Icon(Icons.email_outlined),
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 16),
            turnstileChallenge('email_otp'),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const CircularProgressIndicator()
                  : Text(isArabic ? 'ابعت كود الدخول' : strings.createAccount),
            ),
            const SizedBox(height: 12),
            Text(
              isArabic
                  ? 'هنطلب بيانات التحقق بس لما تيجي تبيع أو تشتري أول مرة.'
                  : 'Verification details are only requested at your first buy or sell.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Align(
              alignment: AlignmentDirectional.center,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const PrivacyPolicyScreen()),
                ),
                child: Text(isArabic ? 'سياسة الخصوصية' : 'Privacy policy'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
