import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_strings.dart';
import '../utils/friendly_error.dart';
import '../models/product.dart';
import '../services/marketplace_service.dart';
import '../services/favorites_service.dart';
import '../utils/price_format.dart';
import 'login_screen.dart';
import '../widgets/product_card.dart';
import 'product_detail_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.query = '', this.categoryId});
  final String query;
  final String? categoryId;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _service = MarketplaceService();
  late final TextEditingController _query;
  final ScrollController _scrollController = ScrollController();
  List<Product> _products = [];
  Set<String> _favoriteIds = {};
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;
  String _sort = 'relevance';
  RangeValues _priceRange = const RangeValues(0, 100000);
  bool _filterPrice = false;
  List<String> _savedSearches = [];

  @override
  void initState() {
    super.initState();
    _query = TextEditingController(text: widget.query);
    _scrollController.addListener(_onScroll);
    _loadSavedSearches();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _loading || _loadingMore || !_hasMore) {
      return;
    }
    if (_scrollController.position.extentAfter < 400) {
      _load(append: true);
    }
  }

  Future<void> _load({bool append = false}) async {
    if (append && (_loadingMore || !_hasMore)) return;
    if (append) {
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _loading = true;
        _error = null;
        _hasMore = false;
      });
    }

    try {
      final page = await _service.searchProducts(
        categoryId: widget.categoryId,
        query: _query.text.trim(),
        minPrice: _filterPrice ? _priceRange.start : null,
        maxPrice: _filterPrice ? _priceRange.end : null,
        sort: _sort,
        limit: 20,
        offset: append ? _products.length : 0,
      );

      var favoriteIds = _favoriteIds;
      if (Supabase.instance.client.auth.currentUser != null) {
        try {
          favoriteIds = await FavoritesService().getFavoriteProductIds();
        } catch (_) {
          // Search remains available if favorites cannot be loaded.
        }
      }

      if (!mounted) return;
      setState(() {
        if (append) {
          final existingIds = _products.map((product) => product.id).toSet();
          _products = [
            ..._products,
            ...page.products.where((product) => !existingIds.contains(product.id)),
          ];
        } else {
          _products = page.products;
        }
        _favoriteIds = favoriteIds;
        _hasMore = page.hasMore;
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error, Localizations.localeOf(context).languageCode));
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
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
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(wasFavorite
              ? AppStrings.of(context)!.favoriteRemoved
              : AppStrings.of(context)!.favoriteAddedToast),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.favoriteUpdateError)),
      );
    }
  }

  Future<void> _loadSavedSearches() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _savedSearches = prefs.getStringList('saved_searches') ?? []);
  }

  Future<void> _saveSearch() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final list = [q, ..._savedSearches.where((e) => e != q)].take(10).toList();
    await prefs.setStringList('saved_searches', list);
    if (!mounted) return;
    setState(() => _savedSearches = list);
    final lang = Localizations.localeOf(context).languageCode;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(lang == 'ar' ? 'اتحفظ البحث' : lang == 'fr' ? 'Recherche enregistrée' : 'Search saved'),
    ));
  }

  Future<void> _showFilters() async {
    var draft = _priceRange;
    var enabled = _filterPrice;
    var sort = _sort;
    final result = await showModalBottomSheet<(RangeValues, bool, String)>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: sort,
                  decoration: InputDecoration(labelText: AppStrings.of(context)!.sortByLabel),
                  items: [
                    DropdownMenuItem(value: 'relevance', child: Text(AppStrings.of(context)!.relevanceLabel)),
                    DropdownMenuItem(value: 'newest', child: Text(AppStrings.of(context)!.newestLabel)),
                    DropdownMenuItem(value: 'price_low', child: Text(AppStrings.of(context)!.priceLowLabel)),
                    DropdownMenuItem(value: 'price_high', child: Text(AppStrings.of(context)!.priceHighLabel)),
                  ],
                  onChanged: (v) => setSheetState(() => sort = v ?? 'relevance'),
                ),
                const SizedBox(height: 16),
                Text(
                  AppStrings.of(context)!.priceRangeTitle,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                ),
                const SizedBox(height: 12),
                Text(
                  '${formatPrice(draft.start.toDouble())} - ${formatPrice(draft.end.toDouble())}',
                ),
                RangeSlider(
                  values: draft,
                  min: 0,
                  max: 100000,
                  divisions: 100,
                  onChanged: (value) => setSheetState(() => draft = value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: enabled,
                  onChanged: (value) => setSheetState(() => enabled = value),
                  title: Text(AppStrings.of(context)!.enablePriceFilter),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(sheetContext, (draft, enabled, sort)),
                    child: Text(AppStrings.of(context)!.applyPriceFilter),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _priceRange = result.$1;
        _filterPrice = result.$2;
        _sort = result.$3;
      });
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(strings.searchTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              controller: _query,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _load(),
              decoration: InputDecoration(
                hintText: strings.searchHint,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  onPressed: () {
                    _query.clear();
                    _load();
                  },
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _showFilters,
                  icon: const Icon(Icons.tune),
                  label: Text(switch (Localizations.localeOf(context).languageCode) {
                    'ar' => 'الفلاتر',
                    'fr' => 'Filtres',
                    _ => 'Filters',
                  }),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: _saveSearch,
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: Text(switch (Localizations.localeOf(context).languageCode) {
                    'ar' => 'حفظ البحث',
                    'fr' => 'Enregistrer',
                    _ => 'Save search',
                  }),
                ),
              ],
            ),
          ),
          if (_savedSearches.isNotEmpty)
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final saved in _savedSearches)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ActionChip(
                        label: Text(saved),
                        onPressed: () {
                          _query.text = saved;
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(strings.searchLoadError, textAlign: TextAlign.center),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: _load,
                                child: Text(strings.retryAction),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _products.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.search_off_rounded, size: 44),
                                  const SizedBox(height: 12),
                                  Text(strings.noResults,
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium),
                                  const SizedBox(height: 8),
                                  Text(
                                    switch (Localizations.localeOf(context)
                                        .languageCode) {
                                      'ar' =>
                                        'جرّب كلمة أعم أو راجع الإملاء، أو تصفّح التصنيفات.',
                                      'fr' =>
                                        'Essayez un mot plus général, vérifiez l’orthographe ou parcourez les catégories.',
                                      _ =>
                                        'Try a broader word, check the spelling, or browse the categories.',
                                    },
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 16),
                                  OutlinedButton(
                                    onPressed: () {
                                      _query.clear();
                                      setState(() {
                                        _filterPrice = false;
                                        _priceRange =
                                            const RangeValues(0, 100000);
                                        _sort = 'relevance';
                                      });
                                      _load();
                                    },
                                    child: Text(switch (
                                        Localizations.localeOf(context)
                                            .languageCode) {
                                      'ar' => 'عرض كل المنتجات',
                                      'fr' => 'Afficher tous les produits',
                                      _ => 'Show all products',
                                    }),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : GridView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.all(12),
                            itemCount: _products.length + (_loadingMore ? 1 : 0),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                              childAspectRatio: 0.50,
                            ),
                            itemBuilder: (context, index) {
                              if (index >= _products.length) {
                                return const Center(child: CircularProgressIndicator());
                              }
                              final product = _products[index];
                              return ProductCard(
                                product: product,
                                isFavorite: _favoriteIds.contains(product.id),
                                onFavoriteTap: () => _toggleFavorite(product),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ProductDetailScreen(productId: product.id),
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
