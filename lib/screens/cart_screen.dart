import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../services/cart_service.dart';
import '../services/marketplace_service.dart';
import '../utils/price_format.dart';
import 'checkout_screen.dart';

/// Cart grouped by seller: one saved cart, checkout splits per seller.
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

  void _reload() => setState(() => _items = _cart.items());

  Future<void> _checkoutGroup(List<Map<String, dynamic>> group) async {
    // Single product: real checkout. Multiple from same seller: bundle
    // checkout is the next step; start with the first product for now.
    final first = group.first;
    final product =
        await MarketplaceService().getProduct(first['product_id'] as String);
    if (!mounted || product == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CheckoutScreen(
          product: product,
          variantId: first['variant_id'] as String?,
          quantity: (first['quantity'] as num?)?.toInt() ?? 1,
        ),
      ),
    );
    _reload();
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
                          subtitle: Text(formatPrice(
                              (((item['products'] as Map?)?['price'] as num?) ??
                                          0)
                                      .toDouble() *
                                  ((item['quantity'] as num?)?.toInt() ?? 1))),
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
                            formatPrice(group.fold<double>(
                                0,
                                (sum, item) =>
                                    sum +
                                    (((item['products'] as Map?)?['price']
                                                as num?) ??
                                            0)
                                        .toDouble() *
                                        ((item['quantity'] as num?)?.toInt() ??
                                            1))),
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, color: navy),
                          ),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: red),
                          onPressed: () => _checkoutGroup(group),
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
