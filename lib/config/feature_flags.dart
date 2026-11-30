/// Launch-time feature flags.
///
/// Every flag below gates a service that is not live yet. The UI for the
/// feature is built but rendered only while its flag is true, so nothing
/// unfinished is ever visible. Flip a flag to true when the service behind
/// it goes live; the app must not be published until all of them are on.
abstract final class FeatureFlags {
  /// Buyer protection (held payment + refunds). Requires the payment gateway.
  static const bool buyerProtectionEnabled = false;

  /// Buyer fee shown as a total line under the item price.
  /// Requires the fee model to be decided.
  static const bool buyerFeeEnabled = false;

  /// Buyer fee as a percentage of the item price (e.g. 5.0 = 5%).
  /// Placeholder until the fee model is decided.
  static const double buyerFeePercent = 0.0;

  /// Shipping price on the product page. Requires the shipping partner.
  static const bool shippingPricingEnabled = false;

  /// Shop bundles (multi-item orders from one seller, seller-set discount).
  /// Requires the bundles backend.
  static const bool bundlesEnabled = false;
}
