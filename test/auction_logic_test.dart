import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/config/feature_flags.dart';
import 'package:kenza_hub_marketplace/models/auction.dart';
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
    test('first bid shows starting price, never jumps to reserve', () {
      final result = resolveProxyBid(
        startingPrice: 100,
        leaderMaxBid: null,
        challengerMaxBid: 500,
      );
      expect(result.visiblePrice, 100);
      expect(result.challengerLeads, isTrue);
      // Reserve met is a boolean from the leader maximum only.
      expect(
        AuctionLogic.reserveMet(reservePrice: 300, leaderMaxBid: 500),
        isTrue,
      );
      expect(
        AuctionLogic.reserveMet(reservePrice: 300, leaderMaxBid: 200),
        isFalse,
      );
    });

    test('incumbent proxy defends at challenger max plus increment', () {
      final result = resolveProxyBid(
        startingPrice: 100,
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
        leaderMaxBid: 500,
        challengerMaxBid: 600,
      );
      // Increment tier at 500 is 25.
      expect(result.visiblePrice, 525);
      expect(result.challengerLeads, isTrue);
    });

    test('visible price is NOT capped at the challenger maximum', () {
      final result = resolveProxyBid(
        startingPrice: 100,
        leaderMaxBid: 500,
        challengerMaxBid: 510,
      );
      // 500 + 25, even though that exceeds the 510 maximum: capping
      // would reveal the maximum. Payable clamps at finalize.
      expect(result.visiblePrice, 525);
      expect(result.challengerLeads, isTrue);
      expect(
        AuctionLogic.payablePrice(
            visiblePrice: result.visiblePrice,
            reservePrice: 300,
            leaderMaxBid: 510),
        510,
      );
    });

    test('tie keeps the earlier leader, visible above both maxima', () {
      final result = resolveProxyBid(
        startingPrice: 100,
        leaderMaxBid: 500,
        challengerMaxBid: 500,
      );
      expect(result.visiblePrice, 525);
      expect(result.challengerLeads, isFalse);
      expect(
        AuctionLogic.payablePrice(
            visiblePrice: result.visiblePrice,
            reservePrice: null,
            leaderMaxBid: 500),
        500,
      );
    });

    test('new leader meeting reserve does not jump visible to reserve',
        () {
      final result = resolveProxyBid(
        startingPrice: 100,
        leaderMaxBid: 200,
        challengerMaxBid: 350,
      );
      // 200 + 10 increment, not the 300 reserve.
      expect(result.visiblePrice, 210);
      expect(result.challengerLeads, isTrue);
      // Payable rises to the reserve only at finalize.
      expect(
        AuctionLogic.payablePrice(
            visiblePrice: result.visiblePrice,
            reservePrice: 300,
            leaderMaxBid: 350),
        300,
      );
    });

    test('payable is null when reserve not met, visible when no reserve',
        () {
      expect(
        AuctionLogic.payablePrice(
            visiblePrice: 100, reservePrice: 300, leaderMaxBid: 200),
        isNull,
      );
      expect(
        AuctionLogic.payablePrice(
            visiblePrice: 410, reservePrice: null, leaderMaxBid: 500),
        410,
      );
    });

    test('no reserve is always met', () {
      expect(
        AuctionLogic.reserveMet(reservePrice: null, leaderMaxBid: null),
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

  group('my auctions buckets', () {
    Set<MyAuctionBucket> buckets({
      String status = 'active',
      bool watching = false,
      bool bid = false,
      bool winner = false,
      bool settling = false,
    }) =>
        MyAuctionsLogic.bucketsFor(
          status: status,
          isWatching: watching,
          hasMyBid: bid,
          isWinner: winner,
          settling: settling,
        );

    test('live watched-only is watching, live bid is bidding', () {
      expect(buckets(watching: true), {MyAuctionBucket.watching});
      expect(buckets(bid: true), {MyAuctionBucket.bidding});
      // Bidding wins over watching so tabs do not double-list live.
      expect(buckets(watching: true, bid: true), {MyAuctionBucket.bidding});
      expect(buckets(), isEmpty);
    });

    test('won is won + history, lost ended is ended + history', () {
      expect(buckets(status: 'ended_won', bid: true, winner: true),
          {MyAuctionBucket.won, MyAuctionBucket.history});
      expect(buckets(status: 'ended_won', bid: true),
          {MyAuctionBucket.ended, MyAuctionBucket.history});
      expect(buckets(status: 'ended_no_sale', watching: true),
          {MyAuctionBucket.ended, MyAuctionBucket.history});
      expect(buckets(status: 'cancelled', bid: true),
          {MyAuctionBucket.ended, MyAuctionBucket.history});
    });

    test('pending review and settling belong to no tab yet', () {
      expect(buckets(status: 'pending_review', watching: true), isEmpty);
      expect(buckets(watching: true, settling: true), isEmpty);
    });
  });

  group('auction headline price + review note parsing', () {
    ProductAuction auction(Map<String, dynamic> extra) =>
        ProductAuction.fromMap({
          'id': 'a1',
          'product_id': 'p1',
          'seller_id': 's1',
          'starting_price': 100,
          'status': 'active',
          'starts_at': '2026-12-12T10:00:00Z',
          'ends_at': '2026-12-15T10:00:00Z',
          ...extra,
        });

    test('current bid headlines, starting price before any bid', () {
      expect(auction({}).displayPrice, 100);
      expect(auction({'current_price': 450, 'bid_count': 3}).displayPrice,
          450);
    });

    test('winning price headlines once sold', () {
      final sold = auction({
        'status': 'ended_won',
        'current_price': 450,
        'winning_price': 500,
      });
      expect(sold.displayPrice, 500);
      expect(sold.isEnded, isTrue);
    });

    test('review note and watchers count parse from the projection', () {
      final rejected = auction({
        'status': 'rejected',
        'review_note': 'الصور غير واضحة',
        'watchers_count': 7,
        'unique_bidders_count': 3,
        'ending_soon': true,
        'server_now': '2026-12-12T11:00:00Z',
        'seconds_remaining': 1800,
      });
      expect(rejected.reviewNote, 'الصور غير واضحة');
      expect(rejected.watchCount, 7);
      expect(rejected.uniqueBiddersCount, 3);
      expect(rejected.endingSoon, isTrue);
      expect(rejected.secondsRemaining, 1800);
      expect(auction({'review_note': '  '}).reviewNote, isNull);
      expect(auction({}).reviewNote, isNull);
      expect(auction({}).watchCount, isNull);
    });

    test('payment deadline parses for the winner projection', () {
      final won = auction({
        'status': 'ended_won',
        'winning_price': 500,
        'is_winner': true,
        'payment_due_at': '2026-12-13T11:00:00Z',
        'order_payment_status': 'unpaid',
      });
      expect(won.paymentDueAt, DateTime.utc(2026, 12, 13, 11));
      expect(won.orderPaymentStatus, 'unpaid');
      expect(auction({}).paymentDueAt, isNull);
    });
  });
}
