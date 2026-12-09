import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/category.dart';
import '../services/marketplace_service.dart';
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

String _miscellaneousSubtitle(String languageCode) {
  switch (languageCode) {
    case 'ar':
      return 'متنوع: ملابس، أحذية، ألعاب، كتب وأكثر';
    case 'fr':
      return 'Divers : vêtements, chaussures, jouets, livres et plus';
    default:
      return 'Mixed: clothes, shoes, toys, books and more';
  }
}

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  // Clothes and shoes split into Women / Men / Kids tiles (Vinted-style);
  // the other roots stay as single tiles.
  static const _discoverCategoryOrder = [
    'clothes-women',
    'clothes-men',
    'clothes-kids',
    'shoes-women',
    'shoes-men',
    'shoes-kids',
    'children-supplies',
    'home-supplies',
    'miscellaneous',
  ];

  final _service = MarketplaceService();
  List<Category> _categories = [];
  bool _loading = true;
  String? _error;
  // Null means counts are unavailable; in that case keep every store card visible.
  Map<String, int>? _storeCounts;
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
      // Best-effort counts: if the count query fails, preserve the old behavior.
      Map<String, int>? storeCounts;
      try {
        storeCounts = await _service.getActiveStoreCountsByType();
      } catch (_) {
        storeCounts = null;
      }
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _storeCounts = storeCounts;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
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

  String _storeName(String key, String languageCode) {
    if (languageCode == 'ar') {
      switch (key) {
        case 'wekala':
          return 'سوق الوكالة';
        case 'social':
          return 'متاجر أونلاين';
        case 'stock':
          return 'كنزا ستوك';
        default:
          return 'متاجر محلية';
      }
    }
    if (languageCode == 'fr') {
      switch (key) {
        case 'wekala':
          return 'Marché Wekala';
        case 'social':
          return 'Boutiques en ligne';
        case 'stock':
          return 'Stock Kenza';
        default:
          return 'Boutiques locales';
      }
    }
    switch (key) {
      case 'wekala':
        return 'Wekala Markets';
      case 'social':
        return 'Online Stores';
      case 'stock':
        return 'Kenza Stock';
      default:
        return 'Local Stores';
    }
  }

  List<({String imageAsset, String title, String storeType})>
      _storeCardConfigs(String languageCode) {
    return [
      (
        imageAsset: 'assets/icons/1000206209.png',
        title: _storeName('wekala', languageCode),
        storeType: 'wekala_markets',
      ),
      (
        imageAsset: 'assets/icons/1000206206.png',
        title: _storeName('social', languageCode),
        storeType: 'social_stores',
      ),
      (
        imageAsset: 'assets/icons/1000206208.png',
        title: _storeName('stock', languageCode),
        storeType: 'kenza_stock',
      ),
      (
        imageAsset: 'assets/icons/1000206207.png',
        title: _storeName('local', languageCode),
        storeType: 'local_brands',
      ),
    ];
  }

  String _sectionTitle(String slug, String languageCode) {
    switch (slug) {
      case 'clothes':
        return languageCode == 'ar'
            ? 'ملابس'
            : languageCode == 'fr'
                ? 'Vêtements'
                : 'Clothes';
      case 'shoes':
        return languageCode == 'ar'
            ? 'أحذية'
            : languageCode == 'fr'
                ? 'Chaussures'
                : 'Shoes';
      default:
        return '';
    }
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
    // Keep clothes together and shoes together, each under its own clear
    // section heading, instead of mixing their Women/Men/Kids tiles in one
    // two-column grid.
    final clothesCategories = gridCategories
        .where((category) => category.slug.startsWith('clothes-'))
        .toList();
    final shoesCategories = gridCategories
        .where((category) => category.slug.startsWith('shoes-'))
        .toList();
    final otherCategories = gridCategories
        .where((category) =>
            !category.slug.startsWith('clothes-') &&
            !category.slug.startsWith('shoes-'))
        .toList();
    // Store cards with no active stores are hidden; the card reappears
    // automatically once a store of that type registers.
    // Hide store cards that have no active stores; they reappear automatically
    // when a store of that type registers. If counts failed, show all cards.
    final storeCards = _storeCardConfigs(languageCode)
        .where((card) =>
            _storeCounts == null || (_storeCounts![card.storeType] ?? 0) > 0)
        .map(
          (card) => _DiscoverStoreCard(
            imageAsset: card.imageAsset,
            title: card.title,
            onTap: () => _openStoreDirectory(
              storeType: card.storeType,
              title: card.title,
            ),
          ),
        )
        .toList();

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
                      if (clothesCategories.isNotEmpty) ...[
                        _sectionHeader(
                          context,
                          _sectionTitle('clothes', languageCode),
                        ),
                        _categoryGrid(
                          clothesCategories,
                          languageCode,
                          crossAxisCount: 3,
                          compact: true,
                        ),
                      ],
                      if (shoesCategories.isNotEmpty) ...[
                        _sectionHeader(
                          context,
                          _sectionTitle('shoes', languageCode),
                        ),
                        _categoryGrid(
                          shoesCategories,
                          languageCode,
                          crossAxisCount: 3,
                          compact: true,
                        ),
                      ],
                      if (otherCategories.isNotEmpty) ...[
                        _sectionHeader(
                          context,
                          strings.discoverCategoriesTitle,
                        ),
                        _categoryGrid(
                          otherCategories,
                          languageCode,
                          crossAxisCount: 2,
                        ),
                      ],
                      if (storeCards.isNotEmpty)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                          sliver: SliverGrid(
                            delegate: SliverChildListDelegate(storeCards),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                              childAspectRatio: 1.05,
                            ),
                          ),
                        ),
                      if (miscellaneousCategory != null)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding:
                                const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            child: _DiscoverWideCategoryCard(
                              category: miscellaneousCategory,
                              languageCode: languageCode,
                              imageAsset: _categoryImageForSlug(
                                  miscellaneousCategory.slug),
                              subtitle:
                                  _miscellaneousSubtitle(languageCode),
                              onTap: () =>
                                  _openCategory(miscellaneousCategory),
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

class _DiscoverWideCategoryCard extends StatelessWidget {
  const _DiscoverWideCategoryCard({
    required this.category,
    required this.languageCode,
    required this.imageAsset,
    required this.subtitle,
    required this.onTap,
  });

  final Category category;
  final String languageCode;
  final String imageAsset;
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
                  color: _categoryBackgroundForSlug(category.slug),
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                child: Image.asset(
                  imageAsset,
                  width: _discoverIconImageSize,
                  height: _discoverIconImageSize,
                  fit: BoxFit.contain,
                  // The 3D asset is uploaded to the repo separately; fall
                  // back to the clean icon until it lands.
                  errorBuilder: (context, error, stackTrace) =>
                      const Icon(Icons.widgets_rounded, size: 64),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.nameFor(languageCode),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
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

class _DiscoverStoreCard extends StatelessWidget {
  const _DiscoverStoreCard({
    required this.imageAsset,
    required this.title,
    this.onTap,
  });

  final String imageAsset;
  final String title;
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
              SizedBox(
                width: _discoverIconBoxSize,
                height: _discoverIconBoxSize,
                child: Center(
                  child: Image.asset(
                    imageAsset,
                    width: _discoverIconImageSize,
                    height: _discoverIconImageSize,
                    fit: BoxFit.contain,
                  ),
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

class _CategoryLevelScreen extends StatelessWidget {
  const _CategoryLevelScreen({
    required this.title,
    required this.categories,
    required this.parentId,
  });

  final String title;
  final List<Category> categories;
  final String parentId;

  List<Category> _childrenOf(String id) => categories
      .where((category) => category.parentId == id)
      .toList()
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  @override
  Widget build(BuildContext context) {
    final languageCode = Localizations.localeOf(context).languageCode;
    final children = _childrenOf(parentId);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.grid_view_rounded)),
            title: Text('$title — ${AppStrings.of(context)!.allProducts}'),
            trailing: const Icon(Icons.chevron_right),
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
  });

  final Category category;
  final String languageCode;
  final bool hasChildren;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      // Subcategory rows intentionally have no repeated generic icon.
      // Keep the category names and navigation clear and uncluttered.
      title: Text(category.nameFor(languageCode)),
      trailing: Icon(
        hasChildren
            ? Icons.chevron_right_rounded
            : Icons.arrow_forward_ios_rounded,
        size: hasChildren ? 24 : 16,
      ),
      onTap: onTap,
    );
  }
}
