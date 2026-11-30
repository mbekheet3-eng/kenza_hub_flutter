/// Unified price display across Kanza: Arabic format, whole pounds only.
///
/// Examples: `250` -> `250 ج.م`, `1299.5` -> `1300 ج.م`.
/// Never renders `EGP` and never renders decimals (`.0` / `.00`).
String formatPrice(double price) => '${price.round()} ج.م';
