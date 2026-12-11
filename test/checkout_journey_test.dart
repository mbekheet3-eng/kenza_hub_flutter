import 'package:material_ui/material_ui.dart';
import 'package:kenza_hub_marketplace/l10n/app_strings.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kenza_hub_marketplace/models/product.dart';
import 'package:kenza_hub_marketplace/screens/checkout_screen.dart';
import 'package:kenza_hub_marketplace/utils/order_totals.dart';

/// Checkout journey states that must hold without any backend:
/// totals per fulfilment/protection choice, and the submit guards
/// that stop an incomplete order before anything reaches the server.
/// The live order flow against Supabase TEST is exercised manually
/// with scripts/checkout_journey_test_env.py (env-only credentials,
/// TEST project allowlisted, dry-run by default) so no secret or
/// test account ever lands in the repo.
Product _product(String id, String title, double price) => Product(
      id: id,
      ownerId: 'test-seller',
      categoryId: null,
      title: title,
      description: 'Test item',
      price: price,
      currency: 'EGP',
      audience: 'all',
      createdAt: DateTime(2026, 12, 11),
      imagePaths: const [],
      imageUrls: const [],
    );

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppStrings.supportedLocales,
      localizationsDelegates: KenzaLocalizations.delegates,
      home: home,
    );

void main() {
  group('checkout totals journey', () {
    test('Kenza shipping + COD without protection: items + shipping', () {
      final totals = calculateOrderTotals(
        itemsTotal: 2 * 450,
        kenzaShipping: true,
        protectionChosen: false,
      );
      expect(totals.shipping, 70);
      expect(totals.protectionFee, 0);
      expect(totals.total, 970);
    });

    test('Kenza shipping + protection (incl. COD): adds exactly 8%', () {
      final totals = calculateOrderTotals(
        itemsTotal: 2 * 450,
        kenzaShipping: true,
        protectionChosen: true,
      );
      expect(totals.protectionFee, 72);
      expect(totals.total, 1042);
    });

    test('protection fee is 8% of items only, never of shipping', () {
      final totals = calculateOrderTotals(
        itemsTotal: 333,
        kenzaShipping: true,
        protectionChosen: true,
      );
      expect(totals.protectionFee, closeTo(26.64, 0.001));
      expect(totals.total, closeTo(429.64, 0.001));
    });

    test('personal pickup never adds shipping or protection', () {
      final totals = calculateOrderTotals(
        itemsTotal: 900,
        kenzaShipping: false,
        protectionChosen: true,
      );
      expect(totals.shipping, 0);
      expect(totals.protectionFee, 0);
      expect(totals.total, 900);
    });

    test('bundle items total is quantity-weighted per line', () {
      const itemsTotal = 450.0 * 1 + 300.0 * 2;
      final totals = calculateOrderTotals(
        itemsTotal: itemsTotal,
        kenzaShipping: true,
        protectionChosen: false,
      );
      expect(totals.itemsTotal, 1050);
      expect(totals.total, 1120);
    });
  });

  testWidgets(
      'single item defaults to personal pickup with no shipping line',
      (tester) async {
    await tester.pumpWidget(_app(CheckoutScreen(
      product: _product('p1', 'Test blazer', 450),
      variantId: null,
      quantity: 2,
    )));
    await tester.pumpAndSettle();

    // Quantity-weighted total, no shipping/protection rows in pickup.
    expect(find.text('900 ج.م'), findsWidgets);
    expect(find.text('Shipping (by distance)'), findsNothing);
    expect(find.text('Optional buyer protection – 8%'), findsNothing);
    expect(
      find.byWidgetPredicate(
          (w) => w is RadioListTile<String> && w.value == 'personal_pickup'),
      findsOneWidget,
    );
  });

  testWidgets(
      'bundle submit without a delivery address is stopped with a '
      'friendly message and sends nothing', (tester) async {
    final first = _product('p1', 'Test blazer', 450);
    final second = _product('p2', 'Test shoes', 300);
    await tester.pumpWidget(_app(CheckoutScreen(
      product: first,
      variantId: null,
      quantity: 1,
      bundleLines: [
        (product: first, variantId: null, quantity: 1),
        (product: second, variantId: null, quantity: 2),
      ],
    )));
    await tester.pumpAndSettle();

    // Bundles are delivery-only: shipping total includes the pilot fee.
    await tester.scrollUntilVisible(find.text('Final total'), 200);
    await tester.pumpAndSettle();
    expect(find.text('1120 ج.م'), findsOneWidget);

    final confirm = find.text('Confirm and send request');
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pump();

    expect(find.text('Choose a delivery address first.'), findsOneWidget);
    // Still on checkout; no success dialog, nothing submitted.
    expect(find.text('Request sent'), findsNothing);
    expect(find.text('Checkout'), findsOneWidget);
  });
}
