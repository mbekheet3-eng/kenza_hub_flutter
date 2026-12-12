import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/l10n/app_strings.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:kenza_hub_marketplace/screens/store_directory_screen.dart';

void main() {
  testWidgets('gateway cards show the four fixed market images', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: KenzaLocalizations.delegates,
        home: StoreDirectoryScreen(storeType: 'all', title: 'المتاجر'),
      ),
    );
    await tester.pump();

    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images, hasLength(4));
    expect(
      images.map((image) => (image.image as AssetImage).assetName),
      [
        'assets/images/market_wekala.webp',
        'assets/images/market_online.webp',
        'assets/images/market_local.webp',
        'assets/images/market_stock.webp',
      ],
    );
    expect(find.text('سوق الوكالة'), findsOneWidget);
    expect(find.text('متاجر أونلاين'), findsOneWidget);
    expect(find.text('متاجر محلية'), findsOneWidget);
    expect(find.text('متاجر استوك'), findsOneWidget);
  });
}
