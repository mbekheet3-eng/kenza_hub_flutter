import 'package:material_ui/material_ui.dart';

import '../config/app_environment.dart';
import '../data/privacy_policy_ar.dart';
import '../l10n/app_strings.dart';
import '../utils/friendly_error.dart';
import '../services/auth_service.dart';
import '../utils/password_strength.dart';
import '../widgets/password_requirements_checklist.dart';
import 'email_otp_screen.dart';
import 'privacy_policy_screen.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  static _SignupDraft? _savedDraft;
  bool _clearDraftOnDispose = false;
  final _auth = AuthService();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _acceptedTerms = false;
  bool _privacyConsent = false;
  bool _marketingConsent = false;
  bool _adultConfirmed = false;
  bool _hidePassword = true;
  String? _gender;

  @override
  void initState() {
    super.initState();
    final draft = _savedDraft;
    if (draft != null) {
      _name.text = draft.name;
      _email.text = draft.email;
      _password.text = draft.password;
      _confirm.text = draft.confirm;
      _acceptedTerms = draft.acceptedTerms;
      _privacyConsent = draft.privacyConsent;
      _marketingConsent = draft.marketingConsent;
      _adultConfirmed = draft.adultConfirmed;
      _gender = draft.gender;
    }
  }

  @override
  void dispose() {
    if (_clearDraftOnDispose) {
      _savedDraft = null;
    } else {
      _savedDraft = _SignupDraft(
        name: _name.text,
        email: _email.text,
        password: _password.text,
        confirm: _confirm.text,
        acceptedTerms: _acceptedTerms,
        privacyConsent: _privacyConsent,
        marketingConsent: _marketingConsent,
        adultConfirmed: _adultConfirmed,
        gender: _gender,
      );
    }
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!PasswordStrength.isStrong(_password.text)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.passwordTooWeak)),
      );
      return;
    }
    if (_password.text != _confirm.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.passwordMismatch)),
      );
      return;
    }
    if (_name.text.trim().isEmpty ||
        _email.text.trim().isEmpty ||
        _gender == null ||
        !_acceptedTerms ||
        !_privacyConsent ||
        !_adultConfirmed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppStrings.of(context)!.signupIncomplete),
        ),
      );
      return;
    }

    setState(() => _busy = true);
    try {
      final email = _email.text.trim();
      await _auth.signUp(
        displayName: _name.text,
        email: email,
        password: _password.text,
        gender: _gender!,
        marketingConsent: _marketingConsent,
        appVersion: AppEnvironment.appVersion,
        privacyPolicyVersion: PrivacyPolicyAr.version,
      );
      _clearDraftOnDispose = true;
      _savedDraft = null;
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => EmailOtpScreen(email: email),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode, fallback: AppStrings.of(context)!.signupFailed))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(AppStrings.of(context)!.signupTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(AppStrings.of(context)!.signupJoinTitle, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text(AppStrings.of(context)!.signupIntro),
            const SizedBox(height: 24),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: AppStrings.of(context)!.signupNameLabel,
                helperText: AppStrings.of(context)!.signupNameHint,
                prefixIcon: const Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: AppStrings.of(context)!.email,
                prefixIcon: const Icon(Icons.email_outlined),
              ),
            ),
            const SizedBox(height: 18),
            Text(AppStrings.of(context)!.signupGenderRequired, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            RadioGroup<String>(
              groupValue: _gender,
              onChanged: (value) {
                if (_busy || value == null) return;
                setState(() => _gender = value);
              },
              child: Column(
                children: [
                  RadioListTile<String>(
                    value: 'male',
                    title: Text(AppStrings.of(context)!.male),
                    contentPadding: EdgeInsets.zero,
                    enabled: !_busy,
                  ),
                  RadioListTile<String>(
                    value: 'female',
                    title: Text(AppStrings.of(context)!.female),
                    contentPadding: EdgeInsets.zero,
                    enabled: !_busy,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _password,
              obscureText: _hidePassword,
              decoration: InputDecoration(
                labelText: AppStrings.of(context)!.passwordMinEight,
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _hidePassword = !_hidePassword),
                  icon: Icon(_hidePassword ? Icons.visibility : Icons.visibility_off),
                ),
              ),
            ),
            const SizedBox(height: 10),
            PasswordRequirementsChecklist(passwordController: _password, confirmController: _confirm),
            const SizedBox(height: 14),
            TextField(
              controller: _confirm,
              obscureText: _hidePassword,
              decoration: InputDecoration(
                labelText: AppStrings.of(context)!.confirmPassword,
                prefixIcon: const Icon(Icons.lock_outline),
              ),
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _acceptedTerms,
              onChanged: _busy ? null : (value) => setState(() => _acceptedTerms = value ?? false),
              title: Text(AppStrings.of(context)!.signupAcceptTerms),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            const SizedBox(height: 8),
            // TODO(guardian-consent): add a guardian approval flow after owner/legal approval.
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _adultConfirmed,
              onChanged: _busy ? null : (value) => setState(() => _adultConfirmed = value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('أؤكد أن عمري ١٨ سنة أو أكثر.'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _privacyConsent,
              onChanged: _busy ? null : (value) => setState(() => _privacyConsent = value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('أوافق على سياسة الخصوصية، وأفهم أن كنزا تستخدم بياناتي لتشغيل حسابي وطلباتي، وأن الدفع يتم عن طريق مزود دفع إلكتروني آمن.'),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PrivacyPolicyScreen())),
                child: const Text('قراءة سياسة الخصوصية'),
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _marketingConsent,
              onChanged: _busy ? null : (value) => setState(() => _marketingConsent = value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('أرغب في تلقي الرسائل والعروض التسويقية من كنزا (اختياري).'),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PrivacyPolicyScreen())),
                child: const Text('سياسة الخصوصية ومعلومات البيانات'),
              ),
            ),
            if (!_adultConfirmed)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text('يجب أن يكون عمرك ١٨ سنة أو أكثر لإنشاء حساب، أو الحصول على موافقة ولي الأمر.'),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy ? const CircularProgressIndicator() : Text(AppStrings.of(context)!.createAccount),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignupDraft {
  const _SignupDraft({
    required this.name,
    required this.email,
    required this.password,
    required this.confirm,
    required this.acceptedTerms,
    required this.privacyConsent,
    required this.marketingConsent,
    required this.adultConfirmed,
    required this.gender,
  });

  final String name;
  final String email;
  final String password;
  final String confirm;
  final bool acceptedTerms;
  final bool privacyConsent;
  final bool marketingConsent;
  final bool adultConfirmed;
  final String? gender;
}

