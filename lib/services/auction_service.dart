import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_locale.dart';
import '../config/feature_flags.dart';
import '../l10n/app_strings.dart';
import '../models/auction.dart';
import 'marketplace_service.dart';

/// Auctions (eBay-style) over the SECURITY DEFINER RPCs in
/// supabase/migrations/20261211233000_product_auctions.sql.
/// Every entry point is hidden unless [FeatureFlags.auctionsEnabled];
/// reads also degrade to "no auction" where the migration has not
/// reached the environment yet (PROD before approval), so an old
/// server never breaks the product page.
class AuctionService {
  AuctionService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<void> _requireLogin() async {
    if (_client.auth.currentUser == null) {
      final strings =
          await AppStrings.delegate.load(AppLocale.notifier.value);
      throw Exception(strings.loginRequired);
    }
  }

  bool _isMissingBackend(Object error) {
    final raw = error.toString().toLowerCase();
    return raw.contains('pgrst202') || // RPC not in schema cache
        raw.contains('42p01') || // undefined table
        raw.contains('42883') || // undefined function
        raw.contains('could not find the function');
  }

  ProductAuction? _parse(Object? result) {
    if (result is Map) {
      return ProductAuction.fromMap(Map<String, dynamic>.from(result));
    }
    return null;
  }

  /// Latest auction for a product, or null when there is none, the
  /// flag is off, or the backend has no auctions yet. Any other
  /// failure throws, so callers can fail closed (hide buy/offer)
  /// instead of mistaking an error for "no auction". Reads never
  /// settle a due auction; that is cron/service-role only.
  Future<ProductAuction?> getProductAuction(String productId) async {
    if (!FeatureFlags.auctionsEnabled) return null;
    try {
      final result = await _client.rpc(
        'get_product_auction',
        params: {'p_product_id': productId},
      );
      return _parse(result);
    } catch (error) {
      if (_isMissingBackend(error)) return null;
      debugPrint('get_product_auction failed: $error');
      rethrow;
    }
  }

  Future<List<AuctionBid>> getBids(String auctionId) async {
    if (!FeatureFlags.auctionsEnabled) return const [];
    try {
      final result = await _client.rpc(
        'get_auction_bids',
        params: {'p_auction_id': auctionId, 'p_limit': 50},
      );
      if (result is List) {
        return result
            .whereType<Map>()
            .map((row) =>
                AuctionBid.fromMap(Map<String, dynamic>.from(row)))
            .toList(growable: false);
      }
      return const [];
    } catch (error) {
      if (_isMissingBackend(error)) return const [];
      debugPrint('get_auction_bids failed: $error');
      return const [];
    }
  }

  Future<ProductAuction> createAuction({
    required String productId,
    required double startingPrice,
    double? reservePrice,
    double? buyNowPrice,
    required int durationDays,
    double? bidIncrement,
  }) async {
    await _requireLogin();
    final result = await _client.rpc('create_product_auction', params: {
      'p_product_id': productId,
      'p_starting_price': startingPrice,
      'p_reserve_price': reservePrice,
      'p_buy_now_price': buyNowPrice,
      'p_duration_days': durationDays,
      'p_bid_increment': bidIncrement,
    });
    final auction = _parse(result);
    if (auction == null) throw Exception('auction_create_failed');
    return auction;
  }

  /// Places a proxy bid: [maxAmount] is the most the buyer will
  /// pay; the server bids only the minimum needed to stay ahead.
  Future<ProductAuction> placeBid({
    required String auctionId,
    required double maxAmount,
  }) async {
    await _requireLogin();
    final result = await _client.rpc('place_auction_bid', params: {
      'p_auction_id': auctionId,
      'p_max_amount': maxAmount,
    });
    final auction = _parse(result);
    if (auction == null) throw Exception('auction_bid_failed');
    return auction;
  }

  Future<ProductAuction> buyNow(String auctionId) async {
    await _requireLogin();
    final result = await _client.rpc(
      'buy_now_auction',
      params: {'p_auction_id': auctionId},
    );
    final auction = _parse(result);
    if (auction == null) throw Exception('auction_buy_now_failed');
    return auction;
  }

  Future<ProductAuction> cancelAuction(String auctionId) async {
    await _requireLogin();
    final result = await _client.rpc(
      'cancel_product_auction',
      params: {'p_auction_id': auctionId},
    );
    final auction = _parse(result);
    if (auction == null) throw Exception('auction_cancel_failed');
    return auction;
  }

  Future<bool> setWatch({
    required String auctionId,
    required bool watch,
  }) async {
    await _requireLogin();
    final result = await _client.rpc('set_auction_watch', params: {
      'p_auction_id': auctionId,
      'p_watch': watch,
    });
    return result == true;
  }

