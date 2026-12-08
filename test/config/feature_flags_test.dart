import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/config/feature_flags.dart';

void main() {
  group('FeatureFlags checkout test mode gate', () {
    test('allowed only in TEST when requested', () {
      expect(
        FeatureFlags.checkoutTestModeAllowed(
          environment: 'test',
          requested: true,
        ),
        isTrue,
      );
    });

    test('never allowed in PROD, even if the define is passed', () {
      expect(
        FeatureFlags.checkoutTestModeAllowed(
          environment: 'prod',
          requested: true,
        ),
        isFalse,
      );
    });

    test('off in TEST when not requested, and for unknown environments', () {
      expect(
        FeatureFlags.checkoutTestModeAllowed(
          environment: 'test',
          requested: false,
        ),
        isFalse,
      );
      expect(
        FeatureFlags.checkoutTestModeAllowed(
          environment: 'staging',
          requested: true,
        ),
        isFalse,
      );
    });
  });
}
