import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/l10n/app_strings.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:kenza_hub_marketplace/screens/welcome_screen.dart';
import 'package:kenza_hub_marketplace/widgets/kenza_logo.dart';

void main() {
  testWidgets('welcome header shows the app icon logo opposite languages',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: KenzaLocalizations.delegates,
        home: WelcomeScreen(),
      ),
    );
    await tester.pump();

    expect(find.byType(KenzaLogo), findsOneWidget);
    expect(find.byIcon(Icons.language_rounded), findsOneWidget);
    expect(find.text('كنزا'), findsNothing);

    // Collage images decode at display size, never original size.
    final images = tester.widgetList<Image>(find.byType(Image));
    expect(images, isNotEmpty);
    for (final image in images) {
      final provider = image.image;
      if (provider is AssetImage &&
          provider.assetName.contains('kenza_mark')) {
        continue; // Header logo, not a collage image.
      }
      expect(provider, isA<ResizeImage>());
      expect((provider as ResizeImage).width, lessThanOrEqualTo(540));
    }
  });
}
