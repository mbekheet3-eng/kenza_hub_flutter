/// The single place an order total is calculated, so every screen
/// (product page, checkout, summary) shows the same numbers.
///
/// Rules decided by the owner:
/// - Buyer protection (8% of the items total) is optional: it applies
///   only when the buyer chooses the protection path, including on
///   cash on delivery when the buyer activates it.
/// - Shipping is the pilot per-shipment fee while no carrier pricing
///   is live; it is labelled as pilot shipping wherever shown.
class OrderTotals {
  const OrderTotals({
    required this.itemsTotal,
    required this.shipping,
    required this.protectionFee,
  });

  final double itemsTotal;
  final double shipping;
  final double protectionFee;

  double get total => itemsTotal + shipping + protectionFee;
}

OrderTotals calculateOrderTotals({
  required double itemsTotal,
  required bool kenzaShipping,
  required bool protectionChosen,
  double protectionPercent = 8,
  double pilotShippingFee = 70,
}) {
  return OrderTotals(
    itemsTotal: itemsTotal,
    shipping: kenzaShipping ? pilotShippingFee : 0,
    protectionFee:
        kenzaShipping && protectionChosen
            ? itemsTotal * protectionPercent / 100
            : 0,
  );
}
