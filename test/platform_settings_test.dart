import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/services/platform_settings_service.dart';
import 'package:kenza_hub_marketplace/utils/order_totals.dart';

void main() {
  group('PlatformSettings.fromRow', () {
    test('null row falls back to EGP 70 shipping and 8% protection', () {
      final settings = PlatformSettings.fromRow(null);
      expect(settings.shippingFeeEgp, 70);
      expect(settings.protectionPercent, 8);
    });

    test('server row is honoured (cents converted to EGP)', () {
      final settings = PlatformSettings.fromRow({
        'shipping_fee_cents': 8500,
        'protection_fee_percent': 10,
      });
      expect(settings.shippingFeeEgp, 85);
      expect(settings.protectionPercent, 10);
    });

    test('bad values fall back per field', () {
      final settings = PlatformSettings.fromRow({
        'shipping_fee_cents': -5,
        'protection_fee_percent': 'eight',
      });
      expect(settings.shippingFeeEgp, 70);
      expect(settings.protectionPercent, 8);
    });
  });

  test('checkout totals use server settings when provided', () {
    final settings = PlatformSettings.fromRow({
      'shipping_fee_cents': 8500,
      'protection_fee_percent': 10,
    });
    final totals = calculateOrderTotals(
      itemsTotal: 400,
      kenzaShipping: true,
      protectionChosen: true,
      protectionPercent: settings.protectionPercent,
      pilotShippingFee: settings.shippingFeeEgp,
    );
    expect(totals.shipping, 85);
    expect(totals.protectionFee, 40);
    expect(totals.total, 525);
  });
}
