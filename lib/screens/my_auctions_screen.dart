import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_strings.dart';
import '../models/auction.dart';
import '../services/auction_service.dart';
import '../utils/auction_logic.dart';
import '../utils/auction_time.dart';
import '../utils/friendly_error.dart';
import '../utils/price_format.dart';
import 'login_screen.dart';
import 'product_detail_screen.dart';

/// My Auctions: watching / bidding / won / ended / history.
///
/// Data comes from [AuctionService.listMyAuctions], which reads the
/// `get_my_auctions` sections (watching / bidding / won / ended /
/// history) and falls back to the live auctions list (watching +
/// bidding only) where that RPC is not deployed yet — the page says
/// so instead of showing a fake-empty history.
class MyAuctionsScreen extends StatefulWidget {
  const MyAuctionsScreen({super.key});

  @override
  State<MyAuctionsScreen> createState() => _MyAuctionsScreenState();
}

class _MyAuctionsScreenState extends State<MyAuctionsScreen> {
  final _service = AuctionService();
  List<AuctionListing> _listings = const [];
  bool _historyAvailable = true;
  bool _loading = true;
  String? _error;
  Timer? _tick;

  AppStrings get _l10n => AppStrings.of(context)!;
  String get _language => Localizations.localeOf(context).languageCode;

