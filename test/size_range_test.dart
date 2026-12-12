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

    test('2XL is the same size as XXL (seller/AI spelling)', () {
      expect(SizeSystems.canonicalSize('2XL'), 'XXL');
      expect(SizeSystems.canonicalSize(' 2 xl '), 'XXL');
      expect(SizeSystems.canonicalSize('XXXL'), '3XL');
      expect(
        SizeSystems.rangeBetween(SizeSystems.intlWomen, 'L', '2XL'),
        ['L', 'XL', 'XXL'],
      );
      expect(
        SizeSystems.rangeBetween(SizeSystems.intlWomen, '2XL', 'L'),
        isEmpty,
      );
    });

    test('free-text range without a system is invalid', () {
      expect(SizeSystems.rangeBetween(null, 'M', 'XL'), isEmpty);
    });
  });
}
