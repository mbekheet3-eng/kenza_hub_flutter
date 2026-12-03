import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../services/auth_service.dart';

class EmailOtpScreen extends StatefulWidget {
  const EmailOtpScreen({
    super.key,
    required this.email,
    this.isPasswordRecovery = false,
  });

  final String email;
  final bool isPasswordRecovery;

  @override
  State<EmailOtpScreen> createState() => _EmailOtpScreenState();
}

class _EmailOtpScreenState extends State<EmailOtpScreen> {
  final _auth = AuthService();
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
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
      if (widget.isPasswordRecovery) {
        await _auth.verifyPasswordRecoveryEmailOtp(
          email: widget.email,
          token: token,
        );
      } else {
        await _auth.verifySignupEmailOtp(email: widget.email, token: token);
      }

      if (mounted) {
        // Recovery verification emits passwordRecovery. AuthGate then opens
        // the new-password screen; signup verification opens the signed-in app.
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.emailOtpVerificationFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    final strings = AppStrings.of(context)!;
    setState(() => _busy = true);
    try {
      if (widget.isPasswordRecovery) {
        await _auth.resendPasswordRecoveryEmailOtp(widget.email);
      } else {
        await _auth.resendSignupEmailOtp(widget.email);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.emailOtpResent)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.emailOtpResendFailed)),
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
            TextField(
              controller: _code,
              enabled: !_busy,
              autofocus: true,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              textAlign: TextAlign.center,
              maxLength: 6,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: InputDecoration(
                labelText: strings.otpCodeLabel,
                counterText: '',
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _verify(),
            ),
            const SizedBox(height: 18),
            FilledButton(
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
            TextButton(
              onPressed: _busy ? null : _resend,
              child: Text(strings.resendEmailCode),
            ),
          ],
        ),
      ),
    );
  }
}
