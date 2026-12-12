import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../utils/friendly_error.dart';
import '../models/product.dart';
import '../services/marketplace_service.dart';
import '../widgets/product_card.dart';
import 'product_detail_screen.dart';

class StoreDirectoryScreen extends StatefulWidget {
  const StoreDirectoryScreen({
    super.key,
    required this.storeType,
    required this.title,
  });

  final String storeType;
  final String title;

  @override
  State<StoreDirectoryScreen> createState() => _StoreDirectoryScreenState();
}

class _StoreDirectoryScreenState extends State<StoreDirectoryScreen> {
  late final _service = MarketplaceService();
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _stores = [];

  @override
  void initState() {
    super.initState();
    // The gateway screen (storeType == 'all') only shows the four store-type
    // entry cards; stores load after the user picks a type.
    if (widget.storeType == 'all') {
      _loading = false;
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stores = await _service.getActiveStoresByType(widget.storeType);
      if (!mounted) return;
      setState(() => _stores = stores);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = friendlyError(
            error,
            Localizations.localeOf(context).languageCode,
          ),
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: widget.storeType == 'all'
          ? _gateway(context)
          : RefreshIndicator(
              onRefresh: _load,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? ListView(
                      children: [
                        const SizedBox(height: 100),
                        Center(child: Text(strings.homeProductsLoadError)),
                        const SizedBox(height: 8),
                        Center(
                          child: Text(_error!, textAlign: TextAlign.center),
                        ),
                        Center(
                          child: TextButton(
                            onPressed: _load,
                            child: Text(strings.retryAction),
                          ),
                        ),
                      ],
                    )
                  : _stores.isEmpty
                  ? ListView(
                      children: [
                        const SizedBox(height: 140),
                        Center(child: Text(strings.noPublishedProducts)),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                      children: [
                        for (final store in _stores) ...[
                          _storeCard(context, store, strings),
                          const SizedBox(height: 14),
                        ],
                      ],
                    ),
            ),
    );
  }

  Widget _gateway(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final entries = <(String, String, String, String)>[
      (
        'wekala_markets',
        'assets/images/market_wekala.webp',
        lang == 'ar'
            ? 'سوق الوكالة'
            : lang == 'fr'
            ? 'Souk Wekala'
            : 'Wekala Market',
        lang == 'ar'
            ? 'متاجر سوق الوكالة'
            : lang == 'fr'
            ? 'Boutiques du souk Wekala'
            : 'Wekala market stores',
      ),
      (
        'social_stores',
        'assets/images/market_online.webp',
        lang == 'ar'
            ? 'متاجر أونلاين'
            : lang == 'fr'
            ? 'Boutiques en ligne'
            : 'Online Stores',
        lang == 'ar'
            ? 'متاجر بتبيع أونلاين'
            : lang == 'fr'
            ? 'Boutiques qui vendent en ligne'
            : 'Stores selling online',
      ),
      (
        'local_brands',
        'assets/images/market_local.webp',
        lang == 'ar'
            ? 'متاجر محلية'
            : lang == 'fr'
            ? 'Boutiques locales'
            : 'Local Stores',
        lang == 'ar'
            ? 'متاجر قريبة منك'
            : lang == 'fr'
            ? 'Boutiques près de chez vous'
            : 'Stores near you',
      ),
      (
        'kenza_stock',
        'assets/images/market_stock.webp',
        lang == 'ar'
            ? 'متاجر استوك'
            : lang == 'fr'
            ? 'Boutiques stock'
            : 'Stock Stores',
        lang == 'ar'
            ? 'متاجر الاستوك والتصفيات'
            : lang == 'fr'
            ? 'Stock et déstockage'
            : 'Stock and clearance stores',
      ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        for (final (type, image, label, subtitle) in entries) ...[
          Card(
            clipBehavior: Clip.antiAlias,
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      StoreDirectoryScreen(storeType: type, title: label),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 2.2,
                    child: Image.asset(
                      image,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => ColoredBox(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.storefront_outlined, size: 40),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 4),
                              Text(subtitle),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_left),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }

  Widget _storeCard(
    BuildContext context,
    Map<String, dynamic> store,
    AppStrings strings,
  ) {
    final logo = store['logo_url'] as String?;
    final banner = store['banner_url'] as String?;
    final name = store['store_name'] as String? ?? '';
    final desc = (store['description'] as String?)?.trim();
    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => StorefrontScreen(store: store)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                if (banner != null && banner.isNotEmpty)
                  AspectRatio(
                    aspectRatio: 3,
                    child: Image.network(
                      banner,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        height: 90,
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                      ),
                    ),
                  )
                else
                  Container(
                    height: 90,
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    child: const Icon(Icons.storefront_outlined, size: 40),
                  ),
                PositionedDirectional(
                  start: 16,
                  bottom: -28,
                  child: CircleAvatar(
                    radius: 30,
                    backgroundColor: Theme.of(context).colorScheme.surface,
                    child: CircleAvatar(
                      radius: 27,
                      backgroundImage: logo == null || logo.isEmpty
                          ? null
                          : NetworkImage(logo),
                      child: logo == null || logo.isEmpty
                          ? Text(
                              name.isEmpty ? 'ك' : name.characters.first,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 36, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          desc?.isNotEmpty == true
                              ? desc!
                              : strings.sellerOnKenza,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_left),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StorefrontScreen extends StatefulWidget {
  const StorefrontScreen({super.key, required this.store});

  final Map<String, dynamic> store;

  @override
  State<StorefrontScreen> createState() => _StorefrontScreenState();
}

class _StorefrontScreenState extends State<StorefrontScreen> {
  late final _service = MarketplaceService();
  bool _loading = true;
  String? _error;
  List<Product> _products = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final products = await _service.getPublishedProductsBySeller(
        widget.store['owner_id'] as String,
      );
      if (!mounted) return;
      setState(() => _products = products);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = friendlyError(
            error,
            Localizations.localeOf(context).languageCode,
          ),
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    final logo = widget.store['logo_url'] as String?;
    final banner = widget.store['banner_url'] as String?;
    final description = (widget.store['description'] as String?)?.trim() ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(widget.store['store_name'] as String? ?? '')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (banner != null && banner.isNotEmpty)
                    AspectRatio(
                      aspectRatio: 3,
                      child: Image.network(
                        banner,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const SizedBox(height: 12),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 34,
                          backgroundImage: logo == null || logo.isEmpty
                              ? null
                              : NetworkImage(logo),
                          child: logo == null || logo.isEmpty
                              ? const Icon(Icons.storefront_outlined, size: 30)
                              : null,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.store['store_name'] as String? ?? '',
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              if (description.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(description),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(strings.homeProductsLoadError),
                      TextButton(
                        onPressed: _load,
                        child: Text(strings.retryAction),
                      ),
                    ],
                  ),
                ),
              )
            else if (_products.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: Text(strings.noPublishedProducts)),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.50,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final product = _products[index];
                    return ProductCard(
                      product: product,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              ProductDetailScreen(productId: product.id),
                        ),
                      ),
                    );
                  }, childCount: _products.length),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
