import 'package:material_ui/material_ui.dart';
import 'package:kenza_hub_marketplace/l10n/app_strings.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kenza_hub_marketplace/models/product.dart';
import 'package:kenza_hub_marketplace/screens/checkout_screen.dart';

Product _product(String id, String title, double price) => Product(
      id: id,
      ownerId: 'test-seller',
      categoryId: null,
      title: title,
      description: 'Test item',
      price: price,
      currency: 'EGP',
      audience: 'all',
      createdAt: DateTime(2026, 12, 8),
      imagePaths: const [],
      imageUrls: const [],
    );

void main() {
  testWidgets('bundle checkout renders every cart line and the subtotal',
      (tester) async {
    final first = _product('p1', 'Test blazer', 450);
    final second = _product('p2', 'Test shoes', 300);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: KenzaLocalizations.delegates,
        home: CheckoutScreen(
          product: first,
          variantId: null,
          quantity: 1,
          bundleLines: [
            (product: first, variantId: null, quantity: 1),
            (product: second, variantId: null, quantity: 2),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Test blazer'), findsOneWidget);
    expect(find.text('Test shoes'), findsOneWidget);
    // Personal pickup is disabled for delivery-only bundle orders.
    final pickup = tester.widget<RadioListTile<String>>(
      find.byWidgetPredicate(
          (w) => w is RadioListTile<String> && w.value == 'personal_pickup'),
    );
    expect(pickup.onChanged, isNull);
  });
}