  /// Active auctions for the auctions list screen, soonest-ending
  /// first. [categoryIds] is the selected root category plus its
  /// descendants (computed by the screen); [endingSoon] keeps only
  /// auctions ending within 24 hours. Degrades to an empty list
  /// where the list RPC has not reached the environment yet.
  Future<List<AuctionListing>> listActiveAuctions({
    String? search,
    List<String>? categoryIds,
    bool endingSoon = false,
    int limit = 50,
  }) async {
    if (!FeatureFlags.auctionsEnabled) return const [];
    try {
      final result = await _client.rpc('list_active_auctions', params: {
        'p_search': (search == null || search.trim().isEmpty)
            ? null
            : search.trim(),
        'p_category_ids':
            (categoryIds == null || categoryIds.isEmpty) ? null : categoryIds,
        'p_ending_soon': endingSoon,
        'p_limit': limit.clamp(1, 100),
      });
      if (result is! List) return const [];
      final listings = result
          .whereType<Map>()
          .map((row) =>
              AuctionListing.fromMap(Map<String, dynamic>.from(row)))
          .toList(growable: false);
      // Card thumbnails: sign the primary image paths in one batch,
      // same thumbnail convention as the normal product cards.
      final thumbPaths = <String>[
        for (final listing in listings)
          if (listing.imagePath != null)
            MarketplaceService.thumbnailPathFor(listing.imagePath!),
      ];
      if (thumbPaths.isEmpty) return listings;
      final urls = await MarketplaceService(client: _client)
          .signedImageUrls(thumbPaths);
      return [
        for (final listing in listings)
          listing.withImageUrl(listing.imagePath == null
              ? null
              : urls[MarketplaceService.thumbnailPathFor(
                  listing.imagePath!)]),
      ];
    } catch (error) {
      if (_isMissingBackend(error)) return const [];
      debugPrint('list_active_auctions failed: $error');
      rethrow;
    }
  }

  /// Live auctions keyed by product id, for the auction badge +
  /// current price on home/search cards. Background decoration:
  /// any failure returns an empty map so the feed never breaks,
  /// and cards simply show no badge until this lands. Uses the
  /// existing list RPC (soonest-ending first, max 100): a batch
  /// `list_auctions_for_products` RPC would remove that ceiling.
  Future<Map<String, ProductAuction>> activeAuctionsByProductId() async {
    if (!FeatureFlags.auctionsEnabled) return const {};
    try {
      final listings = await listActiveAuctions(limit: 100);
      return {
        for (final listing in listings)
          if (listing.auction.isActive)
            listing.auction.productId: listing.auction,
      };
    } catch (error) {
      debugPrint('activeAuctionsByProductId failed: $error');
      return const {};
    }
  }

  /// The caller's own auctions for the My Auctions page
  /// (watching / bidding / won / ended / history).
  ///
  /// Preferred backend contract (pending): `list_my_auctions`
  /// (p_limit) returning the same rows as `list_active_auctions`
  /// — the public auction projection plus product_title /
  /// product_condition / product_audience / product_category_id /
  /// product_image_path — for every auction the caller watches,
  /// bid on, or won, live and finished, newest first.
  ///
  /// Until that RPC exists this degrades to the live list filtered
  /// to the caller's watching/bidding rows, and reports
  /// `historyAvailable: false` so the page can say ended/won
  /// history is not there yet instead of pretending it is empty.
  Future<({List<AuctionListing> listings, bool historyAvailable})>
      listMyAuctions() async {
    if (!FeatureFlags.auctionsEnabled) {
      return (listings: const <AuctionListing>[], historyAvailable: false);
    }
    await _requireLogin();
    try {
      final result = await _client.rpc('list_my_auctions', params: {
        'p_limit': 100,
      });
      if (result is List) {
        final listings = result
            .whereType<Map>()
            .map((row) =>
                AuctionListing.fromMap(Map<String, dynamic>.from(row)))
            .toList(growable: false);
        return (
          listings: await _withThumbnails(listings),
          historyAvailable: true,
        );
      }
    } catch (error) {
      if (!_isMissingBackend(error)) {
        debugPrint('list_my_auctions failed: $error');
        rethrow;
      }
      // Backend RPC pending: fall through to the live-list fallback.
    }
    final active = await listActiveAuctions(limit: 100);
    return (
      listings: active
          .where((listing) =>
              listing.auction.isWatching ||
              listing.auction.myMaxBid != null ||
              listing.auction.isLeader)
          .toList(growable: false),
      historyAvailable: false,
    );
  }

  /// Sign card thumbnails for [listings] in one batch, same
  /// convention as the auctions list.
  Future<List<AuctionListing>> _withThumbnails(
      List<AuctionListing> listings) async {
    final thumbPaths = <String>[
      for (final listing in listings)
        if (listing.imagePath != null)
          MarketplaceService.thumbnailPathFor(listing.imagePath!),
    ];
    if (thumbPaths.isEmpty) return listings;
    final urls =
        await MarketplaceService(client: _client).signedImageUrls(thumbPaths);
    return [
      for (final listing in listings)
        listing.withImageUrl(listing.imagePath == null
            ? null
            : urls[
                MarketplaceService.thumbnailPathFor(listing.imagePath!)]),
    ];
  }
}
