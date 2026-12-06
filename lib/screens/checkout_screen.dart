import 'package:material_ui/material_ui.dart';

import '../config/feature_flags.dart';
import '../l10n/app_strings.dart';
import '../models/product.dart';
import '../services/marketplace_transaction_service.dart';
import '../utils/price_format.dart';
import 'delivery_address_screen.dart';

/// Real checkout: real product, real delivery address, real order creation
/// on the connected Supabase project (TEST builds point at the test DB).
/// Payment itself happens after the seller accepts (accept-first model);
/// the chosen method is shown in the summary for the pay step.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({
    super.key,
    required this.product,
    this.variantId,
    this.quantity = 1,
    this.bundleLines,
  });

  final Product product;
  final String? variantId;
  final int quantity;

  /// Same-seller bundle lines from the cart. When set with 2+ lines the
  /// order is created as a bundle order; discount tiers are derived
  /// server-side by the seller's settings.
  final List<({Product product, String? variantId, int quantity})>? bundleLines;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  AppStrings get _l10n => AppStrings.of(context)!;
  static const red = Color(0xFFC62828), navy = Color(0xFF0F172A);

  final _service = MarketplaceTransactionService();
  Map<String, dynamic>? _delivery;
  bool _protection = false;
  String _payment = 'card';
  bool _submitting = false;
  String? _orderId;

  bool get _isBundle => (widget.bundleLines?.length ?? 0) >= 2;
  double get _itemsTotal => _isBundle
      ? widget.bundleLines!
          .fold(0, (sum, l) => sum + l.product.price * l.quantity)
      : widget.product.price * widget.quantity;
  double get _shipping =>
      FeatureFlags.shippingFeeEgpPerShipment.toDouble();
  double get _protectionFee =>
      _protection ? _itemsTotal * FeatureFlags.buyerFeePercent / 100 : 0;
  double get _total => _itemsTotal + _shipping + _protectionFee;

  Future<void> _pickAddress() async {
    final delivery = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => const DeliveryAddressScreen()),
    );
    if (delivery != null && mounted) setState(() => _delivery = delivery);
  }

  Future<void> _confirm() async {
    if (_delivery == null) {
      await _pickAddress();
      if (_delivery == null || !mounted) return;
    }
    setState(() => _submitting = true);
    try {
      if (_isBundle) {
        final result = await _service.createBundleOrder(
          sellerId: widget.product.ownerId,
          items: [
            for (final l in widget.bundleLines!)
              {
                'product_id': l.product.id,
                'variant_id': l.variantId,
                'quantity': l.quantity,
              }
          ],
          serviceAreaId: _delivery!['service_area_id'] as String,
          deliveryAddress: _delivery!['address'] as String,
          deliveryLatitude: (_delivery!['latitude'] as num).toDouble(),
          deliveryLongitude: (_delivery!['longitude'] as num).toDouble(),
        );
        if (mounted) {
          setState(() => _orderId =
              (result['bundle_order_id'] ?? result['order_id'] ?? 'bundle')
                  .toString());
        }
        return;
      }
      final orderId = await _service.createOrder(
        productId: widget.product.id,
        sellerId: widget.product.ownerId,
        price: widget.product.price,
        serviceAreaId: _delivery!['service_area_id'] as String,
        deliveryAddress: _delivery!['address'] as String,
        deliveryLandmark: _delivery!['landmark'] as String?,
        deliveryLatitude: (_delivery!['latitude'] as num).toDouble(),
        deliveryLongitude: (_delivery!['longitude'] as num).toDouble(),
        variantId: widget.variantId,
        quantity: widget.quantity,
      );
      if (mounted) setState(() => _orderId = orderId);
    } catch (e) {
      if (mounted) {
        final raw = e.toString();
        final message = raw.contains('active purchase request')
            ? _l10n.checkoutActiveOrderExists
            : raw.replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _card(String title, Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xFFE0E2E6)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: const TextStyle(
                  color: navy, fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          child,
        ]),
      );

  Widget _row(String label, double value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label)),
          Text(formatPrice(value),
              style: TextStyle(
                  fontWeight: bold ? FontWeight.w900 : FontWeight.w600)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    if (_orderId != null) {
      return Scaffold(
        appBar: AppBar(title: Text(_l10n.checkoutTitle)),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: _card(
            _l10n.checkoutSellerAccepted,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_l10n.checkoutReservedPayWithin),
              const SizedBox(height: 8),
              Text('Order: $_orderId',
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: red),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(_l10n.checkoutBackToProduct),
                ),
              ),
            ]),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF7F7F8),
      appBar: AppBar(title: Text(_l10n.checkoutTitle)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _card(
          _l10n.checkoutProducts,
          _isBundle
              ? Column(children: [
                  for (final l in widget.bundleLines!)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(l.quantity > 1
                          ? '${l.product.title} × ${l.quantity}'
                          : l.product.title),
                      trailing:
                          Text(formatPrice(l.product.price * l.quantity)),
                    ),
                  Text(_l10n.checkoutBundleDiscountOnSeller,
                      style: const TextStyle(
                          fontSize: 12, color: Colors.black54)),
                ])
              : Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: product.imageUrls.isNotEmpty
                  ? Image.network(product.imageUrls.first,
                      width: 64, height: 64, fit: BoxFit.cover)
                  : Container(
                      width: 64,
                      height: 64,
                      color: const Color(0xFFE8E8EA),
                      child: const Icon(Icons.shopping_bag_outlined,
                          color: navy, size: 28),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        widget.quantity > 1
                            ? '${product.title} × ${widget.quantity}'
                            : product.title,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    if (product.size != null || product.condition != null)
                      Text(
                        [product.size, product.condition]
                            .whereType<String>()
                            .join(' • '),
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black54),
                      ),
                  ]),
            ),
            Text(formatPrice(_itemsTotal),
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
        ),
        _card(
          _l10n.checkoutHomeDelivery,
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.location_on_outlined, color: navy),
            title: Text(_delivery?['address']?.toString() ??
                _l10n.checkoutSavedAddress),
            trailing: const Icon(Icons.edit_outlined, color: red),
            onTap: _pickAddress,
          ),
        ),
        _card(
          _l10n.checkoutProtectionOptional,
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            activeColor: red,
            value: _protection,
            onChanged: (v) => setState(() => _protection = v ?? false),
            title: Text(_l10n.checkoutEnableProtection),
            subtitle: Text(_l10n.checkoutProtectionHint),
          ),
        ),
        _card(
          _l10n.checkoutPaymentMethod,
          Column(children: [
            for (final (value, icon, label) in [
              ('card', Icons.credit_card, _l10n.checkoutCard),
              ('instapay', Icons.bolt_outlined, _l10n.checkoutInstapay),
              ('wallet', Icons.phone_android, _l10n.checkoutWallet),
              ('cod', Icons.payments_outlined, _l10n.checkoutCod),
            ])
              RadioListTile<String>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                activeColor: red,
                value: value,
                groupValue: _payment,
                onChanged: (v) => setState(() => _payment = v ?? 'card'),
                secondary: Icon(icon, color: navy),
                title: Text(label),
              ),
            if (_payment == 'cod') Text(_l10n.checkoutCodNote),
            if (_protection && _payment != 'cod') Text(_l10n.checkoutHeldNote),
          ]),
        ),
        _card(
          _l10n.checkoutOrderSummary,
          Column(children: [
            _row(_l10n.checkoutProductsPrice, _itemsTotal),
            _row(_l10n.checkoutShipping, _shipping),
            if (_protection) _row(_l10n.checkoutProtectionFee, _protectionFee),
            const Divider(),
            _row(_l10n.checkoutTotal, _total, bold: true),
          ]),
        ),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: red),
            onPressed: _submitting ? null : _confirm,
            child: _submitting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2))
                : Text(_l10n.checkoutConfirmOrder(formatPrice(_total)),
                    style: const TextStyle(fontWeight: FontWeight.w900)),
          ),
        ),
      ]),
    );
  }
}
