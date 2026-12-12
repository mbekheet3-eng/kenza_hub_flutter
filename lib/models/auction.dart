/// Public projection of a product auction, as returned by the
/// `get_product_auction` / `place_auction_bid` RPCs. The reserve
/// price and other bidders' proxy maxima are never sent to the
/// client; only [hasReserve] / [reserveMet] and the caller's own
/// [myMaxBid] are exposed.
class ProductAuction {
  const ProductAuction({
    required this.id,
    required this.productId,
    required this.sellerId,
    required this.startingPrice,
    required this.buyNowPrice,
    required this.buyNowAvailable,
    required this.hasReserve,
    required this.reserveMet,
    required this.currentPrice,
    required this.bidCount,
    required this.incrementAmount,
    required this.minNextBid,
    required this.status,
    required this.startsAt,
    required this.endsAt,
    required this.extensionCount,
    required this.winnerId,
    required this.winningPrice,
    required this.orderId,
    required this.isSeller,
    required this.isLeader,
    required this.isWatching,
    required this.myMaxBid,
    this.outbidImmediately = false,
    this.settling = false,
    this.isWinner = false,
    this.locked = false,
    this.reviewNote,
    this.watchCount,
    this.uniqueBiddersCount,
    this.endingSoon = false,
    this.serverNow,
    this.secondsRemaining,
    this.paymentDueAt,
    this.orderPaymentStatus,
  });

  final String id;
  final String productId;
  final String sellerId;
  final double startingPrice;
  final double? buyNowPrice;
  final bool buyNowAvailable;
  final bool hasReserve;
  final bool reserveMet;
  final double? currentPrice;
  final int bidCount;
  final double incrementAmount;
  final double minNextBid;

  /// active | ended_won | ended_no_sale | cancelled
  final String status;
  final DateTime startsAt;
  final DateTime endsAt;
  final int extensionCount;
  final String? winnerId;
  final double? winningPrice;
  final String? orderId;
  final bool isSeller;
  final bool isLeader;
  final bool isWatching;
  final double? myMaxBid;

  /// Set only on the response to a bid the incumbent proxy beat.
  final bool outbidImmediately;

  /// Active but past its end; cron settlement is pending. Reads
  /// never finalize, so the result is not known yet.
  final bool settling;

  /// The caller won this auction.
  final bool isWinner;

  /// Minimal pending-review marker for non-owners: the listing is
  /// locked (no buy/offer) but no auction details are exposed.
  final bool locked;

  /// Admin review note (the rejection reason). The backend sends
  /// it to the seller only; null for everyone else.
  final String? reviewNote;

  /// How many members watch this auction (`watchers_count` in the
  /// public projection; seller follow-up). Null when not provided.
  final int? watchCount;

  /// Distinct bidders so far (`unique_bidders_count`).
  final int? uniqueBiddersCount;

  /// Server flag: active and ending within one hour.
  final bool endingSoon;

  /// Server clock at projection time, for countdown drift checks.
  final DateTime? serverNow;

  /// Seconds to [endsAt] per the server clock (never negative).
  final int? secondsRemaining;

  /// Winner's payment deadline. The backend only sends it to the
  /// seller and the winner; null for everyone else.
  final DateTime? paymentDueAt;

  /// Payment state of the winner order (`unpaid` / `paid` / ...),
  /// likewise seller/winner only.
  final String? orderPaymentStatus;

  bool get isActive => status == 'active';
  bool get endedWon => status == 'ended_won';
  bool get endedNoSale => status == 'ended_no_sale';
  bool get endedUnpaid => status == 'ended_unpaid';
  bool get cancelled => status == 'cancelled';
  bool get pendingReview => status == 'pending_review';
  bool get rejected => status == 'rejected';

  /// Normal buy/offer/cart/bundle actions are blocked in these
  /// states (the server enforces the same).
  bool get blocksNormalSale =>
      pendingReview || isActive || endedWon;

  /// Price to headline: the winning price once sold, otherwise the
  /// current bid, or the starting price before any bid. Never the
  /// product's normal listing price.
  double get displayPrice =>
      (endedWon ? winningPrice : null) ?? currentPrice ?? startingPrice;

  /// True once the auction is over in any final state.
  bool get isEnded =>
      endedWon || endedNoSale || endedUnpaid || cancelled || rejected;

  Duration timeLeft(DateTime now) => endsAt.difference(now);

