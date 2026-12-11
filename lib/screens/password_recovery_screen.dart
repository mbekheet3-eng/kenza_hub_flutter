import 'package:material_ui/material_ui.dart';
import '../utils/friendly_error.dart';
import '../l10n/app_strings.dart';

import '../services/auth_service.dart';
import '../utils/password_strength.dart';
import '../widgets/password_requirements_checklist.dart';

class PasswordRecoveryScreen extends StatefulWidget {
  const PasswordRecoveryScreen({super.key});

  @override
  State<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<PasswordRecoveryScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _auth = AuthService();
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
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

    setState(() => _busy = true);
    try {
      await _auth.updatePassword(_password.text);
      await AuthService.clearPasswordRecovery();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context)!.passwordUpdated)),
        );
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode, fallback: AppStrings.of(context)!.passwordUpdateFailed))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(AppStrings.of(context)!.accountPasswordTitle)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(AppStrings.of(context)!.passwordIntro),
          const SizedBox(height: 18),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: InputDecoration(
              labelText: AppStrings.of(context)!.passwordMinEight,
            ),
          ),
          const SizedBox(height: 10),
          PasswordRequirementsChecklist(passwordController: _password, confirmController: _confirm),
          const SizedBox(height: 14),
          TextField(
            controller: _confirm,
            obscureText: true,
            decoration: InputDecoration(labelText: AppStrings.of(context)!.confirmPassword),
          ),
          const SizedBox(height: 22),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const CircularProgressIndicator()
                : Text(AppStrings.of(context)!.savePassword),
          ),
          const SizedBox(height: 8),
          // Escape hatch (also clears the persisted recovery flag): the
          // recovery session must not trap the user with no way out.
          TextButton(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    try {
                      await _auth.signOut();
                      if (mounted) {
                        Navigator.of(context)
                            .popUntil((route) => route.isFirst);
                      }
                    } catch (error) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(friendlyError(
                              error,
                              Localizations.localeOf(context).languageCode,
                              fallback: AppStrings.of(context)!.logoutFailed,
                            )),
                          ),
                        );
                      }
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
            child: Text(AppStrings.of(context)!.logout),
          ),
        ],
      ),
    );
  }
}
