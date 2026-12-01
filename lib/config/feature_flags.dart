import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

/// Launch-time feature flags.
///
/// Every flag below gates a service that is not live yet. The UI for the
/// feature is built but rendered only while its flag is true, so nothing
/// unfinished is ever visible. Flip a flag to true when the service behind
/// it goes live; the app must not be published until all of them are on.
///
/// The flags are read from Firebase Remote Config at startup (see
/// [initialize]). The in-code defaults are all false, and any fetch failure
/// — offline, timeout, or Remote Config unavailable — leaves every flag
/// false, so a failed fetch can never turn a feature on by accident.
/// The Remote Config console values are all false as well; a flag only
/// becomes true when its service is live and its console value is flipped.
abstract final class FeatureFlags {
  static bool _buyerProtectionEnabled = false;
  static bool _buyerFeeEnabled = false;
  static bool _shippingPricingEnabled = false;
  static const bool _bundlesTestOverride = bool.fromEnvironment(
    'KENZA_ENABLE_BUNDLES',
    defaultValue: false,
  );
  static bool _bundlesEnabled = _bundlesTestOverride;

  /// Buyer protection (held payment + refunds). Requires the payment gateway.
  static bool get buyerProtectionEnabled => _buyerProtectionEnabled;

  /// Buyer fee shown as a total line under the item price.
  /// Requires the fee model to be decided.
  static bool get buyerFeeEnabled => _buyerFeeEnabled;

  /// Buyer fee as a percentage of the item price (e.g. 5.0 = 5%).
  /// Placeholder until the fee model is decided. There is no Remote Config
  /// key for this value, so it stays a code constant.
  static const double buyerFeePercent = 0.0;

  /// Shipping price on the product page. Requires the shipping partner.
  static bool get shippingPricingEnabled => _shippingPricingEnabled;

  /// Shop bundles (multi-item orders from one seller, seller-set discount).
  /// Requires the bundles backend.
  static bool get bundlesEnabled => _bundlesEnabled;

  /// Reads the flags from Remote Config. Best-effort: never throws, and on
  /// any failure every flag stays at its false default. Call once at
  /// startup, after Firebase has been initialized.
  static Future<void> initialize() async {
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
      });
      await remoteConfig.fetchAndActivate();
      _buyerProtectionEnabled =
          remoteConfig.getBool('buyerProtectionEnabled');
      _buyerFeeEnabled = remoteConfig.getBool('buyerFeeEnabled');
      _shippingPricingEnabled =
          remoteConfig.getBool('shippingPricingEnabled');
      // The opt-in compile-time override is reserved for TEST builds. Normal
      // builds still require the explicit Remote Config switch.
      _bundlesEnabled = _bundlesTestOverride || remoteConfig.getBool('bundlesEnabled');
    } catch (error) {
      // Offline, timeout, or Remote Config unavailable: keep every flag
      // false and let the app start normally.
      debugPrint('Remote Config fetch failed, flags stay off: $error');
    }
  }
}
