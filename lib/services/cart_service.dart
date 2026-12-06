import 'package:supabase_flutter/supabase_flutter.dart';

/// Saved cart: products the buyer wants, across sellers. Adding to the
/// cart does NOT reserve stock (same as Amazon/Vinted); reservation starts
/// when the seller accepts the order. Checkout splits per seller.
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
    await _client.from('cart_items').upsert(
      {
        'user_id': userId,
        'product_id': productId,
        'variant_id': variantId,
        'quantity': quantity,
      },
      onConflict: 'user_id,product_id,variant_id',
    );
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
}
