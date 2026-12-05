import 'package:material_ui/material_ui.dart';
import '../widgets/kenza_asset_icon.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../config/feature_flags.dart';
import '../l10n/app_strings.dart';

import '../widgets/member_avatar.dart';
import '../widgets/product_card.dart';

import '../models/product.dart';
import '../models/category.dart';
import '../services/favorites_service.dart';
import '../services/marketplace_service.dart';
import '../utils/price_format.dart';
import '../utils/relative_time.dart';
import 'product_form_screen.dart';
import 'conversation_screen.dart';
import '../services/marketplace_transaction_service.dart';
import 'login_screen.dart';
import 'delivery_address_screen.dart';
import 'seller_profile_screen.dart';

Widget _checkoutPriceLine(String label, String value, {bool bold = false}) {
  final style = bold
      ? const TextStyle(fontWeight: FontWeight.bold)
      : null;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: Text(label, style: style)),
        const SizedBox(width: 12),
        Text(value, style: style),
      ],
    ),
  );
}

class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({super.key, required this.productId});

  final String productId;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  final _service = MarketplaceService();
  final _transactionService = MarketplaceTransactionService();
  final _favoritesService = FavoritesService();
  late Future<Product> _product;
  late Future<List<Category>> _categories;
  late Future<Map<String, dynamic>?> _myRequestState;
  bool _isFavorite = false;
  bool _favoriteLoading = false;
  int _favoriteCount = 0;
  String? _selectedVariantId;
  int _selectedQuantity = 1;
  final Map<String, Future<Map<String, dynamic>?>> _publicMemberProfiles = {};

  AppStrings get _l10n => AppStrings.of(context)!;

  Future<Map<String, dynamic>?> _publicProfileFor(String memberId) {
    return _publicMemberProfiles.putIfAbsent(
      memberId,
      () => _service.getPublicMemberProfile(memberId),
    );
  }

  final Map<String, Future<Map<String, dynamic>>> _sellerDetails = {};

  Future<Map<String, dynamic>> _sellerDetailsFor(String sellerId) {
    return _sellerDetails.putIfAbsent(
      sellerId,
      () => _service.getSellerPublicDetails(sellerId),
    );
  }

  final Map<String, Future<Map<String, dynamic>>> _sellerCardData = {};

  /// Name, avatar and review summary for the seller card, loaded together.
  Future<Map<String, dynamic>> _sellerCardFor(String sellerId) {
    return _sellerCardData.putIfAbsent(sellerId, () async {
      final results = await Future.wait<dynamic>([
        _publicProfileFor(sellerId),
        _sellerDetailsFor(sellerId),
      ]);
      final profile = results[0] as Map<String, dynamic>?;
      final details = results[1] as Map<String, dynamic>;
      final summary = details['summary'] as Map<String, dynamic>?;
      final firstName = profile?['first_name'] as String?;
      return {
        'name': firstName?.trim().isNotEmpty == true ? firstName!.trim() : null,
        'avatar_url': profile?['avatar_url'] as String?,
        'average_rating': (summary?['average_rating'] as num?)?.toDouble(),
        'review_count': (summary?['review_count'] as num?)?.toInt() ?? 0,
      };
    });
  }

  /// Condition word for the meta line under the title (new/used only).
  String _conditionWord(String condition, String language) {
    if (condition == 'new') {
      return language == 'ar' ? 'جديد' : language == 'fr' ? 'Neuf' : 'New';
    }
    return language == 'ar' ? 'مستعمل' : language == 'fr' ? 'Occasion' : 'Used';
  }

  /// One-line meta under the title: size • condition • brand • uploaded time.
  String _metaLine(Product product, String language) {
    final parts = <String>[];
    final size = product.size?.trim();
    if (size != null && size.isNotEmpty) parts.add(size);
    if (product.condition != null) {
      parts.add(_conditionWord(product.condition!, language));
    }
    final brand = product.brand?.trim();
    if (brand != null && brand.isNotEmpty) parts.add(brand);
    parts.add(formatRelativeTime(product.createdAt, _l10n));
    return parts.join(' • ');
  }

  /// "Color / Size" label for the selected variant, as shown in the dropdown.
  String _variantLabel(ProductVariant variant, String language) {
    final color = variant.colorLabel(language);
    final size = variant.size;
    if (color.isNotEmpty && size != null && size.isNotEmpty) {
      return '$color / $size';
    }
    if (color.isNotEmpty) return color;
    return size ?? '';
  }

  /// Sticky bottom action bar: Make an offer + Buy now (non-owners only).
  Widget _stickyActionBar(
    Product product,
    ProductVariant? selectedVariant,
    int selectedQuantity,
  ) {
    final outOfStock = product.hasVariants &&
        (selectedVariant == null || selectedVariant.quantity == 0);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _makeOffer(product, variant: selectedVariant),
                icon: const Icon(Icons.local_offer_outlined),
                label: Text(_l10n.offerLabel),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: outOfStock
                    ? null
                    : () => _buy(
                          product,
                          variantId: selectedVariant?.id,
                          quantity: product.hasVariants ? selectedQuantity : 1,
                        ),
                icon: KenzaAssetIcon('assets/cart.png', size: 22, scale: 1.3),
                label: Text(_l10n.buyNowLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _product = _service.getProduct(widget.productId);
    _categories = _service.getCategories();
    _myRequestState = _transactionService.getMyProductRequestState(widget.productId);
    _loadFavoriteStatus();
  }

  void _reload() => setState(() {
        _product = _service.getProduct(widget.productId);
        _categories = _service.getCategories();
        _myRequestState = _transactionService.getMyProductRequestState(widget.productId);
      });

  Future<void> _loadFavoriteStatus() async {
    // The public count loads for everyone, including guests; it hides
    // when 0 or if the RPC fails. The toggle state is for signed-in
    // users only and never blocks the product details.
    final count = await _service.getFavoriteCount(widget.productId);
    if (mounted) setState(() => _favoriteCount = count);
    if (Supabase.instance.client.auth.currentUser == null) return;
    try {
      final ids = await _favoritesService.getFavoriteProductIds();
      if (mounted) setState(() => _isFavorite = ids.contains(widget.productId));
    } catch (_) {
      // Favorite status is optional; product details remain available.
    }
  }

  String _favoriteLabel() {
    final action = _isFavorite
        ? _l10n.removeFavoriteTooltip
        : _l10n.addFavoriteTooltip;
    return _favoriteCount > 0 ? '$action ($_favoriteCount)' : action;
  }

  Future<void> _toggleFavorite(Product product) async {
    if (!await _ensureLogin() || !mounted || _favoriteLoading) return;
    setState(() => _favoriteLoading = true);
    try {
      final favoriteIds = await _favoritesService.getFavoriteProductIds();
      final currentlyFavorite = favoriteIds.contains(product.id);
      if (currentlyFavorite) {
        await _favoritesService.removeFavorite(product.id);
      } else {
        await _favoritesService.addFavorite(product.id);
      }
      if (!mounted) return;
      setState(() {
        _isFavorite = !currentlyFavorite;
        // Keep the public count in sync with this user's toggle.
        if (currentlyFavorite) {
          if (_favoriteCount > 0) _favoriteCount--;
        } else {
          _favoriteCount++;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isFavorite ? _l10n.favoriteAddedToast : _l10n.favoriteRemoved),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_l10n.favoriteUpdateFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _favoriteLoading = false);
    }
  }

  Future<void> _shareProduct(Product product) async {
    final text = '${product.title}\n${formatPrice(product.price)}\nKenza';
    await SharePlus.instance.share(ShareParams(text: text));
  }

  Future<void> _edit(Product product) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ProductFormScreen(product: product)),
    );
    if (changed == true && mounted) _reload();
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_l10n.deleteProductConfirmTitle),
        content: Text(_l10n.deleteProductConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_l10n.cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_l10n.deleteLabel),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _service.deleteProduct(widget.productId);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${_l10n.deleteProductFailed}: $error')),
        );
      }
    }
  }


  Future<bool> _ensureLogin() async {
    if (Supabase.instance.client.auth.currentUser != null) return true;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
    return mounted && Supabase.instance.client.auth.currentUser != null;
  }

  Future<void> _buy(Product product, {String? variantId, int quantity = 1}) async {
    if (!await _ensureLogin() || !mounted) return;
    final language = Localizations.localeOf(context).languageCode;

    try {
      final hasPendingOffer = await _transactionService.hasPendingOffer(product.id);
      if (!mounted) return;
      if (hasPendingOffer) {
        final message = language == 'ar'
            ? 'عندك عرض قائم على المنتج ده. تابع حالة العرض قبل إرسال طلب شراء جديد.'
            : language == 'fr'
                ? 'Vous avez déjà une offre en attente. Consultez son statut avant de passer une commande.'
                : 'You already have a pending offer. Check its status before placing an order.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
        return;
      }
    } catch (_) {
      if (!mounted) return;
      final message = language == 'ar'
          ? 'تعذر التحقق من حالة العرض. حاول مرة أخرى قبل الشراء.'
          : language == 'fr'
              ? 'Impossible de vérifier le statut de votre offre. Réessayez avant d’acheter.'
              : 'Could not verify your offer status. Please try again before purchasing.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      return;
    }

    final fulfillment = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(language == 'ar' ? 'طريقة الاستلام' : language == 'fr' ? 'Mode de réception' : 'How would you like to receive it?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.local_shipping_outlined),
              title: Text(language == 'ar' ? 'شحن كنزة' : language == 'fr' ? 'Livraison Kenza' : 'Kenza shipping'),
              subtitle: Text(language == 'ar' ? 'توصيل للعنوان أو دفع نقدًا عند الاستلام' : language == 'fr' ? 'Livraison à domicile ou paiement à la réception' : 'Delivery to your address or cash on delivery'),
              onTap: () => Navigator.pop(dialogContext, 'kenza_shipping'),
            ),
            ListTile(
              leading: const Icon(Icons.storefront_outlined),
              title: Text(language == 'ar' ? 'استلام شخصي من البائع' : language == 'fr' ? 'Retrait chez le vendeur' : 'Personal pickup from seller'),
              subtitle: Text(language == 'ar' ? 'بدون شحن أو رسوم حماية' : language == 'fr' ? 'Sans livraison ni protection acheteur' : 'No shipping or buyer-protection fee'),
              onTap: () => Navigator.pop(dialogContext, 'personal_pickup'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(_l10n.backLabel)),
        ],
      ),
    );
    if (fulfillment == null || !mounted) return;

    Map<String, dynamic>? delivery;
    Map<String, dynamic>? pickup;
    try {
      if (fulfillment == 'kenza_shipping') {
        delivery = await Navigator.of(context).push<Map<String, dynamic>>(
          MaterialPageRoute(builder: (_) => const DeliveryAddressScreen()),
        );
        if (delivery == null || !mounted) return;
      } else {
        pickup = await _transactionService.getSellerPickupAddressForProduct(product.id);
        if (!mounted) return;
      }
    } catch (error) {
      if (!mounted) return;
      final message = language == 'ar'
          ? 'تعذر تجهيز طريقة الاستلام: ' + error.toString()
          : 'Could not prepare the selected pickup method: ' + error.toString();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      return;
    }

    var protectionSelected = false;
    var paymentMethod = fulfillment == 'personal_pickup' ? 'offline' : 'card';
    final itemTotal = product.price * quantity;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final shippingFee = fulfillment == 'kenza_shipping' ? 70.0 : 0.0;
          final protectionFee = protectionSelected ? itemTotal * 0.08 : 0.0;
          final total = itemTotal + protectionFee + shippingFee;
          final labels = language == 'ar'
              ? ['قيمة المنتجات', 'حماية المشتري (٨٪)', 'الشحن', 'الإجمالي']
              : language == 'fr'
                  ? ['Articles', 'Protection acheteur (8 %)', 'Livraison', 'Total']
                  : ['Items subtotal', 'Buyer protection (8%)', 'Shipping', 'Total'];
          return AlertDialog(
            title: Text(_l10n.confirmPurchaseTitle),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_l10n.purchaseConfirmMessage),
                  const SizedBox(height: 14),
                  if (fulfillment == 'personal_pickup') ...[
                    Text(language == 'ar' ? 'عنوان الاستلام من البائع' : language == 'fr' ? 'Adresse de retrait' : 'Seller pickup address',
                      style: Theme.of(dialogContext).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text((pickup?['address'] ?? '').toString()),
                    if (pickup?['landmark'] != null && pickup!['landmark'].toString().trim().isNotEmpty)
                      Text((language == 'ar' ? 'علامة مميزة: ' : 'Landmark: ') + pickup['landmark'].toString()),
                    if (pickup?['contact_phone'] != null && pickup!['contact_phone'].toString().trim().isNotEmpty)
                      Text((language == 'ar' ? 'هاتف التواصل: ' : 'Contact: ') + pickup['contact_phone'].toString()),
                    const SizedBox(height: 10),
                  ],
                  _checkoutPriceLine(labels[0], formatPrice(itemTotal)),
                  if (fulfillment == 'kenza_shipping' && protectionSelected)
                    _checkoutPriceLine(labels[1], formatPrice(protectionFee)),
                  if (fulfillment == 'kenza_shipping')
                    _checkoutPriceLine(labels[2], formatPrice(shippingFee)),
                  const Divider(height: 18),
                  _checkoutPriceLine(labels[3], formatPrice(total), bold: true),
                  if (fulfillment == 'kenza_shipping') ...[
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: protectionSelected,
                      onChanged: (value) => setDialogState(() => protectionSelected = value ?? false),
                      title: Text(language == 'ar' ? 'أريد تفعيل حماية المشتري – ٨٪' : language == 'fr' ? 'Activer la protection acheteur – 8 %' : 'Add buyer protection – 8%'),
                      subtitle: Text(language == 'ar'
                          ? 'تُحجز مستحقات البائع، ويمكنك الإبلاغ عن مخالفة خلال ٤٨ ساعة من تأكيد الاستلام.'
                          : language == 'fr'
                              ? 'Les fonds du vendeur sont retenus; vous pouvez signaler un problème dans les 48 heures suivant la réception.'
                              : 'Seller proceeds are held; report a mismatch within 48 hours after confirming receipt.'),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                    const Divider(height: 18),
                    Text(language == 'ar' ? 'طريقة الدفع' : language == 'fr' ? 'Mode de paiement' : 'Payment method',
                      style: Theme.of(dialogContext).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: 'card',
                      groupValue: paymentMethod,
                      onChanged: (value) => setDialogState(() => paymentMethod = value!),
                      title: Text(language == 'ar' ? 'دفع إلكتروني – بطاقة أو محفظة حسب البوابة' : language == 'fr' ? 'En ligne – carte ou portefeuille selon le prestataire' : 'Online – card or wallet, subject to provider support'),
                    ),
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: 'cash_on_delivery',
                      groupValue: paymentMethod,
                      onChanged: (value) => setDialogState(() => paymentMethod = value!),
                      title: Text(language == 'ar' ? 'الدفع نقدًا عند الاستلام' : language == 'fr' ? 'Paiement en espèces à la livraison' : 'Cash on delivery'),
                    ),
                  ] else ...[
                    Text(language == 'ar'
                        ? 'الاستلام الشخصي يتم بالاتفاق المباشر بينك وبين البائع، دون رسوم حماية أو شحن من كنزة.'
                        : language == 'fr'
                            ? 'Le retrait est organisé directement avec le vendeur, sans protection ni livraison Kenza.'
                            : 'Personal pickup is arranged directly with the seller, without Kenza shipping or buyer protection.'),
                  ],
                  if (fulfillment == 'kenza_shipping')
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(language == 'ar'
                          ? 'مهلة الدفع الإلكتروني ٢٤ ساعة بعد قبول البائع. رسوم الشحن التجريبية ٧٠ جنيهًا للشحنة. عند اختيار الحماية مع الدفع عند الاستلام، تُحصّل رسومها ضمن المبلغ النقدي.'
                          : language == 'fr'
                              ? 'Le paiement en ligne est dû dans les 24 heures suivant l’acceptation. Livraison pilote : 70 EGP par envoi. Avec la protection et le paiement à la livraison, les frais de protection sont collectés en espèces.'
                              : 'Online payment is due within 24 hours after seller acceptance. Pilot shipping is EGP 70 per shipment. If protection is selected with cash on delivery, its fee is collected with the cash amount.',
                        style: Theme.of(dialogContext).textTheme.bodySmall),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(_l10n.backLabel)),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(_l10n.sendOrderLabel)),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      if (fulfillment == 'personal_pickup') {
        await _transactionService.createPersonalPickupOrder(
          productId: product.id,
          variantId: variantId,
          quantity: quantity,
        );
      } else {
        await _transactionService.createOrder(
          productId: product.id,
          sellerId: product.ownerId,
          price: product.price,
          serviceAreaId: delivery!['service_area_id'] as String,
          deliveryAddress: delivery['address'] as String,
          deliveryLandmark: delivery['landmark'] as String?,
          deliveryLatitude: (delivery['latitude'] as num).toDouble(),
          deliveryLongitude: (delivery['longitude'] as num).toDouble(),
          variantId: variantId,
          quantity: quantity,
          buyerProtectionSelected: protectionSelected,
          checkoutPaymentMethod: paymentMethod,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_l10n.orderSentWaiting)),
        );
      }
    } catch (error) {
      if (mounted) {
        final message = error.toString().contains('out_of_stock')
            ? (language == 'ar'
                ? 'الكمية المختارة لم تعد متاحة. اختر كمية أو مقاسًا آخر.'
                : language == 'fr'
                    ? 'La quantité choisie n’est plus disponible. Choisissez une autre option.'
                    : 'The selected quantity is no longer available. Choose another option.')
            : _l10n.orderSendFailed + ': ' + error.toString();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  Future<List<Map<String, dynamic>>> _activeBundleTiers(String sellerId) async {
    final rows = await Supabase.instance.client.from('seller_bundle_tiers')
        .select('id,min_items,discount_percent')
        .eq('seller_id', sellerId).eq('is_active', true).order('min_items');
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> _manageBundleTiers(Product product) async {
    if (!await _ensureLogin() || !mounted) return;
    final client = Supabase.instance.client;
    final language = Localizations.localeOf(context).languageCode;
    final minController = TextEditingController(text: '2');
    final discountController = TextEditingController(text: '5');
    var tiers = await _activeBundleTiers(product.ownerId);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(language == 'ar' ? 'إعداد خصم الشراء الجماعي' : 'Bundle discount settings'),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(language == 'ar'
                    ? 'الميزة اختيارية. أضف شرائح الخصم التي تناسب منتجاتك.'
                    : 'This is optional. Add discount tiers for your products.'),
                const SizedBox(height: 8),
                ...tiers.map((tier) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${tier['min_items']} ${language == 'ar' ? 'قطع فأكثر' : 'items or more'}'),
                  subtitle: Text('${tier['discount_percent']}% ${language == 'ar' ? 'خصم' : 'discount'}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await client.from('seller_bundle_tiers')
                          .update({'is_active': false}).eq('id', tier['id']);
                      final refreshed = await _activeBundleTiers(product.ownerId);
                      if (dialogContext.mounted) setDialogState(() => tiers = refreshed);
                    },
                  ),
                )),
                TextField(
                  controller: minController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: language == 'ar' ? 'الحد الأدنى للقطع (2–99)' : 'Minimum items (2–99)'),
                ),
                TextField(
                  controller: discountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: language == 'ar' ? 'نسبة الخصم (حتى 50%)' : 'Discount (up to 50%)'),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: Text(language == 'ar' ? 'إغلاق' : 'Close')),
            FilledButton(
              onPressed: tiers.length >= 5 ? null : () async {
                final minimum = int.tryParse(minController.text.trim());
                final discount = double.tryParse(discountController.text.trim());
                if (minimum == null || minimum < 2 || minimum > 99 ||
                    discount == null || discount <= 0 || discount > 50) return;
                try {
                  await client.from('seller_bundle_tiers').upsert({
                    'seller_id': product.ownerId,
                    'min_items': minimum,
                    'discount_percent': discount,
                    'is_active': true,
                  }, onConflict: 'seller_id,min_items');
                  final refreshed = await _activeBundleTiers(product.ownerId);
                  if (dialogContext.mounted) setDialogState(() => tiers = refreshed);
                } catch (error) {
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      SnackBar(content: Text(error.toString())),
                    );
                  }
                }
              },
              child: Text(language == 'ar' ? 'حفظ الشريحة' : 'Save tier'),
            ),
          ],
        ),
      ),
    );
    minController.dispose();
    discountController.dispose();
  }

  Future<void> _startBundleOrder(Product product, {required int minItems}) async {
    if (!await _ensureLogin() || !mounted) return;
    final items = await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (_) => _BundleProductPickerDialog(
        sellerId: product.ownerId,
        initialProductId: product.id,
        minItems: minItems,
      ),
    );
    if (items == null || !mounted) return;
    final delivery = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => const DeliveryAddressScreen()),
    );
    if (delivery == null || !mounted) return;
    try {
      await _transactionService.createBundleOrder(
        sellerId: product.ownerId,
        items: items,
        serviceAreaId: delivery['service_area_id'] as String,
        deliveryAddress: delivery['address'] as String,
        deliveryLatitude: (delivery['latitude'] as num).toDouble(),
        deliveryLongitude: (delivery['longitude'] as num).toDouble(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(Localizations.localeOf(context).languageCode == 'ar'
              ? 'تم إرسال طلب المجموعة للبائع.' : 'Bundle request sent to the seller.'),
        ));
        _reload();
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _makeOffer(Product product, {ProductVariant? variant}) async {
    if (!await _ensureLogin()) return;
    if (!mounted) return;
    final priceController = TextEditingController();
    final noteController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_l10n.offerDialogTitle),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Offers are per product; the selected variant is shown as
              // context only, because createOffer takes no variant id.
              if (variant != null) ...[
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    _l10n.offerForVariantLabel(
                      _variantLabel(
                        variant,
                        Localizations.localeOf(ctx).languageCode,
                      ),
                    ),
                    style: TextStyle(
                      color: Theme.of(ctx).colorScheme.secondary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              TextFormField(
                controller: priceController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: _l10n.proposedPriceLabel,
                  hintText: product.price.toStringAsFixed(0),
                ),
                validator: (value) {
                  final price = double.tryParse((value ?? '').trim());
                  return price == null || price <= 0 ? _l10n.invalidPrice : null;
                },
              ),
              TextField(
                controller: noteController,
                maxLines: 2,
                decoration: InputDecoration(labelText: _l10n.sellerMessageOptional),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_l10n.cancelLabel)),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: Text(_l10n.sendOfferLabel),
          ),
        ],
      ),
    );
    if (result == true) {
      final delivery = await Navigator.of(context).push<Map<String, dynamic>>(
        MaterialPageRoute(builder: (_) => const DeliveryAddressScreen()),
      );
      if (delivery != null && mounted) {
        try {
          await _transactionService.createOffer(
            productId: product.id,
            sellerId: product.ownerId,
            offeredPrice: double.parse(priceController.text.trim()),
            serviceAreaId: delivery['service_area_id'] as String,
            deliveryAddress: delivery['address'] as String,
            deliveryLandmark: delivery['landmark'] as String?,
            deliveryLatitude: (delivery['latitude'] as num).toDouble(),
            deliveryLongitude: (delivery['longitude'] as num).toDouble(),
            message: noteController.text,
          );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_l10n.offerSent)),
          );
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${_l10n.offerSendFailed}: $error')),
          );
        }
        }
      }
    }
    priceController.dispose();
    noteController.dispose();
  }

  Future<void> _contactSeller(Product product) async {
    if (!await _ensureLogin()) return;
    try {
      final conversationId = await _transactionService.getOrCreateConversation(
        productId: product.id,
        sellerId: product.ownerId,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ConversationScreen(conversationId: conversationId),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${_l10n.conversationOpenFailed}: $error')),
        );
      }
    }
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: TextStyle(color: Theme.of(context).colorScheme.secondary),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    return FutureBuilder<Product>(
      future: _product,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            appBar: AppBar(title: Text(_l10n.productDetailsTitle)),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return Scaffold(
            appBar: AppBar(title: Text(_l10n.productDetailsTitle)),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('${_l10n.productLoadError}: ${snapshot.error ?? ''}'),
              ),
            ),
          );
        }

        final product = snapshot.data!;
        final isOwner = userId != null && userId == product.ownerId;
        ProductVariant? selectedVariant;
        for (final variant in product.variants) {
          if (variant.id == _selectedVariantId) { selectedVariant = variant; break; }
        }
        if (selectedVariant == null) {
          for (final variant in product.variants) {
            if (variant.quantity > 0) { selectedVariant = variant; break; }
          }
          selectedVariant ??= product.variants.isEmpty ? null : product.variants.first;
        }
        final selectedQuantity = selectedVariant == null
            ? 1
            : _selectedQuantity.clamp(1, selectedVariant.quantity > 0 ? selectedVariant.quantity : 1).toInt();

        return Scaffold(
          appBar: AppBar(title: Text(_l10n.productDetailsTitle)),
          bottomNavigationBar: isOwner
              ? null
              : _stickyActionBar(product, selectedVariant, selectedQuantity),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              if (product.imageUrls.isNotEmpty)
                ProductImageCarousel(imageUrls: product.imageUrls)
              else
                SizedBox(
                  height: MediaQuery.sizeOf(context).height * 0.58,
                  child: const Center(child: Icon(Icons.image_outlined, size: 60)),
                ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FutureBuilder<Map<String, dynamic>?>(
                      future: _myRequestState,
                      builder: (context, stateSnapshot) {
                        final state = stateSnapshot.data;
                        if (state == null) return const SizedBox.shrink();
                        final language = Localizations.localeOf(context).languageCode;
                        final isOffer = state['type'] == 'offer';
                        final status = state['status'] as String? ?? '';
                        final statusText = switch (status) {
                          'pending' => _l10n.statusPending,
                          'accepted' => _l10n.statusAccepted,
                          'rejected' => _l10n.statusRejected,
                          'cancelled' => _l10n.statusCancelled,
                          'completed' => _l10n.statusCompleted,
                          'delivered' => _l10n.statusDelivered,
                          'expired' => _l10n.statusExpired,
                          _ => status,
                        };
                        final prefix = language == 'ar'
                            ? (isOffer ? 'حالة عرضك: ' : 'حالة طلبك: ')
                            : language == 'fr'
                                ? (isOffer ? 'Votre offre : ' : 'Votre demande : ')
                                : (isOffer ? 'Your offer: ' : 'Your request: ');
                        final color = status == 'accepted' || status == 'completed'
                            ? Colors.green
                            : status == 'rejected' || status == 'cancelled' || status == 'expired'
                                ? Theme.of(context).colorScheme.error
                                : Theme.of(context).colorScheme.primary;
                        return Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Chip(
                              avatar: Icon(Icons.info_outline, size: 17, color: color),
                              label: Text('$prefix$statusText'),
                              side: BorderSide(color: color.withValues(alpha: 0.35)),
                              backgroundColor: color.withValues(alpha: 0.08),
                              labelStyle: TextStyle(color: color, fontWeight: FontWeight.w600),
                            ),
                          ),
                        );
                      },
                    ),
                    Text(product.title, style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 6),
                    Text(
                      _metaLine(product, Localizations.localeOf(context).languageCode),
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.secondary,
                      ),
                    ),
                    if (product.customCategoryName?.isNotEmpty == true) ...[
                      const SizedBox(height: 6),
                      Text('${_l10n.customCategoryLabel}: ${product.customCategoryName}'),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      formatPrice(product.price),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    Text(
                      Localizations.localeOf(context).languageCode == 'ar'
                          ? 'تضاف حماية المشتري ٨٪ + شحن ٧٠ جنيهًا لكل شحنة'
                          : Localizations.localeOf(context).languageCode == 'fr'
                              ? 'Protection acheteur 8 % + livraison 70 EGP par envoi'
                              : 'Buyer protection 8% + EGP 70 shipping per shipment',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.secondary,
                          ),
                    ),
                    Text(
                      Localizations.localeOf(context).languageCode == 'ar'
                          ? 'الإجمالي المتوقع للكمية المختارة: ${formatPrice(product.price * (product.hasVariants ? _selectedQuantity : 1) * (1 + FeatureFlags.buyerFeePercent / 100) + FeatureFlags.shippingFeeEgpPerShipment)}'
                          : Localizations.localeOf(context).languageCode == 'fr'
                              ? 'Total estimé pour la quantité choisie : ${formatPrice(product.price * (product.hasVariants ? _selectedQuantity : 1) * (1 + FeatureFlags.buyerFeePercent / 100) + FeatureFlags.shippingFeeEgpPerShipment)}'
                              : 'Estimated total for selected quantity: ${formatPrice(product.price * (product.hasVariants ? _selectedQuantity : 1) * (1 + FeatureFlags.buyerFeePercent / 100) + FeatureFlags.shippingFeeEgpPerShipment)}',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                    ),
                    // Optional legacy total line remains controlled by Remote Config.
                    if (FeatureFlags.buyerFeeEnabled) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${_l10n.totalInclFeeLabel}: ${formatPrice(product.price * (1 + FeatureFlags.buyerFeePercent / 100))}',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              color: Theme.of(context).colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (product.condition != null)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              product.condition == 'new'
                                  ? (Localizations.localeOf(context).languageCode == 'ar' ? 'جديد' : Localizations.localeOf(context).languageCode == 'fr' ? 'Neuf' : 'New')
                                  : (Localizations.localeOf(context).languageCode == 'ar' ? 'مستعمل' : Localizations.localeOf(context).languageCode == 'fr' ? 'Occasion' : 'Used'),
                            ),
                          ),
                        if (!product.hasVariants)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              Localizations.localeOf(context).languageCode == 'ar'
                                  ? 'الكمية المتاحة: ${product.availableQuantity}'
                                  : Localizations.localeOf(context).languageCode == 'fr'
                                      ? 'Disponible : ${product.availableQuantity}'
                                      : 'Available: ${product.availableQuantity}',
                            ),
                          ),
                      ],
                    ),
                    if (product.location?.trim().isNotEmpty == true) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(Icons.location_on_outlined, size: 18),
                          const SizedBox(width: 4),
                          Expanded(child: Text(product.location!.trim())),
                        ],
                      ),
                    ],
                    // Structured listing details. Rows with no value are
                    // hidden; defects always shows, as "لا يوجد" when empty.
                    const SizedBox(height: 14),
                    if (product.condition != null)
                      _detailRow(
                        _l10n.productConditionLabel,
                        product.condition == 'new'
                            ? (Localizations.localeOf(context).languageCode == 'ar' ? 'جديد' : Localizations.localeOf(context).languageCode == 'fr' ? 'Neuf' : 'New')
                            : (Localizations.localeOf(context).languageCode == 'ar' ? 'مستعمل' : Localizations.localeOf(context).languageCode == 'fr' ? 'Occasion' : 'Used'),
                      ),
                    if (product.size?.trim().isNotEmpty == true)
                      _detailRow(_l10n.productSizeLabel, product.size!.trim()),
                    if (product.brand?.trim().isNotEmpty == true)
                      _detailRow(_l10n.productBrandLabel, product.brand!.trim()),
                    if (product.material?.trim().isNotEmpty == true)
                      _detailRow(_l10n.productMaterialLabel, product.material!.trim()),
                    _detailRow(
                      _l10n.productDefectsLabel,
                      product.defects?.trim().isNotEmpty == true
                          ? product.defects!.trim()
                          : _l10n.productNoDefects,
                    ),
                    if (product.hasVariants) ...[
                      const SizedBox(height: 14),
                      if (product.variants.isEmpty || product.availableQuantity == 0)
                        Text(Localizations.localeOf(context).languageCode == 'ar' ? 'نفد المخزون' : Localizations.localeOf(context).languageCode == 'fr' ? 'Épuisé' : 'Out of stock', style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.bold))
                      else ...[
                        DropdownButtonFormField<String>(
                          initialValue: selectedVariant?.id,
                          decoration: InputDecoration(labelText: Localizations.localeOf(context).languageCode == 'ar' ? 'اللون / المقاس' : Localizations.localeOf(context).languageCode == 'fr' ? 'Couleur / taille' : 'Color / size'),
                          items: product.variants.map((v) => DropdownMenuItem<String>(
                            value: v.id,
                            enabled: v.quantity > 0,
                            child: Text('${v.color == null ? '—' : v.colorLabel(Localizations.localeOf(context).languageCode)} / ${v.size ?? '—'}  •  ${Localizations.localeOf(context).languageCode == 'ar' ? 'متاح' : Localizations.localeOf(context).languageCode == 'fr' ? 'Disponible' : 'Available'} ${v.quantity}'),
                          )).toList(),
                          onChanged: (id) => setState(() { _selectedVariantId = id; _selectedQuantity = 1; }),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Text(Localizations.localeOf(context).languageCode == 'ar' ? 'الكمية' : Localizations.localeOf(context).languageCode == 'fr' ? 'Quantité' : 'Quantity'),
                            const Spacer(),
                            IconButton(
                              onPressed: selectedVariant == null || selectedQuantity <= 1
                                  ? null : () => setState(() => _selectedQuantity = selectedQuantity - 1),
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                            Text('$selectedQuantity', style: Theme.of(context).textTheme.titleMedium),
                            IconButton(
                              onPressed: selectedVariant == null || selectedQuantity >= selectedVariant.quantity
                                  ? null : () => setState(() => _selectedQuantity = selectedQuantity + 1),
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text('${Localizations.localeOf(context).languageCode == 'ar' ? 'المتاح' : Localizations.localeOf(context).languageCode == 'fr' ? 'Disponible' : 'Available'}: ${selectedVariant?.quantity ?? 0}'),
                        const SizedBox(height: 6),
                        Text(
                          '${Localizations.localeOf(context).languageCode == 'ar' ? 'الإجمالي' : Localizations.localeOf(context).languageCode == 'fr' ? 'Total' : 'Total'}: ${formatPrice(product.price * selectedQuantity)}',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (!isOwner) OutlinedButton.icon(
                          onPressed: _favoriteLoading ? null : () => _toggleFavorite(product),
                          icon: _favoriteLoading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : KenzaAssetIcon('assets/favorite.png', size: 22, scale: 1.3),
                          label: Text(_favoriteLabel()),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _shareProduct(product),
                          icon: KenzaAssetIcon('assets/share.png', size: 22, scale: 1.3),
                          label: Text(_l10n.shareProduct),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FutureBuilder<Map<String, dynamic>>(
                      future: _sellerCardFor(product.ownerId),
                      builder: (context, snapshot) {
                        final data = snapshot.data;
                        final name = data?['name'] as String? ?? _l10n.memberFallbackName;
                        final average = data?['average_rating'] as double?;
                        final reviewCount = data?['review_count'] as int? ?? 0;
                        Widget subtitle;
                        if (snapshot.connectionState == ConnectionState.waiting ||
                            snapshot.hasError) {
                          subtitle = Text(_l10n.seller);
                        } else if (average == null) {
                          subtitle = Text(_l10n.sellerNoReviews);
                        } else {
                          subtitle = Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.star, size: 16, color: Colors.amber),
                              const SizedBox(width: 4),
                              Text(average.toStringAsFixed(1)),
                              const SizedBox(width: 4),
                              Text('($reviewCount)'),
                            ],
                          );
                        }
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: MemberAvatar(
                            avatarUrl: data?['avatar_url'] as String?,
                            radius: 23,
                          ),
                          title: Text(name),
                          subtitle: subtitle,
                          trailing: OutlinedButton(
                            onPressed: () => _contactSeller(product),
                            child: Text(_l10n.askSellerLabel),
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => SellerProfileScreen(sellerId: product.ownerId),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    FutureBuilder<List<Category>>(
                      future: _categories,
                      builder: (context, categorySnapshot) {
                        if (!categorySnapshot.hasData) return const SizedBox.shrink();
                        Category? category;
                        for (final item in categorySnapshot.data!) {
                          if (item.id == product.categoryId) {
                            category = item;
                            break;
                          }
                        }
                        if (category == null) return const SizedBox.shrink();
                        return Chip(
                          avatar: const Icon(Icons.category_outlined, size: 18),
                          label: Text('${_l10n.categoryLabel}: ${category.nameFor(Localizations.localeOf(context).languageCode)}'),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Chip(
                      avatar: const Icon(Icons.groups_outlined, size: 18),
                      label: Text(product.audience == 'women_only'
                          ? _l10n.audienceWomenOnly
                          : product.audience == 'men_only'
                              ? _l10n.audienceMenOnly
                              : _l10n.audienceAll),
                    ),
                    const SizedBox(height: 20),
                    Text(_l10n.descriptionLabel, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(product.description.isEmpty ? _l10n.noDescription : product.description),
                    const SizedBox(height: 18),
                    Text(
                      '${_l10n.publishedDateLabel}: ${MaterialLocalizations.of(context).formatMediumDate(product.createdAt.toLocal())}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),

                    // Buyer protection: built but hidden until the payment
                    // gateway goes live. Final copy is set at activation.
                    if (FeatureFlags.buyerProtectionEnabled) ...[
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          const Icon(Icons.verified_user_outlined, size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _l10n.protectionTitle,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(_l10n.protectionBody),
                      const SizedBox(height: 8),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          // Disabled until the buyer-protection policy screen exists.
                          onPressed: null,
                          child: Text(_l10n.protectionLearnMore),
                        ),
                      ),
                    ],

                    // Shipping pricing: hidden until the shipping partner is live.
                    if (FeatureFlags.shippingPricingEnabled) ...[
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          const Icon(Icons.local_shipping_outlined, size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _l10n.shippingPricingTitle,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(_l10n.shippingPricingBody),
                      const SizedBox(height: 8),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: OutlinedButton(
                          // Disabled until shipping pricing is live.
                          onPressed: null,
                          child: Text(_l10n.addAddressLabel),
                        ),
                      ),
                    ],

                    // Optional bundles: sellers configure tiers; buyers order
                    // multiple published products from the same seller.
                    if (FeatureFlags.bundlesEnabled) ...[
                      const SizedBox(height: 20),
                      if (isOwner)
                        OutlinedButton.icon(
                          onPressed: () => _manageBundleTiers(product),
                          icon: const Icon(Icons.tune),
                          label: Text(Localizations.localeOf(context).languageCode == 'ar'
                              ? 'إعداد خصم الشراء الجماعي' : 'Set bundle discounts'),
                        )
                      else
                        FutureBuilder<List<Map<String, dynamic>>>(
                          future: _activeBundleTiers(product.ownerId),
                          builder: (context, tierSnapshot) {
                            final tiers = tierSnapshot.data ?? const [];
                            if (tierSnapshot.connectionState == ConnectionState.waiting ||
                                tierSnapshot.hasError || tiers.isEmpty) {
                              return const SizedBox.shrink();
                            }
                            return OutlinedButton.icon(
                              onPressed: () => _startBundleOrder(product, minItems: (tiers.first['min_items'] as num).toInt()),
                              icon: const Icon(Icons.groups_outlined),
                              label: Text(Localizations.localeOf(context).languageCode == 'ar'
                                  ? 'اطلب ضمن مجموعة' : 'Order as a bundle'),
                            );
                          },
                        ),
                    ],

                    _RelatedItemsSection(product: product, service: _service),

                    if (isOwner) ...[
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _edit(product),
                              icon: const Icon(Icons.edit_outlined),
                              label: Text(_l10n.editLabel),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: _delete,
                              icon: const Icon(Icons.delete_outline),
                              label: Text(_l10n.deleteLabel),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}


class ProductImageCarousel extends StatefulWidget {
  const ProductImageCarousel({super.key, required this.imageUrls});

  final List<String> imageUrls;

  @override
  State<ProductImageCarousel> createState() => _ProductImageCarouselState();
}

class _ProductImageCarouselState extends State<ProductImageCarousel> {
  late final PageController _pageController;
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _openFullScreen() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _FullScreenProductGallery(
          imageUrls: widget.imageUrls,
          initialIndex: _currentPage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final imageHeight = (screenHeight * 0.58).clamp(300.0, 620.0).toDouble();

    return SizedBox(
      height: imageHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pageController,
            itemCount: widget.imageUrls.length,
            onPageChanged: (index) => setState(() => _currentPage = index),
            itemBuilder: (context, index) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openFullScreen,
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surface,
                child: Image.network(
                  widget.imageUrls[index],
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Center(
                    child: Icon(Icons.broken_image_outlined, size: 48),
                  ),
                ),
              ),
            ),
          ),
          if (widget.imageUrls.length > 1)
            Positioned(
              bottom: 14,
              left: 0,
              right: 0,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Text(
                      '${_currentPage + 1} / ${widget.imageUrls.length}',
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FullScreenProductGallery extends StatefulWidget {
  const _FullScreenProductGallery({
    required this.imageUrls,
    required this.initialIndex,
  });

  final List<String> imageUrls;
  final int initialIndex;

  @override
  State<_FullScreenProductGallery> createState() => _FullScreenProductGalleryState();
}

class _FullScreenProductGalleryState extends State<_FullScreenProductGallery> {
  late final PageController _pageController;
  late final List<TransformationController> _transformControllers;
  int _currentPage = 0;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _currentPage = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
    _transformControllers = List.generate(
      widget.imageUrls.length,
      (_) => TransformationController(),
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    for (final controller in _transformControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _updateZoomState() {
    final scale = _transformControllers[_currentPage].value.getMaxScaleOnAxis();
    final zoomed = scale > 1.02;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text('${_currentPage + 1} / ${widget.imageUrls.length}'),
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: widget.imageUrls.length,
        physics: _isZoomed
            ? const NeverScrollableScrollPhysics()
            : const PageScrollPhysics(),
        onPageChanged: (index) => setState(() {
          _currentPage = index;
          _isZoomed = _transformControllers[index].value.getMaxScaleOnAxis() > 1.02;
        }),
        itemBuilder: (context, index) => Center(
          child: InteractiveViewer(
            transformationController: _transformControllers[index],
            minScale: 1,
            maxScale: 5,
            panEnabled: true,
            scaleEnabled: true,
            onInteractionEnd: (_) => _updateZoomState(),
            child: Image.network(
              widget.imageUrls[index],
              fit: BoxFit.contain,
              width: MediaQuery.sizeOf(context).width,
              height: MediaQuery.sizeOf(context).height,
              errorBuilder: (_, __, ___) => const Icon(
                Icons.broken_image_outlined,
                color: Colors.white,
                size: 56,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Member's items / Similar items tabs below the product description.
/// Loads the seller's other published products and same-category products;
/// hides itself entirely when both lists are empty.
class _RelatedItemsSection extends StatefulWidget {
  const _RelatedItemsSection({required this.product, required this.service});

  final Product product;
  final MarketplaceService service;

  @override
  State<_RelatedItemsSection> createState() => _RelatedItemsSectionState();
}

class _RelatedItemsSectionState extends State<_RelatedItemsSection>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final Future<List<List<Product>>> _allItems;
  int _tabIndex = 0;

  bool get _hasSimilarTab => widget.product.categoryId != null;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: _hasSimilarTab ? 2 : 1,
      vsync: this,
    );
    final memberItems = widget.service
        .getPublishedProductsBySeller(widget.product.ownerId, limit: 8)
        .then((items) =>
            items.where((item) => item.id != widget.product.id).toList())
        .catchError((_) => <Product>[]);
    final similarItems = _hasSimilarTab
        ? widget.service
            .getPublishedProducts(
              categoryId: widget.product.categoryId,
              limit: 8,
            )
            .then((items) =>
                items.where((item) => item.id != widget.product.id).toList())
            .catchError((_) => <Product>[])
        : null;
    _allItems = Future.wait([
      memberItems,
      if (similarItems != null) similarItems,
    ]);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    return FutureBuilder<List<List<Product>>>(
      future: _allItems,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final lists = snapshot.data ?? const <List<Product>>[];
        final memberItems = lists.isNotEmpty ? lists[0] : const <Product>[];
        final similarItems =
            lists.length > 1 ? lists[1] : const <Product>[];
        if (memberItems.isEmpty && similarItems.isEmpty) {
          return const SizedBox.shrink();
        }
        final showingSimilar = _hasSimilarTab && _tabIndex == 1;
        final items = showingSimilar ? similarItems : memberItems;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 20),
            TabBar(
              controller: _tabController,
              onTap: (index) => setState(() => _tabIndex = index),
              tabs: [
                Tab(text: strings.memberItemsTab),
                if (_hasSimilarTab) Tab(text: strings.similarItemsTab),
              ],
            ),
            const SizedBox(height: 12),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  showingSimilar
                      ? strings.noSimilarItems
                      : strings.noMemberItems,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.secondary,
                  ),
                ),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: 0.50,
                ),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  return ProductCard(
                    product: item,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            ProductDetailScreen(productId: item.id),
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}


class _BundleProductPickerDialog extends StatefulWidget {
  const _BundleProductPickerDialog({required this.sellerId, required this.initialProductId, required this.minItems});
  final String sellerId;
  final String initialProductId;
  final int minItems;

  @override
  State<_BundleProductPickerDialog> createState() => _BundleProductPickerDialogState();
}

class _BundleProductPickerDialogState extends State<_BundleProductPickerDialog> {
  late final Future<List<Map<String, dynamic>>> _products;
  final Map<String, bool> _selected = {};
  final Map<String, String?> _variants = {};
  final Map<String, int> _quantities = {};
  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _products = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await Supabase.instance.client.from('products')
        .select('id,title,quantity,has_variants,product_variants(id,color,size,quantity)')
        .eq('owner_id', widget.sellerId).eq('status', 'published')
        .order('created_at', ascending: false).limit(100);
    final products = rows.map((row) => Map<String, dynamic>.from(row)).toList();
    for (final p in products) {
      final id = p['id'] as String;
      _quantities[id] = 1;
      final variants = (p['product_variants'] as List? ?? const [])
          .map((v) => Map<String, dynamic>.from(v as Map))
          .where((v) => ((v['quantity'] as num?)?.toInt() ?? 0) > 0).toList();
      if (variants.isNotEmpty) _variants[id] = variants.first['id'] as String;
      final hasStock = p['has_variants'] == true
          ? variants.isNotEmpty
          : ((p['quantity'] as num?)?.toInt() ?? 0) > 0;
      _selected[id] = id == widget.initialProductId && hasStock;
    }
    return products;
  }

  List<Map<String, dynamic>> _variantsFor(Map<String, dynamic> p) =>
      (p['product_variants'] as List? ?? const [])
          .map((v) => Map<String, dynamic>.from(v as Map))
          .where((v) => ((v['quantity'] as num?)?.toInt() ?? 0) > 0).toList();

  int _available(Map<String, dynamic> p) {
    if (p['has_variants'] == true) {
      final found = _variantsFor(p).where((v) => v['id'] == _variants[p['id']]).toList();
      return found.isEmpty ? 0 : (found.first['quantity'] as num).toInt();
    }
    return (p['quantity'] as num?)?.toInt() ?? 0;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(_ar ? 'اختيار منتجات المجموعة' : 'Choose bundle products'),
    content: SizedBox(
      width: 420,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _products,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
          }
          if (snapshot.hasError) return Text(_ar ? 'تعذر تحميل المنتجات.' : 'Could not load products.');
          final products = snapshot.data ?? const [];
          if (products.length < 2) return Text(_ar
              ? 'يحتاج الباندل إلى منتجين متاحين على الأقل من نفس البائع.'
              : 'A bundle needs at least two available products from this seller.');
          return SizedBox(
            height: 360,
            child: ListView(children: products.map((p) {
              final id = p['id'] as String;
              final variants = _variantsFor(p);
              final selected = _selected[id] == true;
              final available = _available(p);
              return Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Column(children: [
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: selected,
                      onChanged: available == 0 ? null : (v) {
                        if (v == true && _selected.values.where((value) => value).length >= 20) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(_ar ? 'الحد الأقصى 20 منتجًا في طلب المجموعة.' : 'A bundle can contain up to 20 products.'),
                          ));
                          return;
                        }
                        setState(() => _selected[id] = v == true);
                      },
                      title: Text(p['title']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${_ar ? 'المتاح' : 'Available'}: $available'),
                    ),
                    if (selected && p['has_variants'] == true && variants.isNotEmpty)
                      DropdownButtonFormField<String>(
                        value: _variants[id],
                        isExpanded: true,
                        decoration: InputDecoration(labelText: _ar ? 'اللون / المقاس' : 'Color / size'),
                        items: variants.map((v) {
                          final label = [v['color']?.toString(), v['size']?.toString()]
                              .where((x) => x != null && x.isNotEmpty).join(' / ');
                          return DropdownMenuItem<String>(
                            value: v['id'] as String,
                            child: Text(label.isEmpty ? (_ar ? 'اختيار' : 'Option') : label),
                          );
                        }).toList(),
                        onChanged: (v) => setState(() { _variants[id] = v; _quantities[id] = 1; }),
                      ),
                    if (selected && available > 0)
                      Row(children: [
                        Text(_ar ? 'الكمية' : 'Quantity'),
                        const Spacer(),
                        DropdownButton<int>(
                          value: (_quantities[id] ?? 1).clamp(1, available.clamp(1, 99)).toInt(),
                          items: List.generate(available.clamp(0, 99).toInt(), (i) => i + 1)
                              .map((q) => DropdownMenuItem(value: q, child: Text('$q'))).toList(),
                          onChanged: available == 0 ? null : (v) => setState(() => _quantities[id] = v ?? 1),
                        ),
                      ]),
                  ]),
                ),
              );
            }).toList()),
          );
        },
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(_ar ? 'إلغاء' : 'Cancel')),
      FilledButton(
        onPressed: () async {
          final products = await _products;
          final chosen = products.where((p) => _selected[p['id']] == true).toList();
          final totalPieces = chosen.fold<int>(0, (sum, p) => sum + (_quantities[p['id']] ?? 1));
          if (chosen.length < 2 || totalPieces < widget.minItems || totalPieces > 99) {
            final message = totalPieces > 99
                ? (_ar ? 'الحد الأقصى 99 قطعة في طلب المجموعة.' : 'A bundle can contain up to 99 pieces.')
                : (_ar
                    ? 'اختر منتجين على الأقل وبإجمالي لا يقل عن ${widget.minItems} قطع.'
                    : 'Select at least two products and at least ${widget.minItems} pieces in total.');
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
            return;
          }
          final items = <Map<String, dynamic>>[];
          for (final p in chosen) {
            final id = p['id'] as String;
            if (p['has_variants'] == true && _variants[id] == null) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(_ar ? 'اختر اللون أو المقاس لكل منتج.' : 'Choose a variant for each selected product.'),
              ));
              return;
            }
            items.add({'product_id': id, 'variant_id': _variants[id], 'quantity': _quantities[id] ?? 1});
          }
          if (mounted) Navigator.pop(context, items);
        },
        child: Text(_ar ? 'متابعة' : 'Continue'),
      ),
    ],
  );
}
