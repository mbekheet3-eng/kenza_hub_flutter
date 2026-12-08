import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

import 'app_environment.dart';

/// Launch-time feature flags. Payment remains disabled in production until
/// the complete sandbox flow has passed end-to-end verification.
abstract final class FeatureFlags {
  static const bool _checkoutTestMode = bool.fromEnvironment(
    'KENZA_CHECKOUT_TEST_MODE',
    defaultValue: false,
  );

  static bool _buyerProtectionEnabled = false;
  static bool _buyerFeeEnabled = false;
  static bool _shippingPricingEnabled = false;
  static bool _paymentsEnabled = false;

  static const bool _bundlesTestOverride = bool.fromEnvironment(
    'KENZA_ENABLE_BUNDLES',
    defaultValue: false,
  );
  static bool _bundlesEnabled =
      AppEnvironment.name == 'test' && _bundlesTestOverride;

  static const bool _cartTestOverride = bool.fromEnvironment(
    'KENZA_ENABLE_CART',
    defaultValue: false,
  );
  static bool _cartEnabled =
      AppEnvironment.name == 'test' && _cartTestOverride;

  static bool get buyerProtectionEnabled => _buyerProtectionEnabled;
  static bool get buyerFeeEnabled => _buyerFeeEnabled;
  static bool get shippingPricingEnabled => _shippingPricingEnabled;
  static bool get paymentsEnabled => _paymentsEnabled;

  /// Buyer protection fee: 8% of the agreed product price.
  static const double buyerFeePercent = 8.0;

  /// Shipping price: EGP 70 per physical shipment.
  static const int shippingFeeEgpPerShipment = 70;

  static bool get bundlesEnabled => _bundlesEnabled;

  /// Saved cart (per-seller checkout). Off by default in every
  /// environment; TEST builds opt in with KENZA_ENABLE_CART=true,
  /// production only via Remote Config 'cartEnabled' (default false).
  static bool get cartEnabled => _cartEnabled;

  /// Test-mode flags may only take effect in a TEST build. A PROD build
  /// that somehow receives the defines stays fail-closed.
  static bool checkoutTestModeAllowed({
    required String environment,
    required bool requested,
  }) =>
      environment == 'test' && requested;

  /// TEST builds bypass Remote Config for checkout flags so a production
  /// Firebase Remote Config value cannot accidentally disable or enable them.
  static Future<void> initialize() async {
    if (AppEnvironment.name == 'test') {
      // TEST never initializes production Firebase, so Remote Config is
      // unavailable by design; flags come only from the test defines.
      if (checkoutTestModeAllowed(
        environment: AppEnvironment.name,
        requested: _checkoutTestMode,
      )) {
        _buyerProtectionEnabled = true;
        _buyerFeeEnabled = true;
        _shippingPricingEnabled = true;
        _paymentsEnabled = true;
        _bundlesEnabled = _bundlesTestOverride;
        debugPrint('Kenza checkout TEST mode enabled; Supabase TEST only.');
      }
      return;
    }

    try {
      final remoteConfig = FirebaseRemoteConfig.instance;
      await remoteConfig.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 10),
          minimumFetchInterval: const Duration(hours: 1),
        ),
      );
      await remoteConfig.setDefaults(const <String, Object>{
        'buyerProtectionEnabled': false,
        'buyerFeeEnabled': false,
        'shippingPricingEnabled': false,
        'bundlesEnabled': false,
        'cartEnabled': false,
      });
      await remoteConfig.fetchAndActivate();
      _buyerProtectionEnabled =
          remoteConfig.getBool('buyerProtectionEnabled');
      _buyerFeeEnabled = remoteConfig.getBool('buyerFeeEnabled');
      _shippingPricingEnabled =
          remoteConfig.getBool('shippingPricingEnabled');
      _paymentsEnabled = false;
      _bundlesEnabled = remoteConfig.getBool('bundlesEnabled');
      _cartEnabled = remoteConfig.getBool('cartEnabled');
    } catch (error) {
      debugPrint('Remote Config fetch failed, flags stay off: $error');
    }
  }
}