  @override
  void initState() {
    super.initState();
    _load();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _listings.isNotEmpty) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (Supabase.instance.client.auth.currentUser == null) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
      );
      if (!mounted) return;
      if (Supabase.instance.client.auth.currentUser == null) {
        Navigator.of(context).pop();
        return;
      }
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _service.listMyAuctions();
      if (!mounted) return;
      setState(() {
        _listings = result.listings;
        _historyAvailable = result.historyAvailable;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(error, _language);
        _loading = false;
      });
    }
  }

  List<AuctionListing> _bucket(MyAuctionBucket bucket) => _listings
      .where((listing) => MyAuctionsLogic.bucketsFor(
            status: listing.auction.status,
            isWatching: listing.auction.isWatching,
            hasMyBid:
                listing.isBidding || listing.auction.myMaxBid != null,
            isWinner: listing.auction.isWinner,
            settling: listing.auction.settling,
          ).contains(bucket))
      .toList(growable: false);

  String _statusLabel(ProductAuction auction) {
    final strings = _l10n;
    if (auction.settling) return strings.auctionStatusSettling;
    return switch (auction.status) {
      'pending_review' => strings.auctionStatusPendingReview,
      'active' => strings.auctionStatusActive,
      'ended_won' => strings.auctionStatusEndedWon,
      'ended_no_sale' => strings.auctionStatusEndedNoSale,
      'ended_unpaid' => strings.auctionStatusEndedUnpaid,
      'cancelled' => strings.auctionStatusCancelled,
      'rejected' => strings.auctionStatusRejected,
      _ => auction.status,
    };
  }

  Widget _card(AuctionListing listing) {
    final strings = _l10n;
    final theme = Theme.of(context);
    final auction = listing.auction;
    final left = auction.timeLeft(DateTime.now());
    final urgent = AuctionDisplay.isUrgent(left);
    final priceLabel = auction.endedWon
        ? strings.auctionWinnerPrice(formatPrice(auction.displayPrice))
        : auction.bidCount == 0
            ? strings.auctionStartingPriceValue(
                formatPrice(auction.displayPrice))
            : strings.auctionCurrentPriceValue(
                formatPrice(auction.displayPrice));
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                ProductDetailScreen(productId: auction.productId),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  children: [
                    SizedBox(
                      width: 96,
                      height: 96,
                      child: listing.imageUrl == null
                          ? Container(
                              color:
                                  theme.colorScheme.surfaceContainerHighest,
                              child:
                                  const Icon(Icons.gavel_outlined, size: 34),
                            )
                          : Image.network(
                              listing.imageUrl!,
                              fit: BoxFit.cover,
                              cacheWidth: 288,
                              errorBuilder: (_, __, ___) => Container(
                                color: theme
                                    .colorScheme.surfaceContainerHighest,
                                child: const Icon(Icons.image_outlined,
                                    size: 34),
                              ),
                            ),
                    ),
                    PositionedDirectional(
                      top: 6,
                      start: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFC8102E),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          strings.auctionBadge,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      listing.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      priceLabel,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: const Color(0xFFC8102E),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${_statusLabel(auction)} • '
                      '${auction.bidCount == 0 ? strings.auctionNoBidHistory : strings.auctionBidCount(auction.bidCount)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.secondary,
                      ),
                    ),
                    if (auction.isActive && !auction.settling)
                      Text(
                        strings.auctionTimeLeftValue(formatAuctionTimeLeft(
                          left,
                          strings: strings,
                          languageCode: _language,
                        )),
                        style: TextStyle(
                          color: urgent
                              ? const Color(0xFFC8102E)
                              : const Color(0xFFF59E0B),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (auction.isActive)
                      Text(
                        '${strings.auctionNextMinBidLabel}: ${formatPrice(auction.minNextBid)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    if (auction.myMaxBid != null)
                      Text(
                        strings.auctionYourMaxBid(
                            formatPrice(auction.myMaxBid!)),
                        style: theme.textTheme.bodySmall,
                      ),
                    if (auction.endedWon &&
                        auction.isWinner &&
                        auction.orderPaymentStatus == 'unpaid' &&
                        auction.paymentDueAt != null &&
                        auction.paymentDueAt!.isAfter(DateTime.now()))
                      Text(
                        strings.auctionPaymentDueAt(
                          formatAuctionTimeLeft(
                            auction.paymentDueAt!.difference(DateTime.now()),
                            strings: strings,
                            languageCode: _language,
                          ),
                        ),
                        style: const TextStyle(
                          color: Color(0xFFC8102E),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (auction.isWinner)
                          Chip(
                            avatar: const Icon(
                                Icons.emoji_events_outlined,
                                size: 16),
                            label: Text(strings.auctionYouWon),
                            visualDensity: VisualDensity.compact,
                          )
                        else if (auction.isLeader && auction.isActive)
                          Chip(
                            avatar: const Icon(
                                Icons.emoji_events_outlined,
                                size: 16),
                            label: Text(strings.auctionYouAreLeader),
                            visualDensity: VisualDensity.compact,
                          )
                        else if (auction.myMaxBid != null &&
                            auction.isActive)
                          Chip(
                            avatar: const Icon(Icons.trending_up, size: 16),
                            label: Text(strings.auctionOutbidLabel),
                            visualDensity: VisualDensity.compact,
                          ),
                        if (auction.isWatching)
                          Chip(
                            avatar:
                                const Icon(Icons.visibility, size: 16),
                            label: Text(strings.auctionWatching),
                            visualDensity: VisualDensity.compact,
                          ),
                        if (auction.hasReserve)
                          Chip(
                            label: Text(auction.reserveMet
                                ? strings.auctionReserveMetShort
                                : strings.auctionReserveNotMetShort),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabBody(MyAuctionBucket bucket) {
    final items = _bucket(bucket);
    final showHistoryNote = !_historyAvailable &&
        (bucket == MyAuctionBucket.won ||
            bucket == MyAuctionBucket.ended ||
            bucket == MyAuctionBucket.history);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (showHistoryNote) ...[
            Row(
              children: [
                const Icon(Icons.info_outline, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(_l10n.myAuctionsHistoryPendingNote)),
              ],
            ),
            const SizedBox(height: 16),
          ],
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 64),
              child: Column(
                children: [
                  const Icon(Icons.gavel_outlined, size: 44),
                  const SizedBox(height: 12),
                  Text(_l10n.myAuctionsEmpty, textAlign: TextAlign.center),
                ],
              ),
            )
          else
            for (final listing in items) _card(listing),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = _l10n;
    return DefaultTabController(
      length: MyAuctionBucket.values.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(strings.myAuctionsTitle),
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: strings.myAuctionsWatching),
              Tab(text: strings.myAuctionsBidding),
              Tab(text: strings.myAuctionsWon),
              Tab(text: strings.myAuctionsEnded),
              Tab(text: strings.myAuctionsHistory),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.cloud_off_outlined, size: 40),
                          const SizedBox(height: 12),
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _load,
                            child: Text(strings.retryAction),
                          ),
                        ],
                      ),
                    ),
                  )
                : TabBarView(
                    children: [
                      for (final bucket in MyAuctionBucket.values)
                        _tabBody(bucket),
                    ],
                  ),
      ),
    );
  }
}
