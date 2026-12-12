import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Discover tiles use fixed 3D icons, not product photos', () {
    final source =
        File('lib/screens/categories_screen.dart').readAsStringSync();

    // Every Discover section tile resolves to a fixed 3D asset.
    for (final asset in [
      'assets/icons/clothing.png',
      'assets/icons/shoes.png',
      'assets/icons/children_supplies.png',
      'assets/icons/home_supplies.png',
      'assets/icons/miscellaneous.png',
      'assets/icons/discover_stores.webp',
      'assets/icons/discover_auctions.webp',
      'assets/icons/discover_vintage.webp',
    ]) {
      expect(source, contains(asset), reason: asset);
    }

    // No newest-product photo may override a section tile again.
    expect(source, isNot(contains('Image.network')));
    expect(source, isNot(contains('_categoryPhotoUrls')));
  });

  test('stores 3D tile asset is bundled', () async {
    final data = await rootBundle.load('assets/icons/discover_stores.webp');
    expect(data.lengthInBytes, greaterThan(0));
  });

  test('auction entry is a full tile with a 3D icon, not a small row', () {
    final source =
        File('lib/screens/categories_screen.dart').readAsStringSync();
    expect(source, contains('_DiscoverWideCard'));
    expect(source, isNot(contains('Icons.gavel_outlined')));
  });

  test('auctions 3D tile asset is bundled', () async {
    final data = await rootBundle.load('assets/icons/discover_auctions.webp');
    expect(data.lengthInBytes, greaterThan(0));
  });
  test('Kenza Vintage card opens collectibles subcategories', () {
    final source =
        File('lib/screens/categories_screen.dart').readAsStringSync();
    expect(source, contains('كنزا فينتاج'));
    expect(source, contains('discover_vintage.webp'));
  });

  test('vintage tile asset is bundled', () async {
    final data = await rootBundle.load('assets/icons/discover_vintage.webp');
    expect(data.lengthInBytes, greaterThan(0));
  });
}
