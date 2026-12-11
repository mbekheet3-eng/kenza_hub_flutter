import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/l10n/app_strings.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:kenza_hub_marketplace/models/product.dart';
import 'package:kenza_hub_marketplace/widgets/product_card.dart';

Product _product({String? location}) => Product(
      id: 'p1',
      ownerId: 'u1',
      categoryId: null,
      title: 'فستان',
      description: '',
      price: 500,
      currency: 'EGP',
      audience: 'all',
      condition: 'used',
      location: location,
      createdAt: DateTime(2026, 12, 10),
      imagePaths: const [],
      imageUrls: const [],
    );

Future<void> _pumpCard(WidgetTester tester, Product product) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppStrings.supportedLocales,
      localizationsDelegates: KenzaLocalizations.delegates,
      home: Scaffold(
        body: SizedBox(
          width: 170,
          height: 340,
          child: ProductCard(product: product, onTap: () {}),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('product card does not show place',
      (tester) async {
    await _pumpCard(tester, _product(location: 'الزمالك، القاهرة'));

    expect(find.text('القاهرة / الزمالك'), findsNothing);
    // Price-note details live inside the product page, not on cards.
    expect(
      find.text('السعر نهائي • حماية اختيارية ٨٪ • الشحن يُحسب حسب المسافة'),
      findsNothing,
    );
    expect(find.byIcon(Icons.location_on_outlined), findsNothing);
  });

  testWidgets('product card without a place shows no location line',
      (tester) async {
    await _pumpCard(tester, _product());

    expect(find.byIcon(Icons.location_on_outlined), findsNothing);
  });

  testWidgets('product card skeleton matches the card shape', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 170,
            height: 340,
            child: ProductCardSkeleton(),
          ),
        ),
      ),
    );

    expect(find.byType(ProductCardSkeleton), findsOneWidget);
    expect(find.byType(AspectRatio), findsOneWidget);
  });
}
