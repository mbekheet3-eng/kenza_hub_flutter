import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/auction.dart';
import '../models/product.dart';
import '../config/feature_flags.dart';
import '../services/auction_service.dart';
import '../services/marketplace_service.dart';
import '../utils/auction_time.dart';
import '../utils/friendly_error.dart';
import '../utils/price_format.dart';
import 'product_detail_screen.dart';
import 'product_form_screen.dart';

/// Seller listing management: search, status filter, sorting, quick
/// actions (edit / hide-unhide / renew / copy / delete), per-product
/// views/favourites/offers, sales summary and low-stock alerts.
class MyProductsScreen extends StatefulWidget {
  const MyProductsScreen({super.key});

  @override
  State<MyProductsScreen> createState() => _MyProductsScreenState();
}

class _MyProductsScreenState extends State<MyProductsScreen> {
  final _service = MarketplaceService();
  final _search = TextEditingController();
  List<Product> _products = [];
  Map<String, ProductEngagement> _engagement = {};
  Map<String, ProductAuction> _auctions = {};
  Map<String, String> _reviewReasons = {};
  SellerStatsSummary _stats = const SellerStatsSummary();
  bool _loading = true;
  bool _extrasLoading = false;
  bool _failed = false;
  String? _errorMessage;
  int _loadGeneration = 0;
  String _statusFilter = 'all';
  String _sort = 'newest';
  String? _busyId;

