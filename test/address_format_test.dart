import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/utils/address_format.dart';

void main() {
  group('cleanGeneratedAddressParts', () {
    test('removes plus codes and repeated segments', () {
      final parts = cleanGeneratedAddressParts(
        street: '8G3F+2X 25 شارع التحرير، الدقي',
        thoroughfare: 'شارع التحرير',
        subThoroughfare: '25',
        subLocality: 'الدقي',
        locality: 'الجيزة',
        administrativeArea: 'الجيزة',
        country: 'مصر',
      );
      expect(parts, ['25 شارع التحرير', 'الدقي', 'الجيزة']);
    });

    test('drops an implausible building number, keeps the road', () {
      final parts = cleanGeneratedAddressParts(
        street: '123456 شارع التسعين',
        subLocality: 'التجمع الخامس',
        locality: 'القاهرة',
        administrativeArea: 'محافظة القاهرة',
        country: 'Egypt',
      );
      expect(parts, ['شارع التسعين', 'التجمع الخامس', 'محافظة القاهرة']);
    });

    test('uses road name and plausible building number when street is a plus code', () {
      final parts = cleanGeneratedAddressParts(
        street: 'XW2C+3F',
        thoroughfare: 'شارع الجمهورية',
        subThoroughfare: '١٢',
        locality: 'الزمالك',
        administrativeArea: 'القاهرة',
      );
      expect(parts, ['12 شارع الجمهورية', 'الزمالك', 'القاهرة']);
    });

    test('ignores an implausible subThoroughfare', () {
      final parts = cleanGeneratedAddressParts(
        street: 'شارع النيل',
        subThoroughfare: '20261210',
        locality: 'المعادي',
      );
      expect(parts, ['شارع النيل', 'المعادي']);
    });

    test('returns empty when only a plus code and country remain', () {
      final parts = cleanGeneratedAddressParts(
        street: '8G3F+2X',
        country: 'مصر',
      );
      expect(parts, isEmpty);
    });
  });

  test('drops implausible trailing plot number', () {
    final parts = cleanGeneratedAddressParts(
      administrativeArea: 'محافظة القاهرة 4211182',
      country: 'مصر',
    );
    expect(parts, ['محافظة القاهرة']);
  });
}
