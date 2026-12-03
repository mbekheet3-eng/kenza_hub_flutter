import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:kenza_hub_marketplace/screens/checkout_review_screen.dart';

void main() {
  testWidgets('Arabic checkout review shows order summary and test-only notice',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('fr')],
        localizationsDelegates: KenzaLocalizations.delegates,
        home: const CheckoutReviewScreen(
          productTitle: 'جاكيت شتوي',
          unitPrice: 50,
          quantity: 2,
          variantLabel: 'أسود / L',
          delivery: {
            'address': 'شارع النصر، المعادي، عمارة 10',
            'landmark': 'بجوار محطة المترو',
          },
        ),
      ),
    );

    expect(find.text('جاكيت شتوي'), findsOneWidget);
    expect(find.text('أسود / L'), findsOneWidget);
    expect(find.text('50 ج.م × 2'), findsOneWidget);
    expect(find.text('100 ج.م'), findsNWidgets(2));
    expect(find.text('شارع النصر، المعادي، عمارة 10'), findsOneWidget);
    expect(
      find.textContaining('لا يوجد دفع إلكتروني أو تحصيل أموال أو شحن فعلي'),
      findsOneWidget,
    );

    final confirmButton = find.text('تأكيد الطلب التجريبي');
    await tester.scrollUntilVisible(
      confirmButton,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(confirmButton, findsOneWidget);
  });
}
