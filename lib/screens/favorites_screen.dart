import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/kenza_asset_icon.dart';
import '../l10n/app_strings.dart';
import '../utils/friendly_error.dart';
import '../utils/price_format.dart';
import '../models/product.dart';
import '../services/favorites_service.dart';
import '../services/marketplace_service.dart';
import '../widgets/product_card.dart';
import 'product_detail_screen.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  final _favorites = FavoritesService();
  final _marketplace = MarketplaceService();
  List<Product> _products = [];

  /// Favorite ids whose product no longer comes back as published
  /// (sold, unpublished or deleted): shown as unavailable instead of
  /// silently disappearing, so the member can clean them up.
  List<String> _unavailableIds = [];

  /// productId -> previous price, for items cheaper than last seen.
  Map<String, double> _priceDrops = {};
  bool _loading = true;
  String? _error;

  // 'newest' | 'price_low' | 'price_high' | 'title'
  String _sort = 'newest';

  static const _lastSeenPricesKey = 'favorite_last_seen_prices';

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Product> get _sortedProducts {
    final sorted = [..._products];
    switch (_sort) {
      case 'price_low':
        sorted.sort((a, b) => a.price.compareTo(b.price));
      case 'price_high':
        sorted.sort((a, b) => b.price.compareTo(a.price));
      case 'title':
        sorted.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      default:
        sorted.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return sorted;
  }

  /// Compare against the locally stored last-seen price per favorite,
  /// remember drops for this visit, then store current prices. A first
  /// sighting only records the price (no drop is claimed).
  Future<Map<String, double>> _trackPriceDrops(List<Product> products) async {
    final prefs = await SharedPreferences.getInstance();
    var stored = <String, double>{};
    try {
      final raw = prefs.getString(_lastSeenPricesKey);
      if (raw != null) {
        stored = (jsonDecode(raw) as Map).map(
          (key, value) => MapEntry(key as String, (value as num).toDouble()),
        );
      }
    } catch (_) {
      stored = {};
    }
    final drops = <String, double>{};
    final current = <String, double>{};
    for (final product in products) {
      current[product.id] = product.price;
      final previous = stored[product.id];
      if (previous != null && product.price < previous) {
        drops[product.id] = previous;
      }
    }
    await prefs.setString(_lastSeenPricesKey, jsonEncode(current));
    return drops;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ids = await _favorites.getFavoriteProductIds();
      final products = ids.isEmpty
          ? <Product>[]
          : await _marketplace.getProductsByIds(ids.toList());
      final foundIds = products.map((product) => product.id).toSet();
      final drops = await _trackPriceDrops(products);
      if (!mounted) return;
      setState(() {
        _products = products;
        _unavailableIds =
            ids.where((id) => !foundIds.contains(id)).toList();
        _priceDrops = drops;
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error, Localizations.localeOf(context).languageCode));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _remove(String productId) async {
    final lang = Localizations.localeOf(context).languageCode;
    try {
      await _favorites.removeFavorite(productId);
      if (!mounted) return;
      setState(() {
        _products.removeWhere((item) => item.id == productId);
        _unavailableIds.remove(productId);
        _priceDrops.remove(productId);
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(AppStrings.of(context)!.favoriteRemoved),
            duration: const Duration(seconds: 5),
            action: SnackBarAction(
              label: lang == 'ar'
                  ? 'تراجع'
                  : lang == 'fr'
                      ? 'Annuler'
                      : 'Undo',
              onPressed: () async {
                try {
                  await _favorites.addFavorite(productId);
                  if (mounted) _load();
                } catch (_) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content:
                          Text(AppStrings.of(context)!.favoriteUpdateError),
                    ),
                  );
                }
              },
            ),
          ),
        );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.favoriteUpdateError)),
      );
    }
  }

  String _sortLabel(String sort, String lang) => switch ((sort, lang)) {
        ('newest', 'ar') => 'الأحدث',
        ('newest', 'fr') => 'Plus récents',
        ('newest', _) => 'Newest',
        ('price_low', 'ar') => 'السعر: من الأقل',
        ('price_low', 'fr') => 'Prix croissant',
        ('price_low', _) => 'Price: low to high',
        ('price_high', 'ar') => 'السعر: من الأعلى',
        ('price_high', 'fr') => 'Prix décroissant',
        ('price_high', _) => 'Price: high to low',
        ('title', 'ar') => 'الاسم أ-ي',
        ('title', 'fr') => 'Nom A-Z',
        _ => 'Title A-Z',
      };

  Widget _badge(String label, Color background) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _unavailableCard(String productId, String lang) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 3 / 4,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(
                  color: Color(0xFFEDEDF4),
                  child: Icon(Icons.visibility_off_outlined, size: 42),
                ),
                PositionedDirectional(
                  start: 8,
                  top: 8,
                  child: _badge(
                    lang == 'ar'
                        ? 'اتباع أو مش متاح'
                        : lang == 'fr'
                            ? 'Vendu ou indisponible'
                            : 'Sold or unavailable',
                    Colors.black87,
                  ),
                ),
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: IconButton(
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.92),
                      foregroundColor: Colors.red,
                      side: BorderSide.none,
                      shadowColor: Colors.black26,
                      elevation: 2,
                    ),
                    tooltip: AppStrings.of(context)!.removeFavoriteTooltip,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _remove(productId),
                    icon: const Icon(
                      Icons.favorite_rounded,
                      color: Colors.red,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          lang == 'ar'
              ? 'المنتج ده مبقاش متاح'
              : lang == 'fr'
                  ? 'Cet article n’est plus disponible'
                  : 'This item is no longer available',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final sorted = _sortedProducts;
    final itemCount = sorted.length + _unavailableIds.length;
    return Scaffold(
      appBar: AppBar(title: Text(AppStrings.of(context)!.favoritesTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(AppStrings.of(context)!.favoriteLoadError),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: Text(AppStrings.of(context)!.retryAction),
                        ),
                      ],
                    ),
                  ),
                )
              : itemCount == 0
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            KenzaAssetIcon('assets/favorite.png', size: 56, scale: 1.15),
                            const SizedBox(height: 12),
                            Text(AppStrings.of(context)!.emptyFavorites),
                            const SizedBox(height: 6),
                            Text(AppStrings.of(context)!.favoriteHint),
                            ],
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: Row(
                            children: [
                              PopupMenuButton<String>(
                                initialValue: _sort,
                                onSelected: (sort) =>
                                    setState(() => _sort = sort),
                                itemBuilder: (context) => [
                                  for (final sort in const [
                                    'newest',
                                    'price_low',
                                    'price_high',
                                    'title',
                                  ])
                                    PopupMenuItem(
                                      value: sort,
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.check,
                                            size: 18,
                                            color: sort == _sort
                                                ? Theme.of(context)
                                                    .colorScheme
                                                    .primary
                                                : Colors.transparent,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(_sortLabel(sort, lang)),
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
                                      _sortLabel(_sort, lang),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const Icon(Icons.arrow_drop_down, size: 18),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: _load,
                            child: GridView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: itemCount,
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                                childAspectRatio: 0.50,
                              ),
                              itemBuilder: (context, index) {
                                if (index >= sorted.length) {
                                  return _unavailableCard(
                                    _unavailableIds[index - sorted.length],
                                    lang,
                                  );
                                }
                                final product = sorted[index];
                                final previousPrice = _priceDrops[product.id];
                                final soldOut =
                                    product.availableQuantity == 0;
                                return Stack(
                                  children: [
                                    ProductCard(
                                      product: product,
                                      isFavorite: true,
                                      onFavoriteTap: () =>
                                          _remove(product.id),
                                      onTap: () =>
                                          Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => ProductDetailScreen(
                                              productId: product.id),
                                        ),
                                      ).then((_) => _load()),
                                    ),
                                    if (soldOut || previousPrice != null)
                                      PositionedDirectional(
                                        start: 8,
                                        top: 8,
                                        child: _badge(
                                          soldOut
                                              ? (lang == 'ar'
                                                  ? 'نفد / اتباع'
                                                  : lang == 'fr'
                                                      ? 'Épuisé'
                                                      : 'Sold out')
                                              : (lang == 'ar'
                                                  ? 'نزل سعره من ${formatPrice(previousPrice!)}'
                                                  : lang == 'fr'
                                                      ? 'Prix baissé (était ${formatPrice(previousPrice!)})'
                                                      : 'Price dropped from ${formatPrice(previousPrice!)}'),
                                          soldOut
                                              ? Colors.black87
                                              : Colors.green.shade700,
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
    );
  }
}
