import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_strings.dart';
import '../utils/friendly_error.dart';
import '../models/auction.dart';
import '../models/category.dart';
import '../models/product.dart';
import '../data/egypt_locations.dart';
import '../services/auction_service.dart';
import '../services/marketplace_service.dart';
import '../services/favorites_service.dart';
import '../services/buyer_state_service.dart';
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
  // Raw pages exactly as fetched (backend order); the grid shows
  // [_visibleProducts], which applies the client-side filters below.
  List<Product> _rawProducts = [];
  List<Category> _categories = [];
  String? _categoryFilterId;
  String? _condition;
  String? _size;
  String? _brand;
  String? _colour;
  String? _governorate;
  String? _city;
  String? _audience;
  String _saleType = 'all';
  bool _nearbyOnly = false;
  List<String> _nearbyIds = [];
  Set<String> _favoriteIds = {};
  // Live auctions by product id: badge + current price on cards,
  // loaded in the background so search never waits on it.
  Map<String, ProductAuction> _auctionByProductId = {};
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
    _categoryFilterId = widget.categoryId;
    _loadCategories();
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

  Future<void> _loadCategories() async {
    try {
      final categories = await _service.getCategories();
      if (mounted) setState(() => _categories = categories);
    } catch (_) {
      // Category filter simply stays unavailable; search still works.
    }
  }

  int get _activeFilterCount =>
      (_filterPrice ? 1 : 0) +
      (_condition != null ? 1 : 0) +
      (_size != null ? 1 : 0) +
      (_brand != null ? 1 : 0) +
      (_colour != null ? 1 : 0) +
      (_categoryFilterId != null ? 1 : 0) +
      (_governorate != null ? 1 : 0) +
      (_city != null ? 1 : 0) +
      (_audience != null ? 1 : 0) +
      (_saleType != 'all' ? 1 : 0) +
      (_nearbyOnly ? 1 : 0);

  List<String> get _sizeOptions {
    final values = <String>{};
    for (final product in _rawProducts) {
      final size = product.size?.trim();
      if (size != null && size.isNotEmpty) values.add(size);
      for (final variant in product.variants) {
        final vSize = variant.size?.trim();
        if (vSize != null && vSize.isNotEmpty) values.add(vSize);
      }
    }
    return values.toList()..sort();
  }

  List<String> get _brandOptions {
    final values = <String>{};
    for (final product in _rawProducts) {
      final brand = product.brand?.trim();
      if (brand != null && brand.isNotEmpty) values.add(brand);
    }
    return values.toList()..sort();
  }

  List<String> get _colourOptions {
    final values = <String>{};
    for (final product in _rawProducts) {
      for (final variant in product.variants) {
        final colour = variant.color?.trim().toLowerCase();
        if (colour != null && colour.isNotEmpty) values.add(colour);
      }
    }
    return values.toList()..sort();
  }

  /// All filters run server-side in searchProducts; only the nearby
  /// ordering narrows/orders what was fetched.
  List<Product> get _visibleProducts {
    var result = _rawProducts;
    if (_nearbyOnly) {
      final rank = {
        for (var i = 0; i < _nearbyIds.length; i++) _nearbyIds[i]: i,
      };
      result = result.where((product) => rank.containsKey(product.id)).toList()
        ..sort((a, b) => rank[a.id]!.compareTo(rank[b.id]!));
    }
    return result;
  }

  /// Explicit nearby opt-in: ask for location, then order/filter by the
  /// server-side nearest ids. Returns false (and explains) when location
  /// is unavailable, so the toggle never silently does nothing.
  Future<bool> _enableNearby() async {
    final lang = Localizations.localeOf(context).languageCode;
    void explain(String ar, String fr, String en) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(lang == 'ar' ? ar : lang == 'fr' ? fr : en),
      ));
    }

    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        explain('شغّل الموقع عشان نرتب القريب منك',
            'Activez la localisation pour trier par proximité',
            'Turn on location to sort by nearby');
        return false;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        explain('محتاجين إذن الموقع عشان نعرض القريب منك',
            'Autorisation de localisation requise',
            'Location permission is needed to show nearby items');
        return false;
      }
      final position = await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 5),
            ),
          );
      final ids = await _service.getNearestProductIds(
        latitude: position.latitude,
        longitude: position.longitude,
      );
      if (!mounted) return false;
      setState(() => _nearbyIds = ids);
      return true;
    } catch (_) {
      explain('مقدرناش نحدد موقعك، جرّب تاني',
          'Position introuvable, réessayez',
          'Could not determine your location, try again');
      return false;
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
        categoryId: _categoryFilterId,
        query: _query.text.trim(),
        minPrice: _filterPrice ? _priceRange.start : null,
        maxPrice: _filterPrice ? _priceRange.end : null,
        sort: _sort,
        governorate: _governorate,
        city: _city,
        audience: _audience,
        saleType: _saleType,
        condition: _condition,
        size: _size,
        brand: _brand,
        colour: _colour,
        // A wider first page when nearby is on, so the intersection
        // with the nearest ids is not limited to 20 results.
        limit: _nearbyOnly ? 60 : 20,
        offset: append ? _rawProducts.length : 0,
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
      _refreshAuctions();
      setState(() {
        if (append) {
          final existingIds = _rawProducts.map((product) => product.id).toSet();
          _rawProducts = [
            ..._rawProducts,
            ...page.products.where((product) => !existingIds.contains(product.id)),
          ];
        } else {
          _rawProducts = page.products;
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

  Future<void> _refreshAuctions() async {
    final auctions = await AuctionService().activeAuctionsByProductId();
    if (!mounted || auctions.isEmpty) return;
    setState(() => _auctionByProductId = auctions);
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
    final saved = await BuyerStateService().loadSavedSearches();
    if (!mounted) return;
    setState(() => _savedSearches = saved);
  }

  Future<void> _saveSearch() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    final list = await BuyerStateService().saveSearch(q);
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
    var condition = _condition;
    var size = _size;
    var brand = _brand;
    var colour = _colour;
    var categoryId = _categoryFilterId;
    var nearby = _nearbyOnly;
    var governorate = _governorate;
    var city = _city;
    var audience = _audience;
    var saleType = _saleType;
    final lang = Localizations.localeOf(context).languageCode;
    String t(String ar, String fr, String en) =>
        lang == 'ar' ? ar : lang == 'fr' ? fr : en;
    // Options come from the fetched results (plus the current selection,
    // so a chosen value never disappears from its own dropdown).
    final sizes = {..._sizeOptions, if (size != null) size}.toList()..sort();
    final brands = {..._brandOptions, if (brand != null) brand}.toList()
      ..sort();
    final colours = {..._colourOptions, if (colour != null) colour}.toList()
      ..sort();
    final categories = [..._categories]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    String colourLabel(String value) => ProductVariant(
          color: value,
          quantity: 0,
        ).colorLabel(lang);

    final result = await showModalBottomSheet<
        (RangeValues, bool, String, String?, String?, String?, String?,
            String?, bool, String?, String?, String?, String)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: SingleChildScrollView(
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
                DropdownButtonFormField<String?>(
                  initialValue: categoryId,
                  decoration: InputDecoration(
                    labelText: t('التصنيف', 'Catégorie', 'Category'),
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(t('كل التصنيفات', 'Toutes', 'All categories')),
                    ),
                    // Keep a preselected category selectable even before
                    // the category list arrives (or if it is hidden).
                    if (categoryId != null &&
                        !categories.any((c) => c.id == categoryId))
                      DropdownMenuItem<String?>(
                        value: categoryId,
                        child: Text(t('التصنيف الحالي', 'Catégorie actuelle',
                            'Current category')),
                      ),
                    for (final category in categories)
                      DropdownMenuItem<String?>(
                        value: category.id,
                        child: Text(category.nameFor(lang)),
                      ),
                  ],
                  onChanged: (v) => setSheetState(() => categoryId = v),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  initialValue: condition,
                  decoration: InputDecoration(
                    labelText: t('الحالة', 'État', 'Condition'),
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(t('الكل', 'Tous', 'Any')),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'new',
                      child: Text(t('جديد', 'Neuf', 'New')),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'used',
                      child: Text(t('مستعمل', 'Occasion', 'Used')),
                    ),
                  ],
                  onChanged: (v) => setSheetState(() => condition = v),
                ),
                if (sizes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String?>(
                    initialValue: size,
                    decoration: InputDecoration(
                      labelText: t('المقاس', 'Taille', 'Size'),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(t('الكل', 'Toutes', 'Any')),
                      ),
                      for (final value in sizes)
                        DropdownMenuItem<String?>(
                          value: value,
                          child: Text(value),
                        ),
                    ],
                    onChanged: (v) => setSheetState(() => size = v),
                  ),
                ],
                if (brands.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String?>(
                    initialValue: brand,
                    decoration: InputDecoration(
                      labelText: t('الماركة', 'Marque', 'Brand'),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(t('الكل', 'Toutes', 'Any')),
                      ),
                      for (final value in brands)
                        DropdownMenuItem<String?>(
                          value: value,
                          child: Text(value),
                        ),
                    ],
                    onChanged: (v) => setSheetState(() => brand = v),
                  ),
                ],
                if (colours.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String?>(
                    initialValue: colour,
                    decoration: InputDecoration(
                      labelText: t('اللون', 'Couleur', 'Colour'),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(t('الكل', 'Toutes', 'Any')),
                      ),
                      for (final value in colours)
                        DropdownMenuItem<String?>(
                          value: value,
                          child: Text(colourLabel(value)),
                        ),
                    ],
                    onChanged: (v) => setSheetState(() => colour = v),
                  ),
                ],

                DropdownButtonFormField<String?>(
                  initialValue: governorate,
                  decoration: InputDecoration(
                    labelText: t('المحافظة', 'Gouvernorat', 'Governorate'),
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(t('كل المحافظات', 'Tous', 'All governorates')),
                    ),
                    for (final gov in EgyptLocations.governorates)
                      DropdownMenuItem<String?>(
                        value: gov.nameAr,
                        child: Text(lang == 'ar' ? gov.nameAr : gov.nameEn),
                      ),
                  ],
                  onChanged: (v) => setSheetState(() {
                    governorate = v;
                    city = null;
                  }),
                ),
                if (governorate != null) ...[
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String?>(
                    initialValue: city,
                    decoration: InputDecoration(
                      labelText: t('المدينة', 'Ville', 'City'),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(t('كل المدن', 'Toutes', 'All cities')),
                      ),
                      for (final c in EgyptLocations.governorates
                          .firstWhere((g) => g.nameAr == governorate)
                          .cities)
                        DropdownMenuItem<String?>(
                          value: c.nameAr,
                          child: Text(lang == 'ar'
                              ? c.nameAr
                              : (c.nameEn ?? c.nameAr)),
                        ),
                    ],
                    onChanged: (v) => setSheetState(() => city = v),
                  ),
                ],
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  initialValue: audience,
                  decoration: InputDecoration(
                    labelText: t('جمهور الإعلان', 'Audience', 'Listing audience'),
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(t('الكل', 'Tous', 'Any')),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'women_only',
                      child: Text(t('للسيدات فقط', 'Femmes uniquement', 'Women only')),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'men_only',
                      child: Text(t('للرجال فقط', 'Hommes uniquement', 'Men only')),
                    ),
                    DropdownMenuItem<String?>(
                      value: 'all',
                      child: Text(t('للجميع', 'Tout le monde', 'Everyone')),
                    ),
                  ],
                  onChanged: (v) => setSheetState(() => audience = v),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: saleType,
                  decoration: InputDecoration(
                    labelText: t('نوع البيع', 'Type de vente', 'Sale type'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'all',
                      child: Text(t('الكل', 'Tous', 'All')),
                    ),
                    DropdownMenuItem(
                      value: 'buy_now',
                      child: Text(t('شراء فوري', 'Achat immédiat', 'Buy now')),
                    ),
                    DropdownMenuItem(
                      value: 'auction',
                      child: Text(t('مزاد', 'Enchère', 'Auction')),
                    ),
                    DropdownMenuItem(
                      value: 'ending_soon',
                      child: Text(t('مزاد بينتهي قريب', 'Enchère bientôt terminée', 'Auction ending soon')),
                    ),
                  ],
                  onChanged: (v) => setSheetState(() => saleType = v ?? 'all'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: nearby,
                  onChanged: (value) => setSheetState(() => nearby = value),
                  title: Text(t('القريب مني أولاً', 'Près de moi d’abord',
                      'Nearby first')),
                ),
                const SizedBox(height: 8),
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
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => setSheetState(() {
                          draft = const RangeValues(0, 100000);
                          enabled = false;
                          sort = 'relevance';
                          condition = null;
                          size = null;
                          brand = null;
                          colour = null;
                          categoryId = null;
                          nearby = false;
                          governorate = null;
                          city = null;
                          audience = null;
                          saleType = 'all';
                        }),
                        child: Text(t('مسح الكل', 'Tout effacer', 'Clear all')),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(sheetContext, (
                          draft,
                          enabled,
                          sort,
                          condition,
                          size,
                          brand,
                          colour,
                          categoryId,
                          nearby,
                          governorate,
                          city,
                          audience,
                          saleType,
                        )),
                        child: Text(AppStrings.of(context)!.applyPriceFilter),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    final nearbyWanted = result.$9;
    var nearbyOn = false;
    if (nearbyWanted) {
      nearbyOn = _nearbyOnly && _nearbyIds.isNotEmpty
          ? true
          : await _enableNearby();
      if (!mounted) return;
    }
    final categoryChanged = result.$8 != _categoryFilterId;
    final sortOrPriceChanged = result.$3 != _sort ||
        result.$2 != _filterPrice ||
        result.$1 != _priceRange ||
        result.$4 != _condition ||
        result.$5 != _size ||
        result.$6 != _brand ||
        result.$7 != _colour ||
        result.$10 != _governorate ||
        result.$11 != _city ||
        result.$12 != _audience ||
        result.$13 != _saleType;
    setState(() {
      _priceRange = result.$1;
      _filterPrice = result.$2;
      _sort = result.$3;
      _condition = result.$4;
      _size = result.$5;
      _brand = result.$6;
      _colour = result.$7;
      _categoryFilterId = result.$8;
      _governorate = result.$10;
      _city = result.$11;
      _audience = result.$12;
      _saleType = result.$13;
      _nearbyOnly = nearbyOn;
      if (!nearbyOn) _nearbyIds = [];
    });
    // Backend-backed inputs refetch; the rest filter what is loaded.
    if (categoryChanged || sortOrPriceChanged || nearbyOn != nearbyWanted ||
        (nearbyOn && _rawProducts.length < 60)) {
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
              onChanged: (value) {
                // Clearing the search text restores the full product list.
                if (value.trim().isEmpty) _load();
              },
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
                  label: Text(
                    '${switch (Localizations.localeOf(context).languageCode) {
                      'ar' => 'الفلاتر',
                      'fr' => 'Filtres',
                      _ => 'Filters',
                    }}${_activeFilterCount > 0 ? ' ($_activeFilterCount)' : ''}',
                  ),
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
                    : _visibleProducts.isEmpty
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
                                        _condition = null;
                                        _size = null;
                                        _brand = null;
                                        _colour = null;
                                        _categoryFilterId = null;
                                        _governorate = null;
                                        _city = null;
                                        _audience = null;
                                        _saleType = 'all';
                                        _nearbyOnly = false;
                                        _nearbyIds = [];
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
                            itemCount:
                                _visibleProducts.length + (_loadingMore ? 1 : 0),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                              childAspectRatio: 0.50,
                            ),
                            itemBuilder: (context, index) {
                              if (index >= _visibleProducts.length) {
                                return const Center(child: CircularProgressIndicator());
                              }
                              final product = _visibleProducts[index];
                              return ProductCard(
                                product: product,
                                isFavorite: _favoriteIds.contains(product.id),
                                auction: _auctionByProductId[product.id],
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
