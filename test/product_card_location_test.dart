import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/l10n/app_strings.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:kenza_hub_marketplace/models/product.dart';
import 'package:kenza_hub_marketplace/widgets/product_card.dart';

Product _product({String? location, String title = 'فستان', String? condition = 'used'}) => Product(
      id: 'p1',
      ownerId: 'u1',
      categoryId: null,
      title: title,
      description: '',
      price: 500,
      currency: 'EGP',
      audience: 'all',
      condition: condition,
      location: location,
      createdAt: DateTime(2026, 12, 10),
      imagePaths: const [],
      imageUrls: const [],
    );

Future<void> _pumpCard(WidgetTester tester, Product product,
    {int favoriteCount = 0}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppStrings.supportedLocales,
      localizationsDelegates: KenzaLocalizations.delegates,
      home: Scaffold(
        body: SizedBox(
          width: 170,
          height: 340,
          child: ProductCard(
            product: product,
            onTap: () {},
            onFavoriteTap: () {},
            favoriteCount: favoriteCount,
          ),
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

  testWidgets('long title stays one line and price position is fixed',
      (tester) async {
    await _pumpCard(
      tester,
      _product(
        title: 'جاكيت شتوي منفوخ للبنات ببرقع مبطن بالفرو طويل جدًا',
      ),
    );
    final longPriceY = tester.getTopLeft(find.text('500 ج.م')).dy;
    final title = tester.widget<Text>(
      find.text('جاكيت شتوي منفوخ للبنات ببرقع مبطن بالفرو طويل جدًا'),
    );
    expect(title.maxLines, 1);
    expect(title.overflow, TextOverflow.ellipsis);

    await _pumpCard(tester, _product(title: 'فستان', condition: null));
    final shortPriceY = tester.getTopLeft(find.text('500 ج.م')).dy;
    expect(shortPriceY, longPriceY);
  });

  testWidgets('favourite count beside heart and in-demand badge',
      (tester) async {
    await _pumpCard(tester, _product(), favoriteCount: 62);
    expect(find.text('62'), findsOneWidget);
    expect(find.text('مطلوب'), findsOneWidget);

    await _pumpCard(tester, _product(), favoriteCount: 2);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('مطلوب'), findsNothing);

    await _pumpCard(tester, _product());
    expect(find.text('0'), findsNothing);
    expect(find.text('مطلوب'), findsNothing);
  });
}
