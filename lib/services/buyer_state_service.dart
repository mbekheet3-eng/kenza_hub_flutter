import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Server-side buyer state (saved searches, hidden finished transactions,
/// daily offer count) with an on-device fallback.
///
/// The backing tables ship in migration
/// 20261211193000_server_saved_searches_hidden_finished_offer_limit.sql,
/// which is applied to TEST first. Until it is approved and applied to
/// PROD, every server call here fails soft and the previous
/// SharedPreferences behaviour keeps working unchanged. Local values are
/// always kept as a cache and are merged into the server copy on load, so
/// nothing saved on the device is lost when the tables appear.
class BuyerStateService {
  BuyerStateService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  static const int dailyOfferLimit = 25;
  static const int _maxSavedSearches = 10;

  String? get _userId => _client.auth.currentUser?.id;

  // ---------------------------------------------------------------------
  // Saved searches
  // ---------------------------------------------------------------------

  Future<List<String>> loadSavedSearches() async {
    final prefs = await SharedPreferences.getInstance();
    final local = prefs.getStringList('saved_searches') ?? const <String>[];
    final userId = _userId;
    if (userId == null) return local;
    try {
      final rows = await _client
          .from('saved_searches')
          .select('query')
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(_maxSavedSearches);
      final server = [
        for (final row in rows)
          if ((row['query'] as String?)?.trim().isNotEmpty == true)
            (row['query'] as String).trim(),
      ];
      final merged = <String>[];
      for (final query in [...server, ...local]) {
        if (!merged.any((e) => e.toLowerCase() == query.toLowerCase())) {
          merged.add(query);
        }
      }
      final capped = merged.take(_maxSavedSearches).toList();
      await prefs.setStringList('saved_searches', capped);
      // Push device-only searches up so they follow the account.
      final serverLower = server.map((e) => e.toLowerCase()).toSet();
      for (final query in capped) {
        if (!serverLower.contains(query.toLowerCase())) {
          await _upsertSavedSearch(userId, query);
        }
      }
      return capped;
    } catch (_) {
      // Table absent (PROD before the migration is approved) or offline:
      // the on-device list is the source of truth, as before.
      return local;
    }
  }

  Future<List<String>> saveSearch(String rawQuery) async {
    final query = rawQuery.trim();
    final prefs = await SharedPreferences.getInstance();
    final current = prefs.getStringList('saved_searches') ?? const <String>[];
    if (query.isEmpty) return current;
    final list = [
      query,
      ...current.where((e) => e.toLowerCase() != query.toLowerCase()),
    ].take(_maxSavedSearches).toList();
    await prefs.setStringList('saved_searches', list);
    final userId = _userId;
    if (userId != null) {
      try {
        await _upsertSavedSearch(userId, query);
      } catch (_) {
        // Local copy already saved; server sync retries on next load.
      }
    }
    return list;
  }

  Future<void> _upsertSavedSearch(String userId, String query) async {
    await _client.from('saved_searches').upsert(
      {'user_id': userId, 'query': query},
      onConflict: 'user_id,query',
      ignoreDuplicates: true,
    );
  }

  // ---------------------------------------------------------------------
  // Hidden finished transactions (keys look like "offer:<uuid>")
  // ---------------------------------------------------------------------

  Future<Set<String>> loadHiddenFinished() async {
    final prefs = await SharedPreferences.getInstance();
    final local =
        (prefs.getStringList('hidden_finished_transactions') ?? const [])
            .toSet();
    final userId = _userId;
    if (userId == null) return local;
    try {
      final rows = await _client
          .from('hidden_finished_transactions')
          .select('transaction_kind,transaction_id')
          .eq('user_id', userId);
      final merged = <String>{
        ...local,
        for (final row in rows)
          '${row['transaction_kind']}:${row['transaction_id']}',
      };
      await prefs.setStringList(
          'hidden_finished_transactions', merged.toList());
      // Push device-only hides up so they follow the account.
      final serverKeys = {
        for (final row in rows)
          '${row['transaction_kind']}:${row['transaction_id']}',
      };
      for (final key in merged.difference(serverKeys)) {
        await _upsertHiddenFinished(userId, key);
      }
      return merged;
    } catch (_) {
      return local;
    }
  }

  Future<Set<String>> hideFinished(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final current =
        (prefs.getStringList('hidden_finished_transactions') ?? const [])
            .toSet();
    final updated = {...current, key};
    await prefs.setStringList(
        'hidden_finished_transactions', updated.toList());
    final userId = _userId;
    if (userId != null) {
      try {
        await _upsertHiddenFinished(userId, key);
      } catch (_) {
        // Local copy already saved; server sync retries on next load.
      }
    }
    return updated;
  }

  Future<void> _upsertHiddenFinished(String userId, String key) async {
    final split = key.indexOf(':');
    if (split <= 0) return;
    await _client.from('hidden_finished_transactions').upsert(
      {
        'user_id': userId,
        'transaction_kind': key.substring(0, split),
        'transaction_id': key.substring(split + 1),
      },
      onConflict: 'user_id,transaction_kind,transaction_id',
      ignoreDuplicates: true,
    );
  }

  // ---------------------------------------------------------------------
  // Daily offer limit
  // ---------------------------------------------------------------------

  /// Offers the buyer has really created today, counted on the server
  /// from product_offers so the limit cannot be reset by switching
  /// devices. Falls back to the on-device counter if the query fails.
  /// A matching database trigger enforces the same limit on insert once
  /// the migration is applied.
  Future<int> offersCreatedToday() async {
    final userId = _userId;
    if (userId != null) {
      try {
        final now = DateTime.now();
        final startOfDay = DateTime(now.year, now.month, now.day);
        final rows = await _client
            .from('product_offers')
            .select('id')
            .eq('buyer_id', userId)
            .gte('created_at', startOfDay.toUtc().toIso8601String());
        return rows.length;
      } catch (_) {
        // Fall through to the local counter.
      }
    }
    final prefs = await SharedPreferences.getInstance();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    return prefs.getString('offers_date') == today
        ? (prefs.getInt('offers_count') ?? 0)
        : 0;
  }

  /// Keep the on-device counter in step after a successful offer, so the
  /// fallback path stays roughly correct if the server count is later
  /// unavailable.
  Future<void> recordOfferCreatedLocally(int offersTodayBefore) async {
    final prefs = await SharedPreferences.getInstance();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    await prefs.setString('offers_date', today);
    await prefs.setInt('offers_count', offersTodayBefore + 1);
  }
}
