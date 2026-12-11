import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/config/feature_flags.dart';

void main() {
  test('Apple sign-in is hidden by default until configured', () {
    // No initialize() call and no KENZA_ENABLE_APPLE_SIGN_IN define in
    // the test build: the flag must stay off so the login screen does
    // not offer a button that cannot work yet.
    expect(FeatureFlags.appleSignInEnabled, isFalse);
  });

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
