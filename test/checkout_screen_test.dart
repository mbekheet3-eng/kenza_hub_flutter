import 'package:material_ui/material_ui.dart';
import 'package:kenza_hub_marketplace/l10n/app_strings.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kenza_hub_marketplace/models/product.dart';
import 'package:kenza_hub_marketplace/screens/checkout_screen.dart';

void main() {
  testWidgets('checkout screen renders the selected product and price summary',
      (tester) async {
    final product = Product(
      id: 'test-product',
      ownerId: 'test-seller',
      categoryId: null,
      title: 'Test blazer',
      description: 'Test item',
      price: 450,
      currency: 'EGP',
      audience: 'all',
      createdAt: DateTime(2026, 12, 7),
      imagePaths: const [],
      imageUrls: const [],
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: KenzaLocalizations.delegates,
        home: CheckoutScreen(
          product: product,
          variantId: null,
          quantity: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Test blazer'), findsOneWidget);
    expect(find.text('Checkout'), findsOneWidget);
    expect(find.text('Price summary'), findsOneWidget);
    expect(find.text('Product price (final)'), findsOneWidget);
    expect(find.text('Final total'), findsOneWidget);
  });
}
