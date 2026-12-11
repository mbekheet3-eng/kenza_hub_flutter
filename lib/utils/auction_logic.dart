/// Pure eBay-style auction rules, mirrored server-side by
/// `place_auction_bid` / `auction_bid_increment` in
/// supabase/migrations/20261211233000_product_auctions.sql.
/// The server is authoritative; this copy drives UI hints
/// (minimum next bid, countdown) and is unit-tested directly.
abstract final class AuctionLogic {
  /// Anti-sniping window: a bid this close to the end extends it.
  static const Duration antiSnipingWindow = Duration(minutes: 2);

  /// Allowed listing durations, in days.
  static const List<int> durationsDays = [1, 3, 5, 7];

  /// eBay-style increment tiers (EGP), unless the seller fixed one.
  static double bidIncrement(double price, {double? custom}) {
    if (custom != null && custom > 0) return custom;
    if (price < 100) return 5;
    if (price < 500) return 10;
    if (price < 1000) return 25;
    if (price < 5000) return 50;
    if (price < 10000) return 100;
    return 250;
  }

  /// Smallest maximum a new bidder may enter.
  static double minNextBid({
    required double startingPrice,
    required double? currentPrice,
    required int bidCount,
    double? customIncrement,
  }) {
    if (bidCount == 0 || currentPrice == null) return startingPrice;
    return currentPrice +
        bidIncrement(currentPrice, custom: customIncrement);
  }

  /// Whether the hidden reserve is met at [currentPrice].
  /// A null reserve means there is nothing to meet.
  static bool reserveMet({required double? reservePrice, double? currentPrice}) {
    if (reservePrice == null) return true;
    return currentPrice != null && currentPrice >= reservePrice;
  }

  /// Buy-now disappears after the first bid (simplified eBay rule).
  static bool buyNowAvailable({
    required bool isActive,
    required int bidCount,
    required double? buyNowPrice,
  }) =>
      isActive && bidCount == 0 && buyNowPrice != null;

  /// End time after a bid placed at [now]: bids inside the last
  /// [antiSnipingWindow] push the end to now + window.
  static DateTime endAfterBid({required DateTime endsAt, required DateTime now}) {
    if (endsAt.difference(now) <= antiSnipingWindow) {
      return now.add(antiSnipingWindow);
    }
    return endsAt;
  }

  static bool extendsEnd({required DateTime endsAt, required DateTime now}) =>
      endAfterBid(endsAt: endsAt, now: now) != endsAt;
}

/// Outcome of resolving one proxy bid against the current leader.
class ProxyResolution {
  const ProxyResolution({
    required this.visiblePrice,
    required this.challengerLeads,
  });

  /// Price shown to everyone after the bid.
  final double visiblePrice;

  /// True when the challenger becomes (or stays) the leader.
  final bool challengerLeads;
}

/// Resolves a challenger maximum against the incumbent leader,
/// exactly as the server does:
/// * no leader yet: visible price is the starting price, jumping to
///   the reserve when the maximum already meets it;
/// * challenger maximum above the leader's: challenger leads at the
///   leader maximum plus one increment (capped at their maximum,
///   and at least the reserve when their maximum meets it);
/// * otherwise the incumbent proxy defends at the challenger
///   maximum plus one increment, capped at the leader maximum.
///   Ties keep the earlier leader.
ProxyResolution resolveProxyBid({
  required double startingPrice,
  required double? reservePrice,
  required double? leaderMaxBid,
  required double challengerMaxBid,
  double? customIncrement,
}) {
  if (leaderMaxBid == null) {
    final price = (reservePrice != null && challengerMaxBid >= reservePrice)
        ? reservePrice
        : startingPrice;
    return ProxyResolution(visiblePrice: price, challengerLeads: true);
  }
  if (challengerMaxBid > leaderMaxBid) {
    var price = leaderMaxBid +
        AuctionLogic.bidIncrement(leaderMaxBid, custom: customIncrement);
    if (price > challengerMaxBid) price = challengerMaxBid;
    if (reservePrice != null &&
        price < reservePrice &&
        challengerMaxBid >= reservePrice) {
      price = reservePrice;
    }
    return ProxyResolution(visiblePrice: price, challengerLeads: true);
  }
  var price = challengerMaxBid +
      AuctionLogic.bidIncrement(challengerMaxBid, custom: customIncrement);
  if (price > leaderMaxBid) price = leaderMaxBid;
  return ProxyResolution(visiblePrice: price, challengerLeads: false);
}
