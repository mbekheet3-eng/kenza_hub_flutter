import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/data/size_systems.dart';

void main() {
  group('SizeSystems.rangeBetween', () {
    test('expands a women numeric range in system steps', () {
      expect(
        SizeSystems.rangeBetween(SizeSystems.womenNumeric, '42', '48'),
        ['42', '44', '46', '48'],
      );
    });

    test('expands letter sizes in system order', () {
      expect(
        SizeSystems.rangeBetween(SizeSystems.intlMen, 'M', 'XXL'),
        ['M', 'L', 'XL', 'XXL'],
      );
    });

    test('blank to-size is a single size', () {
      expect(
        SizeSystems.rangeBetween(SizeSystems.womenNumeric, '42', ''),
        ['42'],
      );
    });

    test('reversed range is invalid', () {
      expect(
        SizeSystems.rangeBetween(SizeSystems.womenNumeric, '48', '42'),
        isEmpty,
      );
    });

    test('numeric range without a system expands by one', () {
      expect(SizeSystems.rangeBetween(null, '42', '45'),
          ['42', '43', '44', '45']);
    });

    test('free-text range without a system is invalid', () {
      expect(SizeSystems.rangeBetween(null, 'M', 'XL'), isEmpty);
    });
  });
}
