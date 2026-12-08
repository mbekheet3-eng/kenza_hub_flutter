import 'package:supabase_flutter/supabase_flutter.dart';

/// Saved cart: products the buyer wants, across sellers. Adding to the
/// cart does NOT reserve stock (same as Amazon/Vinted); reservation starts
/// when the seller accepts the order. Checkout splits per seller.
///
/// Adapted from feature/checkout-ui-only for main (Phase B). Difference
/// from the source branch: no `upsert(onConflict: ...)` — a plain unique
/// constraint on (user_id, product_id, variant_id) never dedupes rows
/// whose variant_id is NULL, so re-adding a variant-less product created
/// duplicate cart rows. add() therefore looks the row up first (with an
/// explicit IS NULL match) and updates its quantity, and pack 03 adds a
/// coalesce-based unique index as the database backstop.
class CartService {
  CartService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<void> add({
    required String productId,
    String? variantId,
    int quantity = 1,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw Exception('login_required');
    if (quantity < 1) throw Exception('invalid_quantity');

    var query = _client
        .from('cart_items')
        .select('id,quantity')
        .eq('user_id', userId)
        .eq('product_id', productId);
    query = variantId == null
        ? query.isFilter('variant_id', null)
        : query.eq('variant_id', variantId);
    final existing = await query.maybeSingle();

    if (existing != null) {
      await _client.from('cart_items').update({
        'quantity': ((existing['quantity'] as num?)?.toInt() ?? 1) + quantity,
      }).eq('id', existing['id'] as String);
      return;
    }
    await _client.from('cart_items').insert({
      'user_id': userId,
      'product_id': productId,
      'variant_id': variantId,
      'quantity': quantity,
    });
  }

  Future<List<Map<String, dynamic>>> items() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return [];
    final rows = await _client
        .from('cart_items')
        .select(
            'id,product_id,variant_id,quantity,products(id,owner_id,title,price,status)')
        .eq('user_id', userId)
        .order('created_at');
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<void> remove(String cartItemId) async {
    await _client.from('cart_items').delete().eq('id', cartItemId);
  }

  /// Removes a seller group after its checkout request was sent, so the
  /// same items are not ordered twice from a stale cart.
  Future<void> removeAll(Iterable<String> cartItemIds) async {
    final ids = cartItemIds.toList();
    if (ids.isEmpty) return;
    await _client.from('cart_items').delete().inFilter('id', ids);
  }
}
