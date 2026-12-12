import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_strings.dart';
import '../models/auction.dart';
import '../screens/login_screen.dart';
import '../screens/orders_offers_screen.dart';
import '../services/auction_service.dart';
import '../utils/auction_logic.dart';
import '../utils/auction_time.dart';
import '../utils/friendly_error.dart';
import '../utils/price_format.dart';
import '../utils/relative_time.dart';

const _auctionRed = Color(0xFFC8102E);
const _auctionOrange = Color(0xFFF59E0B);
const _auctionBlue = Color(0xFF1565C0);

/// Live auction section on the product page (approved design
/// 2026-12-12): live badge, current price + bid count + last bidder
/// summary, progress bar, time left, reserve state, bid box with an
/// optional auto-bid maximum, buy-now (before the first bid), watch,
/// and bid history with shortened names. Auctions are for products
/// and collectibles worth owning; admin decides acceptance.
/// Refreshes itself while active; settlement is server-side only.
class AuctionPanel extends StatefulWidget {
  const AuctionPanel({
    super.key,
    required this.productId,
    required this.isOwner,
    this.onAuctionChanged,
    this.onBlockedChanged,
  });

  final String productId;
  final bool isOwner;

  /// Lets the product page hide/show the normal buy/offer bar and
  /// draw the live badge / time-left pill over the product image.
  final ValueChanged<ProductAuction?>? onAuctionChanged;

  /// Fail-closed signal: true while loading, on load error, and
  /// whenever the auction blocks normal sale (pending/active/won).
  final ValueChanged<bool>? onBlockedChanged;

  @override
  State<AuctionPanel> createState() => _AuctionPanelState();
}

class _AuctionPanelState extends State<AuctionPanel> {
  final _service = AuctionService();
  final _bid = TextEditingController();
  final _autoMax = TextEditingController();
  ProductAuction? _auction;
  List<AuctionBid> _bids = const [];
  bool _loaded = false;
  bool _loadError = false;
  bool _busy = false;
  Timer? _timer;
  Timer? _tick;

