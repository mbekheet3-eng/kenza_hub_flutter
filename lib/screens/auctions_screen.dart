import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/auction.dart';
import '../models/category.dart';
import '../services/auction_service.dart';
import '../services/marketplace_service.dart';
import '../utils/auction_logic.dart';
import '../utils/auction_time.dart';
import '../utils/friendly_error.dart';
import '../utils/price_format.dart';
import 'my_auctions_screen.dart';
import 'product_detail_screen.dart';

/// Auctions list (approved design 2026-12-12): search, الكل /
/// ينتهي قريبًا / root-category filter chips, and cards with current
/// price, bid count, time left (red inside the last hour) and the
/// buy-now price when still available. Auctions are for products
/// and collectibles worth owning; admin decides acceptance. Entry
/// point is hidden unless
/// FeatureFlags.auctionsEnabled (Discover screen).
class AuctionsScreen extends StatefulWidget {
  const AuctionsScreen({super.key});

  @override
  State<AuctionsScreen> createState() => _AuctionsScreenState();
}

enum _AuctionFilter { all, endingSoon, category }

class _AuctionsScreenState extends State<AuctionsScreen> {
  final _auctionService = AuctionService();
  final _marketplaceService = MarketplaceService();
  final _search = TextEditingController();
  Timer? _searchDebounce;
  Timer? _tick;

  List<Category> _categories = const [];
  List<AuctionListing> _listings = const [];
  _AuctionFilter _filter = _AuctionFilter.all;
  String? _categoryId;
  bool _loading = true;
  String? _error;

  AppStrings get _l10n => AppStrings.of(context)!;
  String get _language => Localizations.localeOf(context).languageCode;

