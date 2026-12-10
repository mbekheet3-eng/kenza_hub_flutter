import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/utils/order_totals.dart';

void main() {
  group('calculateOrderTotals', () {
    test('no protection chosen: items + pilot shipping only', () {
      final totals = calculateOrderTotals(
        itemsTotal: 400,
        kenzaShipping: true,
        protectionChosen: false,
      );
      expect(totals.protectionFee, 0);
      expect(totals.shipping, 70);
      expect(totals.total, 470);
    });

    test('protection chosen: adds 8% of items total', () {
      final totals = calculateOrderTotals(
        itemsTotal: 400,
        kenzaShipping: true,
        protectionChosen: true,
      );
      expect(totals.protectionFee, 32);
      expect(totals.total, 502);
    });

    test('personal pickup: no shipping, no protection fee', () {
      final totals = calculateOrderTotals(
        itemsTotal: 400,
        kenzaShipping: false,
        protectionChosen: true,
      );
      expect(totals.shipping, 0);
      expect(totals.protectionFee, 0);
      expect(totals.total, 400);
    });
  });
}
