import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_strings.dart';
import '../models/auction.dart';
import '../screens/login_screen.dart';
import '../services/auction_service.dart';
import '../utils/auction_logic.dart';
import '../utils/friendly_error.dart';
import '../utils/price_format.dart';

/// Live auction panel on the product page: current price, countdown,
/// reserve state, proxy bidding, buy-now (before the first bid),
/// watch, and visible bid history. Refreshes itself while active;
/// viewing past the end settles the auction server-side.
class AuctionPanel extends StatefulWidget {
  const AuctionPanel({
    super.key,
    required this.productId,
    required this.isOwner,
    this.onAuctionChanged,
  });

  final String productId;
  final bool isOwner;

  /// Lets the product page hide/show the normal buy/offer bar.
  final ValueChanged<ProductAuction?>? onAuctionChanged;

  @override
  State<AuctionPanel> createState() => _AuctionPanelState();
}

class _AuctionPanelState extends State<AuctionPanel> {
  final _service = AuctionService();
  final _maxBid = TextEditingController();
  ProductAuction? _auction;
  List<AuctionBid> _bids = const [];
  bool _loaded = false;
  bool _busy = false;
  Timer? _timer;

  AppStrings get _l10n => AppStrings.of(context)!;
  String get _language => Localizations.localeOf(context).languageCode;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && (_auction?.isActive ?? false)) _load();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _maxBid.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final auction = await _service.getProductAuction(widget.productId);
    final bids =
        auction == null ? const <AuctionBid>[] : await _service.getBids(auction.id);
    if (!mounted) return;
    setState(() {
      _auction = auction;
      _bids = bids;
      _loaded = true;
    });
    widget.onAuctionChanged?.call(auction);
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
    final amount = double.tryParse(_maxBid.text.trim());
    if (amount == null || amount < auction.minNextBid) {
      _showMessage(_l10n.auctionMinNextBid(formatPrice(auction.minNextBid)));
      return;
    }
    if (!await _ensureLogin() || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated =
          await _service.placeBid(auctionId: auction.id, maxAmount: amount);
      if (!mounted) return;
      _maxBid.clear();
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

  String _timeLeftText(ProductAuction auction) {
    final left = auction.timeLeft(DateTime.now());
    if (left <= Duration.zero) return _l10n.auctionEndedLabel;
    final days = left.inDays;
    final hours = left.inHours % 24;
    final minutes = left.inMinutes % 60;
    final seconds = left.inSeconds % 60;
    final parts = <String>[
      if (days > 0) _l10n.auctionDurationDays(days),
      if (hours > 0 || days > 0) '$hours ${_language == 'ar' ? 'ساعة' : _language == 'fr' ? 'h' : 'h'}',
      '$minutes ${_language == 'ar' ? 'دقيقة' : 'min'}',
      if (days == 0 && hours == 0) '$seconds ${_language == 'ar' ? 'ثانية' : 's'}',
    ];
    return parts.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final auction = _auction;
    if (auction == null) {
      // No auction yet: the owner gets the convert entry point.
      if (!widget.isOwner) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: OutlinedButton.icon(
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
      );
    }

    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(top: 20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.gavel_outlined),
                const SizedBox(width: 8),
                Text(_l10n.auctionTitle, style: theme.textTheme.titleMedium),
                const Spacer(),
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
            const SizedBox(height: 10),
            Text(
              auction.bidCount == 0
                  ? _l10n.auctionStartingPrice
                  : _l10n.auctionCurrentBid,
              style: theme.textTheme.bodySmall,
            ),
            Text(
              formatPrice(auction.displayPrice),
              style: theme.textTheme.headlineSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(auction.bidCount == 0
                      ? _l10n.auctionNoBidsYet
                      : _l10n.auctionBidCount(auction.bidCount)),
                ),
                if (auction.hasReserve)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(auction.reserveMet
                        ? _l10n.auctionReserveMet
                        : _l10n.auctionReserveNotMet),
                  ),
                if (auction.isLeader && auction.isActive)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.emoji_events_outlined, size: 16),
                    label: Text(_l10n.auctionYouAreLeader),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (auction.isActive) ...[
              Row(
                children: [
                  const Icon(Icons.timer_outlined, size: 18),
                  const SizedBox(width: 6),
                  Text('${_l10n.auctionTimeLeft}: ${_timeLeftText(auction)}'),
                ],
              ),
              Text(_l10n.auctionAntiSnipingNote,
                  style: theme.textTheme.bodySmall),
            ] else if (auction.endedWon) ...[
              Text(
                _l10n.auctionWinnerPrice(
                    formatPrice(auction.winningPrice ?? auction.displayPrice)),
                style: theme.textTheme.titleMedium,
              ),
              Text(_l10n.auctionPayWithin24,
                  style: theme.textTheme.bodySmall),
            ] else if (auction.endedNoSale)
              Text(_l10n.auctionEndedNoSale,
                  style: theme.textTheme.titleMedium)
            else if (auction.cancelled)
              Text(_l10n.auctionCancelledLabel,
                  style: theme.textTheme.titleMedium),
            if (auction.myMaxBid != null && auction.isActive) ...[
              const SizedBox(height: 4),
              Text(_l10n.auctionYourMaxBid(formatPrice(auction.myMaxBid!)),
                  style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 6),
            Text(_l10n.finalPriceNote, style: theme.textTheme.bodySmall),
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
              const SizedBox(height: 12),
              Text(_l10n.auctionProxyExplain,
                  style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _maxBid,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: _l10n.auctionMaxBidLabel,
                        helperText: _l10n
                            .auctionMinNextBid(formatPrice(auction.minNextBid)),
                        suffixText: 'ج.م',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _placeBid(auction),
                    icon: const Icon(Icons.gavel_outlined),
                    label: Text(_l10n.auctionPlaceBid),
                  ),
                ],
              ),
              if (auction.buyNowAvailable) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _buyNow(auction),
                    icon: const Icon(Icons.shopping_bag_outlined),
                    label: Text(_l10n
                        .auctionBuyNowAction(formatPrice(auction.buyNowPrice!))),
                  ),
                ),
                Text(_l10n.auctionBuyNowHint,
                    style: theme.textTheme.bodySmall),
              ],
            ],
            if (_bids.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(_l10n.auctionBidHistory,
                  style: theme.textTheme.titleSmall),
              for (final bid in _bids.take(10))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    bid.isAuto
                        ? Icons.smart_toy_outlined
                        : Icons.person_outline,
                    size: 20,
                  ),
                  title: Text(formatPrice(bid.amount)),
                  subtitle: Text([
                    bid.isMine ? _l10n.auctionYou : bid.bidderFirstName,
                    if (bid.isAuto) _l10n.auctionAutoBid,
                  ].join(' • ')),
                ),
            ],
          ],
        ),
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
