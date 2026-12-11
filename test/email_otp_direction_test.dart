import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/l10n/app_strings.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:kenza_hub_marketplace/screens/email_otp_screen.dart';

void main() {
  testWidgets('OTP boxes stay left-to-right in Arabic', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: KenzaLocalizations.delegates,
        home: EmailOtpScreen(email: 'test@example.com'),
      ),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();

    final positions = [
      for (final digit in ['1', '2', '3', '4', '5', '6'])
        tester.getCenter(find.text(digit)).dx,
    ];
    for (var i = 1; i < positions.length; i++) {
      expect(positions[i], greaterThan(positions[i - 1]),
          reason: 'digit ${i + 1} must be right of digit $i');
    }
  });
}
