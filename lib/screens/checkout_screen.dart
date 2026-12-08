import 'package:material_ui/material_ui.dart';

import '../models/product.dart';
import '../config/feature_flags.dart';
import '../services/marketplace_transaction_service.dart';
import '../utils/price_format.dart';
import 'delivery_address_screen.dart';

/// Real, server-backed single-product checkout request.
/// Order creation is performed by the TEST Edge Function/RPC; no payment is
/// claimed at this stage. Payment becomes available after seller acceptance.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({
    super.key,
    required this.product,
    required this.variantId,
    required this.quantity,
  });

  final Product product;
  final String? variantId;
  final int quantity;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  MarketplaceTransactionService? _transactionService;

  MarketplaceTransactionService get _transactions =>
      _transactionService ??= MarketplaceTransactionService();

  String _fulfillment = FeatureFlags.shippingPricingEnabled ? 'kenza_shipping' : 'personal_pickup';
  String _paymentMethod = FeatureFlags.paymentsEnabled ? 'card' : 'cash_on_delivery';
  Map<String, dynamic>? _delivery;
  bool _protection = false;
  bool _submitting = false;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  bool get _fr => Localizations.localeOf(context).languageCode == 'fr';
  String _t(String ar, String en, [String? fr]) =>
      _ar ? ar : _fr ? (fr ?? en) : en;

  double get _itemsTotal => widget.product.price * widget.quantity;
  double get _shipping => _fulfillment == 'kenza_shipping' ? 70 : 0;
  double get _protectionFee =>
      _fulfillment == 'kenza_shipping' &&
              FeatureFlags.buyerProtectionEnabled &&
              FeatureFlags.buyerFeeEnabled &&
              _paymentMethod != 'cash_on_delivery' &&
              _protection
          ? _itemsTotal * 0.08
          : 0;
  double get _total => _itemsTotal + _shipping + _protectionFee;

  Future<void> _chooseAddress() async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => const DeliveryAddressScreen()),
    );
    if (result != null && mounted) setState(() => _delivery = result);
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
      if (_fulfillment == 'personal_pickup') {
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
      if (mounted) Navigator.of(context).pop(orderId);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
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
      appBar: AppBar(title: Text(_t('إتمام الطلب', 'Checkout', 'Finaliser la commande'))),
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
                  Text(widget.product.title,
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  Text('${formatPrice(widget.product.price)} × ${widget.quantity}'),
                  if (widget.variantId != null) ...[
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
            title: Text(_t('شحن كنزة', 'Kenza shipping', 'Livraison Kenza')),
            subtitle: Text(_t('توصيل للعنوان مع متابعة الطلب', 'Delivery to your address with order tracking', 'Livraison à votre adresse avec suivi')),
          ),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            value: 'personal_pickup',
            groupValue: _fulfillment,
            onChanged: (value) => setState(() {
              _fulfillment = value!;
              _protection = false;
              _paymentMethod = 'offline';
            }),
            title: Text(_t('استلام شخصي من البائع', 'Personal pickup', 'Retrait chez le vendeur')),
            subtitle: Text(_t('اتفاق مباشر بدون شحن أو حماية من كنزة', 'Direct arrangement without Kenza shipping or protection', 'Accord direct sans livraison ni protection Kenza')),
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
              subtitle: Text(_t('الدفع يتم في صفحة بوابة دفع مستضافة؛ بيانات البطاقة لا تمر على كنزة.', 'Payment opens the provider-hosted page; card details never pass through Kenza.', 'Le paiement se fait sur la page sécurisée du prestataire.')),
            ),
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: 'cash_on_delivery',
              groupValue: _paymentMethod,
              onChanged: (value) => setState(() {
                _paymentMethod = value!;
                _protection = false;
              }),
              title: Text(_t('الدفع نقدًا عند الاستلام', 'Cash on delivery', 'Paiement à la livraison')),
            ),
            if (FeatureFlags.buyerProtectionEnabled && FeatureFlags.buyerFeeEnabled && _paymentMethod != 'cash_on_delivery')
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _protection,
                onChanged: (value) => setState(() => _protection = value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(_t('حماية المشتري الاختيارية – ٨٪', 'Optional buyer protection – 8%', 'Protection acheteur facultative – 8 %')),
                subtitle: Text(_t('تُحجز مستحقات البائع، وتقدر تقدم اعتراض خلال ٤٨ ساعة بعد تأكيد الاستلام.', 'Seller proceeds stay on hold; you can report a mismatch within 48 hours after confirming receipt.', 'Les fonds restent bloqués; vous pouvez signaler un problème dans les 48 heures après réception.')),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(_t(
                  'رسوم الحماية مع الدفع عند الاستلام لم تُحسم بعد؛ لذلك لن تُضاف لهذا الطلب.',
                  'The protection-fee rule for cash on delivery is not approved yet, so no protection fee is added.',
                  'La règle de protection pour le paiement à la livraison n’est pas encore approuvée.',
                ), style: Theme.of(context).textTheme.bodySmall),
              ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_t(
                'الاستلام الشخصي بدون رسوم شحن أو حماية. تفاصيل الاستلام تظهر بعد قبول البائع.',
                'Personal pickup has no Kenza shipping or buyer-protection fee. Pickup details appear after seller acceptance.',
                'Le retrait personnel ne comporte pas de frais de livraison ni de protection.',
              )),
            ),
          const Divider(height: 24),
          Text(_t('ملخص المبلغ', 'Price summary', 'Récapitulatif'),
              style: Theme.of(context).textTheme.titleMedium),
          _priceLine(_t('قيمة المنتجات', 'Items subtotal', 'Sous-total'), _itemsTotal),
          if (_protectionFee > 0)
            _priceLine(_t('حماية المشتري (٨٪)', 'Buyer protection (8%)', 'Protection (8 %)'), _protectionFee),
          if (_shipping > 0)
            _priceLine(_t('الشحن التجريبي', 'Pilot shipping', 'Livraison pilote'), _shipping),
          const Divider(height: 18),
          _priceLine(_t('الإجمالي', 'Total', 'Total'), _total, bold: true),
          const SizedBox(height: 10),
          Text(
            _t(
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
                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_t('تأكيد وإرسال الطلب', 'Confirm and send request', 'Confirmer et envoyer')),
          ),
        ],
      ),
    );
  }
}