  String get _lang => Localizations.localeOf(context).languageCode;
  String _t(String ar, String en, String fr) =>
      _lang == 'ar' ? ar : _lang == 'fr' ? fr : en;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    // Keep already-loaded products visible on refresh instead of
    // blanking the screen back to a spinner.
    setState(() {
      _loading = _products.isEmpty;
      _failed = false;
      _errorMessage = null;
    });
    List<Product> products;
    try {
      products = await _service
          .getMyProducts()
          .timeout(const Duration(seconds: 20));
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        // Only a first-load failure is a full-screen error; a failed
        // refresh keeps the list and says so precisely.
        if (_products.isEmpty) {
          _failed = true;
          _errorMessage = friendlyError(error, _lang,
              fallback: _t(
                  'تعذر تحميل منتجاتك. تأكد من الاتصال ودوس إعادة المحاولة.',
                  'Could not load your products. Check your connection and tap retry.',
                  'Impossible de charger vos produits. Vérifiez la connexion et réessayez.'));
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyError(error, _lang))),
          );
        }
      });
      return;
    }
    if (!mounted || generation != _loadGeneration) return;
    // Show the products immediately. Engagement counts, review reasons
    // and sales stats load in the background and fill in when ready —
    // they must never hold the whole screen hostage (that was the
    // endless spinner: one favorites request per product, no timeout).
    setState(() {
      _products = products;
      _loading = false;
      _extrasLoading = true;
    });
    try {
      final results = await Future.wait<dynamic>([
        _service
            .getMyProductEngagement(products.map((p) => p.id).toList())
            .timeout(const Duration(seconds: 15),
                onTimeout: () => <String, ProductEngagement>{}),
        _service.getMyProductReviewReasons().timeout(
            const Duration(seconds: 10),
            onTimeout: () => <String, String>{}),
        _service.getSellerStats().timeout(const Duration(seconds: 10),
            onTimeout: () => const SellerStatsSummary()),
        _loadAuctions(products).timeout(const Duration(seconds: 10),
            onTimeout: () => <String, ProductAuction>{}),
      ]);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _engagement = results[0] as Map<String, ProductEngagement>;
        _reviewReasons = results[1] as Map<String, String>;
        _stats = results[2] as SellerStatsSummary;
        _auctions = results[3] as Map<String, ProductAuction>;
      });
    } catch (_) {
      // Extras are best-effort; the product list above stays usable.
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _extrasLoading = false);
      }
    }
  }

  /// Best-effort full auction per product (follow-up stats, status,
  /// rejection reason, edit lock). The server lock is authoritative;
  /// this only labels and summarises the card.
  Future<Map<String, ProductAuction>> _loadAuctions(
      List<Product> products) async {
    if (!FeatureFlags.auctionsEnabled) return const {};
    final service = AuctionService();
    final entries = await Future.wait(products.map((product) async {
      try {
        final auction = await service.getProductAuction(product.id);
        return auction == null ? null : MapEntry(product.id, auction);
      } catch (_) {
        return null;
      }
    }));
    return Map.fromEntries(
        entries.whereType<MapEntry<String, ProductAuction>>());
  }

  String? _auctionChipLabel(String productId) =>
      switch (_auctions[productId]?.status) {
        'pending_review' => _t('مزاد قيد المراجعة', 'Auction in review',
            'Enchère en révision'),
        'active' => _t('مزاد شغال', 'Live auction', 'Enchère en cours'),
        'ended_won' =>
          _t('اتباع بالمزاد', 'Sold by auction', 'Vendu aux enchères'),
        'ended_no_sale' => _t('مزاد انتهى من غير بيع',
            'Auction ended without a sale', 'Enchère sans vente'),
        'ended_unpaid' => _t('مزاد انتهى من غير دفع',
            'Auction ended unpaid', 'Enchère impayée'),
        'rejected' => _t('المزاد مرفوض من الإدارة',
            'Auction rejected by admin', 'Enchère refusée'),
        'cancelled' =>
          _t('المزاد اتلغى', 'Auction cancelled', 'Enchère annulée'),
        _ => null,
      };

  bool _auctionLocks(String productId) => const {'pending_review', 'active'}
      .contains(_auctions[productId]?.status);

  /// Seller follow-up block: status, current/start price, bids,
  /// time left, reserve state (never its value), buy-now, watchers
  /// when provided, and the rejection reason when the backend
  /// exposes it (otherwise it lives in the rejection notification).
  Widget _auctionFollowUp(Product product) {
    final auction = _auctions[product.id];
    if (auction == null) return const SizedBox.shrink();
    final strings = AppStrings.of(context)!;
    final lines = <String>[
      if (auction.isActive || auction.pendingReview || auction.endedWon)
        auction.endedWon
            ? strings.auctionWinnerPrice(formatPrice(auction.displayPrice))
            : auction.bidCount == 0
                ? strings.auctionStartingPriceValue(
                    formatPrice(auction.displayPrice))
                : strings.auctionCurrentPriceValue(
                    formatPrice(auction.displayPrice)),
      '${strings.auctionBidCountLabel}: ${auction.bidCount}',
      if (auction.isActive)
        '${strings.auctionNextMinBidLabel}: ${formatPrice(auction.minNextBid)}',
      if (auction.isActive && !auction.settling)
        strings.auctionTimeLeftValue(formatAuctionTimeLeft(
          auction.timeLeft(DateTime.now()),
          strings: strings,
          languageCode: _lang,
        )),
      '${strings.auctionReserveLabel}: ${!auction.hasReserve ? strings.auctionNoReserve : auction.reserveMet ? strings.auctionReserveMetShort : strings.auctionReserveNotMetShort}',
      if (auction.buyNowPrice != null)
        '${strings.auctionBuyNowLabel}: ${auction.buyNowAvailable ? formatPrice(auction.buyNowPrice!) : strings.auctionBuyNowUnavailable}',
      if (auction.watchCount != null)
        strings.auctionWatchersCount(auction.watchCount!),
    ];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(strings.auctionSellerFollowUpTitle,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(lines.join(' • '),
              style: Theme.of(context).textTheme.bodySmall),
          if (auction.rejected) ...[
            const SizedBox(height: 4),
            Text(
              auction.reviewNote != null
                  ? strings.auctionRejectionReason(auction.reviewNote!)
                  : strings.auctionRejectionReasonInNotifications,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _skeletonRow() {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget box(double width, double height) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
          ),
        );
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            box(72, 72),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  box(double.infinity, 16),
                  const SizedBox(height: 8),
                  box(140, 14),
                  const SizedBox(height: 8),
                  box(90, 14),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Product> get _visible {
    final query = _search.text.trim().toLowerCase();
    final list = _products.where((p) {
      if (_statusFilter == 'low_stock') {
        if (p.status == 'archived' || p.availableQuantity > 2) return false;
      } else if (_statusFilter != 'all' && p.status != _statusFilter) {
        return false;
      }
      return query.isEmpty ||
          p.title.toLowerCase().contains(query) ||
          p.description.toLowerCase().contains(query);
    }).toList();
    switch (_sort) {
      case 'oldest':
        list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      case 'price_asc':
        list.sort((a, b) => a.price.compareTo(b.price));
      case 'price_desc':
        list.sort((a, b) => b.price.compareTo(a.price));
      case 'title':
        list.sort((a, b) => a.title.compareTo(b.title));
      default:
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return list;
  }

  List<Product> get _lowStock => _products
      .where((p) => p.status != 'archived' && p.availableQuantity <= 2)
      .toList();

  String _statusLabel(Product p) => switch (p.status) {
        'published' => _t('منشور', 'Published', 'Publié'),
        'draft' => _t('قيد المراجعة / لم يُنشر بعد',
            'In review / not published yet', 'En révision / non publié'),
        'archived' => _t('مخفي', 'Hidden', 'Masqué'),
        _ => p.status,
      };

  Future<void> _run(String id, Future<void> Function() action,
      {String? success}) async {
    setState(() => _busyId = id);
    try {
      await action();
      if (!mounted) return;
      if (success != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(success)));
      }
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(error, _lang))),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _confirmDelete(Product product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('حذف الإعلان؟', 'Delete listing?', 'Supprimer ?')),
        content: Text(_t(
          'سيتم حذف «${product.title}». لو له طلبات أو عروض سابقة هيتأرشف بدل الحذف عشان السجلات تفضل موجودة.',
          '"${product.title}" will be deleted. If it has past orders or offers it will be archived instead so records stay intact.',
          '« ${product.title} » sera supprimé, ou archivé s’il a un historique.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('إلغاء', 'Cancel', 'Annuler')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_t('حذف', 'Delete', 'Supprimer')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(product.id, () async {
      final archived = await _service.deleteProduct(product.id);
      if (mounted && archived) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_t(
            'الإعلان له سجل سابق، فاتأرشف واختفى من العرض بدل الحذف النهائي.',
            'This listing has history, so it was archived and hidden instead of fully deleted.',
            'Annonce archivée car elle a un historique.',
          )),
        ));
      }
    });
  }

  Widget _statChip(IconData icon, String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Icon(icon, size: 20),
          const SizedBox(height: 4),
          Text(value,
              style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _productCard(Product product) {
    final engagement = _engagement[product.id];
    final busy = _busyId == product.id;
    final reason = _reviewReasons[product.id];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: product.primaryImage == null
                      ? Container(
                          width: 72,
                          height: 72,
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: const Icon(Icons.image_outlined),
                        )
                      : Image.network(
                          product.primaryImage!,
                          width: 72,
                          height: 72,
                          fit: BoxFit.cover,
                          cacheWidth: 216,
                          errorBuilder: (_, __, ___) => const SizedBox(
                            width: 72,
                            height: 72,
                            child: Icon(Icons.broken_image_outlined),
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(product.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(
                        _auctions[product.id] != null &&
                                (_auctions[product.id]!.isActive ||
                                    _auctions[product.id]!.pendingReview ||
                                    _auctions[product.id]!.endedWon)
                            ? '${_t('مزاد', 'Auction', 'Enchère')}: ${formatPrice(_auctions[product.id]!.displayPrice)}'
                                ' • ${_statusLabel(product)}'
                            : '${product.price.toStringAsFixed(0)} ${_t('جنيه', 'EGP', 'EGP')}'
                                ' • ${_statusLabel(product)}'
                                ' • ${_t('الكمية', 'Qty', 'Qté')} ${product.availableQuantity}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (_auctionChipLabel(product.id) != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Chip(
                            avatar: const Icon(Icons.gavel_outlined,
                                size: 16),
                            label: Text(_auctionChipLabel(product.id)!),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      if (product.availableQuantity <= 2 &&
                          product.status != 'archived')
                        Text(
                          _t('تنبيه: المخزون قرب يخلص',
                              'Low stock warning', 'Stock faible'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      if (engagement != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 12,
                            children: [
                              if (engagement.views != null)
                                _count(Icons.visibility_outlined,
                                    engagement.views!),
                              _count(Icons.favorite_border,
                                  engagement.favorites),
                              _count(Icons.local_offer_outlined,
                                  engagement.offers),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            _auctionFollowUp(product),
            if (product.status == 'draft') ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  reason != null
                      ? _t(
                          'الإعلان لم يُنشر. سبب الرفض: $reason\nعدّله وابعتُه للمراجعة تاني، وهيوصلك إشعار داخل التطبيق عند النشر أو الرفض.',
                          'Not published. Rejection reason: $reason\nEdit it and resubmit for review; you will get an in-app notification when it is published or rejected.',
                          'Non publié. Motif : $reason\nModifiez-le et resoumettez-le ; vous serez notifié dans l’application.',
                        )
                      : _t(
                          'الإعلان قيد مراجعة الصور والبيانات قبل النشر عشان نتأكد إنه مطابق لسياسات كنزا. لو اتنشر أو اترفض هيوصلك إشعار داخل التطبيق، ولو اترفض هيظهر السبب هنا.',
                          'This listing is being reviewed (photos and details) before publishing to check it follows Kanza policies. You will get an in-app notification when it is published or rejected, and any rejection reason will show here.',
                          'Cette annonce est en cours de révision avant publication. Vous serez notifié dans l’application, et tout motif de refus s’affichera ici.',
                        ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  ProductDetailScreen(productId: product.id),
                            ),
                          );
                          if (mounted) _load();
                        },
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(_t('فتح', 'Open', 'Ouvrir')),
                ),
                TextButton.icon(
                  onPressed: busy || _auctionLocks(product.id)
                      ? null
                      : () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  ProductFormScreen(product: product),
                            ),
                          );
                          if (mounted) _load();
                        },
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text(_t('تعديل', 'Edit', 'Modifier')),
                ),
                if (product.status == 'published')
                  TextButton.icon(
                    onPressed: busy
                        ? null
                        : () => _run(
                              product.id,
                              () => _service.setMyProductStatus(
                                  product.id, 'archived'),
                              success: _t('تم إخفاء الإعلان',
                                  'Listing hidden', 'Annonce masquée'),
                            ),
                    icon: const Icon(Icons.visibility_off_outlined,
                        size: 18),
                    label: Text(_t('إخفاء', 'Hide', 'Masquer')),
                  ),
                if (product.status == 'archived')
                  TextButton.icon(
                    onPressed: busy
                        ? null
                        : () => _run(
                              product.id,
                              () => _service.setMyProductStatus(
                                  product.id, 'published'),
                              success: _t('تم إظهار الإعلان',
                                  'Listing shown', 'Annonce affichée'),
                            ),
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    label: Text(_t('إظهار', 'Unhide', 'Afficher')),
                  ),
                if (product.status != 'draft')
                  TextButton.icon(
                    onPressed: busy
                        ? null
                        : () => _run(
                              product.id,
                              () => _service.renewProduct(product),
                              success: _t(
                                  'تم تجديد الإعلان ورفعه في الأحدث',
                                  'Listing renewed to the top',
                                  'Annonce renouvelée'),
                            ),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(_t('تجديد', 'Renew', 'Renouveler')),
                  ),
                TextButton.icon(
                  onPressed: busy
                      ? null
                      : () => _run(
                            product.id,
                            () async =>
                                _service.copyProductAsDraft(product),
                            success: _t(
                                'اتعملت نسخة مسودة — عدّلها وانشرها',
                                'Draft copy created — edit and publish it',
                                'Copie en brouillon créée'),
                          ),
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  label: Text(_t('نسخ', 'Copy', 'Copier')),
                ),
                TextButton.icon(
                  onPressed: busy || _auctionLocks(product.id)
                      ? null
                      : () => _confirmDelete(product),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text(_t('حذف', 'Delete', 'Supprimer')),
                ),
                if (busy)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _count(IconData icon, int value) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 4),
          Text('$value', style: const TextStyle(fontSize: 12)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    final visible = _visible;
    final lowStock = _lowStock;
    return Scaffold(
      appBar: AppBar(title: Text(strings.myProductsTitle)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  for (var i = 0; i < 5; i++) _skeletonRow(),
                ],
              )
            : _failed
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 180),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            _errorMessage ?? strings.profileLoadError,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: FilledButton(
                          onPressed: _load,
                          child: Text(strings.retryAction),
                        ),
                      ),
                    ],
                  )
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_extrasLoading) ...[
                        const LinearProgressIndicator(minHeight: 2),
                        const SizedBox(height: 10),
                      ],
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              vertical: 14, horizontal: 8),
                          child: Row(
                            children: [
                              _statChip(
                                Icons.shopping_bag_outlined,
                                _t('مبيعات', 'Sales', 'Ventes'),
                                '${_stats.soldCount}',
                              ),
                              _statChip(
                                Icons.payments_outlined,
                                _t('إيرادات', 'Revenue', 'Revenus'),
                                '${_stats.revenue.toStringAsFixed(0)} ${_t('ج', 'EGP', 'EGP')}',
                              ),
                              _statChip(
                                Icons.pending_actions_outlined,
                                _t('طلبات منتظرة', 'Pending orders',
                                    'Commandes en attente'),
                                '${_stats.pendingOrders}',
                              ),
                              _statChip(
                                Icons.local_offer_outlined,
                                _t('عروض منتظرة', 'Pending offers',
                                    'Offres en attente'),
                                '${_stats.pendingOffers}',
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (lowStock.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _t(
                                  'تنبيه مخزون منخفض (${lowStock.length})',
                                  'Low-stock alert (${lowStock.length})',
                                  'Alerte stock faible (${lowStock.length})',
                                ),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color:
                                      Theme.of(context).colorScheme.error,
                                ),
                              ),
                              const SizedBox(height: 4),
                              for (final p in lowStock.take(5))
                                Text(
                                  '• ${p.title} — ${_t('المتبقي', 'left', 'restant')} ${p.availableQuantity}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: _t('ابحث في منتجاتك',
                              'Search your products', 'Rechercher'),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final entry in [
                              ('all', _t('الكل', 'All', 'Tout')),
                              (
                                'published',
                                _t('منشور', 'Published', 'Publié')
                              ),
                              (
                                'draft',
                                _t('قيد المراجعة', 'In review',
                                    'En révision')
                              ),
                              (
                                'archived',
                                _t('مخفي', 'Hidden', 'Masqué')
                              ),
                              (
                                'low_stock',
                                _t('مخزون منخفض', 'Low stock',
                                    'Stock faible')
                              ),
                            ])
                              Padding(
                                padding:
                                    const EdgeInsetsDirectional.only(end: 8),
                                child: ChoiceChip(
                                  label: Text(entry.$2),
                                  selected: _statusFilter == entry.$1,
                                  onSelected: (_) => setState(
                                      () => _statusFilter = entry.$1),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(_t('الترتيب:', 'Sort:', 'Trier :')),
                          const SizedBox(width: 8),
                          DropdownButton<String>(
                            value: _sort,
                            onChanged: (value) =>
                                setState(() => _sort = value ?? 'newest'),
                            items: [
                              DropdownMenuItem(
                                value: 'newest',
                                child: Text(_t('الأحدث', 'Newest',
                                    'Plus récents')),
                              ),
                              DropdownMenuItem(
                                value: 'oldest',
                                child: Text(_t('الأقدم', 'Oldest',
                                    'Plus anciens')),
                              ),
                              DropdownMenuItem(
                                value: 'price_asc',
                                child: Text(_t('السعر: من الأقل',
                                    'Price: low to high', 'Prix croissant')),
                              ),
                              DropdownMenuItem(
                                value: 'price_desc',
                                child: Text(_t('السعر: من الأعلى',
                                    'Price: high to low',
                                    'Prix décroissant')),
                              ),
                              DropdownMenuItem(
                                value: 'title',
                                child: Text(
                                    _t('الاسم', 'Title', 'Titre')),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_products.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 120),
                          child: Center(
                              child: Text(strings.myProductsEmpty)),
                        )
                      else if (visible.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 80),
                          child: Center(
                            child: Text(_t(
                              'لا توجد منتجات مطابقة للبحث أو الفلتر',
                              'No products match your search or filter',
                              'Aucun produit ne correspond',
                            )),
                          ),
                        )
                      else
                        for (final product in visible)
                          _productCard(product),
                    ],
                  ),
      ),
    );
  }
}