  AppStrings get _l10n => AppStrings.of(context)!;
  String get _language => Localizations.localeOf(context).languageCode;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && (_auction?.isActive ?? false)) _load();
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && (_auction?.isActive ?? false)) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tick?.cancel();
    _bid.dispose();
    _autoMax.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ProductAuction? auction;
    try {
      auction = await _service.getProductAuction(widget.productId);
    } catch (_) {
      // Fail closed: the product page keeps buy/offer hidden until
      // the auction state is known.
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _loadError = true;
      });
      widget.onBlockedChanged?.call(true);
      return;
    }
    // Pending/rejected auctions expose no bid history to non-owners
    // (and have no bids for the owner either): do not even fetch.
    final hideBids = auction == null ||
        auction.locked ||
        auction.pendingReview ||
        auction.rejected;
    final bids = hideBids
        ? const <AuctionBid>[]
        : await _service.getBids(auction.id);
    if (!mounted) return;
    setState(() {
      _auction = auction;
      _bids = bids;
      _loaded = true;
      _loadError = false;
      // Prefill the bid box with the minimum next bid (design), but
      // never overwrite what the buyer is typing.
      if (auction != null && auction.isActive && _bid.text.trim().isEmpty) {
        _bid.text = auction.minNextBid.toStringAsFixed(0);
      }
    });
    widget.onAuctionChanged?.call(auction);
    widget.onBlockedChanged?.call(auction?.blocksNormalSale ?? false);
  }

  Future<bool> _ensureLogin() async {
    if (Supabase.instance.client.auth.currentUser != null) return true;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
    return Supabase.instance.client.auth.currentUser != null;
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _placeBid(ProductAuction auction) async {
    final bid = double.tryParse(_bid.text.trim());
    if (bid == null || bid < auction.minNextBid) {
      _showMessage(_l10n.auctionMinNextBid(formatPrice(auction.minNextBid)));
      return;
    }
    final autoText = _autoMax.text.trim();
    final autoMax = autoText.isEmpty ? null : double.tryParse(autoText);
    if (autoText.isNotEmpty && autoMax == null) {
      _showMessage(_l10n.auctionAutoBidTooLow);
      return;
    }
    // The server bids by proxy up to the maximum: the visible bid,
    // or the optional auto-bid maximum when the buyer set one.
    final maxAmount = AuctionDisplay.effectiveMaxBid(bid: bid, autoMax: autoMax);
    if (maxAmount == null) {
      _showMessage(_l10n.auctionAutoBidTooLow);
      return;
    }
    if (!await _ensureLogin() || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated =
          await _service.placeBid(auctionId: auction.id, maxAmount: maxAmount);
      if (!mounted) return;
      _bid.clear();
      _autoMax.clear();
      _showMessage(updated.outbidImmediately
          ? _l10n.auctionOutbidNow
          : _l10n.auctionBidPlaced);
      await _load();
    } catch (error) {
      _showMessage(friendlyError(error, _language));
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _buyNow(ProductAuction auction) async {
    if (!await _ensureLogin() || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.buyNow(auction.id);
      _showMessage(_l10n.auctionWinnerPrice(
          formatPrice(auction.buyNowPrice ?? auction.displayPrice)));
      await _load();
    } catch (error) {
      _showMessage(friendlyError(error, _language));
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleWatch(ProductAuction auction) async {
    if (!await _ensureLogin() || !mounted) return;
    try {
      await _service.setWatch(
          auctionId: auction.id, watch: !auction.isWatching);
      await _load();
    } catch (error) {
      _showMessage(friendlyError(error, _language));
    }
  }

  Future<void> _cancel(ProductAuction auction) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_l10n.auctionCancel),
        content: Text(_l10n.auctionCancelConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(MaterialLocalizations.of(dialogContext)
                .cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_l10n.auctionCancel),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.cancelAuction(auction.id);
      await _load();
    } catch (error) {
      _showMessage(friendlyError(error, _language));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _timeLeftText(ProductAuction auction) => formatAuctionTimeLeft(
        auction.timeLeft(DateTime.now()),
        strings: _l10n,
        languageCode: _language,
      );

  Widget _detailItem(String label, String value) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 140,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.secondary)),
          Text(value,
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    if (_loadError) {
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _language == 'ar'
                    ? 'تعذر تحميل حالة المزاد، فالشراء العادي متوقف مؤقتًا.'
                    : 'Could not load the auction state, so normal buying is paused.',
              ),
            ),
            TextButton(onPressed: _load, child: Text(_l10n.retryAction)),
          ],
        ),
      );
    }
    final auction = _auction;
    // Pending/rejected: non-owners see nothing at all; the owner
    // sees the review status only (plus withdraw while pending).
    if (auction != null &&
        (auction.locked || auction.pendingReview || auction.rejected)) {
      if (!widget.isOwner) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(auction.rejected
                  ? Icons.block
                  : Icons.hourglass_top),
              title: Text(auction.rejected
                  ? _l10n.auctionRejectedTitle
                  : _l10n.auctionPendingReviewTitle),
              subtitle: Text(auction.rejected
                  ? (auction.reviewNote != null
                      ? _l10n.auctionRejectionReason(auction.reviewNote!)
                      : _l10n.auctionRejectionReasonInNotifications)
                  : _l10n.auctionPendingReviewBody),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 56),
              child: Text(
                '${_l10n.auctionStartingPriceValue(formatPrice(auction.startingPrice))}'
                '${auction.buyNowPrice != null ? ' • ${_l10n.auctionBuyNowLabel}: ${formatPrice(auction.buyNowPrice!)}' : ''}'
                ' • ${_l10n.auctionReserveLabel}: ${auction.hasReserve ? _l10n.auctionReserveNotMetShort : _l10n.auctionNoReserve}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (auction.pendingReview)
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _cancel(auction),
                icon: const Icon(Icons.cancel_outlined),
                label: Text(_l10n.auctionWithdrawReview),
              ),
          ],
        ),
      );
    }
    if (auction == null) {
      // No auction yet: the owner gets the convert entry point.
      if (!widget.isOwner) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final created = await showAuctionCreateDialog(
                        context,
                        productId: widget.productId,
                      );
                      if (created == true) await _load();
                    },
              icon: const Icon(Icons.gavel_outlined),
              label: Text(_l10n.auctionConvert),
            ),
            const SizedBox(height: 6),
            Text(_l10n.auctionsCollectiblesNote,
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
    }

    final theme = Theme.of(context);
    final left = auction.timeLeft(DateTime.now());
    final lastBid = _bids.isEmpty ? null : _bids.first;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (auction.isActive)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: _auctionRed,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _l10n.auctionLiveBadge,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                )
              else
                Text(_l10n.auctionTitle, style: theme.textTheme.titleMedium),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _l10n.auctionsCollectiblesNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.secondary,
                  ),
                ),
              ),
              if (!widget.isOwner && auction.isActive)
                TextButton.icon(
                  onPressed: _busy ? null : () => _toggleWatch(auction),
                  icon: Icon(auction.isWatching
                      ? Icons.visibility
                      : Icons.visibility_outlined),
                  label: Text(auction.isWatching
                      ? _l10n.auctionWatching
                      : _l10n.auctionWatch),
                ),
            ],
          ),
          const SizedBox(height: 12),
          // Summary box: current price / bid count / last bidder.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        auction.bidCount == 0
                            ? _l10n.auctionStartingPrice
                            : _l10n.auctionCurrentBid,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.secondary,
                        ),
                      ),
                      Text(
                        formatPrice(auction.displayPrice),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: _auctionRed,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      auction.bidCount == 0
                          ? _l10n.auctionNoBidsYet
                          : _l10n.auctionBidCount(auction.bidCount),
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    if (lastBid != null)
                      Text(
                        _l10n.auctionLastBid(lastBid.isMine
                            ? _l10n.auctionYou
                            : (_language == 'ar' ? 'مزايد' : 'a bidder')),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.secondary,
                        ),
                      ),
                    if (auction.isLeader && auction.isActive)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.emoji_events_outlined, size: 16),
                          const SizedBox(width: 4),
                          Text(_l10n.auctionYouAreLeader,
                              style: theme.textTheme.bodySmall),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
          // Full auction facts in one place: start / current / next
          // minimum / bid count / time left / buy-now / reserve
          // state (met or not — the reserve value is never shown).
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 10,
            children: [
              _detailItem(_l10n.auctionStartingPrice,
                  formatPrice(auction.startingPrice)),
              _detailItem(
                  _l10n.auctionCurrentBid,
                  auction.bidCount == 0
                      ? _l10n.auctionNoBidHistory
                      : formatPrice(auction.displayPrice)),
              if (auction.isActive)
                _detailItem(_l10n.auctionNextMinBidLabel,
                    formatPrice(auction.minNextBid)),
              _detailItem(_l10n.auctionBidCountLabel,
                  '${auction.bidCount}'),
              if (auction.isActive)
                _detailItem(
                    _l10n.auctionTimeLeft, _timeLeftText(auction)),
              if (auction.buyNowPrice != null)
                _detailItem(
                    _l10n.auctionBuyNowLabel,
                    auction.buyNowAvailable
                        ? formatPrice(auction.buyNowPrice!)
                        : _l10n.auctionBuyNowUnavailable),
              _detailItem(
                  _l10n.auctionReserveLabel,
                  !auction.hasReserve
                      ? _l10n.auctionNoReserve
                      : auction.reserveMet
                          ? _l10n.auctionReserveMetShort
                          : _l10n.auctionReserveNotMetShort),
              if (widget.isOwner && auction.watchCount != null)
                _detailItem(_l10n.auctionSellerFollowUpTitle,
                    _l10n.auctionWatchersCount(auction.watchCount!)),
            ],
          ),
          if (auction.isActive) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: AuctionDisplay.elapsedFraction(
                  startsAt: auction.startsAt,
                  endsAt: auction.endsAt,
                  now: DateTime.now(),
                ),
                minHeight: 8,
                color: _auctionOrange,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_l10n.auctionTimeLeft}: ${_timeLeftText(auction)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AuctionDisplay.isUrgent(left) ? _auctionRed : null,
                    ),
                  ),
                ),
                if (auction.hasReserve)
                  Text(
                    auction.reserveMet
                        ? _l10n.auctionReserveMetShort
                        : _l10n.auctionReserveNotMetShort,
                    style: const TextStyle(
                      color: _auctionOrange,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            Text(_l10n.auctionAntiSnipingNote,
                style: theme.textTheme.bodySmall),
          ] else if (auction.settling) ...[
            const SizedBox(height: 10),
            Text(
              _language == 'ar'
                  ? 'المزاد انتهى وجاري اعتماد النتيجة…'
                  : 'The auction has ended; the result is being settled…',
              style: theme.textTheme.titleMedium,
            ),
          ] else if (auction.endedWon) ...[
            const SizedBox(height: 10),
            Text(
              _l10n.auctionWinnerPrice(
                  formatPrice(auction.winningPrice ?? auction.displayPrice)),
              style: theme.textTheme.titleMedium,
            ),
            // Pay copy/CTA only for the winner.
            if (auction.isWinner) ...[
              Text(_l10n.auctionPayWithin24,
                  style: theme.textTheme.bodySmall),
              if (auction.orderId != null) ...[
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => OrdersOffersScreen(
                        initialTab: 1,
                        targetTransactionId: auction.orderId,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.payment_outlined),
                  label: Text(_l10n.payNowLabel),
                ),
              ],
            ],
          ] else if (auction.endedUnpaid) ...[
            const SizedBox(height: 10),
            Text(
              _language == 'ar'
                  ? 'انتهى المزاد من غير دفع في المهلة، فاتلغى الطلب.'
                  : 'The auction ended unpaid, so the order was cancelled.',
              style: theme.textTheme.titleMedium,
            ),
          ] else if (auction.endedNoSale) ...[
            const SizedBox(height: 10),
            Text(_l10n.auctionEndedNoSale,
                style: theme.textTheme.titleMedium),
          ] else if (auction.cancelled) ...[
            const SizedBox(height: 10),
            Text(_l10n.auctionCancelledLabel,
                style: theme.textTheme.titleMedium),
          ],
          if (auction.myMaxBid != null && auction.isActive) ...[
            const SizedBox(height: 4),
            Text(_l10n.auctionYourMaxBid(formatPrice(auction.myMaxBid!)),
                style: theme.textTheme.bodySmall),
          ],
          if (auction.isActive && widget.isOwner) ...[
            const SizedBox(height: 10),
            Text(_l10n.auctionOwnListingNote,
                style: theme.textTheme.bodySmall),
            if (auction.bidCount == 0)
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _cancel(auction),
                icon: const Icon(Icons.cancel_outlined),
                label: Text(_l10n.auctionCancel),
              ),
          ],
          if (auction.isActive && !widget.isOwner) ...[
            const SizedBox(height: 14),
            Text(_l10n.auctionYourBidLabel,
                style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _bid,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    textAlign: TextAlign.center,
                    decoration: InputDecoration(
                      helperText: _l10n
                          .auctionMinNextBid(formatPrice(auction.minNextBid)),
                      suffixText: 'ج.م',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 52,
                  child: FilledButton(
                    onPressed: _busy ? null : () => _placeBid(auction),
                    style: FilledButton.styleFrom(
                      backgroundColor: _auctionRed,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 26),
                    ),
                    child: Text(_l10n.auctionBidNowAction),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(_l10n.auctionAutoBidMaxLabel,
                style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _autoMax,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(
                      suffixText: 'ج.م',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _l10n.auctionAutoBidHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.secondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (auction.buyNowAvailable && auction.buyNowPrice != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _buyNow(auction),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _auctionBlue,
                    side: const BorderSide(color: _auctionBlue),
                  ),
                  child: Text(
                    _l10n.auctionBuyNowAction(
                        formatPrice(auction.buyNowPrice!)),
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              Text(_l10n.auctionBuyNowHint, style: theme.textTheme.bodySmall),
            ],
          ],
          if (_bids.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(_l10n.auctionBidHistory, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            for (final bid in _bids.take(10))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 17,
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      child: const Icon(Icons.gavel_outlined,
                          size: 16, color: _auctionBlue),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        bid.isMine
                            ? _l10n.auctionYou
                            : (_language == 'ar' ? 'مزايدة' : 'Bid'),
                      ),
                    ),
                    Text(
                      formatPrice(bid.amount),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      formatRelativeTime(bid.createdAt, _l10n),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.secondary,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 12),
          Center(
            child: Text(
              _l10n.finalPriceNote,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.secondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Seller dialog to start an auction on an existing listing.
/// Returns true when an auction was created.
Future<bool?> showAuctionCreateDialog(
  BuildContext context, {
  required String productId,
  double? initialStartingPrice,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _AuctionCreateDialog(
      productId: productId,
      initialStartingPrice: initialStartingPrice,
    ),
  );
}

class _AuctionCreateDialog extends StatefulWidget {
  const _AuctionCreateDialog({
    required this.productId,
    this.initialStartingPrice,
  });

  final String productId;
  final double? initialStartingPrice;

  @override
  State<_AuctionCreateDialog> createState() => _AuctionCreateDialogState();
}

class _AuctionCreateDialogState extends State<_AuctionCreateDialog> {
  final _service = AuctionService();
  late final _starting = TextEditingController(
    text: widget.initialStartingPrice?.toStringAsFixed(0) ?? '',
  );
  final _reserve = TextEditingController();
  final _buyNow = TextEditingController();
  final _increment = TextEditingController();
  int _durationDays = 3;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _starting.dispose();
    _reserve.dispose();
    _buyNow.dispose();
    _increment.dispose();
    super.dispose();
  }

  double? _parseOptional(TextEditingController controller) {
    final text = controller.text.trim();
    if (text.isEmpty) return null;
    return double.tryParse(text);
  }

  Future<void> _submit() async {
    final strings = AppStrings.of(context)!;
    final language = Localizations.localeOf(context).languageCode;
    final starting = double.tryParse(_starting.text.trim());
    if (starting == null || starting <= 0) {
      setState(() => _error = strings.priceMustBePositive);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _service.createAuction(
        productId: widget.productId,
        startingPrice: starting,
        reservePrice: _parseOptional(_reserve),
        buyNowPrice: _parseOptional(_buyNow),
        durationDays: _durationDays,
        bidIncrement: _parseOptional(_increment),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(strings.auctionStarted)));
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() => _error = friendlyError(error, language));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    return AlertDialog(
      title: Text(strings.auctionTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(strings.auctionsCollectiblesNote),
            const SizedBox(height: 12),
            TextField(
              controller: _starting,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: strings.auctionStartingPrice,
                suffixText: 'ج.م',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reserve,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: strings.auctionReservePrice,
                helperText: strings.auctionReserveHint,
                helperMaxLines: 3,
                suffixText: 'ج.م',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _buyNow,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: strings.auctionBuyNowPrice,
                helperText: strings.auctionBuyNowHint,
                helperMaxLines: 2,
                suffixText: 'ج.م',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _durationDays,
              decoration: InputDecoration(labelText: strings.auctionDuration),
              items: [
                for (final days in AuctionLogic.durationsDays)
                  DropdownMenuItem(
                    value: days,
                    child: Text(days == 1
                        ? strings.auctionDurationOneDay
                        : strings.auctionDurationDays(days)),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (value) =>
                      setState(() => _durationDays = value ?? 3),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _increment,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: strings.auctionIncrement,
                helperText: strings.auctionIncrementHint,
                helperMaxLines: 3,
                suffixText: 'ج.م',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text(
              MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(strings.auctionStartAction),
        ),
      ],
    );
  }
}
