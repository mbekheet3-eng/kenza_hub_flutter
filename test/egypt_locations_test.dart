import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/data/egypt_locations.dart';
import 'package:kenza_hub_marketplace/models/service_area.dart';

void main() {
  group('dataset coverage', () {
    test('all 27 governorates, each with at least one city', () {
      expect(EgyptLocations.governorates.length, 27);
      for (final governorate in EgyptLocations.governorates) {
        expect(governorate.cities, isNotEmpty, reason: governorate.nameAr);
      }
    });

    test('governorate names are unique in Arabic and English', () {
      final arabic = EgyptLocations.governorates.map((g) => g.nameAr).toSet();
      final english = EgyptLocations.governorates.map((g) => g.nameEn).toSet();
      expect(arabic.length, 27);
      expect(english.length, 27);
    });

    test('active delivery districts exist in the dataset', () {
      final cairo = EgyptLocations.governorateByName('Cairo')!;
      final city = EgyptLocations.cityByName(cairo, 'Cairo')!;
      expect(city.districts, containsAll(['المعادي', 'زهراء المعادي']));
      expect(
        city.districts.any(
          (d) => 'وسط البلد – بولاق أبو العلا (الوكالة)'.contains(d),
        ),
        isTrue,
      );
    });
  });

  group('compose / parse round-trip', () {
    test('Cairo district composes without repeating the city', () {
      const selection = EgyptLocationSelection(
        governorate: 'القاهرة',
        city: 'القاهرة',
        district: 'المعادي',
      );
      expect(selection.compose(), 'المعادي، القاهرة');
      expect(EgyptLocations.parse('المعادي، القاهرة'), selection);
    });

    test('New Cairo keeps all three levels', () {
      const selection = EgyptLocationSelection(
        governorate: 'القاهرة',
        city: 'القاهرة الجديدة',
        district: 'التجمع الخامس',
      );
      expect(selection.compose(), 'التجمع الخامس، القاهرة الجديدة، القاهرة');
      expect(EgyptLocations.parse(selection.compose()), selection);
    });

    test('lone district and English values resolve', () {
      expect(
        EgyptLocations.parse('المعادي'),
        const EgyptLocationSelection(
          governorate: 'القاهرة',
          city: 'القاهرة',
          district: 'المعادي',
        ),
      );
      expect(EgyptLocations.parse('Cairo').governorate, 'القاهرة');
    });

    test('unrecognised legacy text parses empty so callers keep it', () {
      expect(EgyptLocations.parse('جنب الجامعة').isEmpty, isTrue);
      expect(EgyptLocations.parse('').isEmpty, isTrue);
      expect(EgyptLocations.parse(null).isEmpty, isTrue);
    });

    test('seller public location parts parse (area, city, governorate)', () {
      expect(
        EgyptLocations.parseParts(['القاهرة', 'القاهرة', 'المعادي']),
        const EgyptLocationSelection(
          governorate: 'القاهرة',
          city: 'القاهرة',
          district: 'المعادي',
        ),
      );
    });
  });

  group('service area mapping', () {
    test('selectionForServiceArea preselects the dataset district', () {
      expect(
        EgyptLocations.selectionForServiceArea(
          governorate: 'Cairo',
          city: 'Cairo',
          nameAr: 'وسط البلد – بولاق أبو العلا (الوكالة)',
        ).district,
        'بولاق أبو العلا',
      );
      expect(
        EgyptLocations.selectionForServiceArea(
          governorate: 'Cairo',
          city: 'Cairo',
          nameAr: 'المعادي',
        ),
        const EgyptLocationSelection(
          governorate: 'القاهرة',
          city: 'القاهرة',
          district: 'المعادي',
        ),
      );
    });

    test('exactDistrict keeps the area name verbatim (delivery)', () {
      expect(
        EgyptLocations.selectionForServiceArea(
          governorate: 'Cairo',
          city: 'Cairo',
          nameAr: 'وسط البلد – بولاق أبو العلا (الوكالة)',
          exactDistrict: true,
        ).district,
        'وسط البلد – بولاق أبو العلا (الوكالة)',
      );
    });

    test('matchesServiceArea requires governorate, city and district', () {
      const maadi = EgyptLocationSelection(
        governorate: 'القاهرة',
        city: 'القاهرة',
        district: 'المعادي',
      );
      expect(
        EgyptLocations.matchesServiceArea(
          maadi,
          governorate: 'Cairo',
          city: 'Cairo',
          nameAr: 'المعادي',
        ),
        isTrue,
      );
      expect(
        EgyptLocations.matchesServiceArea(
          maadi,
          governorate: 'Giza',
          city: 'Giza',
          nameAr: 'المعادي',
        ),
        isFalse,
      );
      const boulaq = EgyptLocationSelection(
        governorate: 'القاهرة',
        city: 'القاهرة',
        district: 'بولاق أبو العلا',
      );
      expect(
        EgyptLocations.matchesServiceArea(
          boulaq,
          governorate: 'Cairo',
          city: 'Cairo',
          nameAr: 'وسط البلد – بولاق أبو العلا (الوكالة)',
        ),
        isTrue,
      );
      const noDistrict = EgyptLocationSelection(
        governorate: 'القاهرة',
        city: 'القاهرة',
      );
      expect(
        EgyptLocations.matchesServiceArea(
          noDistrict,
          governorate: 'Cairo',
          city: 'Cairo',
          nameAr: 'المعادي',
        ),
        isFalse,
      );
    });

    test('Arabic label shows the Arabic city, not "Cairo"', () {
      const area = ServiceArea(
        id: 'x',
        governorate: 'Cairo',
        city: 'Cairo',
        nameAr: 'المعادي',
        nameEn: 'Maadi',
      );
      expect(area.labelFor('ar'), 'المعادي — القاهرة');
      expect(area.labelFor('en'), 'Maadi — Cairo');
    });
  });
}
