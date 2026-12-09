import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/l10n/app_strings.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:kenza_hub_marketplace/widgets/password_requirements_checklist.dart';

void main() {
  testWidgets('password checklist updates live without a digit rule',
      (tester) async {
    final password = TextEditingController();
    final confirm = TextEditingController();
    addTearDown(password.dispose);
    addTearDown(confirm.dispose);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: KenzaLocalizations.delegates,
        home: Scaffold(
          body: PasswordRequirementsChecklist(
            passwordController: password,
            confirmController: confirm,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('٨ أحرف على الأقل'), findsOneWidget);
    expect(find.text('تطابق كلمتي المرور'), findsOneWidget);
    expect(find.byIcon(Icons.cancel_outlined), findsNWidgets(5));

    password.text = 'Kenza@hub';
    confirm.text = 'Kenza@hub';
    await tester.pump();

    expect(find.byIcon(Icons.check_circle), findsNWidgets(5));
    expect(find.byIcon(Icons.cancel_outlined), findsNothing);
  });
}
