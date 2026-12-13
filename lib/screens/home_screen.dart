import '../widgets/kenza_asset_icon.dart';

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_strings.dart';
import '../utils/friendly_error.dart';

import '../models/auction.dart';
import '../models/category.dart';
import '../models/product.dart';
import '../services/auction_service.dart';
import '../services/marketplace_service.dart';
import '../services/favorites_service.dart';
import '../widgets/product_card.dart';
import 'login_screen.dart';
import 'product_detail_screen.dart';
import 'search_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _service = MarketplaceService();
  final _search = TextEditingController();
  static const int _pageSize = 20;
  final ScrollController _scrollController = ScrollController();
  List<Category> _categories = [];
  List<Product> _products = [];
  Set<String> _favoriteIds = {};
  Map<String, int> _favoriteCounts = {};
  // Live auctions by product id: badge + current price on cards,
  // loaded in the background like favourite counts.
  Map<String, ProductAuction> _auctionByProductId = {};
  String? _categoryId;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _nextOffset = 0;
  int _loadGeneration = 0;
  String? _error;
  String? _loadMoreError;
  // 'nearest' (default) | 'newest' | 'price_low' | 'price_high'
  String _sort = 'nearest';
  bool _nearestApplied = false;
  Position? _position;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _search.dispose();
    super.dispose();
  }

  Future<Position?> _knownPosition({bool requestIfNeeded = false}) async {
    try {
      var permission = await Geolocator.checkPermission();
      if (requestIfNeeded && permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return null;
      }
      return await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 5),
            ),
          );
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _hasMore = true;
      _nextOffset = 0;
      _error = null;
      _loadMoreError = null;
    });
    try {
      final categories = await _service.getCategories();
      final position = _sort == 'nearest'
          ? await _knownPosition()
          : _position;
      _position = position ?? _position;
      final feed = await _service.getPublishedProductsOrdered(
        categoryId: _categoryId,
        query: _search.text,
        limit: _pageSize,
        offset: 0,
        latitude: _position?.latitude,
        longitude: _position?.longitude,
        sort: _sort,
      );
      final products = feed.products;
      var favoriteIds = <String>{};
      if (Supabase.instance.client.auth.currentUser != null) {
        try {
          favoriteIds = await FavoritesService().getFavoriteProductIds();
        } catch (_) {
          // Product discovery should remain available if favorites cannot load.
        }
      }
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _categories = categories;
        _nearestApplied = feed.nearestApplied;
        _products = products;
        _favoriteIds = favoriteIds;
        _nextOffset = products.length;
        _hasMore = products.length == _pageSize;
      });
      _refreshFavoriteCounts(products, generation);
      _refreshAuctions(generation);
    } catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _error = friendlyError(error, Localizations.localeOf(context).languageCode));
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loading = false);
        WidgetsBinding.instance.addPostFrameCallback((_) => _maybeLoadMore());
      }
    }
  }

  void _onScroll() => _maybeLoadMore();

  void _maybeLoadMore() {
    if (!mounted || !_scrollController.hasClients || _loading || _loadingMore || !_hasMore) {
      return;
    }
    if (_scrollController.position.extentAfter < 600) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _error != null) return;
    final generation = _loadGeneration;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      List<Product> products;
      try {
        products = (await _service.getPublishedProductsOrdered(
          categoryId: _categoryId,
          query: _search.text,
          limit: _pageSize,
          offset: _nextOffset,
          latitude: _position?.latitude,
          longitude: _position?.longitude,
          sort: _sort,
        ))
            .products;
      } catch (_) {
        // One quiet retry: a transient network drop should not stop
        // the feed with an error the user has to tap away.
        await Future<void>.delayed(const Duration(seconds: 2));
        products = (await _service.getPublishedProductsOrdered(
          categoryId: _categoryId,
          query: _search.text,
          limit: _pageSize,
          offset: _nextOffset,
          latitude: _position?.latitude,
          longitude: _position?.longitude,
          sort: _sort,
        ))
            .products;
      }
      if (!mounted || generation != _loadGeneration) return;
      final existingIds = _products.map((product) => product.id).toSet();
      final added =
          products.where((product) => existingIds.add(product.id)).toList();
      setState(() {
        _products = [..._products, ...added];
        _nextOffset += products.length;
        _hasMore = products.length == _pageSize;
      });
      _refreshFavoriteCounts(added, generation);
    } catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loadMoreError = friendlyError(error, Localizations.localeOf(context).languageCode));
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loadingMore = false);
      }
    }
  }

  /// Favourite counts for the heart pill / «مطلوب» badge, loaded in
  /// the background so the feed never waits on them. One batch RPC
  /// for the whole page; failures leave counts hidden.
  /// Auction badge/current-price overlay for the feed cards.
  /// Best-effort background load; failures leave cards unbadged.
  Future<void> _refreshAuctions(int generation) async {
    final auctions = await AuctionService().activeAuctionsByProductId();
    if (!mounted || generation != _loadGeneration || auctions.isEmpty) {
      return;
    }
    setState(() => _auctionByProductId = auctions);
  }

  Future<void> _refreshFavoriteCounts(
      List<Product> products, int generation) async {
    if (products.isEmpty) return;
    try {
      final counts = await _service
          .getFavoriteCounts(products.map((p) => p.id).toList());
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _favoriteCounts = {..._favoriteCounts, ...counts});
    } catch (_) {
      // Counts are decoration; the feed stands without them.
    }
  }

  Future<void> _toggleFavorite(Product product) async {
    var user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
      );
      if (!mounted) return;
      user = Supabase.instance.client.auth.currentUser;
      if (user == null) return;
    }

    final wasFavorite = _favoriteIds.contains(product.id);
    try {
      final favorites = FavoritesService();
      if (wasFavorite) {
        await favorites.removeFavorite(product.id);
      } else {
        await favorites.addFavorite(product.id);
      }
      if (!mounted) return;
      setState(() {
        if (wasFavorite) {
          _favoriteIds.remove(product.id);
        } else {
          _favoriteIds.add(product.id);
        }
        final count = (_favoriteCounts[product.id] ?? 0) +
            (wasFavorite ? -1 : 1);
        _favoriteCounts = {
          ..._favoriteCounts,
          product.id: count < 0 ? 0 : count,
        };
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(wasFavorite
              ? AppStrings.of(context)!.favoriteRemoved
              : AppStrings.of(context)!.favoriteAdded),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${AppStrings.of(context)!.favoriteUpdateFailed}')),
      );
    }
  }


  List<Category> get _rootCategories =>
      _categories.where((category) => category.parentId == null).toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  Future<void> _showImageSearchOptions() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: Text(AppStrings.of(context)!.imageTakeCamera),
              onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(AppStrings.of(context)!.imagePickGallery),
              onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source != null && mounted) {
      await _startImageSearch(source);
    }
  }

  Future<void> _startImageSearch(ImageSource source) async {
    var loadingDialogOpen = false;
    try {
      final image = await ImagePicker().pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (image == null || !mounted) return;

      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 16),
              Expanded(child: Text(AppStrings.of(dialogContext)!.imageSearch)),
            ],
          ),
        ),
      );
      loadingDialogOpen = true;

      final query = await _service.analyzeImageForSearch(image);
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      loadingDialogOpen = false;

      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => SearchScreen(query: query)),
      );
    } catch (error) {
      if (!mounted) return;
      if (loadingDialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      final strings = AppStrings.of(context)!;
      final message = error is ImageSearchUnavailableException
          ? strings.imageSearchTemporarilyUnavailable
          : strings.searchLoadError;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  Future<void> _selectSort(String sort) async {
    if (sort == _sort) return;
    setState(() => _sort = sort);
    if (sort == 'nearest' && _position == null) {
      // Explicit choice: this is the moment to ask for location.
      _position = await _knownPosition(requestIfNeeded: true);
      if (!mounted) return;
    }
    _load();
  }

  String _sortLabel(String sort, String lang) => switch ((sort, lang)) {
        ('nearest', 'ar') => 'الأقرب ليّا',
        ('nearest', 'fr') => 'Près de moi',
        ('nearest', _) => 'Nearest',
        ('newest', 'ar') => 'الأحدث',
        ('newest', 'fr') => 'Plus récents',
        ('newest', _) => 'Newest',
        ('price_low', 'ar') => 'السعر: من الأقل',
        ('price_low', 'fr') => 'Prix croissant',
        ('price_low', _) => 'Price: low to high',
        ('price_high', 'ar') => 'السعر: من الأعلى',
        ('price_high', 'fr') => 'Prix décroissant',
        _ => 'Price: high to low',
      };

  /// One thin text tab: red text with a thin red underline when active,
  /// grey text otherwise. No pills, no backgrounds.
  Widget _categoryTab({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.only(bottom: 3),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: selected ? colorScheme.primary : Colors.transparent,
                    width: 2,
                  ),
                ),
              ),
              child: Text(
                label,
                softWrap: false,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? colorScheme.primary : Colors.grey[600],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Empty feed: instead of plain text, offer a way forward — clear the
  /// active category/search, or jump into a suggested category.
  Widget _emptyState(String languageCode) {
    final strings = AppStrings.of(context)!;
    final filtered =
        _categoryId != null || _search.text.trim().isNotEmpty;
    final suggestions = _rootCategories
        .where((category) => category.id != _categoryId)
        .take(8)
        .toList();
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.storefront_outlined,
              size: 56,
              color: Theme.of(context).hintColor,
            ),
            const SizedBox(height: 16),
            Text(
              strings.noPublishedProducts,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              strings.homeEmptySuggestions,
              style: TextStyle(color: Theme.of(context).hintColor),
              textAlign: TextAlign.center,
            ),
            if (filtered) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  setState(() {
                    _categoryId = null;
                    _search.clear();
                  });
                  _load();
                },
                child: Text(strings.clearFilters),
              ),
            ],
            if (suggestions.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text(
                strings.homeEmptyTryCategory,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final category in suggestions)
                    ActionChip(
                      label: Text(category.nameFor(languageCode)),
                      onPressed: () {
                        setState(() {
                          _categoryId = category.id;
                          _search.clear();
                        });
                        _load();
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final languageCode = Localizations.localeOf(context).languageCode;
    // Pinned header (search bar + category tabs) above the grid; only the
    // product grid scrolls. The bottom navigation lives in
    // MainNavigationScreen and stays fixed as well. No header/greeting/bell:
    // notifications moved to a badge on the Messages tab.
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      textInputAction: TextInputAction.search,
                      onChanged: (value) {
                        // Clearing the search text restores the products.
                        if (value.trim().isEmpty) _load();
                      },
                      onSubmitted: (_) => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SearchScreen(
                            query: _search.text.trim(),
                            categoryId: _categoryId,
                          ),
                        ),
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        hintText: AppStrings.of(context)!.searchProductHint,
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: Theme.of(context).colorScheme.outline,
                            width: 1.5,
                          ),
                        ),
                        prefixIcon: Padding(
                          padding: const EdgeInsets.all(12),
                          child: KenzaAssetIcon('assets/brows.png', size: 22, scale: 1.3),
                        ),
                        suffixIcon: IconButton(
                          tooltip: AppStrings.of(context)!.imageSearch,
                          onPressed: _showImageSearchOptions,
                          icon: KenzaAssetIcon(
                            'assets/icons/camera.png',
                            size: 24,
                            scale: 1.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 36,
              child: Stack(
                children: [
                  ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                scrollDirection: Axis.horizontal,
                children: [
                  _categoryTab(
                    label: AppStrings.of(context)!.allLabel,
                    selected: _categoryId == null,
                    onTap: () {
                      setState(() => _categoryId = null);
                      _load();
                    },
                  ),
                  ..._rootCategories.map(
                    (category) => _categoryTab(
                      label: category.nameFor(languageCode),
                      selected: _categoryId == category.id,
                      onTap: () {
                        setState(() => _categoryId = category.id);
                        _load();
                      },
                    ),
                  ),
                ],
                  ),
                  // Soft fade on the trailing edge: more tabs follow.
                  PositionedDirectional(
                    end: 0,
                    top: 0,
                    bottom: 0,
                    width: 28,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: AlignmentDirectional.centerEnd,
                            end: AlignmentDirectional.centerStart,
                            colors: [
                              Theme.of(context).scaffoldBackgroundColor,
                              Theme.of(context)
                                  .scaffoldBackgroundColor
                                  .withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Builder(
              builder: (context) {
                final selected = _categories.where((c) => c.id == _categoryId).firstOrNull;
                if (selected == null) return const SizedBox.shrink();
                var children = _categories.where((c) => c.parentId == selected.id).toList();
                if (children.isEmpty && selected.parentId != null) {
                  children = _categories.where((c) => c.parentId == selected.parentId).toList();
                }
                if (children.isEmpty) return const SizedBox.shrink();
                children.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
                return SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    children: [
                      for (final child in children)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: ChoiceChip(
                            label: Text(child.nameFor(languageCode)),
                            selected: _categoryId == child.id,
                            onSelected: (_) {
                              setState(() => _categoryId = child.id);
                              _load();
                            },
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
              child: Row(
                children: [
                  PopupMenuButton<String>(
                    initialValue: _sort,
                    onSelected: _selectSort,
                    itemBuilder: (context) => [
                      for (final sort in const [
                        'nearest',
                        'newest',
                        'price_low',
                        'price_high',
                      ])
                        PopupMenuItem(
                          value: sort,
                          child: Row(
                            children: [
                              Icon(
                                sort == _sort
                                    ? Icons.check
                                    : Icons.remove,
                                size: 18,
                                color: sort == _sort
                                    ? Theme.of(context).colorScheme.primary
                                    : Colors.transparent,
                              ),
                              const SizedBox(width: 8),
                              Text(_sortLabel(sort, languageCode)),
                            ],
                          ),
                        ),
                    ],
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.swap_vert, size: 18),
                        const SizedBox(width: 4),
                        Text(
                          _sortLabel(_sort, languageCode),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down, size: 18),
                      ],
                    ),
                  ),
                  const Spacer(),
                  // Honest ordering indicator: only claims nearest-first
                  // when the server actually ordered that way.
                  if (!_loading && _error == null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _nearestApplied
                              ? Icons.near_me_outlined
                              : Icons.schedule_outlined,
                          size: 15,
                          color: Theme.of(context).colorScheme.secondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _nearestApplied
                              ? (languageCode == 'ar'
                                  ? 'مرتبة الأقرب ليك أولاً'
                                  : languageCode == 'fr'
                                      ? 'Triés par proximité'
                                      : 'Sorted nearest first')
                              : _sort == 'nearest'
                                  ? (languageCode == 'ar'
                                      ? 'مرتبة الأحدث أولاً'
                                      : languageCode == 'fr'
                                          ? 'Triés par nouveauté'
                                          : 'Sorted newest first')
                                  : _sortLabel(_sort, languageCode),
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.secondary,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
              if (_loading)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                  sliver: SliverGrid(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => const ProductCardSkeleton(),
                      childCount: 6,
                    ),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 0.50,
                    ),
                  ),
                )
              else if (_error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.cloud_off_outlined, size: 42),
                          const SizedBox(height: 12),
                          Text(AppStrings.of(context)!.homeProductsLoadError),
                          const SizedBox(height: 8),
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _load,
                            child: Text(AppStrings.of(context)!.retryAction),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (_products.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _emptyState(languageCode),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                  sliver: SliverGrid(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final product = _products[index];
                        return ProductCard(
                          product: product,
                          isFavorite: _favoriteIds.contains(product.id),
                          favoriteCount: _favoriteCounts[product.id] ?? 0,
                          auction: _auctionByProductId[product.id],
                          onFavoriteTap: () => _toggleFavorite(product),
                          onTap: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => ProductDetailScreen(productId: product.id),
                              ),
                            );
                            if (mounted) _load();
                          },
                        );
                      },
                      childCount: _products.length,
                    ),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 0.50,
                    ),
                  ),
                ),
              if (!_loading && _error == null && _products.isNotEmpty &&
                  (_loadingMore || _loadMoreError != null))
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: _loadingMore
                          ? const CircularProgressIndicator()
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(AppStrings.of(context)!.homeProductsLoadError),
                                TextButton(
                                  onPressed: _loadMore,
                                  child: Text(AppStrings.of(context)!.retryAction),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
