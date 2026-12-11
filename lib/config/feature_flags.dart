import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

import 'app_environment.dart';

/// Launch-time feature flags. Kashier payment is enabled in production
/// for the owner's trial (2026-12-09); buyer protection, the buyer fee,
/// bundles and cart remain off until separately activated.
abstract final class FeatureFlags {
  static const bool _checkoutTestMode = bool.fromEnvironment(
    'KENZA_CHECKOUT_TEST_MODE',
    defaultValue: false,
  );

  /// Apple sign-in is not configured yet (no Apple Developer account,
  /// Services ID/key, or Supabase Apple provider), so its button stays
  /// hidden until this flag is turned on. Default off everywhere;
  /// production flips it via Remote Config 'appleSignInEnabled' only
  /// after Apple is actually configured, TEST via the define below.
  static const bool _appleSignInTestOverride = bool.fromEnvironment(
    'KENZA_ENABLE_APPLE_SIGN_IN',
    defaultValue: false,
  );
  static bool _appleSignInEnabled = false;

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

  static const bool _auctionsTestOverride = bool.fromEnvironment(
    'KENZA_ENABLE_AUCTIONS',
    defaultValue: false,
  );
  static bool _auctionsEnabled =
      AppEnvironment.name == 'test' && _auctionsTestOverride;

  static bool get appleSignInEnabled => _appleSignInEnabled;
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

  /// eBay-style auctions. Off by default in every environment;
  /// TEST builds opt in with KENZA_ENABLE_AUCTIONS=true (the auction
  /// migration is applied on TEST only), production only via Remote
  /// Config 'auctionsEnabled' (default false) after the migration
  /// is approved and applied there.
  static bool get auctionsEnabled => _auctionsEnabled;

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
      _appleSignInEnabled = _appleSignInTestOverride;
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
      _auctionsEnabled = _auctionsTestOverride;
      return;
    }

    // Production trial activation (owner decision 2026-12-09): online
    // payment via Kashier and Kenza shipping are on so a real checkout
    // can be tried end to end. These two are not read from Remote
    // Config during the trial; buyer protection, the buyer fee,
    // bundles and cart stay controlled by Remote Config (default off).
    _paymentsEnabled = true;
    _shippingPricingEnabled = true;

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
        'appleSignInEnabled': false,
        'auctionsEnabled': false,
      });
      await remoteConfig.fetchAndActivate();
      _buyerProtectionEnabled =
          remoteConfig.getBool('buyerProtectionEnabled');
      _buyerFeeEnabled = remoteConfig.getBool('buyerFeeEnabled');
      _bundlesEnabled = remoteConfig.getBool('bundlesEnabled');
      _cartEnabled = remoteConfig.getBool('cartEnabled');
      _appleSignInEnabled = remoteConfig.getBool('appleSignInEnabled');
      _auctionsEnabled = remoteConfig.getBool('auctionsEnabled');
    } catch (error) {
      debugPrint('Remote Config fetch failed, flags stay off: $error');
    }
  }
}
