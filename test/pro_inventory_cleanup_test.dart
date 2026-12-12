import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final source =
      File('lib/screens/product_form_screen.dart').readAsStringSync();

  test('single size and cm measurements hide while Pro stock is on', () {
    expect(source, contains('if (!_hasVariants) ...['));
    // A stale single size must not be saved alongside variant rows.
    expect(source, contains("if (_hasVariants) return '';"));
  });

  test('auction and Pro stock are mutually exclusive', () {
    expect(source, contains('_saving || _sellByAuction'));
    expect(source, contains('_saving || _hasVariants'));
    expect(source, contains('if (value) _sellByAuction = false;'));
    expect(source, contains('if (value) _hasVariants = false;'));
  });

  test('stock toggle sits before the optional-details section', () {
    final editor = source.indexOf('_buildVariantEditor(),');
    final optional = source.indexOf('تفاصيل إضافية (اختياري)');
    expect(editor, greaterThan(-1));
    expect(optional, greaterThan(editor));
    // Exactly one editor placement.
    expect('_buildVariantEditor(),'.allMatches(source).length, 1);
  });

  test('publishing requires a stock row with quantity above zero', () {
    expect(source, contains('anyPositive'));
    expect(source, contains('سطر مخزون واحد على الأقل بكمية أكبر من صفر'));
  });
}
