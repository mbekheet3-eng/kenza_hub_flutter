import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../config/feature_flags.dart';
import '../l10n/app_strings.dart';
import '../models/product.dart';
import '../services/cart_service.dart';
import '../services/marketplace_service.dart';
import '../utils/price_format.dart';
import 'checkout_screen.dart';

/// Cart grouped by seller: one saved cart, checkout splits per seller.
/// One product from a seller is a single order; several from the same
/// seller go through checkout as a bundle order (seller discount tiers
/// applied server-side), which requires FeatureFlags.bundlesEnabled.
///
/// Adapted from feature/checkout-ui-only onto main's checkout screen
/// (Phase B): error state with retry, unavailable items (unpublished or
/// the buyer's own product) are shown but cannot be checked out, and a
/// seller group leaves the cart once its order request was sent.
class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  AppStrings get _l10n => AppStrings.of(context)!;
  static const red = Color(0xFFC62828), navy = Color(0xFF0F172A);

  final _cart = CartService();
  late Future<List<Map<String, dynamic>>> _items = _cart.items();
  bool _checkingOut = false;

  void _reload() => setState(() => _items = _cart.items());

  bool _isAvailable(Map<String, dynamic> item) {
    final product = item['products'] as Map?;
    return product != null && product['status'] == 'published';
  }

  double _lineTotal(Map<String, dynamic> item) =>
      (((item['products'] as Map?)?['price'] as num?) ?? 0).toDouble() *
      ((item['quantity'] as num?)?.toInt() ?? 1);

  Future<void> _checkoutGroup(List<Map<String, dynamic>> group) async {
    if (_checkingOut) return;
    final available = group.where(_isAvailable).toList();
    if (available.isEmpty) return;
    if (available.length >= 2 &&
        (!FeatureFlags.bundlesEnabled ||
            !FeatureFlags.shippingPricingEnabled)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_l10n.cartBundleUnavailable)),
      );
      return;
    }
    setState(() => _checkingOut = true);
    try {
      final lines = <({Product product, String? variantId, int quantity})>[];
      for (final item in available) {
        final product =
            await MarketplaceService().getProduct(item['product_id'] as String);
        lines.add((
          product: product,
          variantId: item['variant_id'] as String?,
          quantity: (item['quantity'] as num?)?.toInt() ?? 1,
        ));
      }
      if (!mounted || lines.isEmpty) return;
      final orderId = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => CheckoutScreen(
            product: lines.first.product,
            variantId: lines.first.variantId,
            quantity: lines.first.quantity,
            bundleLines: lines.length >= 2 ? lines : null,
          ),
        ),
      );
      if (orderId != null && orderId.isNotEmpty) {
        await _cart.removeAll(available.map((i) => i['id'] as String));
      }
      if (mounted) _reload();
    } catch (error, stackTrace) {
      debugPrint('Cart checkout failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_l10n.cartLoadError)),
        );
      }
    } finally {
      if (mounted) setState(() => _checkingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F7F8),
      appBar: AppBar(title: Text(_l10n.cartTitle)),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_l10n.cartLoadError),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _reload,
                    child: const Icon(Icons.refresh),
                  ),
                ],
              ),
            );
          }
          final items = snapshot.data ?? [];
          if (items.isEmpty) {
            return Center(child: Text(_l10n.cartEmpty));
          }
          final bySeller = <String, List<Map<String, dynamic>>>{};
          for (final item in items) {
            final product = item['products'] as Map?;
            final sellerId = product?['owner_id']?.toString() ?? '';
            bySeller.putIfAbsent(sellerId, () => []).add(item);
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final group in bySeller.values) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: const Color(0xFFE0E2E6)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final item in group)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                              (item['products'] as Map?)?['title']?.toString() ??
                                  ''),
                          subtitle: Text(_isAvailable(item)
                              ? '${formatPrice(_lineTotal(item))} × ${(item['quantity'] as num?)?.toInt() ?? 1}'
                              : _l10n.cartItemUnavailable),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, color: red),
                            onPressed: () async {
                              await _cart.remove(item['id'] as String);
                              _reload();
                            },
                          ),
                        ),
                      const Divider(),
                      Row(children: [
                        Expanded(
                          child: Text(
                            formatPrice(group
                                .where(_isAvailable)
                                .fold<double>(
                                    0, (sum, item) => sum + _lineTotal(item))),
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, color: navy),
                          ),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: red),
                          onPressed: _checkingOut ||
                                  !group.any(_isAvailable)
                              ? null
                              : () => _checkoutGroup(group),
                          child: Text(_l10n.cartCheckoutSeller),
                        ),
                      ]),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