  @override
  void initState() {
    super.initState();
    _loadCategories();
    _load();
    // Keep the countdowns honest without hammering the RPC.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _listings.isNotEmpty) setState(() {});
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _tick?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final categories = await _marketplaceService.getCategories();
      if (mounted) setState(() => _categories = categories);
    } catch (_) {
      // Category chips are optional; الكل / ينتهي قريبًا still work.
    }
  }

  List<Category> get _rootCategories {
    const order = [
      'clothes',
      'shoes',
      'children-supplies',
      'home-supplies',
      'miscellaneous',
    ];
    final roots = _categories.where((c) => c.isRoot).toList();
    roots.sort((a, b) {
      final ai = order.indexOf(a.slug);
      final bi = order.indexOf(b.slug);
      if (ai != -1 || bi != -1) {
        return (ai == -1 ? order.length : ai)
            .compareTo(bi == -1 ? order.length : bi);
      }
      return a.sortOrder.compareTo(b.sortOrder);
    });
    return roots;
  }

  /// Selected root category plus every descendant, so a product filed
  /// under a subcategory still matches its root chip.
  List<String>? get _categoryScope {
    final rootId = _categoryId;
    if (_filter != _AuctionFilter.category || rootId == null) return null;
    final scope = <String>{rootId};
    var grew = true;
    while (grew) {
      grew = false;
      for (final category in _categories) {
        if (category.parentId != null &&
            scope.contains(category.parentId) &&
            scope.add(category.id)) {
          grew = true;
        }
      }
    }
    return scope.toList(growable: false);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final listings = await _auctionService.listActiveAuctions(
        search: _search.text,
        categoryIds: _categoryScope,
        endingSoon: _filter == _AuctionFilter.endingSoon,
      );
      if (!mounted) return;
      setState(() {
        // Defence in depth: only live auctions belong on this list,
        // even if the server ever returns a settling/ended row.
        _listings =
            listings.where((listing) => listing.auction.isActive).toList();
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

  void _selectFilter(_AuctionFilter filter, [String? categoryId]) {
    setState(() {
      _filter = filter;
      _categoryId = categoryId;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final strings = _l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.auctionsListTitle),
        actions: [
          IconButton(
            tooltip: strings.myAuctionsTitle,
            icon: const Icon(Icons.gavel_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const MyAuctionsScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              strings.auctionsCollectiblesNote,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.secondary,
                  ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: strings.auctionSearchHint,
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (_) {
                _searchDebounce?.cancel();
                _searchDebounce =
                    Timer(const Duration(milliseconds: 400), _load);
              },
              onSubmitted: (_) => _load(),
            ),
          ),
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              children: [
                _filterChip(
                  label: strings.auctionFilterAll,
                  selected: _filter == _AuctionFilter.all,
                  onTap: () => _selectFilter(_AuctionFilter.all),
                ),
                _filterChip(
                  label: strings.auctionFilterEndingSoon,
                  selected: _filter == _AuctionFilter.endingSoon,
                  onTap: () => _selectFilter(_AuctionFilter.endingSoon),
                ),
                for (final category in _rootCategories)
                  _filterChip(
                    label: category.nameFor(_language),
                    selected: _filter == _AuctionFilter.category &&
                        _categoryId == category.id,
                    onTap: () =>
                        _selectFilter(_AuctionFilter.category, category.id),
                  ),
              ],
            ),
          ),
          Expanded(child: _body(strings)),
        ],
      ),
    );
  }

  Widget _filterChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        selectedColor: const Color(0xFFC8102E),
        labelStyle: TextStyle(
          color: selected ? Colors.white : null,
          fontWeight: selected ? FontWeight.bold : null,
        ),
        onSelected: (_) => onTap(),
      ),
    );
  }

  Widget _body(AppStrings strings) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, size: 40),
              const SizedBox(height: 12),
              Text(strings.auctionsLoadError, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _load,
                child: Text(strings.retryAction),
              ),
            ],
          ),
        ),
      );
    }
    if (_listings.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 80, 24, 24),
              child: Column(
                children: [
                  const Icon(Icons.gavel_outlined, size: 44),
                  const SizedBox(height: 12),
                  Text(
                    strings.auctionsEmpty,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: _listings.length,
        itemBuilder: (context, index) => _AuctionCard(
          listing: _listings[index],
          strings: strings,
          languageCode: _language,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ProductDetailScreen(
                productId: _listings[index].auction.productId,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AuctionCard extends StatelessWidget {
  const _AuctionCard({
    required this.listing,
    required this.strings,
    required this.languageCode,
    required this.onTap,
  });

  final AuctionListing listing;
  final AppStrings strings;
  final String languageCode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final auction = listing.auction;
    final left = auction.timeLeft(DateTime.now());
    final urgent = AuctionDisplay.isUrgent(left);
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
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
                      width: 104,
                      height: 104,
                      child: listing.imageUrl == null
                          ? Container(
                              color: theme.colorScheme.surfaceContainerHighest,
                              child: const Icon(Icons.gavel_outlined, size: 36),
                            )
                          : Image.network(
                              listing.imageUrl!,
                              fit: BoxFit.cover,
                              cacheWidth: 312,
                              errorBuilder: (_, __, ___) => Container(
                                color:
                                    theme.colorScheme.surfaceContainerHighest,
                                child:
                                    const Icon(Icons.image_outlined, size: 36),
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
                      auction.bidCount == 0
                          ? strings.auctionStartingPrice
                          : strings.auctionCurrentBid,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.secondary,
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          formatPrice(auction.displayPrice),
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: const Color(0xFFC8102E),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          auction.bidCount == 0
                              ? strings.auctionNoBidsYet
                              : strings.auctionBidCount(auction.bidCount),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      strings.auctionTimeLeftValue(formatAuctionTimeLeft(
                        left,
                        strings: strings,
                        languageCode: languageCode,
                      )),
                      style: TextStyle(
                        color: urgent
                            ? const Color(0xFFC8102E)
                            : const Color(0xFFF59E0B),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${strings.auctionNextMinBidLabel}: ${formatPrice(auction.minNextBid)}'
                      '${auction.bidCount > 0 ? ' • ${strings.auctionStartingPriceValue(formatPrice(auction.startingPrice))}' : ''}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.secondary,
                      ),
                    ),
                    if (auction.hasReserve)
                      Text(
                        auction.reserveMet
                            ? strings.auctionReserveMetShort
                            : strings.auctionReserveNotMetShort,
                        style: const TextStyle(
                          color: Color(0xFFF59E0B),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (auction.buyNowAvailable &&
                        auction.buyNowPrice != null)
                      Text(
                        strings.auctionBuyNowAction(
                            formatPrice(auction.buyNowPrice!)),
                        style: const TextStyle(
                          color: Color(0xFF1565C0),
                          fontWeight: FontWeight.w600,
                        ),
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
}
