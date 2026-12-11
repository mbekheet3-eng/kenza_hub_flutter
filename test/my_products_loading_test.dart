import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/utils/friendly_error.dart';

void main() {
  test('timeout gets a precise slow-connection message, not generic', () {
    final message = friendlyError(
      TimeoutException('Future not completed'),
      'ar',
    );
    expect(message, contains('وقت طويل'));
    expect(message, contains('إعادة المحاولة'));
  });

  test('permission error stays precise', () {
    final message = friendlyError(
      Exception('permission denied for function get_favorite_counts'),
      'ar',
    );
    expect(message, contains('صلاحية'));
  });
}
