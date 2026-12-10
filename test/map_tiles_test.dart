import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/config/map_tiles.dart';

void main() {
  test('without a build key, tiles fall back to OpenStreetMap', () {
    // Tests run without --dart-define=STADIA_API_KEY.
    expect(MapTiles.usesStadia, isFalse);
    expect(MapTiles.urlTemplate, contains('tile.openstreetmap.org'));
    expect(MapTiles.attribution, contains('OpenStreetMap'));
  });
}
