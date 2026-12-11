import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/product.dart';
import '../config/feature_flags.dart';
import '../services/marketplace_transaction_service.dart';
import '../services/platform_settings_service.dart';
import '../utils/order_totals.dart';
import '../utils/price_format.dart';
import 'delivery_address_screen.dart';

/// Real, server-backed checkout request: a single product, or — when
/// [bundleLines] carries 2+ lines from the same seller (cart checkout) —
/// a bundle order whose discount tiers are derived server-side from the
/// seller's settings. Order creation is performed by the Edge
/// Function/RPC; no payment is claimed at this stage. Payment becomes
/// available after seller acceptance.
///
/// Bundle limits (adaptation notes, Phase B): bundle orders are
/// delivery-only (no personal pickup), and the bundle RPC carries no
/// buyer-protection/payment-method fields yet, so those selectors are
/// hidden for bundles instead of pretending to persist them.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({
    super.key,
    required this.product,
    required this.variantId,
    required this.quantity,
    this.bundleLines,
  });

  final Product product;
  final String? variantId;
  final int quantity;

  /// Same-seller cart lines. When set with 2+ lines the order is created
  /// as a bundle order; [product]/[variantId]/[quantity] mirror line 1.
  final List<({Product product, String? variantId, int quantity})>?
      bundleLines;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  MarketplaceTransactionService? _transactionService;

  MarketplaceTransactionService get _transactions =>
      _transactionService ??= MarketplaceTransactionService();

  bool get _isBundle => (widget.bundleLines?.length ?? 0) >= 2;

  // Bundles are delivery-only; single items keep main's behaviour.
  late String _fulfillment = _isBundle || FeatureFlags.shippingPricingEnabled
      ? 'kenza_shipping'
      : 'personal_pickup';
  String _paymentMethod = FeatureFlags.paymentsEnabled ? 'card' : 'cash_on_delivery';
  Map<String, dynamic>? _delivery;
  bool _protection = false;
  bool _submitting = false;

  // Server money settings (shipping fee + protection %); starts at
  // the 70 EGP / 8% fallback and updates when the server row loads.
  PlatformSettings _settings = PlatformSettingsService.current;

  @override
  void initState() {
    super.initState();
    PlatformSettingsService().load().then((settings) {
      if (mounted) setState(() => _settings = settings);
    });
  }

  String get _protectionPercentLabel {
    final percent = _settings.protectionPercent;
    final text = percent == percent.roundToDouble()
        ? percent.toInt().toString()
        : percent.toString();
    if (!_ar) return text;
    const arabicDigits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    return text.replaceAllMapped(
      RegExp(r'[0-9]'),
      (match) => arabicDigits[int.parse(match.group(0)!)],
    );
  }

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  bool get _fr => Localizations.localeOf(context).languageCode == 'fr';
  String _t(String ar, String en, [String? fr]) =>
      _ar ? ar : _fr ? (fr ?? en) : en;

  double get _itemsTotal => _isBundle
      ? widget.bundleLines!
          .fold(0.0, (sum, l) => sum + l.product.price * l.quantity)
      : widget.product.price * widget.quantity;
  // One shared calculation (see order_totals.dart): protection 8% is
  // optional and applies only when the buyer chooses it, including on
  // cash on delivery when the buyer activates it.
  OrderTotals get _totals => calculateOrderTotals(
        itemsTotal: _itemsTotal,
        kenzaShipping: _fulfillment == 'kenza_shipping',
        protectionChosen: !_isBundle &&
            FeatureFlags.buyerProtectionEnabled &&
            FeatureFlags.buyerFeeEnabled &&
            _protection,
        protectionPercent: _settings.protectionPercent,
        pilotShippingFee: _settings.shippingFeeEgp,
      );
  double get _shipping => _totals.shipping;
  double get _protectionFee => _totals.protectionFee;
  double get _total => _totals.total;

  Future<void> _chooseAddress() async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => const DeliveryAddressScreen()),
    );
    if (result != null && mounted) setState(() => _delivery = result);
  }

  /// Maps any checkout-submit failure to a friendly, localized message.
  /// Raw server/exception text (PostgrestException, error codes such as
  /// seller_pickup_not_configured, SQLSTATEs) must never reach the buyer:
  /// known codes get a specific message, already-friendly service
  /// messages pass through, and everything else falls back to a generic
  /// "could not send, try again" message.
  String _friendlyCheckoutError(Object error) {
    final raw = error.toString();
    final generic = _t(
      'تعذر إرسال الطلب حاليًا. لم يتم إرسال أي طلب، حاول مرة أخرى.',
      'The request could not be sent right now. No order was submitted; please try again.',
      'La demande n’a pas pu être envoyée. Aucune commande n’a été soumise ; réessayez.',
    );
    if (raw.contains('seller_pickup_not_configured')) {
      // Legacy server before the pickup-without-address migration.
      // Pickup is agreed with the seller in chat and needs no seller
      // pickup configuration, so never blame a missing configuration.
      return _t(
        'تعذر إرسال طلب الاستلام الشخصي حاليًا. لم يتم إرسال الطلب، حاول مرة أخرى.',
        'The personal-pickup request could not be sent right now. No order was submitted; please try again.',
        'La demande de retrait personnel n’a pas pu être envoyée. Aucune commande n’a été soumise ; réessayez.',
      );
    }
    if (raw.contains('out_of_stock') ||
        raw.contains('Product unavailable') ||
        raw.contains('Product is not available') ||
        raw.contains('not available for purchase')) {
      return _t(
        'المنتج أو الكمية المطلوبة لم تعد متاحة. حدّث الصفحة وحاول مرة أخرى.',
        'This item or quantity is no longer available. Refresh and try again.',
        'Cet article ou cette quantité n’est plus disponible. Actualisez et réessayez.',
      );
    }
    if (raw.contains('active purchase request already exists')) {
      return _t(
        'عندك طلب قائم على المنتج ده بالفعل. تابعه من طلباتك.',
        'You already have an active request for this item. Follow it from your orders.',
        'Vous avez déjà une demande en cours pour cet article. Suivez-la depuis vos commandes.',
      );
    }
    if (raw.contains('Authentication required') ||
        raw.contains('AuthException') ||
        raw.contains('42501')) {
      return _t(
        'سجّل الدخول الأول وبعدين ابعت الطلب.',
        'Please sign in first, then send the request.',
        'Connectez-vous d’abord, puis envoyez la demande.',
      );
    }
    // Preserve messages the service layer already localized for the
    // buyer, but only when they carry no raw-exception markers.
    final cleaned = raw.replaceFirst('Exception: ', '').trim();
    final looksRaw = cleaned.isEmpty ||
        cleaned.contains('Exception') ||
        cleaned.contains('Postgrest') ||
        cleaned.contains('FunctionsHttp') ||
        cleaned.contains('SocketException') ||
        cleaned.contains('ClientException') ||
        cleaned.contains('details:') ||
        cleaned.contains('hint:') ||
        cleaned.contains('code:') ||
        RegExp(r'\b[a-z]+(?:_[a-z]+)+\b').hasMatch(cleaned) ||
        RegExp(r'\b[0-9A-Z]{5}\b').hasMatch(cleaned);
    return looksRaw ? generic : cleaned;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_fulfillment == 'kenza_shipping' && _delivery == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_t(
          'اختار عنوان التوصيل الأول.',
          'Choose a delivery address first.',
          'Choisissez d’abord une adresse de livraison.',
        ))),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      late final String orderId;
      if (_isBundle) {
        final delivery = _delivery!;
        final result = await _transactions.createBundleOrder(
          sellerId: widget.product.ownerId,
          items: [
            for (final l in widget.bundleLines!)
              {
                'product_id': l.product.id,
                'variant_id': l.variantId,
                'quantity': l.quantity,
              },
          ],
          serviceAreaId: delivery['service_area_id'] as String,
          deliveryAddress: delivery['address'] as String,
          deliveryLatitude: (delivery['latitude'] as num).toDouble(),
          deliveryLongitude: (delivery['longitude'] as num).toDouble(),
          deliveryLandmark: delivery['landmark'] as String?,
        );
        orderId =
            (result['bundle_order_id'] ?? result['order_id'] ?? '').toString();
        if (orderId.isEmpty) {
          throw Exception(_t(
            'تعذر إرسال طلب الباندل. حاول مرة أخرى.',
            'The bundle request could not be sent. Try again.',
            'La demande groupée n’a pas pu être envoyée. Réessayez.',
          ));
        }
      } else if (_fulfillment == 'personal_pickup') {
        orderId = await _transactions.createPersonalPickupOrder(
          productId: widget.product.id,
          variantId: widget.variantId,
          quantity: widget.quantity,
        );
      } else {
        final delivery = _delivery!;
        orderId = await _transactions.createOrder(
          productId: widget.product.id,
          sellerId: widget.product.ownerId,
          price: widget.product.price,
          serviceAreaId: delivery['service_area_id'] as String,
          deliveryAddress: delivery['address'] as String,
          deliveryLandmark: delivery['landmark'] as String?,
          deliveryLatitude: (delivery['latitude'] as num).toDouble(),
          deliveryLongitude: (delivery['longitude'] as num).toDouble(),
          variantId: widget.variantId,
          quantity: widget.quantity,
          buyerProtectionSelected: _protection,
          checkoutPaymentMethod: _paymentMethod,
        );
      }
      if (!mounted) return;
      final shortId = orderId.length > 8 ? orderId.substring(0, 8) : orderId;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: Colors.green, size: 48),
          title: Text(_t('تم إرسال الطلب', 'Request sent', 'Demande envoyée')),
          content: Text(_t(
            'رقم الطلب: $shortId\nالحالة: بانتظار قبول البائع.\nبعد قبول البائع يكون أمامك ٢٤ ساعة لإتمام الدفع، وتقدر تتابع الطلب من طلباتك.',
            'Order number: $shortId\nStatus: waiting for the seller to accept.\nAfter acceptance you have 24 hours to pay, and you can follow it from your orders.',
            'Numéro de commande : $shortId\nStatut : en attente d’acceptation du vendeur.\nAprès acceptation, vous avez 24 heures pour payer.',
          )),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(_t('تمام', 'OK', 'OK')),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).pop(orderId);
    } catch (error, stackTrace) {
      // Raw cause logged; buyer sees only the friendly checkout message.
      debugPrint('Checkout submit failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyCheckoutError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _priceLine(String label, double value, {bool bold = false}) {
    final style = bold
        ? Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)
        : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(formatPrice(value), style: style),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final address = _delivery?['address']?.toString() ?? '';
    final landmark = _delivery?['landmark']?.toString() ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Text(_t('إتمام الطلب', 'Checkout', 'Finaliser la commande')),
        // Solid header: content scrolls under it, never through it,
        // with a light shadow once the page moves.
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 2,
        shadowColor: Colors.black.withValues(alpha: 0.12),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_t('المنتج', 'Item', 'Article'),
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (_isBundle) ...[
                    for (final l in widget.bundleLines!)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(child: Text(l.product.title)),
                            Text(
                                '${formatPrice(l.product.price)} × ${l.quantity}'),
                          ],
                        ),
                      ),
                    const SizedBox(height: 6),
                    Text(
                      _t(
                        'خصم الباندل (إن وجد) بيتحسب من إعدادات البائع وبيظهر في طلب الباندل بعد الإرسال.',
                        'Any bundle discount comes from the seller’s tiers and shows on the bundle order after sending.',
                        'La remise groupée éventuelle vient des paliers du vendeur et s’affiche après l’envoi.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ] else ...[
                    Text(widget.product.title,
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 6),
                    Text(
                        '${formatPrice(widget.product.price)} × ${widget.quantity}'),
                  ],
                  if (!_isBundle && widget.variantId != null) ...[
                    const SizedBox(height: 4),
                    Text(_t('المقاس/اللون المختار محفوظ مع الطلب', 'Selected variant will be saved with the order', 'La variante choisie sera enregistrée avec la commande'),
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(_t('طريقة الاستلام', 'Fulfilment', 'Mode de réception'),
              style: Theme.of(context).textTheme.titleMedium),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            value: 'kenza_shipping',
            groupValue: _fulfillment,
            onChanged: FeatureFlags.shippingPricingEnabled ? (value) => setState(() {
              _fulfillment = value!;
              _paymentMethod = FeatureFlags.paymentsEnabled ? 'card' : 'cash_on_delivery';
              _protection = false;
            }) : null,
            title: Text(_t('شحن كنزا', 'Kenza shipping', 'Livraison Kenza')),
            subtitle: Text(_t('الشحن يُحسب حسب المسافة', 'Shipping is calculated by distance', 'Livraison calculée selon la distance')),
          ),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            value: 'personal_pickup',
            groupValue: _fulfillment,
            // Bundle orders are delivery-only for now.
            onChanged: _isBundle
                ? null
                : (value) => setState(() {
              _fulfillment = value!;
              _protection = false;
                    _paymentMethod = 'offline';
                  }),
            title: Text(_t('استلام شخصي من البائع', 'Personal pickup', 'Retrait chez le vendeur')),
            subtitle: Text(_t('اتفاق مباشر بدون شحن أو حماية من كنزا', 'Direct arrangement without Kenza shipping or protection', 'Accord direct sans livraison ni protection Kenza')),
          ),
          const Divider(height: 24),
          if (_fulfillment == 'kenza_shipping') ...[
            Row(
              children: [
                Expanded(
                  child: Text(_t('عنوان التوصيل', 'Delivery address', 'Adresse de livraison'),
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                TextButton.icon(
                  onPressed: _chooseAddress,
                  icon: const Icon(Icons.location_on_outlined),
                  label: Text(_t('اختيار العنوان', 'Choose address', 'Choisir')),
                ),
              ],
            ),
            if (address.isEmpty)
              Text(_t('لم يتم اختيار عنوان بعد.', 'No address selected yet.', 'Aucune adresse sélectionnée.'),
                  style: TextStyle(color: colors.error))
            else ...[
              Text(address),
              if (landmark.isNotEmpty) Text('${_t('علامة مميزة', 'Landmark', 'Repère')}: $landmark'),
            ],
            const Divider(height: 24),
            if (_isBundle)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _t(
                    'طلب الباندل بيتبعت للبائع الأول؛ الدفع وحماية المشتري للباندل لسه مش مفعّلين، فمش هيتخصم أي مبلغ دلوقتي.',
                    'The bundle request goes to the seller first; bundle payment and buyer protection are not enabled yet, so nothing is charged now.',
                    'La demande groupée part d’abord au vendeur; le paiement et la protection groupés ne sont pas encore activés.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else ...[
            Text(_t('طريقة الدفع', 'Payment method', 'Mode de paiement'),
                style: Theme.of(context).textTheme.titleMedium),
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: 'card',
              groupValue: _paymentMethod,
              onChanged: FeatureFlags.paymentsEnabled
                  ? (value) => setState(() => _paymentMethod = value!)
                  : null,
              title: Text(_t('دفع إلكتروني بعد قبول البائع', 'Online payment after seller acceptance', 'Paiement en ligne après acceptation du vendeur')),
              subtitle: Text(_t('الدفع يتم في صفحة بوابة دفع مستضافة؛ بيانات البطاقة لا تمر على كنزا.', 'Payment opens the provider-hosted page; card details never pass through Kenza.', 'Le paiement se fait sur la page sécurisée du prestataire.')),
            ),
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: 'cash_on_delivery',
              groupValue: _paymentMethod,
              onChanged: (value) => setState(() {
                _paymentMethod = value!;
              }),
              title: Text(_t('الدفع نقدًا عند الاستلام', 'Cash on delivery', 'Paiement à la livraison')),
            ),
            if (FeatureFlags.buyerProtectionEnabled && FeatureFlags.buyerFeeEnabled)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _protection,
                onChanged: (value) => setState(() => _protection = value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(_t('حماية المشتري الاختيارية – $_protectionPercentLabel٪', 'Optional buyer protection – $_protectionPercentLabel%', 'Protection acheteur facultative – $_protectionPercentLabel %')),
                subtitle: Text(_t('تُحجز مستحقات البائع، وتقدر تقدم اعتراض خلال ٤٨ ساعة بعد تأكيد الاستلام.', 'Seller proceeds stay on hold; you can report a mismatch within 48 hours after confirming receipt.', 'Les fonds restent bloqués; vous pouvez signaler un problème dans les 48 heures après réception.')),
              ),
            ],
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_t(
                'الاستلام الشخصي باتفاقك مع البائع في شات التطبيق على المكان والوقت، وبدون رسوم شحن أو حماية من كنزا. الدفع للبائع مباشرة عند الاستلام.',
                'Personal pickup is arranged with the seller in the in-app chat (place and time), with no Kenza shipping or protection fee. You pay the seller directly at pickup.',
                'Le retrait personnel s’organise avec le vendeur dans la discussion de l’application (lieu et heure), sans frais de livraison ni de protection Kenza. Vous payez le vendeur directement lors du retrait.',
              )),
            ),
          const Divider(height: 24),
          Text(_t('ملخص المبلغ', 'Price summary', 'Récapitulatif'),
              style: Theme.of(context).textTheme.titleMedium),
          _priceLine(_t('سعر المنتجات (نهائي)', 'Product price (final)', 'Prix des produits (final)'), _itemsTotal),
          if (_protectionFee > 0)
            _priceLine(_t('حماية المشتري ($_protectionPercentLabel٪)', 'Buyer protection ($_protectionPercentLabel%)', 'Protection ($_protectionPercentLabel %)'), _protectionFee),
          if (_shipping > 0)
            _priceLine(_t('الشحن (يُحسب حسب المسافة)', 'Shipping (by distance)', 'Livraison (selon la distance)'), _shipping),
          const Divider(height: 18),
          _priceLine(_t('الإجمالي النهائي', 'Final total', 'Total final'), _total, bold: true),
          if (_fulfillment == 'kenza_shipping')
            Text(
              _t('الشحن متغير حسب المحافظة وشركة الشحن والمسافة.', 'Shipping varies by governorate, carrier and distance.', 'La livraison varie selon le gouvernorat, le transporteur et la distance.'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.secondary),
            ),
          const SizedBox(height: 10),
          Text(
            _fulfillment == 'personal_pickup'
                ? _t(
                    'إرسال الطلب لا يخصم أي مبلغ. لو البائع قبل، اتفقوا على مكان ووقت الاستلام في الشات وادفع له مباشرة عند الاستلام.',
                    'Submitting the request does not charge you. If the seller accepts, agree the pickup place and time in chat and pay them directly at pickup.',
                    'L’envoi de la demande ne débite rien. Si le vendeur accepte, convenez du lieu et de l’heure dans la discussion et payez-le directement lors du retrait.',
                  )
                : _t(
                    'إرسال الطلب لا يخصم أي مبلغ. بعد قبول البائع، يكون أمامك ٢٤ ساعة لإتمام الدفع الإلكتروني.',
                    'Submitting the request does not charge you. After seller acceptance, you have 24 hours to complete online payment.',
                    'L’envoi de la demande ne débite rien. Après acceptation, vous avez 24 heures pour payer en ligne.',
                  ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 12),
                      Text(_t('جارٍ إرسال الطلب...', 'Sending your request...', 'Envoi de la demande...')),
                    ],
                  )
                : Text(_t('تأكيد وإرسال الطلب', 'Confirm and send request', 'Confirmer et envoyer')),
          ),
        ],
      ),
    );
  }
}
