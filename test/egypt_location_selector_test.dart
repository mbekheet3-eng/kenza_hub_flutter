import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/data/egypt_locations.dart';
import 'package:kenza_hub_marketplace/l10n/app_strings.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:kenza_hub_marketplace/widgets/egypt_location_selector.dart';

void main() {
  testWidgets('governorate picker does not cover the publish button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    EgyptLocationSelection selection = const EgyptLocationSelection(
      governorate: 'القاهرة',
      city: 'القاهرة',
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: KenzaLocalizations.delegates,
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  StatefulBuilder(
                    builder: (context, setState) => EgyptLocationSelector(
                      selection: selection,
                      onChanged: (value) => setState(() => selection = value),
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {},
                      child: const Text('نشر المنتج'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('المحافظة'));
    await tester.pumpAndSettle();

    final dialogRect = tester.getRect(
      find.byKey(const ValueKey('egypt-location-picker')),
    );
    final publishRect = tester.getRect(find.text('نشر المنتج'));
    expect(dialogRect.height, lessThanOrEqualTo(440));
    expect(dialogRect.bottom, lessThan(publishRect.top));
    // Governorates are alphabetical now; scroll the picker to it.
    await tester.scrollUntilVisible(
      find.text('الجيزة'),
      80,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('egypt-location-picker')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('الجيزة'), findsOneWidget);

    await tester.tap(find.text('الجيزة'));
    await tester.pumpAndSettle();
    expect(selection.governorate, 'الجيزة');
  });
}
