import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/config/feature_flags.dart';
import 'package:kenza_hub_marketplace/utils/auction_logic.dart';

void main() {
  group('bid increment tiers', () {
    test('eBay-style tiers by price', () {
      expect(AuctionLogic.bidIncrement(50), 5);
      expect(AuctionLogic.bidIncrement(100), 10);
      expect(AuctionLogic.bidIncrement(499), 10);
      expect(AuctionLogic.bidIncrement(500), 25);
      expect(AuctionLogic.bidIncrement(1000), 50);
      expect(AuctionLogic.bidIncrement(5000), 100);
      expect(AuctionLogic.bidIncrement(10000), 250);
      expect(AuctionLogic.bidIncrement(99999), 250);
    });

    test('seller-fixed increment wins over tiers', () {
      expect(AuctionLogic.bidIncrement(500, custom: 7), 7);
      expect(AuctionLogic.bidIncrement(500, custom: 0), 25);
    });
  });

  group('minimum next bid', () {
    test('first bid may start at the starting price', () {
      expect(
        AuctionLogic.minNextBid(
            startingPrice: 100, currentPrice: null, bidCount: 0),
        100,
      );
    });

    test('later bids must beat current price plus increment', () {
      expect(
        AuctionLogic.minNextBid(
            startingPrice: 100, currentPrice: 410, bidCount: 2),
        420,
      );
      expect(
        AuctionLogic.minNextBid(
            startingPrice: 100,
            currentPrice: 410,
            bidCount: 2,
            customIncrement: 30),
        440,
      );
    });
  });

  group('proxy (auto-bid) resolution', () {
    test('first bid shows starting price when reserve not met', () {
      final result = resolveProxyBid(
        startingPrice: 100,
        reservePrice: 300,
        leaderMaxBid: null,
        challengerMaxBid: 200,
      );
      expect(result.visiblePrice, 100);
      expect(result.challengerLeads, isTrue);
      expect(
        AuctionLogic.reserveMet(reservePrice: 300, currentPrice: 100),
        isFalse,
      );
    });

    test('first bid meeting reserve jumps visible price to reserve', () {
      final result = resolveProxyBid(
        startingPrice: 100,
        reservePrice: 300,
        leaderMaxBid: null,
        challengerMaxBid: 500,
      );
      expect(result.visiblePrice, 300);
      expect(result.challengerLeads, isTrue);
    });

    test('incumbent proxy defends at challenger max plus increment', () {
      final result = resolveProxyBid(
        startingPrice: 100,
        reservePrice: 300,
        leaderMaxBid: 500,
        challengerMaxBid: 400,
      );
      expect(result.visiblePrice, 410);
      expect(result.challengerLeads, isFalse);
    });

    test('challenger above leader max leads at leader max plus increment',
        () {
      final result = resolveProxyBid(
        startingPrice: 100,
        reservePrice: 300,
        leaderMaxBid: 500,
        challengerMaxBid: 600,
      );
      // Increment tier at 500 is 25.
      expect(result.visiblePrice, 525);
      expect(result.challengerLeads, isTrue);
    });

    test('challenger lead is capped at their own maximum', () {
      final result = resolveProxyBid(
        startingPrice: 100,
        reservePrice: null,
        leaderMaxBid: 500,
        challengerMaxBid: 510,
      );
      expect(result.visiblePrice, 510);
      expect(result.challengerLeads, isTrue);
    });

    test('tie keeps the earlier leader at the tied maximum', () {
      final result = resolveProxyBid(
        startingPrice: 100,
        reservePrice: null,
        leaderMaxBid: 500,
        challengerMaxBid: 500,
      );
      expect(result.visiblePrice, 500);
      expect(result.challengerLeads, isFalse);
    });

    test('new leader meeting reserve jumps at least to reserve', () {
      final result = resolveProxyBid(
        startingPrice: 100,
        reservePrice: 300,
        leaderMaxBid: 200,
        challengerMaxBid: 350,
      );
      expect(result.visiblePrice, 300);
      expect(result.challengerLeads, isTrue);
    });

    test('no reserve is always met', () {
      expect(
        AuctionLogic.reserveMet(reservePrice: null, currentPrice: null),
        isTrue,
      );
    });
  });

  group('buy-now availability', () {
    test('available only before the first bid', () {
      expect(
        AuctionLogic.buyNowAvailable(
            isActive: true, bidCount: 0, buyNowPrice: 900),
        isTrue,
      );
      expect(
        AuctionLogic.buyNowAvailable(
            isActive: true, bidCount: 1, buyNowPrice: 900),
        isFalse,
      );
      expect(
        AuctionLogic.buyNowAvailable(
            isActive: false, bidCount: 0, buyNowPrice: 900),
        isFalse,
      );
      expect(
        AuctionLogic.buyNowAvailable(
            isActive: true, bidCount: 0, buyNowPrice: null),
        isFalse,
      );
    });
  });

  group('anti-sniping extension', () {
    final endsAt = DateTime.utc(2026, 12, 14, 12);

    test('bid well before the end does not extend', () {
      final now = endsAt.subtract(const Duration(hours: 1));
      expect(AuctionLogic.endAfterBid(endsAt: endsAt, now: now), endsAt);
      expect(AuctionLogic.extendsEnd(endsAt: endsAt, now: now), isFalse);
    });

    test('bid in the last two minutes extends by two minutes', () {
      final now = endsAt.subtract(const Duration(seconds: 60));
      expect(
        AuctionLogic.endAfterBid(endsAt: endsAt, now: now),
        now.add(const Duration(minutes: 2)),
      );
      expect(AuctionLogic.extendsEnd(endsAt: endsAt, now: now), isTrue);
    });

    test('bid exactly two minutes before the end keeps the same end', () {
      // now + window == endsAt, so there is nothing to extend yet.
      final now = endsAt.subtract(const Duration(minutes: 2));
      expect(AuctionLogic.endAfterBid(endsAt: endsAt, now: now), endsAt);
      final inside = endsAt.subtract(const Duration(seconds: 119));
      expect(AuctionLogic.extendsEnd(endsAt: endsAt, now: inside), isTrue);
    });
  });

  test('durations are 1/3/5/7 days', () {
    expect(AuctionLogic.durationsDays, [1, 3, 5, 7]);
  });

  test('auctions are off by default (no define, no Remote Config)', () {
    expect(FeatureFlags.auctionsEnabled, isFalse);
  });

  group('auction display helpers (approved screens)', () {
    test('ending soon is within 24 hours, urgent within 1 hour', () {
      expect(AuctionDisplay.isEndingSoon(const Duration(hours: 23)), isTrue);
      expect(AuctionDisplay.isEndingSoon(const Duration(hours: 25)), isFalse);
      expect(AuctionDisplay.isEndingSoon(Duration.zero), isFalse);
      expect(AuctionDisplay.isUrgent(const Duration(minutes: 48)), isTrue);
      expect(
          AuctionDisplay.isUrgent(const Duration(hours: 2, minutes: 14)),
          isFalse);
    });

    test('elapsed fraction is clamped for the progress bar', () {
      final start = DateTime.utc(2026, 12, 12, 12);
      final end = start.add(const Duration(hours: 10));
      expect(
        AuctionDisplay.elapsedFraction(
            startsAt: start,
            endsAt: end,
            now: start.add(const Duration(hours: 5))),
        0.5,
      );
      expect(
        AuctionDisplay.elapsedFraction(
            startsAt: start,
            endsAt: end,
            now: start.subtract(const Duration(hours: 1))),
        0,
      );
      expect(
        AuctionDisplay.elapsedFraction(
            startsAt: start,
            endsAt: end,
            now: end.add(const Duration(hours: 1))),
        1,
      );
    });

    test('bidder names are shortened to first name + initial', () {
      expect(AuctionDisplay.shortenedBidderName('أحمد محمد'), 'أحمد م.');
      expect(AuctionDisplay.shortenedBidderName('سارة'), 'سارة');
      expect(AuctionDisplay.shortenedBidderName('  '), '');
    });

    test('effective max is the bid, or the optional auto maximum', () {
      expect(AuctionDisplay.effectiveMaxBid(bid: 1300), 1300);
      expect(AuctionDisplay.effectiveMaxBid(bid: 1300, autoMax: 1500), 1500);
      expect(AuctionDisplay.effectiveMaxBid(bid: 1300, autoMax: 1200), isNull);
    });
  });
}
