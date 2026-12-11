import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/utils/product_condition.dart';

void main() {
  group('ProductCondition labels', () {
    test('four confirmed Arabic labels', () {
      expect(ProductCondition.label('new', 'ar'), 'جديد');
      expect(ProductCondition.label('like_new', 'ar'), 'زي الجديد');
      expect(ProductCondition.label('good_used', 'ar'), 'مستعمل بحالة كويسة');
      expect(ProductCondition.label('used_with_defect', 'ar'), 'مستعمل فيه عيب');
    });

    test('legacy used stays readable but is not selectable', () {
      expect(ProductCondition.label('used', 'ar'), 'مستعمل');
      expect(ProductCondition.isSelectable('used'), isFalse);
      expect(ProductCondition.selectable,
          ['new', 'like_new', 'good_used', 'used_with_defect']);
    });

    test('unknown and null values have no label', () {
      expect(ProductCondition.label(null, 'ar'), isNull);
      expect(ProductCondition.label('whatever', 'ar'), isNull);
    });

    test('every selectable condition has a short definition', () {
      for (final value in ProductCondition.selectable) {
        expect(ProductCondition.definition(value, 'ar'), isNotEmpty);
        expect(ProductCondition.definition(value, 'en'), isNotEmpty);
        expect(ProductCondition.definition(value, 'fr'), isNotEmpty);
      }
    });
  });

  group('defect requirements', () {
    test('only used_with_defect requires defect details', () {
      expect(ProductCondition.requiresDefectDetails('used_with_defect'), isTrue);
      expect(ProductCondition.requiresDefectDetails('good_used'), isFalse);
      expect(ProductCondition.requiresDefectDetails('new'), isFalse);
    });

    test('defect must be written, not "none"', () {
      expect(ProductCondition.hasMeaningfulDefectText('خدش واضح في الضهر'), isTrue);
      expect(ProductCondition.hasMeaningfulDefectText('لا يوجد'), isFalse);
      expect(ProductCondition.hasMeaningfulDefectText('None'), isFalse);
      expect(ProductCondition.hasMeaningfulDefectText('  '), isFalse);
      expect(ProductCondition.hasMeaningfulDefectText(null), isFalse);
    });

    test('defect must be photographed: 2+ photos and confirmation', () {
      expect(
          ProductCondition.defectPhotoRequirementMet(
              imageCount: 1, defectPhotoConfirmed: true),
          isFalse);
      expect(
          ProductCondition.defectPhotoRequirementMet(
              imageCount: 3, defectPhotoConfirmed: false),
          isFalse);
      expect(
          ProductCondition.defectPhotoRequirementMet(
              imageCount: 2, defectPhotoConfirmed: true),
          isTrue);
    });
  });
}
