import 'dart:async';

import 'package:flutter/services.dart';
import '../utils/friendly_error.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../services/auth_service.dart';
import '../widgets/turnstile_challenge.dart';

class EmailOtpScreen extends StatefulWidget {
  const EmailOtpScreen({
    super.key,
    required this.email,
    this.isPasswordRecovery = false,
    this.isEmailLogin = false,
    this.startWithResendCooldown = true,
  });

  final String email;
  final bool isPasswordRecovery;
  final bool isEmailLogin;

  /// True when a code was just sent before this screen opened. False when
  /// the user came to enter a code sent earlier (unconfirmed-email login),
  /// so resend is available immediately instead of after a fresh 60s.
  final bool startWithResendCooldown;

  @override
  State<EmailOtpScreen> createState() => _EmailOtpScreenState();
}

class _EmailOtpScreenState extends State<EmailOtpScreen>
    with TurnstileGate {
  late final _auth = AuthService();
  final _code = TextEditingController();
  final _focusNode = FocusNode();
  bool _busy = false;

  // Supabase refuses a new email code within 60 seconds of the last one
  // (smtp_max_frequency). Count down instead of letting the user tap
  // resend and get a rate-limit error. The first code was just sent
  // before this screen opened, so the countdown starts on entry.
  static const _resendCooldownSeconds = 60;
  late int _resendIn =
      widget.startWithResendCooldown ? _resendCooldownSeconds : 0;
  Timer? _resendTimer;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
    if (widget.startWithResendCooldown) _startResendCooldown();
  }

  void _startResendCooldown() {
    _resendTimer?.cancel();
    setState(() => _resendIn = _resendCooldownSeconds);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _resendIn <= 1) {
        timer.cancel();
        if (mounted) setState(() => _resendIn = 0);
        return;
      }
      setState(() => _resendIn--);
    });
  }

  void _handleFocusChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final strings = AppStrings.of(context)!;
    final token = _code.text.trim();
    if (token.length != 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.emailOtpRequired)),
      );
      return;
    }

    setState(() => _busy = true);
    try {
      if (widget.isEmailLogin) {
        await _auth.verifyEmailOtp(email: widget.email, token: token);
      } else if (widget.isPasswordRecovery) {
        await _auth.verifyPasswordRecoveryEmailOtp(
          email: widget.email,
          token: token,
        );
      } else {
        await _auth.verifySignupEmailOtp(email: widget.email, token: token);
      }

      if (mounted) {
        // AuthGate is the root route. Once the recovery OTP emits the
        // passwordRecovery auth event, AuthGate displays PasswordRecoveryScreen.
        // Returning to that root avoids stacking a second recovery screen.
        Navigator.of(context, rootNavigator: true)
            .popUntil((route) => route.isFirst);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode, fallback: strings.emailOtpVerificationFailed))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    final strings = AppStrings.of(context)!;
    // Sending a fresh code is CAPTCHA-gated in Supabase (verifying
    // the code is not), so the resend carries the Turnstile token.
    if (!ensureCaptchaReady()) return;
    setState(() => _busy = true);
    try {
      if (widget.isEmailLogin) {
        await _auth.sendEmailOtp(widget.email, captchaToken: captchaToken);
      } else if (widget.isPasswordRecovery) {
        await _auth.resendPasswordRecoveryEmailOtp(
          widget.email,
          captchaToken: captchaToken,
        );
      } else {
        await _auth.resendSignupEmailOtp(
          widget.email,
          captchaToken: captchaToken,
        );
      }
      await resetCaptcha();
      _code.clear();
      if (mounted) _startResendCooldown();
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.emailOtpResent)),
        );
      }
    } catch (error) {
      await resetCaptcha();
      // Only a rate-limit refusal restarts the full countdown. A network
      // failure sent nothing, so resend must stay available immediately.
      if (mounted && isRateLimitError(error)) _startResendCooldown();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode, fallback: strings.emailOtpResendFailed))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _buildCodeBoxes(BuildContext context) {
    final theme = Theme.of(context);
    final code = _code.text;
    return Semantics(
      label: AppStrings.of(context)!.otpCodeLabel,
      textField: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _busy ? null : () => _focusNode.requestFocus(),
        child: SizedBox(
          height: 62,
          child: Stack(
            children: [
              Positioned.fill(
                child: Opacity(
                  opacity: 0,
                  child: TextField(
                    controller: _code,
                    focusNode: _focusNode,
                    enabled: !_busy,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    maxLength: 6,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    decoration: const InputDecoration(
                      counterText: '',
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _verify(),
                  ),
                ),
              ),
              IgnorePointer(
                child: Row(
                  // OTP digits are always entered left-to-right,
                  // even when the app/phone language is Arabic (RTL).
                  textDirection: TextDirection.ltr,
                  children: List.generate(6, (index) {
                    final hasDigit = index < code.length;
                    final isCurrent = index == code.length && _focusNode.hasFocus;
                    return Expanded(
                      child: Container(
                        height: 58,
                        margin: EdgeInsets.only(
                          right: index == 5 ? 0 : 7,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isCurrent
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outline,
                            width: isCurrent ? 2 : 1,
                          ),
                        ),
                        child: Text(
                          hasDigit ? code[index] : '',
                          textDirection: TextDirection.ltr,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(strings.otpVerificationTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 28),
            Icon(
              Icons.mark_email_read_outlined,
              size: 64,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 20),
            Text(
              strings.otpVerificationTitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            Text(
              strings.otpVerificationMessage,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              widget.email,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 28),
            _buildCodeBoxes(context),
            const SizedBox(height: 8),
            Text(
              Localizations.localeOf(context).languageCode == 'ar'
                  ? 'متبقي ${6 - _code.text.trim().length} أرقام لإكمال الرمز'
                  : Localizations.localeOf(context).languageCode == 'fr'
                      ? 'Encore ${6 - _code.text.trim().length} chiffres à saisir'
                      : '${6 - _code.text.trim().length} digits remaining',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                disabledBackgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.45),
                disabledForegroundColor: Colors.white,
              ),
              onPressed: _busy || _code.text.trim().length != 6
                  ? null
                  : _verify,
              child: _busy
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(strings.verifyEmailCode),
            ),
            const SizedBox(height: 8),
            Text(
              Localizations.localeOf(context).languageCode == 'ar'
                  ? 'الكود صالح ١٥ دقيقة. لو طلبت كودًا جديدًا، استخدم أحدث كود يوصلك بس.'
                  : Localizations.localeOf(context).languageCode == 'fr'
                      ? 'Le code est valable 15 minutes. Si vous en demandez un nouveau, utilisez uniquement le plus récent.'
                      : 'The code is valid for 15 minutes. If you request a new one, use only the newest code.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 12),
            turnstileChallenge(
              widget.isPasswordRecovery
                  ? 'password_recovery'
                  : 'email_otp_resend',
            ),
            TextButton(
              onPressed: _busy || _resendIn > 0 ? null : _resend,
              child: Text(
                _resendIn > 0
                    ? (Localizations.localeOf(context).languageCode == 'ar'
                        ? 'إعادة الإرسال بعد $_resendIn ثانية'
                        : Localizations.localeOf(context).languageCode == 'fr'
                            ? 'Renvoyer dans $_resendIn s'
                            : 'Resend in $_resendIn s')
                    : strings.resendEmailCode,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
