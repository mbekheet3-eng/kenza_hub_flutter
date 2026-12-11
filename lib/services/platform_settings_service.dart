import 'package:supabase_flutter/supabase_flutter.dart';

/// Server-side money settings (shipping fee + buyer-protection %),
/// read from the single-row `platform_settings` table so the owner can
/// change them without an app release.
///
/// Fail-soft by design: the migration lands on TEST first, so on PROD
/// (and offline, or on any read error) every caller gets the previous
/// hardcoded values -- EGP 70 shipping, 8% protection -- and checkout
/// behaves exactly as before. The order itself always stores the
/// amounts the server calculated; this is display-side only.
class PlatformSettings {
  const PlatformSettings({
    required this.shippingFeeEgp,
    required this.protectionPercent,
  });

  /// Previous hardcoded values, used whenever the server row cannot
  /// be read.
  static const PlatformSettings fallback = PlatformSettings(
    shippingFeeEgp: 70,
    protectionPercent: 8,
  );

  final double shippingFeeEgp;
  final double protectionPercent;

  /// Parse a `platform_settings` row. Anything missing, mistyped or
  /// out of range falls back per-field instead of breaking checkout.
  factory PlatformSettings.fromRow(Map<String, dynamic>? row) {
    if (row == null) return fallback;
    final shippingCents = row['shipping_fee_cents'];
    final percent = row['protection_fee_percent'];
    return PlatformSettings(
      shippingFeeEgp: shippingCents is num && shippingCents >= 0
          ? shippingCents / 100
          : fallback.shippingFeeEgp,
      protectionPercent: percent is num && percent >= 0 && percent <= 100
          ? percent.toDouble()
          : fallback.protectionPercent,
    );
  }
}

class PlatformSettingsService {
  PlatformSettingsService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  static PlatformSettings? _cached;

  /// Last successfully read settings (or the fallback before the
  /// first read), for synchronous display code.
  static PlatformSettings get current => _cached ?? PlatformSettings.fallback;

  Future<PlatformSettings> load({bool forceRefresh = false}) async {
    final cached = _cached;
    if (cached != null && !forceRefresh) return cached;
    try {
      // Resolved lazily inside the try: Supabase may not be
      // initialised yet (widget tests, early startup).
      final client = _client ?? Supabase.instance.client;
      final row = await client
          .from('platform_settings')
          .select('shipping_fee_cents, protection_fee_percent')
          .eq('id', true)
          .maybeSingle();
      return _cached = PlatformSettings.fromRow(row);
    } catch (_) {
      // Table not on this environment yet / offline: keep 70 + 8%.
      return _cached = PlatformSettings.fallback;
    }
  }
}
