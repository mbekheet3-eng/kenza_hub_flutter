import 'package:material_ui/material_ui.dart';

import '../config/app_colors.dart';
import '../l10n/app_strings.dart';
import '../utils/password_strength.dart';

/// Live checklist for Kanza's current password rule only: at least eight
/// characters, one uppercase letter, one lowercase letter, one special
/// symbol, and a matching confirmation. Digits are not required.
class PasswordRequirementsChecklist extends StatelessWidget {
  const PasswordRequirementsChecklist({
    super.key,
    required this.passwordController,
    required this.confirmController,
  });

  final TextEditingController passwordController;
  final TextEditingController confirmController;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: passwordController,
      builder: (context, passwordValue, _) {
        return ValueListenableBuilder<TextEditingValue>(
          valueListenable: confirmController,
          builder: (context, confirmValue, _) {
            final strings = AppStrings.of(context)!;
            final password = passwordValue.text;
            final confirm = confirmValue.text;
            final requirements = <(bool, String)>[
              (
                PasswordStrength.hasMinLength(password),
                strings.passwordRequirementMinLength,
              ),
              (
                PasswordStrength.hasUppercase(password),
                strings.passwordRequirementUppercase,
              ),
              (
                PasswordStrength.hasLowercase(password),
                strings.passwordRequirementLowercase,
              ),
              (
                PasswordStrength.hasSpecialSymbol(password),
                strings.passwordRequirementSpecial,
              ),
              (
                password.isNotEmpty && confirm.isNotEmpty && password == confirm,
                strings.passwordRequirementMatch,
              ),
            ];
            return Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final requirement in requirements)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Icon(
                            requirement.$1
                                ? Icons.check_circle
                                : Icons.cancel_outlined,
                            size: 18,
                            color: requirement.$1
                                ? AppColors.secondary
                                : AppColors.error,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              requirement.$2,
                              style: TextStyle(
                                color: requirement.$1
                                    ? AppColors.secondary
                                    : AppColors.textSecondary,
                                fontWeight: requirement.$1
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
