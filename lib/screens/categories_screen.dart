import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../utils/friendly_error.dart';
import '../models/category.dart';
import '../config/feature_flags.dart';
import '../services/marketplace_service.dart';
import 'auctions_screen.dart';
import 'search_screen.dart';
import 'store_directory_screen.dart';

const double _discoverIconBoxSize = 88;
const double _discoverIconImageSize = 80;

Color _categoryBackgroundForSlug(String slug) {
  switch (slug) {
    case 'clothes':
    case 'clothes-women':
    case 'clothes-men':
    case 'clothes-kids':
      return const Color(0xFFFCE8E8);
    case 'shoes':
    case 'shoes-women':
    case 'shoes-men':
    case 'shoes-kids':
      return const Color(0xFFE7F0FF);
    case 'children-supplies':
      return const Color(0xFFE8F5E9);
    case 'home-supplies':
      return const Color(0xFFFFF1D6);
    case 'miscellaneous':
      return const Color(0xFFEDE7F6);
    default:
      return const Color(0xFFF1EAFE);
  }
}

String _categoryImageForSlug(String slug) {
  switch (slug) {
    case 'clothes':
    case 'clothes-women':
    case 'clothes-men':
    case 'clothes-kids':
      return 'assets/icons/clothing.png';
    case 'shoes':
    case 'shoes-women':
    case 'shoes-men':
    case 'shoes-kids':
      return 'assets/icons/shoes.png';
    case 'children-supplies':
      return 'assets/icons/children_supplies.png';
    case 'home-supplies':
      return 'assets/icons/home_supplies.png';
    case 'miscellaneous':
      return 'assets/icons/miscellaneous.png';
    default:
      return 'assets/icons/clothing.png';
  }
}

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  // One tile per root category: tapping Clothes or Shoes opens its
  // Women / Men / Kids subcategories inside.
  static const _discoverCategoryOrder = [
    'clothes',
    'shoes',
    'children-supplies',
    'home-supplies',
    'miscellaneous',
  ];

  final _service = MarketplaceService();
  List<Category> _categories = [];
  bool _loading = true;
  String? _error;
  // Null means counts are unavailable; in that case keep every store card visible.
  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final categories = await _service.getCategories();
      if (!mounted) return;
      setState(() {
        _categories = categories;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = friendlyError(error, Localizations.localeOf(context).languageCode));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Category> _childrenOf(String? parentId) => _categories
      .where((category) => category.parentId == parentId)
      .toList()
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  Future<void> _openCategory(Category category) async {
    final children = _childrenOf(category.id);
    if (children.isNotEmpty) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _CategoryLevelScreen(
            title: category.nameFor(Localizations.localeOf(context).languageCode),
            categories: _categories,
            parentId: category.id,
          ),
        ),
      );
      return;
    }
    _showProducts(category);
  }

  void _showProducts(Category category) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SearchScreen(categoryId: category.id)),
    );
  }

  Future<void> _openAllProducts() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SearchScreen()),
    );
  }

  Future<void> _openStoreDirectory({
    required String storeType,
    required String title,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StoreDirectoryScreen(storeType: storeType, title: title),
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
        child: Text(
          title,
          style: Theme.of(context)
              .textTheme
              .titleLarge
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
      ),
    );
  }

  Widget _categoryGrid(
    List<Category> categories,
    String languageCode, {
    required int crossAxisCount,
    bool compact = false,
  }) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final category = categories[index];
            return _DiscoverCategoryCard(
              category: category,
              languageCode: languageCode,
              imageAsset: _categoryImageForSlug(category.slug),
              compact: compact,
              onTap: () => _openCategory(category),
            );
          },
          childCount: categories.length,
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: compact ? 0.82 : 1.05,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    final languageCode = Localizations.localeOf(context).languageCode;
    final categoriesBySlug = {
      for (final category in _categories) category.slug: category,
    };
    final discoverCategories = _discoverCategoryOrder
        .map((slug) => categoriesBySlug[slug])
        .whereType<Category>()
        .toList();
    // Miscellaneous sits at the very bottom of the screen, full width with
    // its own 3D image, instead of breaking the category grid in the middle.
    final miscellaneousCategory = discoverCategories
        .where((category) => category.slug == 'miscellaneous')
        .firstOrNull;
    final gridCategories = discoverCategories
        .where((category) => category.slug != 'miscellaneous')
        .toList();
    // Store cards with no active stores are hidden; the card reappears
    // automatically once a store of that type registers.
    // Hide store cards that have no active stores; they reappear automatically
    // when a store of that type registers. If counts failed, show all cards.
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.discoverTitle),
        actions: [
          IconButton(
            tooltip: strings.searchProductHint,
            onPressed: _openAllProducts,
            icon: const Icon(Icons.search_rounded),
          ),
        ],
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
                        Text(strings.categoriesLoadScreenError),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _loadCategories,
                          child: Text(strings.retryAction),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadCategories,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      if (gridCategories.isNotEmpty) ...[
                        _sectionHeader(
                          context,
                          strings.discoverCategoriesTitle,
                        ),
                        _categoryGrid(
                          gridCategories,
                          languageCode,
                          crossAxisCount: 2,
                        ),
                      ],
                      // Kenza Vintage (محمد, 2026-12-13): old/rare pieces
                      // and collectibles live under miscellaneous hobbies;
                      // the card opens those subcategories under the
                      // Vintage name instead of duplicating products.
                      if (miscellaneousCategory != null)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                            child: AspectRatio(
                              aspectRatio: 2.15,
                              child: _DiscoverWideCard(
                                imageAsset:
                                    'assets/icons/discover_vintage.webp',
                                title: languageCode == 'ar'
                                    ? 'كنزا فينتاج'
                                    : 'Kenza Vintage',
                                subtitle: languageCode == 'ar'
                                    ? 'قطع قديمة ونادرة ومقتنيات تستحق الاقتناء'
                                    : languageCode == 'fr'
                                        ? 'Pièces anciennes, rares et de collection'
                                        : 'Old, rare pieces and collectibles',
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => _CategoryLevelScreen(
                                      title: languageCode == 'ar'
                                          ? 'كنزا فينتاج'
                                          : 'Kenza Vintage',
                                      categories: _categories,
                                      parentId: miscellaneousCategory.id,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (FeatureFlags.auctionsEnabled)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                            // Same height and 3D icon box as the section
                            // tiles around it (محمد, 2026-12-12): the old
                            // small list row was invisible among them.
                            // Full width so no half-row sits empty beside
                            // the stores/miscellaneous pair below.
                            child: AspectRatio(
                              aspectRatio: 2.15,
                              child: _DiscoverWideCard(
                                imageAsset: 'assets/icons/discover_auctions.webp',
                                title: strings.auctionsListTitle,
                                subtitle: strings.auctionsCollectiblesNote,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const AuctionsScreen(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: AspectRatio(
                                  aspectRatio: 1.05,
                                  child: _DiscoverStoreCard(
                                    imageAsset: 'assets/icons/discover_stores.webp',
                                    fillImage: true,
                                    title: languageCode == 'ar'
                                        ? 'المتاجر'
                                        : languageCode == 'fr'
                                            ? 'Boutiques'
                                            : 'Stores',
                                    backgroundColor: const Color(0xFFFCE8E8),
                                    onTap: () => _openStoreDirectory(
                                      storeType: 'all',
                                      title: languageCode == 'ar'
                                          ? 'المتاجر'
                                          : languageCode == 'fr'
                                              ? 'Boutiques'
                                              : 'Stores',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: AspectRatio(
                                  aspectRatio: 1.05,
                                  child: miscellaneousCategory == null
                                      ? const SizedBox.shrink()
                                      : _DiscoverStoreCard(
                                          imageAsset: _categoryImageForSlug(
                                              miscellaneousCategory.slug),
                                          title: languageCode == 'ar'
                                              ? 'متفرقات'
                                              : languageCode == 'fr'
                                                  ? 'Divers'
                                                  : 'Miscellaneous',
                                          backgroundColor:
                                              _categoryBackgroundForSlug(
                                                  miscellaneousCategory.slug),
                                          onTap: () => _openCategory(
                                              miscellaneousCategory),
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

class _DiscoverCategoryCard extends StatelessWidget {
  const _DiscoverCategoryCard({
    required this.category,
    required this.languageCode,
    required this.imageAsset,
    required this.onTap,
    this.compact = false,
  });

  final Category category;
  final String languageCode;
  final String imageAsset;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: compact ? 64 : _discoverIconBoxSize,
                height: compact ? 64 : _discoverIconBoxSize,
                decoration: BoxDecoration(
                  color: _categoryBackgroundForSlug(category.slug),
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                clipBehavior: Clip.antiAlias,
                // Fixed 3D icon per section (محمد, 2026-12-12): no
                // newest-product photos on Discover tiles.
                child: imageAsset.isEmpty
                    ? const Icon(Icons.widgets_rounded, size: 64)
                    : Image.asset(
                        imageAsset,
                        width: compact ? 58 : _discoverIconImageSize,
                        height: compact ? 58 : _discoverIconImageSize,
                        fit: BoxFit.contain,
                      ),
              ),
              const SizedBox(height: 9),
              // The name fits on one line (shrunk if needed) instead of
              // wrapping awkwardly mid-word on narrow cards.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  category.nameFor(languageCode),
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DiscoverStoreCard extends StatelessWidget {
  const _DiscoverStoreCard({
    required this.imageAsset,
    required this.title,
    required this.backgroundColor,
    this.fillImage = false,
    this.onTap,
  });

  final String imageAsset;
  final String title;
  final Color backgroundColor;

  /// True when the asset carries its own background (the stores 3D
  /// plate): fill the icon box instead of floating inside it.
  final bool fillImage;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: _discoverIconBoxSize,
                height: _discoverIconBoxSize,
                decoration: BoxDecoration(
                  color: backgroundColor,
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                clipBehavior: Clip.antiAlias,
                child: Image.asset(
                  imageAsset,
                  width: fillImage
                      ? _discoverIconBoxSize
                      : _discoverIconImageSize,
                  height: fillImage
                      ? _discoverIconBoxSize
                      : _discoverIconImageSize,
                  fit: fillImage ? BoxFit.cover : BoxFit.contain,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Wide entry on Discover (auctions, Kenza Vintage), sized and styled
/// like the section tiles: same card, same 88px icon box, same bold title.
class _DiscoverWideCard extends StatelessWidget {
  const _DiscoverWideCard({
    required this.imageAsset,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String imageAsset;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: _discoverIconBoxSize,
                height: _discoverIconBoxSize,
                decoration: BoxDecoration(
                  color: const Color(0xFFFCE8E8),
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                clipBehavior: Clip.antiAlias,
                child: Image.asset(
                  imageAsset,
                  width: _discoverIconBoxSize,
                  height: _discoverIconBoxSize,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryLevelScreen extends StatefulWidget {
  const _CategoryLevelScreen({
    required this.title,
    required this.categories,
    required this.parentId,
  });

  final String title;
  final List<Category> categories;
  final String parentId;

  @override
  State<_CategoryLevelScreen> createState() => _CategoryLevelScreenState();
}

class _CategoryLevelScreenState extends State<_CategoryLevelScreen> {
  Map<String, int> _counts = {};

  @override
  void initState() {
    super.initState();
    MarketplaceService().getPublishedProductCountsByCategory().then((counts) {
      if (mounted) setState(() => _counts = counts);
    }).catchError((_) {});
  }

  int _countFor(String id) {
    var total = _counts[id] ?? 0;
    for (final child in widget.categories.where((c) => c.parentId == id)) {
      total += _countFor(child.id);
    }
    return total;
  }

  List<Category> _childrenOf(String id) => widget.categories
      .where((category) => category.parentId == id)
      .toList()
    ..sort((a, b) {
      final byCount = _countFor(b.id).compareTo(_countFor(a.id));
      return byCount != 0 ? byCount : a.sortOrder.compareTo(b.sortOrder);
    });

  @override
  Widget build(BuildContext context) {
    final languageCode = Localizations.localeOf(context).languageCode;
    final title = widget.title;
    final parentId = widget.parentId;
    final categories = widget.categories;
    final children = _childrenOf(parentId);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.grid_view_rounded)),
            title: Text('$title — ${AppStrings.of(context)!.allProducts}'),
            trailing: Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SearchScreen(categoryId: parentId),
              ),
            ),
          ),
          const Divider(height: 1),
          ...children.map((category) {
            final hasChildren = _childrenOf(category.id).isNotEmpty;
            return _CategoryTile(
              count: _counts.isEmpty ? null : _countFor(category.id),
              category: category,
              languageCode: languageCode,
              hasChildren: hasChildren,
              onTap: () {
                if (hasChildren) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => _CategoryLevelScreen(
                        title: category.nameFor(languageCode),
                        categories: categories,
                        parentId: category.id,
                      ),
                    ),
                  );
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SearchScreen(categoryId: category.id),
                    ),
                  );
                }
              },
            );
          }),
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.languageCode,
    required this.hasChildren,
    required this.onTap,
    this.count,
  });

  final int? count;
  final Category category;
  final String languageCode;
  final bool hasChildren;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      // Subcategory rows intentionally have no repeated generic icon.
      // Keep the category names and navigation clear and uncluttered.
      title: Text(count == null
          ? category.nameFor(languageCode)
          : '${category.nameFor(languageCode)} ($count)'),
      trailing: Icon(
        Directionality.of(context) == TextDirection.rtl
            ? (hasChildren
                ? Icons.chevron_left_rounded
                : Icons.arrow_back_ios_new_rounded)
            : (hasChildren
                ? Icons.chevron_right_rounded
                : Icons.arrow_forward_ios_rounded),
        size: hasChildren ? 24 : 16,
      ),
      onTap: onTap,
    );
  }
}
