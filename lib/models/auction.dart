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

  bool get isActive => status == 'active';
  bool get endedWon => status == 'ended_won';
  bool get endedNoSale => status == 'ended_no_sale';
  bool get cancelled => status == 'cancelled';
  bool get pendingReview => status == 'pending_review';
  bool get rejected => status == 'rejected';

  /// Price to headline: current bid, or the starting price before
  /// any bid.
  double get displayPrice => currentPrice ?? startingPrice;

  Duration timeLeft(DateTime now) => endsAt.difference(now);

  factory ProductAuction.fromMap(Map<String, dynamic> map) {
    double? numOrNull(Object? value) =>
        value is num ? value.toDouble() : null;
    return ProductAuction(
      id: map['id'] as String,
      productId: map['product_id'] as String,
      sellerId: map['seller_id'] as String,
      startingPrice: (map['starting_price'] as num).toDouble(),
      buyNowPrice: numOrNull(map['buy_now_price']),
      buyNowAvailable: map['buy_now_available'] == true,
      hasReserve: map['has_reserve'] == true,
      reserveMet: map['reserve_met'] == true,
      currentPrice: numOrNull(map['current_price']),
      bidCount: (map['bid_count'] as num?)?.toInt() ?? 0,
      incrementAmount: (map['increment_amount'] as num?)?.toDouble() ?? 0,
      minNextBid: (map['min_next_bid'] as num?)?.toDouble() ?? 0,
      status: map['status'] as String? ?? 'active',
      startsAt: DateTime.parse(map['starts_at'] as String),
      endsAt: DateTime.parse(map['ends_at'] as String),
      extensionCount: (map['extension_count'] as num?)?.toInt() ?? 0,
      winnerId: map['winner_id'] as String?,
      winningPrice: numOrNull(map['winning_price']),
      orderId: map['order_id'] as String?,
      isSeller: map['is_seller'] == true,
      isLeader: map['is_leader'] == true,
      isWatching: map['is_watching'] == true,
      myMaxBid: numOrNull(map['my_max_bid']),
      outbidImmediately: map['outbid_immediately'] == true,
    );
  }
}

/// One visible row of bid history (amounts only, never maxima).
class AuctionBid {
  const AuctionBid({
    required this.amount,
    required this.isAuto,
    required this.isMine,
    required this.bidderFirstName,
    required this.createdAt,
  });

  final double amount;
  final bool isAuto;
  final bool isMine;
  final String bidderFirstName;
  final DateTime createdAt;

  factory AuctionBid.fromMap(Map<String, dynamic> map) => AuctionBid(
        amount: (map['amount'] as num).toDouble(),
        isAuto: map['is_auto'] == true,
        isMine: map['is_mine'] == true,
        bidderFirstName: map['bidder_first_name'] as String? ?? '',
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
  });

  final ProductAuction auction;
  final String title;
  final String? condition;
  final String audience;
  final String? categoryId;
  final String? imagePath;

  /// Signed thumbnail URL, resolved by the service after the RPC.
  final String? imageUrl;

  AuctionListing withImageUrl(String? url) => AuctionListing(
        auction: auction,
        title: title,
        condition: condition,
        audience: audience,
        categoryId: categoryId,
        imagePath: imagePath,
        imageUrl: url,
      );

  factory AuctionListing.fromMap(Map<String, dynamic> map) => AuctionListing(
        auction: ProductAuction.fromMap(map),
        title: map['product_title'] as String? ?? '',
        condition: map['product_condition'] as String?,
        audience: map['product_audience'] as String? ?? 'all',
        categoryId: map['product_category_id'] as String?,
        imagePath: map['product_image_path'] as String?,
      );
}
