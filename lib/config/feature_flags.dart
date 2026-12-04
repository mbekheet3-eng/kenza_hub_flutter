import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

/// Launch-time feature flags.
///
/// Payment and shipping remain disabled until the complete server-side
/// Paymob flow and sandbox callback have passed end-to-end tests.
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
  static bool get buyerFeeEnabled => _buyerFeeEnabled;

  /// Approved pilot buyer protection fee: 8% of the agreed product price.
  static const double buyerFeePercent = 8.0;

  /// Approved pilot shipping price: EGP 70 per physical shipment.
  /// A bundled order dispatched as one shipment pays this once.
  static const int shippingFeeEgpPerShipment = 70;

  /// Shipping price on the product/checkout summary. Requires the
  /// server-side payment snapshot to include the fee.
  static bool get shippingPricingEnabled => _shippingPricingEnabled;

  /// Shop bundles (multi-item orders from one seller, seller-set discount).
  /// Requires the bundles backend.
  static bool get bundlesEnabled => _bundlesEnabled;

  /// Reads the flags from Remote Config. Best-effort: never throws, and on
  /// any failure every flag stays false. Payment stays off until verified.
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
      _bundlesEnabled =
          _bundlesTestOverride || remoteConfig.getBool('bundlesEnabled');
    } catch (error) {
      debugPrint('Remote Config fetch failed, flags stay off: $error');
    }
  }
}
