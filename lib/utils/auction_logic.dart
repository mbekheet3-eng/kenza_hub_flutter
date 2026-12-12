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

  /// Whether the hidden reserve is met by the leader's maximum.
  /// The server only ever exposes this as a boolean; the visible
  /// price never jumps to (or otherwise reveals) the reserve.
  /// A null reserve means there is nothing to meet.
  static bool reserveMet({required double? reservePrice, double? leaderMaxBid}) {
    if (reservePrice == null) return true;
    return leaderMaxBid != null && leaderMaxBid >= reservePrice;
  }

  /// Payable price at finalize: the visible price raised to the
  /// reserve when met, but never above the leader's maximum.
  /// Null when the reserve is not met (no sale).
  static double? payablePrice({
    required double visiblePrice,
    required double? reservePrice,
    required double leaderMaxBid,
  }) {
    if (!reserveMet(reservePrice: reservePrice, leaderMaxBid: leaderMaxBid)) {
      return null;
    }
    final floor = reservePrice ?? 0;
    final raised = visiblePrice > floor ? visiblePrice : floor;
    return raised < leaderMaxBid ? raised : leaderMaxBid;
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
/// exactly as the server does. The visible price is always the
/// second maximum plus one increment: it never jumps to the
/// reserve and is never capped at either maximum, so neither
/// secret can be read off the price. The payable price is clamped
/// to the leader maximum only at finalize (see
/// [AuctionLogic.payablePrice]). Ties keep the earlier leader.
ProxyResolution resolveProxyBid({
  required double startingPrice,
  required double? leaderMaxBid,
  required double challengerMaxBid,
  double? customIncrement,
}) {
  if (leaderMaxBid == null) {
    return ProxyResolution(visiblePrice: startingPrice, challengerLeads: true);
  }
  if (challengerMaxBid > leaderMaxBid) {
    final price = leaderMaxBid +
        AuctionLogic.bidIncrement(leaderMaxBid, custom: customIncrement);
    return ProxyResolution(visiblePrice: price, challengerLeads: true);
  }
  final price = challengerMaxBid +
      AuctionLogic.bidIncrement(challengerMaxBid, custom: customIncrement);
  return ProxyResolution(visiblePrice: price, challengerLeads: false);
}

/// Display helpers for the approved auction screens (list + product
/// page). Pure so they are unit-tested directly.
abstract final class AuctionDisplay {
  /// "Ending soon" filter window on the auctions list.
  static const Duration endingSoonWindow = Duration(hours: 24);

  /// Time-left turns red inside the last hour (design: 25/48 minutes
  /// red, 2h14 orange).
  static const Duration urgentWindow = Duration(hours: 1);

  static bool isEndingSoon(Duration left) =>
      left > Duration.zero && left <= endingSoonWindow;

  static bool isUrgent(Duration left) =>
      left > Duration.zero && left <= urgentWindow;

  /// Fraction of the auction window already elapsed, for the
  /// progress bar on the product page. Clamped to 0..1.
  static double elapsedFraction({
    required DateTime startsAt,
    required DateTime endsAt,
    required DateTime now,
  }) {
    final total = endsAt.difference(startsAt).inSeconds;
    if (total <= 0) return 1;
    final elapsed = now.difference(startsAt).inSeconds;
    return (elapsed / total).clamp(0.0, 1.0).toDouble();
  }

  /// Shortened bidder name for the summary/history: first name plus
  /// the initial of the next name part ("أحمد م."). The server only
  /// exposes first names today, so a single name passes through.
  static String shortenedBidderName(String name) {
    final parts = name.trim().split(RegExp(r'\s+'))
      ..removeWhere((part) => part.isEmpty);
    if (parts.isEmpty) return '';
    if (parts.length == 1) return parts.first;
    return '${parts.first} ${parts[1].substring(0, 1)}.';
  }

  /// Effective proxy maximum for the design's two boxes: the visible
  /// bid, raised to the optional auto-bid maximum when one is set.
  /// Returns null when the auto maximum is below the bid (invalid).
  static double? effectiveMaxBid({
    required double bid,
    double? autoMax,
  }) {
    if (autoMax == null) return bid;
    if (autoMax < bid) return null;
    return autoMax;
  }
}

/// Tabs of the My Auctions page.
enum MyAuctionBucket { watching, bidding, won, ended, history }

/// Which My Auctions tabs an auction belongs to, from the caller's
/// own flags only (watching / my maximum / leader / winner). Pure
/// so the tab logic is unit-tested without a backend: the same
/// classification runs on `get_my_auctions` section rows and on
/// the active-list fallback where that RPC is not deployed yet.
///
/// - watching: live and watched (and not bid on — bidding wins).
/// - bidding: live and the caller has a maximum bid on it.
/// - won: the caller won it.
/// - ended: over, and the caller did not win (lost / no sale /
///   unpaid / cancelled), but had watched or bid.
/// - history: every finished auction the caller took part in,
///   won included.
abstract final class MyAuctionsLogic {
  static Set<MyAuctionBucket> bucketsFor({
    required String status,
    required bool isWatching,
    required bool hasMyBid,
    required bool isWinner,
    bool settling = false,
  }) {
    final active = status == 'active' && !settling;
    final ended = const {
      'ended_won',
      'ended_no_sale',
      'ended_unpaid',
      'cancelled',
      'rejected',
    }.contains(status);
    final tookPart = isWatching || hasMyBid || isWinner;
    return {
      if (active && isWatching && !hasMyBid) MyAuctionBucket.watching,
      if (active && hasMyBid) MyAuctionBucket.bidding,
      if (isWinner && status == 'ended_won') MyAuctionBucket.won,
      if (ended && tookPart && !isWinner) MyAuctionBucket.ended,
      if (ended && tookPart) MyAuctionBucket.history,
    };
  }
}