  factory ProductAuction.fromMap(Map<String, dynamic> map) {
    double? numOrNull(Object? value) =>
        value is num ? value.toDouble() : null;
    return ProductAuction(
      id: map['id'] as String,
      productId: map['product_id'] as String,
      sellerId: map['seller_id'] as String? ?? '',
      startingPrice: (map['starting_price'] as num?)?.toDouble() ?? 0,
      buyNowPrice: numOrNull(map['buy_now_price']),
      buyNowAvailable: map['buy_now_available'] == true,
      hasReserve: map['has_reserve'] == true,
      reserveMet: map['reserve_met'] == true,
      currentPrice: numOrNull(map['current_price']),
      bidCount: (map['bid_count'] as num?)?.toInt() ?? 0,
      incrementAmount: (map['increment_amount'] as num?)?.toDouble() ?? 0,
      minNextBid: (map['min_next_bid'] as num?)?.toDouble() ?? 0,
      status: map['status'] as String? ?? 'active',
      startsAt: DateTime.tryParse(map['starts_at'] as String? ?? '') ??
          DateTime.now(),
      endsAt: DateTime.tryParse(map['ends_at'] as String? ?? '') ??
          DateTime.now(),
      extensionCount: (map['extension_count'] as num?)?.toInt() ?? 0,
      winnerId: map['winner_id'] as String?,
      winningPrice: numOrNull(map['winning_price']),
      orderId: map['order_id'] as String?,
      isSeller: map['is_seller'] == true,
      isLeader: map['is_leader'] == true,
      isWatching: map['is_watching'] == true,
      myMaxBid: numOrNull(map['my_max_bid']),
      outbidImmediately: map['outbid_immediately'] == true,
      settling: map['settling'] == true,
      isWinner: map['is_winner'] == true,
      locked: map['locked'] == true,
      reviewNote: (map['review_note'] as String?)?.trim().isEmpty == true
          ? null
          : map['review_note'] as String?,
      watchCount: ((map['watchers_count'] ?? map['watch_count']) as num?)
          ?.toInt(),
      uniqueBiddersCount: (map['unique_bidders_count'] as num?)?.toInt(),
      endingSoon: map['ending_soon'] == true,
      serverNow: DateTime.tryParse(map['server_now'] as String? ?? ''),
      secondsRemaining: (map['seconds_remaining'] as num?)?.toInt(),
      paymentDueAt: DateTime.tryParse(map['payment_due_at'] as String? ?? ''),
      orderPaymentStatus: map['order_payment_status'] as String?,
    );
  }
}

/// One visible row of bid history: the visible price after the
/// bid and its time. Anonymised — no bidder names, no auto flag,
/// never a maximum.
class AuctionBid {
  const AuctionBid({
    required this.amount,
    required this.isMine,
    required this.createdAt,
  });

  final double amount;
  final bool isMine;
  final DateTime createdAt;

  factory AuctionBid.fromMap(Map<String, dynamic> map) => AuctionBid(
        amount: (map['amount'] as num).toDouble(),
        isMine: map['is_mine'] == true,
        createdAt: DateTime.parse(map['created_at'] as String),
      );
}

/// One row of the auctions list: the public auction projection plus
/// the product card fields from `list_active_auctions`.
class AuctionListing {
  const AuctionListing({
    required this.auction,
    required this.title,
    required this.condition,
    required this.audience,
    required this.categoryId,
    required this.imagePath,
    this.imageUrl,
    this.isBidding = false,
    this.finalizedAt,
    this.createdAt,
  });

  final ProductAuction auction;
  final String title;
  final String? condition;
  final String audience;
  final String? categoryId;
  final String? imagePath;

  /// Signed thumbnail URL, resolved by the service after the RPC.
  final String? imageUrl;

  /// The caller has bid on this auction (`is_bidding`, My Auctions
  /// rows only; false on the public list).
  final bool isBidding;

  /// When the auction reached a final state, if it has.
  final DateTime? finalizedAt;

  /// When the auction was submitted.
  final DateTime? createdAt;

  AuctionListing withImageUrl(String? url) => AuctionListing(
        auction: auction,
        title: title,
        condition: condition,
        audience: audience,
        categoryId: categoryId,
        imagePath: imagePath,
        imageUrl: url,
        isBidding: isBidding,
        finalizedAt: finalizedAt,
        createdAt: createdAt,
      );

  factory AuctionListing.fromMap(Map<String, dynamic> map) => AuctionListing(
        auction: ProductAuction.fromMap(map),
        title: map['product_title'] as String? ?? '',
        condition: map['product_condition'] as String?,
        audience: map['product_audience'] as String? ?? 'all',
        categoryId: map['product_category_id'] as String?,
        imagePath: map['product_image_path'] as String?,
        isBidding: map['is_bidding'] == true,
        finalizedAt: DateTime.tryParse(map['finalized_at'] as String? ?? ''),
        createdAt: DateTime.tryParse(map['created_at'] as String? ?? ''),
      );
}
