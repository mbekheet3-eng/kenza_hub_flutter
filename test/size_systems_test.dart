import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/data/size_systems.dart';

void main() {
  group('SizeSystems.systemForSlug', () {
    test('maps adult shoes to the EU list with halves', () {
      final system = SizeSystems.systemForSlug('shoes-men-sneakers');
      expect(system, isNotNull);
      expect(system!.first, '34');
      expect(system.last, '49.5');
      expect(system, contains('42.5'));
      expect(system, contains('46'));
    });

    test('maps kids shoes to EU 16-36', () {
      final system = SizeSystems.systemForSlug('shoes-kids-sneakers');
      expect(system, isNotNull);
      expect(system!.first, '16');
      expect(system.last, '36');
    });

    test('maps men suits to numeric and trousers to waist', () {
      expect(SizeSystems.systemForSlug('clothes-men-suits'), contains('48'));
      expect(
          SizeSystems.systemForSlug('clothes-men-trousers'), contains('32'));
      expect(SizeSystems.systemForSlug('clothes-men-shirts'), contains('M'));
    });

    test('maps women dresses to numeric and blouses to letters', () {
      expect(
          SizeSystems.systemForSlug('clothes-women-dresses'), contains('42'));
      expect(SizeSystems.systemForSlug('clothes-women-shorts'), contains('50'));
      expect(
          SizeSystems.systemForSlug('clothes-women-blouses'), contains('M'));
    });

    test('maps kids clothing to age codes', () {
      final system = SizeSystems.systemForSlug('clothes-kids-dresses');
      expect(system, isNotNull);
      expect(system!.first, '0-3M');
      expect(system.last, '13-14Y');
      expect(SizeSystems.labelFor('13-14Y', 'fr'), '13–14 ans');
    });

    test('returns null for categories without sizes', () {
      expect(SizeSystems.systemForSlug('home-furniture'), isNull);
      expect(SizeSystems.systemForSlug('kids-toys'), isNull);
    });
  });

  group('SizeSystems.baseOf / measurementsOf', () {
    test('splits a stored size with a measurements suffix', () {
      expect(SizeSystems.baseOf('M (الطول 70 سم، الصدر 56 سم)'), 'M');
      expect(SizeSystems.measurementsOf('M (الطول 70 سم، الصدر 56 سم)'),
          'الطول 70 سم، الصدر 56 سم');
    });

    test('returns the whole value when there is no suffix', () {
      expect(SizeSystems.baseOf('42.5'), '42.5');
      expect(SizeSystems.measurementsOf('42.5'), '');
    });
  });

  group('SizeSystems.labelFor', () {
    test('localizes kids age codes', () {
      expect(SizeSystems.labelFor('0-3M', 'ar'), '0–3 شهور');
      expect(SizeSystems.labelFor('2-3Y', 'ar'), '2–3 سنوات');
      expect(SizeSystems.labelFor('2-3Y', 'en'), '2–3 years');
    });

    test('returns other values unchanged', () {
      expect(SizeSystems.labelFor('42.5', 'ar'), '42.5');
      expect(SizeSystems.labelFor('XL', 'fr'), 'XL');
    });
  });
}
