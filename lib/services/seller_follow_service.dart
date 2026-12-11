import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Server-side seller follows (seller_follows table) with an on-device
/// fallback. The migration is applied to TEST first; until it is
/// approved for PROD every server call fails soft and the previous
/// SharedPreferences list keeps working. Device-only follows are pushed
/// up on load so nothing is lost when the table appears, and followers
/// then get an in-app notification when the seller publishes a product
/// (database trigger).
class SellerFollowService {
  SellerFollowService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  String? get _userId => _client.auth.currentUser?.id;

  Future<Set<String>> _localFollows() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList('followed_sellers') ?? const []).toSet();
  }

  Future<void> _saveLocal(Set<String> follows) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('followed_sellers', follows.toList());
  }

  /// All followed seller ids, merged from server + device.
  Future<Set<String>> loadFollows() async {
    final local = await _localFollows();
    final userId = _userId;
    if (userId == null) return local;
    try {
      final rows = await _client
          .from('seller_follows')
          .select('seller_id')
          .eq('follower_id', userId);
      final server = {
        for (final row in rows) row['seller_id'] as String,
      };
      final merged = {...server, ...local}..remove(userId);
      await _saveLocal(merged);
      for (final sellerId in merged.difference(server)) {
        await _insertFollow(userId, sellerId);
      }
      return merged;
    } catch (_) {
      return local;
    }
  }

  Future<bool> isFollowing(String sellerId) async =>
      (await loadFollows()).contains(sellerId);

  /// Toggle and return the new state. Local copy always updates first,
  /// so the button works offline / before the PROD migration.
  Future<bool> toggleFollow(String sellerId) async {
    final follows = await _localFollows();
    final nowFollowing = !follows.contains(sellerId);
    if (nowFollowing) {
      follows.add(sellerId);
    } else {
      follows.remove(sellerId);
    }
    await _saveLocal(follows);
    final userId = _userId;
    if (userId != null && userId != sellerId) {
      try {
        if (nowFollowing) {
          await _insertFollow(userId, sellerId);
        } else {
          await _client
              .from('seller_follows')
              .delete()
              .eq('follower_id', userId)
              .eq('seller_id', sellerId);
        }
      } catch (_) {
        // Local state is saved; server sync retries on next load.
      }
    }
    return nowFollowing;
  }

  Future<void> _insertFollow(String userId, String sellerId) async {
    await _client.from('seller_follows').upsert(
      {'follower_id': userId, 'seller_id': sellerId},
      onConflict: 'follower_id,seller_id',
      ignoreDuplicates: true,
    );
  }

  /// Public follower count, or null when unavailable (pre-migration).
  Future<int?> followerCount(String sellerId) async {
    try {
      final response = await _client.rpc(
        'get_seller_follower_count',
        params: {'p_seller_id': sellerId},
      );
      return (response as num?)?.toInt();
    } catch (_) {
      return null;
    }
  }
}
