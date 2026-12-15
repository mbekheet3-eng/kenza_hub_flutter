import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_locale.dart';
import '../data/category_labels.dart';
import '../l10n/app_strings.dart';
import '../models/category.dart';
import '../models/product.dart';
import '../models/service_area.dart';
import '../utils/product_condition.dart';
import '../utils/product_image_paths.dart' as image_paths;
import 'image_processing_service.dart';

class ImageSearchUnavailableException implements Exception {
  const ImageSearchUnavailableException();

  @override
  String toString() => 'Image search temporarily unavailable';
}

class MarketplaceSearchPage {
  const MarketplaceSearchPage({
    required this.products,
    required this.totalCount,
    required this.hasMore,
  });

  final List<Product> products;
  final int totalCount;
  final bool hasMore;
}

class ProductEngagement {
  const ProductEngagement({this.views, this.favorites = 0, this.offers = 0});
  final int? views;
  final int favorites;
  final int offers;
}

class SellerStatsSummary {
  const SellerStatsSummary({
    this.soldCount = 0,
    this.revenue = 0,
    this.pendingOrders = 0,
    this.pendingOffers = 0,
  });
  final int soldCount;
  final double revenue;
  final int pendingOrders;
  final int pendingOffers;
}

/// Per-photo upload state reported to the publish form so each thumbnail
/// can show its own spinner/check instead of one opaque blocking spinner.
enum ImageUploadState { uploading, done, failed }

/// [imageIndex] is the index inside the list of newly picked photos
/// (0-based); the form offsets it past any already-saved photos when
/// editing. [totalImages] is how many new photos are being uploaded.
typedef ImageUploadProgressCallback = void Function(
  int imageIndex,
  int totalImages,
  ImageUploadState state,
);

/// A photo could not be uploaded even after retries. [message] is already
/// localized and names the photo by its 1-based position, so the form can
/// show it verbatim instead of a generic network error.
class ProductImageUploadException implements Exception {
  const ProductImageUploadException(this.message, {required this.imageIndex});

  final String message;
  final int imageIndex;

  @override
  String toString() => message;
}

/// Result of saving a listing. When [reviewPending] is true the listing is
/// saved as a draft and image review is running in the background: the
/// seller is told it is under review and can leave immediately instead of
/// waiting on the review service. [reviewCompletion] resolves to true only
/// when the review approved and published the listing (used to chain
/// auction creation, which needs a published product); it never throws.
class ProductSaveResult {
  const ProductSaveResult({
    required this.productId,
    required this.reviewPending,
    this.reviewCompletion,
  });

  final String productId;
  final bool reviewPending;
  final Future<bool>? reviewCompletion;
}

enum _ReviewOutcome { approved, rejected, pending }

class _CachedSignedImageUrl {
  const _CachedSignedImageUrl(this.url, this.expiresAt);

  final String url;
  final DateTime expiresAt;
}

class MarketplaceService {
  MarketplaceService({SupabaseClient? client, ImageProcessingService? imageProcessing})
      : _client = client ?? Supabase.instance.client,
        _imageProcessing = imageProcessing ?? ImageProcessingService();

  final SupabaseClient _client;
  final ImageProcessingService _imageProcessing;

  Future<AppStrings> _localizedStrings() =>
      AppStrings.delegate.load(AppLocale.notifier.value);
  Future<List<Category>>? _categoriesCache;
  Future<List<ServiceArea>> getActiveServiceAreas() async {
    final rows = await _client
        .from('service_areas')
        .select('id,governorate,city,name_ar,name_en,name_fr,max_road_distance_km')
        .eq('is_active', true)
        .order('governorate')
        .order('city')
        .order('name_ar');
    return rows
        .map((row) => ServiceArea.fromMap(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  Future<Map<String, double>?> getProductPickupPoint(String productId) async {
    final response = await _client.rpc(
      'get_product_pickup_point',
      params: {'p_product_id': productId},
    );
    if (response is! List || response.isEmpty || response.first is! Map) {
      return null;
    }
    final row = Map<String, dynamic>.from(response.first as Map);
    final latitude = (row['latitude'] as num?)?.toDouble();
    final longitude = (row['longitude'] as num?)?.toDouble();
    if (latitude == null || longitude == null) return null;
    return {'latitude': latitude, 'longitude': longitude};
  }

  Future<void> saveProductPickupPoint({
    required String productId,
    required double latitude,
    required double longitude,
  }) async {
    await _client.rpc('set_product_pickup_point', params: {
      'p_product_id': productId,
      'p_latitude': latitude,
      'p_longitude': longitude,
    });
  }

  Future<void> removeProductPickupPoint(String productId) async {
    await _client.rpc('clear_product_pickup_point', params: {
      'p_product_id': productId,
    });
  }
  static const String bucket = 'product-images';
  static const int maxImageBytes = 10 * 1024 * 1024;
  Future<bool> isActiveProSeller() async {
    final user = _client.auth.currentUser;
    if (user == null) return false;
    final row = await _client.from('account_roles').select('id')
      .eq('user_id', user.id).eq('role', 'pro_seller')
      .eq('is_active', true).maybeSingle();
    return row != null;
  }

  Future<void> _syncProductVariants(String productId, List<ProductVariant> variants) async {
    final current = await _client.from('product_variants').select('id').eq('product_id', productId);
    final currentIds = current.map((r) => r['id'] as String).toSet();
    final retained = variants.where((v) => v.id != null).map((v) => v.id!).toSet();
    for (final v in variants) {
      if (v.id == null) {
        await _client.from('product_variants').insert(v.toInsertMap(productId));
      } else {
        await _client.from('product_variants').update({
          'color': v.color, 'size': v.size, 'quantity': v.quantity,
        }).eq('id', v.id!).eq('product_id', productId);
      }
    }
    final removed = currentIds.difference(retained);
    if (removed.isNotEmpty) {
      await _client.from('product_variants').delete()
        .eq('product_id', productId).inFilter('id', removed.toList());
    }
  }

  static const int maxImages = 8;

  Future<String?> getMyGender() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    final row = await _client
        .from('profiles')
        .select('gender')
        .eq('id', user.id)
        .maybeSingle();
    return row?['gender'] as String?;
  }

  Future<Map<String, dynamic>?> getPublicMemberProfile(String memberId) async {
    return _client
        .from('member_public_profiles')
        .select('first_name,avatar_url,last_active_at')
        .eq('id', memberId)
        .maybeSingle();
  }

  /// Orders this seller actually sold (delivered + completed).
  /// Best-effort: returns 0 if the RPC is unavailable.
  Future<int> getSellerSoldCount(String sellerId) async {
    final response = await _client.rpc(
      'get_seller_sold_count',
      params: {'p_seller_id': sellerId},
    );
    return (response as num?)?.toInt() ?? 0;
  }

  /// Refreshes the signed-in user's public "last active" timestamp.
  /// Best-effort: silently does nothing for guests or on failure.
  /// Public favorite count for a product. Returns 0 for unpublished or
  /// never-favorited products, and on any failure. Never throws.
  Future<int> getFavoriteCount(String productId) async {
    try {
      final response = await _client.rpc(
        'get_favorite_count',
        params: {'p_product_id': productId},
      );
      return (response as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Favorite counts for many products in ONE request via the batch RPC
  /// (migration 20261212010000, TEST first). Until that RPC reaches an
  /// environment, fall back to the single-product RPC but capped at 4
  /// concurrent calls with a per-call timeout, instead of firing one
  /// request per product all at once (the منتجاتي slowness: a seller
  /// with dozens of listings flooded mobile data and blocked the screen).
  Future<Map<String, int>> getFavoriteCounts(List<String> productIds) async {
    if (productIds.isEmpty) return {};
    try {
      final rows = await _client.rpc(
        'get_favorite_counts',
        params: {'p_product_ids': productIds},
      ).timeout(const Duration(seconds: 10));
      final counts = <String, int>{for (final id in productIds) id: 0};
      for (final row in rows as List<dynamic>) {
        final map = Map<String, dynamic>.from(row as Map);
        counts[map['product_id'] as String] =
            (map['favorite_count'] as num?)?.toInt() ?? 0;
      }
      return counts;
    } catch (_) {
      final counts = <String, int>{};
      for (var i = 0; i < productIds.length; i += 4) {
        final chunk = productIds.skip(i).take(4).toList();
        final chunkCounts = await Future.wait(
          chunk.map(
            (id) => getFavoriteCount(id)
                .timeout(const Duration(seconds: 8), onTimeout: () => 0),
          ),
        );
        for (var j = 0; j < chunk.length; j++) {
          counts[chunk[j]] = chunkCounts[j];
        }
      }
      return counts;
    }
  }

  Future<void> touchLastActive() async {
    if (_client.auth.currentUser == null) return;
    await _client.rpc('touch_last_active');
  }

  Future<Map<String, dynamic>> getSellerPublicDetails(String sellerId) async {
    final results = await Future.wait<dynamic>([
      _client.from('seller_public_locations')
          .select('governorate,city,area')
          .eq('seller_id', sellerId)
          .maybeSingle(),
      _client.from('seller_review_summaries')
          .select('average_rating,review_count')
          .eq('seller_id', sellerId)
          .maybeSingle(),
      _client.from('seller_public_reviews')
          .select('id,rating,comment,created_at')
          .eq('seller_id', sellerId)
          .order('created_at', ascending: false)
          .limit(20),
      _client.from('seller_public_badges')
          .select('badge_type,verified_at')
          .eq('seller_id', sellerId),
    ]);
    return {
      'location': results[0] as Map<String, dynamic>?,
      'summary': results[1] as Map<String, dynamic>?,
      'reviews': (results[2] as List).cast<Map<String, dynamic>>(),
      'badges': (results[3] as List).cast<Map<String, dynamic>>(),
    };
  }

  Future<void> saveSellerPublicLocation({
    required String governorate,
    required String city,
    String? area,
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw Exception('Authentication required');
    await _client.from('seller_public_locations').upsert({
      'seller_id': userId,
      'governorate': governorate.trim(),
      'city': city.trim(),
      'area': area?.trim().isEmpty == true ? null : area?.trim(),
    }, onConflict: 'seller_id');
  }

  Future<void> removeSellerPublicLocation() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw Exception('Authentication required');
    await _client.from('seller_public_locations').delete().eq('seller_id', userId);
  }

  Future<List<Category>> getCategories() async {
    final cached = _categoriesCache;
    if (cached != null) return cached;

    final request = _loadCategories();
    _categoriesCache = request;
    try {
      return await request;
    } catch (_) {
      _categoriesCache = null;
      rethrow;
    }
  }

  Future<List<Category>> _loadCategories() async {
    final rows = await _client
        .from('categories')
        .select('id,parent_id,name_ar,name_en,name_fr,slug,sort_order')
        .eq('is_active', true)
        .order('sort_order');
    const hiddenGenericCategories = {'clothes-other', 'shoes-other'};
    return rows
        .where((row) => !hiddenGenericCategories.contains(row['slug']))
        .map((row) => Category.fromMap(row))
        .toList();
  }

  Set<String> _categoryScopeIds(
    List<Category> categories,
    Set<String> selectedIds,
  ) {
    final result = <String>{};
    final pending = selectedIds.toList();
    while (pending.isNotEmpty) {
      final currentId = pending.removeLast();
      if (!result.add(currentId)) continue;
      for (final child in categories.where((item) => item.parentId == currentId)) {
        pending.add(child.id);
      }
    }
    return result;
  }

  /// Published product count per category id, for ordering subcategories
  /// by activity and showing the count beside each one.
  ///
  /// Counted server-side (published_product_counts_by_category RPC):
  /// fetching one row per product client-side silently stops at the
  /// PostgREST 1000-row cap, so counts would freeze once the catalogue
  /// passes 1000 published products. Falls back to the old client-side
  /// count if the RPC is not deployed yet (e.g. PROD before the
  /// migration is approved there), so the app works either way.
  Future<Map<String, int>> getPublishedProductCountsByCategory() async {
    try {
      final rows =
          await _client.rpc('published_product_counts_by_category');
      if (rows is List) {
        final counts = <String, int>{};
        for (final row in rows) {
          if (row is! Map) continue;
          final id = row['category_id']?.toString();
          final count = (row['product_count'] as num?)?.toInt();
          if (id != null && count != null) counts[id] = count;
        }
        return counts;
      }
    } catch (_) {
      // RPC unavailable: fall through to the client-side count.
    }
    final rows = await _client
        .from('products')
        .select('category_id')
        .eq('status', 'published');
    final counts = <String, int>{};
    for (final row in rows) {
      final id = row['category_id']?.toString();
      if (id != null) counts[id] = (counts[id] ?? 0) + 1;
    }
    return counts;
  }

  Future<List<Product>> getPublishedProducts({
    String? categoryId,
    String? query,
    int limit = 40,
    int offset = 0,
    double? latitude,
    double? longitude,
  }) async =>
      (await getPublishedProductsOrdered(
        categoryId: categoryId,
        query: query,
        limit: limit,
        offset: offset,
        latitude: latitude,
        longitude: longitude,
      ))
          .products;

  /// Same feed as [getPublishedProducts], plus which ordering actually
  /// applied. [sort] is 'nearest' (default), 'newest', 'price_low' or
  /// 'price_high'. Nearest only applies to the plain feed (no category,
  /// no query) with a known position; otherwise it falls back to
  /// newest and [nearestApplied] is false, so the UI never claims a
  /// nearest ordering that did not happen.
  Future<({List<Product> products, bool nearestApplied})>
      getPublishedProductsOrdered({
    String? categoryId,
    String? query,
    int limit = 40,
    int offset = 0,
    double? latitude,
    double? longitude,
    String sort = 'nearest',
  }) async {
    // Nearest-first on the plain home feed when we know where the
    // member is. Coordinates stay server-side; only ordered ids return.
    if (sort == 'nearest' &&
        latitude != null &&
        longitude != null &&
        (categoryId == null || categoryId.isEmpty) &&
        (query == null || query.trim().isEmpty)) {
      try {
        final rows = await _client.rpc(
          'nearest_product_ids',
          params: {
            'p_latitude': latitude,
            'p_longitude': longitude,
            'p_limit': limit,
            'p_offset': offset,
          },
        );
        final ids = (rows as List<dynamic>)
            .map((row) => (row as Map)['product_id']?.toString())
            .whereType<String>()
            .toList();
        if (ids.isNotEmpty) {
          final products = await getProductsByIds(ids);
          final byId = {for (final product in products) product.id: product};
          return (
            products: ids
                .map((id) => byId[id])
                .whereType<Product>()
                .toList(),
            nearestApplied: true,
          );
        }
      } catch (_) {
        // Fall through to the normal newest-first feed.
      }
    }
    var request = _client
        .from('products')
        .select(
          'id,owner_id,category_id,title,description,custom_category_name,price,currency,audience,condition,location,quantity,size,brand,material,defects,service_area_id,status,has_variants,created_at,product_images(id,storage_path,sort_order),product_variants(id,color,size,quantity)',
        )
        .eq('status', 'published');

    final categories = await getCategories();
    final searchSlugs = CategoryLabels.searchSlugs(query);
    final searchCategoryIds = categories
        .where((item) => searchSlugs.contains(item.slug))
        .map((item) => item.id)
        .toSet();

    Set<String>? categoryScope;
    if (categoryId != null && categoryId.isNotEmpty) {
      categoryScope = _categoryScopeIds(categories, {categoryId});
    }
    if (searchCategoryIds.isNotEmpty) {
      final intentScope = _categoryScopeIds(categories, searchCategoryIds);
      categoryScope = categoryScope == null
          ? intentScope
          : categoryScope.intersection(intentScope);
    }

    if (categoryScope != null) {
      if (categoryScope.isEmpty) {
        return (products: <Product>[], nearestApplied: false);
      }
      request = request.inFilter('category_id', categoryScope.toList());
    }

    final normalizedQuery = query?.trim() ?? '';
    final isCategoryIntent = searchSlugs.isNotEmpty;
    if (normalizedQuery.isNotEmpty && !isCategoryIntent) {
      request = request.ilike('title', '%$normalizedQuery%');
    }

    final safeLimit = limit.clamp(1, 100).toInt();
    final safeOffset = offset < 0 ? 0 : offset;
    final ordered = switch (sort) {
      'price_low' => request.order('price', ascending: true),
      'price_high' => request.order('price', ascending: false),
      _ => request.order('created_at', ascending: false),
    };
    final rows = await ordered
        .order('id', ascending: true)
        .range(safeOffset, safeOffset + safeLimit - 1);
    return (products: await _mapProducts(rows), nearestApplied: false);
  }

  /// Product ids ordered nearest-first for a known position. Only ids
  /// return; coordinates stay server-side (same RPC as the home feed).
  Future<List<String>> getNearestProductIds({
    required double latitude,
    required double longitude,
    int limit = 200,
  }) async {
    final rows = await _client.rpc(
      'nearest_product_ids',
      params: {
        'p_latitude': latitude,
        'p_longitude': longitude,
        'p_limit': limit,
        'p_offset': 0,
      },
    );
    return (rows as List<dynamic>)
        .map((row) => (row as Map)['product_id']?.toString())
        .whereType<String>()
        .toList();
  }

  Future<MarketplaceSearchPage> searchProducts({
    String query = '',
    String? categoryId,
    double? minPrice,
    double? maxPrice,
    String sort = 'relevance',
    int limit = 20,
    int offset = 0,
    String? governorate,
    String? city,
    String? audience,
    String saleType = 'all',
    String? condition,
    String? size,
    String? brand,
    String? colour,
  }) async {
    final hasServerFilters = governorate != null ||
        city != null ||
        audience != null ||
        saleType != 'all' ||
        condition != null ||
        size != null ||
        brand != null ||
        colour != null;
    if (hasServerFilters) {
      return _searchProductsFiltered(
        query: query,
        categoryId: categoryId,
        minPrice: minPrice,
        maxPrice: maxPrice,
        sort: sort,
        limit: limit,
        offset: offset,
        governorate: governorate,
        city: city,
        audience: audience,
        saleType: saleType,
        condition: condition,
        size: size,
        brand: brand,
        colour: colour,
      );
    }
    final response = await _client.rpc(
      'search_products',
      params: {
        'search_query': query,
        'p_category_id': categoryId,
        'p_min_price': minPrice,
        'p_max_price': maxPrice,
        'p_sort': sort,
        'p_limit': limit,
        'p_offset': offset,
      },
    );

    if (response is! Map) {
      throw Exception('Invalid search response');
    }
    final payload = Map<String, dynamic>.from(response);
    final itemRows = (payload['items'] as List<dynamic>? ?? []);
    final ids = itemRows
        .whereType<Map>()
        .map((item) => item['id'])
        .whereType<String>()
        .toList();

    final loadedProducts = await getProductsByIds(ids);
    final byId = {for (final product in loadedProducts) product.id: product};
    final orderedProducts = ids
        .map((id) => byId[id])
        .whereType<Product>()
        .toList();

    return MarketplaceSearchPage(
      products: orderedProducts,
      totalCount: (payload['total_count'] as num?)?.toInt() ??
          orderedProducts.length,
      hasMore: payload['has_more'] == true,
    );
  }


  /// Server-side filtered search (governorate/city, listing audience,
  /// sale type, condition, size, brand, colour). Every narrowing runs
  /// in Postgres via PostgREST, so a matching product is never hidden
  /// just because its page had not loaded yet. No migration needed:
  /// products.location carries the Arabic governorate/city string,
  /// seller_public_locations covers sellers who set a public location,
  /// and active auctions come from the existing list RPC.
  Future<MarketplaceSearchPage> _searchProductsFiltered({
    required String query,
    String? categoryId,
    double? minPrice,
    double? maxPrice,
    required String sort,
    required int limit,
    required int offset,
    String? governorate,
    String? city,
    String? audience,
    required String saleType,
    String? condition,
    String? size,
    String? brand,
    String? colour,
  }) async {
    final safeLimit = limit.clamp(1, 50).toInt();
    final safeOffset = offset < 0 ? 0 : offset;

    // Auction product ids (active only; ending-soon within 24h).
    List<String>? auctionIds;
    if (saleType == 'auction' || saleType == 'ending_soon' ||
        saleType == 'buy_now') {
      try {
        final rows = await _client.rpc('list_active_auctions', params: {
          'p_search': null,
          'p_category_ids': null,
          'p_ending_soon': saleType == 'ending_soon',
          'p_limit': 100,
        });
        auctionIds = (rows as List<dynamic>)
            .whereType<Map>()
            .map((row) => row['product_id']?.toString())
            .whereType<String>()
            .toList();
      } catch (_) {
        auctionIds = const [];
      }
      if (saleType != 'buy_now' && auctionIds.isEmpty) {
        return const MarketplaceSearchPage(
            products: [], totalCount: 0, hasMore: false);
      }
    }

    // Sellers whose public location matches governorate/city.
    List<String> locationSellerIds = const [];
    if (governorate != null || city != null) {
      try {
        var loc = _client.from('seller_public_locations').select('seller_id');
        if (governorate != null) loc = loc.eq('governorate', governorate);
        if (city != null) loc = loc.eq('city', city);
        final rows = await loc.limit(500);
        locationSellerIds = (rows as List<dynamic>)
            .whereType<Map>()
            .map((row) => row['seller_id']?.toString())
            .whereType<String>()
            .toList();
      } catch (_) {
        locationSellerIds = const [];
      }
    }

    // Colour lives on variants: resolve matching product ids first.
    List<String>? colourProductIds;
    if (colour != null) {
      final rows = await _client
          .from('product_variants')
          .select('product_id')
          .ilike('color', colour)
          .limit(500);
      colourProductIds = (rows as List<dynamic>)
          .whereType<Map>()
          .map((row) => row['product_id']?.toString())
          .whereType<String>()
          .toSet()
          .toList();
      if (colourProductIds.isEmpty) {
        return const MarketplaceSearchPage(
            products: [], totalCount: 0, hasMore: false);
      }
    }

    var request = _client
        .from('products')
        .select(
          'id,owner_id,category_id,title,description,custom_category_name,price,currency,audience,condition,location,quantity,size,brand,material,defects,service_area_id,status,has_variants,created_at,product_images(id,storage_path,sort_order),product_variants(id,color,size,quantity)',
        )
        .eq('status', 'published');

    if (categoryId != null && categoryId.isNotEmpty) {
      final categories = await getCategories();
      final scope = _categoryScopeIds(categories, {categoryId});
      if (scope.isEmpty) {
        return const MarketplaceSearchPage(
            products: [], totalCount: 0, hasMore: false);
      }
      request = request.inFilter('category_id', scope.toList());
    }
    final q = query.trim().replaceAll('%', '').replaceAll(',', ' ');
    if (q.isNotEmpty) {
      request = request.or(
          'title.ilike.%$q%,description.ilike.%$q%,custom_category_name.ilike.%$q%');
    }
    if (minPrice != null) request = request.gte('price', minPrice);
    if (maxPrice != null) request = request.lte('price', maxPrice);
    if (audience != null) request = request.eq('audience', audience);
    if (condition != null) {
      // Legacy 'used' rows count as used in the condition filter.
      request = condition == 'used'
          ? request.inFilter(
              'condition', ['used', 'like_new', 'good_used', 'used_with_defect'])
          : request.eq('condition', condition);
    }
    if (brand != null) request = request.ilike('brand', brand);
    if (size != null) {
      final rows = await _client
          .from('product_variants')
          .select('product_id')
          .eq('size', size)
          .limit(500);
      final variantIds = (rows as List<dynamic>)
          .whereType<Map>()
          .map((row) => row['product_id']?.toString())
          .whereType<String>()
          .toSet()
          .toList();
      request = variantIds.isEmpty
          ? request.eq('size', size)
          : request.or('size.eq.$size,id.in.(${variantIds.join(',')})');
    }
    if (colourProductIds != null) {
      request = request.inFilter('id', colourProductIds);
    }
    if (governorate != null || city != null) {
      final place = city ?? governorate!;
      final safePlace = place.replaceAll(',', ' ').replaceAll('%', '');
      if (locationSellerIds.isEmpty) {
        request = request.ilike('location', '%$safePlace%');
      } else {
        request = request.or(
            'location.ilike.%$safePlace%,owner_id.in.(${locationSellerIds.join(',')})');
      }
      if (city != null && governorate != null) {
        // Both chosen: the composed location carries both names, or
        // the seller public location matched both exactly above.
        request = request.or(
            'location.ilike.%${governorate.replaceAll(',', ' ')}%,owner_id.in.(${locationSellerIds.isEmpty ? '00000000-0000-0000-0000-000000000000' : locationSellerIds.join(',')})');
      }
    }
    if (auctionIds != null) {
      request = saleType == 'buy_now'
          ? (auctionIds.isEmpty
              ? request
              : request.not('id', 'in', '(${auctionIds.join(',')})'))
          : request.inFilter('id', auctionIds);
    }

    final ordered = switch (sort) {
      'price_low' => request.order('price', ascending: true),
      'price_high' => request.order('price', ascending: false),
      _ => request.order('created_at', ascending: false),
    };
    // Fetch one extra row to know whether another page exists.
    final rows = await ordered
        .order('id', ascending: true)
        .range(safeOffset, safeOffset + safeLimit);
    final hasMore = rows.length > safeLimit;
    final pageRows = hasMore ? rows.sublist(0, safeLimit) : rows;
    var products = await _mapProducts(pageRows);
    if (saleType == 'auction' || saleType == 'ending_soon') {
      // Soonest-ending first, matching the auctions list order.
      final rank = {for (var i = 0; i < auctionIds!.length; i++) auctionIds[i]: i};
      products = [...products]
        ..sort((a, b) => (rank[a.id] ?? 1 << 30).compareTo(rank[b.id] ?? 1 << 30));
    }
    return MarketplaceSearchPage(
      products: products,
      totalCount: safeOffset + products.length + (hasMore ? 1 : 0),
      hasMore: hasMore,
    );
  }

  Future<String> analyzeImageForSearch(XFile image) async {
    final bytes = await image.readAsBytes();
    if (bytes.isEmpty || bytes.length > maxImageBytes) {
      throw Exception('Image must be smaller than 10 MB');
    }

    final extension = image.name.toLowerCase().split('.').last;
    final mimeType = extension == 'png'
        ? 'image/png'
        : extension == 'webp'
            ? 'image/webp'
            : (extension == 'jpg' || extension == 'jpeg')
                ? 'image/jpeg'
                : null;
    if (mimeType == null) {
      throw Exception('Only JPEG, PNG, and WebP images are supported');
    }

    late final dynamic response;
    try {
      response = await _client.functions.invoke(
        'visual-product-search',
        body: {
          'image_base64': base64Encode(bytes),
          'mime_type': mimeType,
        },
      );
    } on FunctionException catch (error) {
      final details = error.details;
      if (details is Map && details['error_code'] == 'temporary_unavailable') {
        throw const ImageSearchUnavailableException();
      }
      rethrow;
    }
    if (response.status < 200 || response.status >= 300) {
      final data = response.data;
      if (data is Map && data['error_code'] == 'temporary_unavailable') {
        throw const ImageSearchUnavailableException();
      }
      throw Exception('Image analysis failed');
    }

    final data = response.data;
    if (data is! Map) throw Exception('Invalid image analysis response');
    final terms = (data['terms'] as List<dynamic>? ?? [])
        .whereType<String>()
        .map((term) => term.trim())
        .where((term) => term.length >= 2)
        .toSet()
        .take(10)
        .toList();
    if (terms.isEmpty) {
      throw Exception('No product could be identified in this image');
    }
    return terms.join(' ');
  }


  Future<List<Product>> getMyProducts() async {
    final user = _client.auth.currentUser;
    if (user == null) return [];

    final rows = await _client
        .from('products')
        .select(
          'id,owner_id,category_id,title,description,custom_category_name,price,currency,audience,condition,location,quantity,size,brand,material,defects,service_area_id,status,has_variants,created_at,product_images(id,storage_path,sort_order),product_variants(id,color,size,quantity)',
        )
        .eq('owner_id', user.id)
        .order('created_at', ascending: false)
        .timeout(const Duration(seconds: 20));

    return _mapProducts(rows);
  }

  Future<List<Map<String, dynamic>>> getActiveStoresByType(String storeType) async {
    const legacyTypes = {
      'wekala_markets': 'wekala_corner',
      'social_stores': 'online_store',
      'kenza_stock': 'individual_seller',
      'local_brands': 'physical_shop',
    };
    const supportedTypes = {
      'wekala_markets',
      'social_stores',
      'kenza_stock',
      'local_brands',
    };
    if (!supportedTypes.contains(storeType)) {
      throw ArgumentError.value(storeType, 'storeType');
    }
    final rows = await _client
        .from('stores')
        .select('id,owner_id,store_name,store_type,description,logo_url,banner_url,created_at')
        .inFilter('store_type', [storeType, legacyTypes[storeType]!])
        .eq('status', 'active')
        .order('created_at', ascending: false);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  /// Counts of active stores per store type, keyed by the new type names.
  /// Used to hide Discover store cards that have no stores yet; the card
  /// reappears automatically once a store of that type registers.
  Future<Map<String, int>> getActiveStoreCountsByType() async {
    const legacyTypes = {
      'wekala_markets': 'wekala_corner',
      'social_stores': 'online_store',
      'kenza_stock': 'individual_seller',
      'local_brands': 'physical_shop',
    };
    final newTypeFor = <String, String>{
      for (final entry in legacyTypes.entries) ...{
        entry.key: entry.key,
        entry.value: entry.key,
      },
    };
    final rows = await _client
        .from('stores')
        .select('store_type')
        .inFilter('store_type', newTypeFor.keys.toList())
        .eq('status', 'active');
    final counts = <String, int>{};
    for (final row in rows) {
      final key = newTypeFor[row['store_type'] as String?];
      if (key == null) continue;
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return counts;
  }

  Future<List<Product>> getPublishedProductsBySeller(
    String sellerId, {
    int limit = 40,
  }) async {
    final rows = await _client
        .from('products')
        .select(
          'id,owner_id,category_id,title,description,custom_category_name,price,currency,audience,condition,location,quantity,size,brand,material,defects,service_area_id,has_variants,created_at,product_images(id,storage_path,sort_order),product_variants(id,color,size,quantity)',
        )
        .eq('owner_id', sellerId)
        .eq('status', 'published')
        .order('created_at', ascending: false)
        .limit(limit);

    return _mapProducts(rows);
  }

  Future<int> getPublishedProductCountBySeller(String sellerId) async {
    final response = await _client
        .from('products')
        .select('id')
        .eq('owner_id', sellerId)
        .eq('status', 'published')
        .count(CountOption.exact);
    return response.count;
  }

  Future<List<Product>> getProductsByIds(List<String> productIds) async {
    if (productIds.isEmpty) return [];

    final rows = await _client
        .from('products')
        .select(
          'id,owner_id,category_id,title,description,custom_category_name,price,currency,audience,condition,location,quantity,size,brand,material,defects,service_area_id,has_variants,created_at,product_images(id,storage_path,sort_order),product_variants(id,color,size,quantity)',
        )
        .inFilter('id', productIds)
        .eq('status', 'published')
        .order('created_at', ascending: false);

    return _mapProducts(rows);
  }

  Future<Product> getProduct(String productId) async {
    final row = await _client
        .from('products')
        .select(
          'id,owner_id,category_id,title,description,custom_category_name,price,currency,audience,condition,location,quantity,size,brand,material,defects,service_area_id,has_variants,created_at,product_images(id,storage_path,sort_order),product_variants(id,color,size,quantity)',
        )
        .eq('id', productId)
        .single();
    return (await _mapProducts([row], includeAllImages: true)).single;
  }

  static const int _signedImageUrlLifetimeSeconds = 3600;
  static const Duration _signedImageUrlSafetyWindow = Duration(minutes: 5);
  static const int _maxCachedSignedImageUrls = 500;
  static final Map<String, _CachedSignedImageUrl> _signedImageUrlCache = {};

  /// Resolve Storage paths in the product-images bucket to signed URLs,
  /// reusing the cached batch signer. Used for list thumbnails that do not
  /// go through the full product mapper.
  Future<Map<String, String>> signedImageUrls(List<String> paths) =>
      _getSignedImageUrls(paths);

  /// Signed display URLs for cards/lists, keyed by the ORIGINAL storage
  /// path: the 540px thumbnail when it exists, otherwise the original.
  ///
  /// Older products and web uploads may have no thumbnail; signing a
  /// missing thumbnail simply yields no URL for it, and those paths are
  /// re-signed against the original in one extra batch. This is the
  /// single fallback chain every card/list surface must use — never
  /// sign originals directly for a card, and never sign thumbnails
  /// without this fallback (the image would silently disappear).
  Future<Map<String, String>> signedThumbnailUrls(
    List<String> originalPaths,
  ) async {
    final uniqueOriginals = originalPaths.toSet().toList();
    if (uniqueOriginals.isEmpty) return {};
    final thumbByOriginal = {
      for (final path in uniqueOriginals) path: thumbnailPathFor(path),
    };
    final thumbUrls =
        await _getSignedImageUrls(thumbByOriginal.values.toList());
    final urls = <String, String>{};
    final missingOriginals = <String>[];
    for (final path in uniqueOriginals) {
      final url = thumbUrls[thumbByOriginal[path]];
      if (url != null) {
        urls[path] = url;
      } else {
        missingOriginals.add(path);
      }
    }
    if (missingOriginals.isNotEmpty) {
      urls.addAll(await _getSignedImageUrls(missingOriginals));
    }
    return urls;
  }

  Future<Map<String, String>> _getSignedImageUrls(List<String> paths) async {
    final uniquePaths = paths.toSet().toList();
    if (uniquePaths.isEmpty) return {};

    // Signed URLs are bearer links. Scope the in-memory cache to the signed-in
    // user so one account never reuses another account's cached image links.
    final userScope = _client.auth.currentUser?.id ?? 'anonymous';
    final now = DateTime.now();
    final urlsByPath = <String, String>{};
    final pathsToSign = <String>[];

    for (final path in uniquePaths) {
      final cacheKey = '$userScope::$path';
      final cached = _signedImageUrlCache[cacheKey];
      if (cached != null &&
          cached.expiresAt.isAfter(now.add(_signedImageUrlSafetyWindow))) {
        urlsByPath[path] = cached.url;
      } else {
        if (cached != null) _signedImageUrlCache.remove(cacheKey);
        pathsToSign.add(path);
      }
    }

    if (pathsToSign.isNotEmpty) {
      // A slow/hung Storage signing call must not block the whole list
      // (e.g. منتجاتي spinner forever): time out and return whatever
      // cached URLs we have; cards render without/with placeholder.
      List<dynamic> results;
      try {
        results = await _client.storage
            .from(bucket)
            .createSignedUrlsResult(
                pathsToSign, _signedImageUrlLifetimeSeconds)
            .timeout(const Duration(seconds: 10));
      } catch (_) {
        return urlsByPath;
      }
      final expiresAt = DateTime.now().add(
        Duration(seconds: _signedImageUrlLifetimeSeconds) -
            _signedImageUrlSafetyWindow,
      );

      for (final result in results) {
        if (result is SignedUrlSuccess) {
          urlsByPath[result.path] = result.signedUrl;
          _signedImageUrlCache['$userScope::${result.path}'] =
              _CachedSignedImageUrl(result.signedUrl, expiresAt);
        }
        // Missing thumbnail/original: skip, fallback handles it.
      }

    }

    _pruneSignedImageUrlCache(DateTime.now());
    return urlsByPath;
  }

  static void _pruneSignedImageUrlCache(DateTime now) {
    _signedImageUrlCache.removeWhere(
      (_, cached) => !cached.expiresAt.isAfter(now),
    );
    if (_signedImageUrlCache.length <= _maxCachedSignedImageUrls) return;

    final oldestFirst = _signedImageUrlCache.entries.toList()
      ..sort((a, b) => a.value.expiresAt.compareTo(b.value.expiresAt));
    final overflow = _signedImageUrlCache.length - _maxCachedSignedImageUrls;
    for (final entry in oldestFirst.take(overflow)) {
      _signedImageUrlCache.remove(entry.key);
    }
  }

  /// Thumbnail path beside an original; extension-agnostic and
  /// idempotent. See `lib/utils/product_image_paths.dart`.
  static String thumbnailPathFor(String path) =>
      image_paths.thumbnailPathFor(path);

  /// Photos uploaded at the same time. Three keeps a weak connection busy
  /// without starving each upload (and three background isolates doing
  /// the compression) on low-end phones.
  static const int _imageUploadConcurrency = 3;

  /// Attempts per photo (first try + retries) before giving up and
  /// naming the photo that failed.
  static const int _imageUploadAttempts = 3;

  bool _isRetryableUploadError(Object error) {
    if (error is TimeoutException || error is SocketException) return true;
    if (error is StorageException) {
      final status = int.tryParse(error.statusCode ?? '');
      // No status = the request never got an answer (network); 408/429
      // and 5xx are transient. Other 4xx (auth, RLS, bad path) would fail
      // identically on every retry, so fail fast with the real error.
      return status == null || status == 408 || status == 429 || status >= 500;
    }
    final raw = error.toString().toLowerCase();
    return raw.contains('socket') ||
        raw.contains('connection') ||
        raw.contains('network') ||
        raw.contains('timed out') ||
        raw.contains('failed host lookup');
  }

  /// Uploads one object, retrying transient network failures with
  /// backoff. `upsert: true` makes a retry safe when the previous attempt
  /// actually landed but its response was lost; paths are unique per
  /// product/photo, so upsert can never overwrite someone else's photo.
  Future<void> _uploadBinaryWithRetry(
    String path,
    Uint8List bytes, {
    int attempts = _imageUploadAttempts,
  }) async {
    for (var attempt = 1; attempt <= attempts; attempt++) {
      try {
        await _client.storage
            .from(bucket)
            .uploadBinary(
              path,
              bytes,
              fileOptions: const FileOptions(
                contentType: 'image/jpeg',
                upsert: true,
              ),
            )
            .timeout(const Duration(seconds: 60));
        return;
      } catch (error) {
        if (attempt >= attempts || !_isRetryableUploadError(error)) rethrow;
        await Future<void>.delayed(
          Duration(milliseconds: attempt == 1 ? 600 : 1800),
        );
      }
    }
  }

  Future<void> _uploadThumbnailBytes(String path, Uint8List? thumb) async {
    if (thumb == null) return;
    try {
      await _uploadBinaryWithRetry(thumbnailPathFor(path), thumb, attempts: 2);
    } catch (_) {
      // Thumbnail is an optimization; the original still works and lists
      // fall back to it.
    }
  }

  Future<void> _uploadThumbnail(String path, List<int> bytes) async {
    try {
      final thumb = await _imageProcessing.thumbnailBytes(
        Uint8List.fromList(bytes),
      );
      await _uploadThumbnailBytes(path, thumb);
    } catch (_) {
      // Thumbnail is an optimization; the original still works.
    }
  }

  /// Compresses and uploads [images] for [productId], at most
  /// [_imageUploadConcurrency] at a time, reporting per-photo progress.
  /// Returns the storage paths in the same order as [images]. Every
  /// uploaded path is also added to [uploadedPaths] as soon as it lands,
  /// so the caller can clean up after a partial failure. On final failure
  /// of a photo (after retries) no new photos are started and a
  /// [ProductImageUploadException] naming that photo is thrown.
  Future<List<String>> _uploadProductImages({
    required String userId,
    required String productId,
    required List<File> images,
    required AppStrings strings,
    required List<String> uploadedPaths,
    ImageUploadProgressCallback? onProgress,
  }) async {
    final paths = List<String?>.filled(images.length, null);
    var nextIndex = 0;
    Object? firstFailure;

    Future<void> uploadOne(int index) async {
      onProgress?.call(index, images.length, ImageUploadState.uploading);
      try {
        // EXIF stripped, capped at 1600px, watermarked, plus the 540px
        // thumbnail — one decode in a background isolate.
        final processed =
            await _imageProcessing.processProductImage(images[index]);
        final bytes = processed.mainBytes;
        if (bytes.isEmpty || bytes.length > maxImageBytes) {
          throw ProductImageUploadException(
            strings.imageTooLarge,
            imageIndex: index,
          );
        }
        final path =
            '$userId/$productId/${DateTime.now().microsecondsSinceEpoch}_$index.jpg';
        await _uploadBinaryWithRetry(path, bytes);
        uploadedPaths.add(path);
        await _uploadThumbnailBytes(path, processed.thumbnailBytes);
        paths[index] = path;
        onProgress?.call(index, images.length, ImageUploadState.done);
      } catch (error) {
        onProgress?.call(index, images.length, ImageUploadState.failed);
        if (error is ProductImageUploadException) rethrow;
        // Name the exact photo (1-based, as the seller sees them) instead
        // of a generic failure after minutes of uploading.
        throw ProductImageUploadException(
          strings.imageUploadFailedAt(index + 1),
          imageIndex: index,
        );
      }
    }

    Future<void> worker() async {
      while (firstFailure == null) {
        final index = nextIndex++;
        if (index >= images.length) return;
        try {
          await uploadOne(index);
        } catch (error) {
          firstFailure ??= error;
          return;
        }
      }
    }

    final workers = images.length < _imageUploadConcurrency
        ? images.length
        : _imageUploadConcurrency;
    await Future.wait([for (var i = 0; i < workers; i++) worker()]);
    final failure = firstFailure;
    if (failure != null) throw failure;
    return paths.cast<String>();
  }

  Future<List<Product>> _mapProducts(
    List<Map<String, dynamic>> rows, {
    bool includeAllImages = false,
  }) async {
    final pathsByProduct = <List<String>>[];
    final allPaths = <String>[];

    for (final row in rows) {
      final imageRows = (row['product_images'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>()
        ..sort(
          (a, b) => (a['sort_order'] as int).compareTo(b['sort_order'] as int),
        );

      // Listing cards use only the primary image. Full galleries are fetched
      // when the product detail/editor screen requests the complete product.
      final visibleImageRows = includeAllImages || imageRows.isEmpty
          ? imageRows
          : imageRows.take(1).toList();
      // imagePaths always names the ORIGINALS, even on cards: consumers
      // (editor, copy-as-draft) download from these paths and must never
      // receive the 540px thumbnail as if it were the original.
      final paths = visibleImageRows
          .map((image) => image['storage_path'] as String)
          .toList();
      pathsByProduct.add(paths);
      allPaths.addAll(paths);
    }

    // Sign all uncached images in one Storage request for this product batch,
    // instead of firing one request per product card. Cards sign the
    // thumbnail with fallback to the original; the detail gallery signs
    // the originals themselves.
    final urlsByPath = includeAllImages
        ? await _getSignedImageUrls(allPaths)
        : await signedThumbnailUrls(allPaths);
    return List<Product>.generate(rows.length, (index) {
      final paths = pathsByProduct[index];
      return Product.fromMap(
        rows[index],
        signedImageUrls: paths.map((path) => urlsByPath[path]).whereType<String>().toList(),
        paths: paths,
      );
    });
  }

  Future<File> downloadImageForEditing(String storagePath) async {
    final bytes = await _client.storage.from(bucket).download(storagePath);
    final directory = await Directory.systemTemp.createTemp('kenza-image-edit-');
    final extension = storagePath.split('.').last.toLowerCase();
    final safeExtension = ['jpg', 'jpeg', 'png', 'webp'].contains(extension)
        ? extension
        : 'jpg';
    final file = File('${directory.path}/source.$safeExtension');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Saves the listing as a draft, uploads its photos (bounded-parallel,
  /// with retries and per-photo progress), then starts image review in
  /// the background and returns immediately with
  /// [ProductSaveResult.reviewPending] — the seller never waits on the
  /// review service. Approval publishes server-side; rejection keeps the
  /// draft with its reason for the owner to fix and resubmit.
  Future<ProductSaveResult> publishProduct({
    required String categoryId,
    required String title,
    required String description,
    required double price,
    required List<File> images,
    required String audience,
    required String condition,
    String? location,
    String? serviceAreaId,
    String? size,
    String? brand,
    String? material,
    String? defects,
    int quantity = 1,
    String? customCategoryName,
    int primaryImageIndex = 0,
    bool hasVariants = false,
    List<ProductVariant> variants = const [],
    ImageUploadProgressCallback? onImageUploadProgress,
  }) async {
    final strings = await _localizedStrings();
    final user = _client.auth.currentUser;
    if (user == null) throw Exception(strings.loginRequired);
    if (images.isEmpty || images.length > maxImages) {
      throw Exception(strings.selectAtLeastOnePhoto);
    }
    if (hasVariants && (!await isActiveProSeller() || variants.isEmpty || variants.any((v) => v.quantity < 0 || ((v.color ?? '').trim().isEmpty && (v.size ?? '').trim().isEmpty)) || variants.map((v) => '${(v.color ?? '').trim().toLowerCase()}::${(v.size ?? '').trim().toLowerCase()}').toSet().length != variants.length)) {
      throw Exception('Only active Pro Sellers can publish variants; add a valid stock row.');
    }
    if (title.trim().isEmpty || price <= 0 || !ProductCondition.isSelectable(condition) || quantity < 1 || (location?.trim().length ?? 0) > 80) {
      throw Exception(strings.productTitleAndPriceRequired);
    }
    if (ProductCondition.requiresDefectDetails(condition) &&
        !ProductCondition.hasMeaningfulDefectText(defects)) {
      throw Exception('used_with_defect requires a written defect description.');
    }

    final created = await _client
        .from('products')
        .insert({
          'owner_id': user.id,
          'category_id': categoryId,
          'title': title.trim(),
          'description': description.trim(),
          'custom_category_name': customCategoryName?.trim().isEmpty == true ? null : customCategoryName?.trim(),
          'price': price,
          'currency': 'EGP',
          'status': 'draft',
          'audience': audience,
          'condition': condition,
          'location': location?.trim().isEmpty == true ? null : location?.trim(),
          'service_area_id': serviceAreaId,
          'size': size?.trim().isEmpty == true ? null : size?.trim(),
          'brand': brand?.trim().isEmpty == true ? null : brand?.trim(),
          'material': material?.trim().isEmpty == true ? null : material?.trim(),
          'defects': defects?.trim().isEmpty == true ? null : defects?.trim(),
          'quantity': hasVariants ? 1 : quantity,
          'has_variants': hasVariants,
        })
        .select('id')
        .single();

    final productId = created['id'] as String;
    final uploadedPaths = <String>[];

    try {
      if (hasVariants) await _syncProductVariants(productId, variants);

      final paths = await _uploadProductImages(
        userId: user.id,
        productId: productId,
        images: images,
        strings: strings,
        uploadedPaths: uploadedPaths,
        onProgress: onImageUploadProgress,
      );
      final imageRows = <Map<String, dynamic>>[
        for (var index = 0; index < paths.length; index++)
          {
            'product_id': productId,
            'storage_path': paths[index],
            'sort_order': index,
          },
      ];

      final safePrimaryIndex = primaryImageIndex.clamp(0, imageRows.length - 1).toInt();
      final primaryImageRow = imageRows.removeAt(safePrimaryIndex);
      imageRows.insert(0, primaryImageRow);
      for (var index = 0; index < imageRows.length; index++) {
        imageRows[index]['sort_order'] = index;
      }
      await _client.from('product_images').insert(imageRows);
    } catch (_) {
      // The draft never reached review, so remove it and its photos; the
      // seller fixes the named problem and publishes again from the form.
      if (uploadedPaths.isNotEmpty) {
        try {
          await _client.storage.from(bucket).remove([
            ...uploadedPaths,
            ...uploadedPaths.map(thumbnailPathFor),
          ]);
        } catch (_) {
          // Keep the original publishing error; orphan cleanup can be retried.
        }
      }
      try {
        await _client.from('products').delete().eq('id', productId);
      } catch (_) {
        // Keep the original publishing error.
      }
      rethrow;
    }

    // Draft + photos are saved. Review runs in the background from here:
    // approved publishes server-side, rejected/review-required keeps the
    // draft (with its reason) for the owner to edit and resubmit. The
    // seller is told the product is under review and leaves now.
    final reviewCompletion = _triggerReviewInBackground(productId);
    return ProductSaveResult(
      productId: productId,
      reviewPending: true,
      reviewCompletion: reviewCompletion,
    );
  }

  /// Starts image review without blocking the seller. Returns a future
  /// resolving to true only when the review approved and published the
  /// listing; it never throws, so it is safe to leave unawaited.
  ///
  /// If the request itself never reaches the server (network drop right
  /// after uploading), it is retried a few times over the next couple of
  /// minutes while the app stays alive. A recorded server outcome
  /// (approved / rejected / review_required / quota) is final for this
  /// trigger — the draft keeps the reason and the owner can resubmit by
  /// editing. If the app is killed before any attempt lands, the draft
  /// simply stays unpublished until the owner resubmits; a server-side
  /// sweep for stale drafts would close that last gap.
  Future<bool> _triggerReviewInBackground(String productId) async {
    const retryDelays = [
      Duration(seconds: 10),
      Duration(seconds: 30),
      Duration(seconds: 60),
    ];
    for (var attempt = 0; attempt <= retryDelays.length; attempt++) {
      final outcome = await _reviewProductImages(productId);
      if (outcome != null) return outcome == _ReviewOutcome.approved;
      if (attempt < retryDelays.length) {
        await Future<void>.delayed(retryDelays[attempt]);
      }
    }
    return false;
  }

  /// One review request. Returns the recorded outcome, or `null` when the
  /// request did not reach a recorded outcome (network failure / timeout)
  /// and may be retried. Server contract: JSON with `status`
  /// (approved | rejected | review_required | quota_exceeded) and
  /// `message_ar`; non-2xx outcomes arrive as [FunctionException] with
  /// that JSON in `details`. `processing` and any unknown status are
  /// treated as still pending, never as a rejection.
  Future<_ReviewOutcome?> _reviewProductImages(String productId) async {
    try {
      final response = await _client.functions.invoke(
        'review-product-images',
        body: {'product_id': productId},
      ).timeout(const Duration(seconds: 90));
      return _reviewOutcomeFrom(response.data);
    } on FunctionException catch (error) {
      final outcome = _reviewOutcomeFrom(error.details);
      if (outcome != null) return outcome;
      // 409 = product no longer a draft (an earlier attempt already
      // finished server-side, e.g. after a client timeout): report
      // approved only if it actually published.
      if (error.status == 409) {
        try {
          final row = await _client
              .from('products')
              .select('status')
              .eq('id', productId)
              .maybeSingle();
          return row?['status'] == 'published'
              ? _ReviewOutcome.approved
              : _ReviewOutcome.pending;
        } catch (_) {
          return _ReviewOutcome.pending;
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  _ReviewOutcome? _reviewOutcomeFrom(Object? data) {
    if (data is! Map) return null;
    return switch (data['status']) {
      'approved' => _ReviewOutcome.approved,
      'rejected' => _ReviewOutcome.rejected,
      'review_required' || 'quota_exceeded' || 'processing' =>
        _ReviewOutcome.pending,
      _ => null,
    };
  }

  /// Like [publishProduct], an edit that needs image review returns as
  /// soon as the draft is saved, with review running in the background.
  Future<ProductSaveResult> updateProduct({
    required String productId,
    required String title,
    required String description,
    required double price,
    required String categoryId,
    required String audience,
    required String condition,
    String? location,
    String? serviceAreaId,
    String? size,
    String? brand,
    String? material,
    String? defects,
    int quantity = 1,
    String? customCategoryName,
    List<File> images = const [],
    List<String> removedImagePaths = const [],
    int primaryImageIndex = 0,
    bool hasVariants = false,
    List<ProductVariant> variants = const [],
    ImageUploadProgressCallback? onImageUploadProgress,
  }) async {
    final strings = await _localizedStrings();
    final user = _client.auth.currentUser;
    if (user == null) throw Exception(strings.loginRequired);

    // Keep a snapshot so an incomplete edit can restore the previous listing data.
    final previous = await _client
        .from('products')
        .select(
          'title,description,category_id,status,price,audience,custom_category_name,has_variants,condition,location,quantity,size,brand,material,defects,service_area_id',
        )
        .eq('id', productId)
        .eq('owner_id', user.id)
        .maybeSingle();

    if (previous == null) {
      throw Exception(strings.productNotFoundOrNoEditPermission);
    }
    if (!ProductCondition.isSelectable(condition) || quantity < 1 || (location?.trim().length ?? 0) > 80) {
      throw Exception('Invalid product condition, location, or quantity.');
    }
    if (ProductCondition.requiresDefectDetails(condition) &&
        !ProductCondition.hasMeaningfulDefectText(defects)) {
      throw Exception('used_with_defect requires a written defect description.');
    }

    if (hasVariants && (!await isActiveProSeller() || variants.isEmpty || variants.any((v) => v.quantity < 0 || ((v.color ?? '').trim().isEmpty && (v.size ?? '').trim().isEmpty)) || variants.map((v) => '${(v.color ?? '').trim().toLowerCase()}::${(v.size ?? '').trim().toLowerCase()}').toSet().length != variants.length)) {
      throw Exception('Only active Pro Sellers can manage variants; add a valid stock row.');
    }

    final currentImageRows = await _client
        .from('product_images')
        .select('storage_path,sort_order')
        .eq('product_id', productId)
        .order('sort_order');
    final currentPaths = currentImageRows
        .map((row) => row['storage_path'] as String)
        .toSet();
    final removedPaths = removedImagePaths.toSet();
    if (!currentPaths.containsAll(removedPaths)) {
      throw Exception(strings.productNotFoundOrNoEditPermission);
    }

    final finalImageCount = currentPaths.length - removedPaths.length + images.length;
    if (finalImageCount < 1 || finalImageCount > maxImages) {
      throw Exception(strings.selectAtLeastOnePhoto);
    }

    final needsImageReview = previous['status'] == 'draft' ||
        previous['title'] != title.trim() ||
        (previous['description'] ?? '') != description.trim() ||
        previous['category_id'] != categoryId ||
        images.isNotEmpty ||
        removedPaths.isNotEmpty;

    final originalSortOrders = <String, int>{
      for (final row in currentImageRows)
        row['storage_path'] as String: (row['sort_order'] as num).toInt(),
    };
    final uploadedPaths = <String>[];
    final insertedPaths = <String>[];
    var productUpdateAttempted = false;
    var sortOrderUpdateAttempted = false;

    try {
      var nextSortOrder = currentImageRows.isEmpty
          ? 0
          : currentImageRows
                  .map((row) => (row['sort_order'] as num).toInt())
                  .reduce((a, b) => a > b ? a : b) +
              1;
      // Same treatment as on create, bounded-parallel with retries and
      // per-photo progress; paths come back in pick order.
      final newPaths = images.isEmpty
          ? const <String>[]
          : await _uploadProductImages(
              userId: user.id,
              productId: productId,
              images: images,
              strings: strings,
              uploadedPaths: uploadedPaths,
              onProgress: onImageUploadProgress,
            );
      insertedPaths.addAll(newPaths);
      final imageRows = <Map<String, dynamic>>[
        for (final path in newPaths)
          {
            'product_id': productId,
            'storage_path': path,
            'sort_order': nextSortOrder++,
          },
      ];

      if (imageRows.isNotEmpty) {
        // Track paths before the request so cleanup also covers an ambiguous
        // network failure where the server may have committed the insert.
        await _client.from('product_images').insert(imageRows);
      }

      productUpdateAttempted = true;
      final rows = await _client
          .from('products')
          .update({
            'title': title.trim(),
            'description': description.trim(),
            'price': price,
            'category_id': categoryId,
            'custom_category_name': customCategoryName?.trim().isEmpty == true
                ? null
                : customCategoryName?.trim(),
            'audience': audience,
            'condition': condition,
            'location': location?.trim().isEmpty == true ? null : location?.trim(),
            'service_area_id': serviceAreaId,
            'size': size?.trim().isEmpty == true ? null : size?.trim(),
            'brand': brand?.trim().isEmpty == true ? null : brand?.trim(),
            'material': material?.trim().isEmpty == true ? null : material?.trim(),
            'defects': defects?.trim().isEmpty == true ? null : defects?.trim(),
            'quantity': hasVariants ? 1 : quantity,
            'has_variants': hasVariants,
            // Hide changed content until the image review approves it.
            if (needsImageReview) 'status': 'draft',
          })
          .eq('id', productId)
          .eq('owner_id', user.id)
          .select('id');

      if (rows.isEmpty) {
        throw Exception(strings.productNotFoundOrNoEditPermission);
      }
      await _syncProductVariants(productId, hasVariants ? variants : const []);

      // Apply the new primary-photo order before deleting any old image rows.
      // If any reorder fails, the old rows and files are still available.
      final orderedPaths = <String>[
        ...currentImageRows
            .map((row) => row['storage_path'] as String)
            .where((path) => !removedPaths.contains(path)),
        ...insertedPaths,
      ];
      if (orderedPaths.isNotEmpty) {
        final safePrimaryIndex =
            primaryImageIndex.clamp(0, orderedPaths.length - 1).toInt();
        final primaryPath = orderedPaths.removeAt(safePrimaryIndex);
        orderedPaths.insert(0, primaryPath);

        for (var index = 0; index < orderedPaths.length; index++) {
          final path = orderedPaths[index];
          final oldSortOrder = originalSortOrders[path];
          if (oldSortOrder == index) continue;

          sortOrderUpdateAttempted = true;
          await _client
              .from('product_images')
              .update({'sort_order': index})
              .eq('product_id', productId)
              .eq('storage_path', path);
        }
      }

      // Destructive database changes happen only after uploads, product update,
      // and ordering have all succeeded. Storage deletion is deferred until
      // after this method's recoverable database work has completed.
      if (removedPaths.isNotEmpty) {
        final deletedRows = await _client
            .from('product_images')
            .delete()
            .eq('product_id', productId)
            .inFilter('storage_path', removedPaths.toList())
            .select('storage_path');
        if (deletedRows.length != removedPaths.length) {
          throw Exception(strings.productNotFoundOrNoEditPermission);
        }
      }
    } catch (_) {
      // Restore editable product fields if the update may have reached the
      // server. Keep moderation status unchanged: image mutations correctly
      // leave a previously published listing in draft pending a fresh review.
      if (productUpdateAttempted) {
        try {
          await _client
              .from('products')
              .update({
                'title': previous['title'],
                'description': previous['description'],
                'price': previous['price'],
                'category_id': previous['category_id'],
                'custom_category_name': previous['custom_category_name'],
                'audience': previous['audience'],
                'condition': previous['condition'],
                'location': previous['location'],
                'service_area_id': previous['service_area_id'],
                'size': previous['size'],
                'brand': previous['brand'],
                'material': previous['material'],
                'defects': previous['defects'],
                'quantity': previous['quantity'],
              })
              .eq('id', productId)
              .eq('owner_id', user.id);
        } catch (_) {
          // Preserve the original error; the owner can retry after inspection.
        }
      }

      // Restore original order only if this edit actually started changing it.
      if (sortOrderUpdateAttempted) {
        for (final entry in originalSortOrders.entries) {
          try {
            await _client
                .from('product_images')
                .update({'sort_order': entry.value})
                .eq('product_id', productId)
                .eq('storage_path', entry.key);
          } catch (_) {
            // Preserve the original error; old image rows/files are retained.
          }
        }
      }

      if (insertedPaths.isNotEmpty) {
        try {
          await _client
              .from('product_images')
              .delete()
              .eq('product_id', productId)
              .inFilter('storage_path', insertedPaths);
        } catch (_) {
          // Preserve the original failure; orphan cleanup can be retried.
        }
      }
      if (uploadedPaths.isNotEmpty) {
        try {
          await _client.storage.from(bucket).remove([
            ...uploadedPaths,
            ...uploadedPaths.map(thumbnailPathFor),
          ]);
        } catch (_) {
          // Preserve the original failure; orphan cleanup can be retried.
        }
      }
      rethrow;
    }

    // Old files are removed only after their database references have been
    // deleted successfully. A storage cleanup failure leaves harmless orphans,
    // never broken references in the product gallery.
    if (removedPaths.isNotEmpty) {
      try {
        await _client.storage.from(bucket).remove(removedPaths.toList());
      } catch (_) {
        // Best-effort cleanup; do not report a failed edit after it committed.
      }
    }

    if (!needsImageReview) {
      return ProductSaveResult(productId: productId, reviewPending: false);
    }
    // Draft is saved; review continues in the background and the seller
    // leaves now with the under-review notice.
    return ProductSaveResult(
      productId: productId,
      reviewPending: true,
      reviewCompletion: _triggerReviewInBackground(productId),
    );
  }


  /// Views/favourites/offers per owned product. Views come from the
  /// view_count column added by the seller-recommendations migration;
  /// until it is approved for PROD that query fails soft and views stay
  /// null (hidden) instead of breaking the screen.
  Future<Map<String, ProductEngagement>> getMyProductEngagement(
    List<String> productIds,
  ) async {
    final user = _client.auth.currentUser;
    if (user == null || productIds.isEmpty) return {};
    final favorites = <String, int>{};
    final offers = <String, int>{};
    final views = <String, int>{};
    await Future.wait([
      () async {
        favorites.addAll(await getFavoriteCounts(productIds));
      }(),
      () async {
        try {
          final rows = await _client
              .from('product_offers')
              .select('product_id')
              .eq('seller_id', user.id)
              .inFilter('product_id', productIds)
              .timeout(const Duration(seconds: 10));
          for (final row in rows) {
            final id = row['product_id'] as String;
            offers[id] = (offers[id] ?? 0) + 1;
          }
        } catch (_) {}
      }(),
      () async {
        try {
          final rows = await _client
              .from('products')
              .select('id,view_count')
              .eq('owner_id', user.id)
              .inFilter('id', productIds)
              .timeout(const Duration(seconds: 10));
          for (final row in rows) {
            views[row['id'] as String] =
                (row['view_count'] as num?)?.toInt() ?? 0;
          }
        } catch (_) {}
      }(),
    ]);
    return {
      for (final id in productIds)
        id: ProductEngagement(
          views: views[id],
          favorites: favorites[id] ?? 0,
          offers: offers[id] ?? 0,
        ),
    };
  }

  /// Moderation rejection reasons per owned product, when the column
  /// exists (seller-recommendations migration, TEST first). Empty map
  /// before that, so the UI simply shows the generic draft explanation.
  Future<Map<String, String>> getMyProductReviewReasons() async {
    final user = _client.auth.currentUser;
    if (user == null) return {};
    try {
      final rows = await _client
          .from('products')
          .select('id,review_rejection_reason')
          .eq('owner_id', user.id)
          .not('review_rejection_reason', 'is', null)
          .timeout(const Duration(seconds: 10));
      return {
        for (final row in rows)
          if ((row['review_rejection_reason'] as String?)?.trim().isNotEmpty ==
              true)
            row['id'] as String:
                (row['review_rejection_reason'] as String).trim(),
      };
    } catch (_) {
      return {};
    }
  }

  /// Sales/revenue/pending summary from the seller's real orders and
  /// offers. Revenue counts delivered/completed orders only.
  Future<SellerStatsSummary> getSellerStats() async {
    final user = _client.auth.currentUser;
    if (user == null) return const SellerStatsSummary();
    var sold = 0;
    var revenue = 0.0;
    var pendingOrders = 0;
    var pendingOffers = 0;
    try {
      final orders = await _client
          .from('product_orders')
          .select('status,agreed_price,quantity')
          .eq('seller_id', user.id)
          .timeout(const Duration(seconds: 10));
      for (final row in orders) {
        final status = row['status'] as String?;
        if (status == 'delivered' || status == 'completed') {
          sold++;
          revenue += ((row['agreed_price'] as num?)?.toDouble() ?? 0) *
              ((row['quantity'] as num?)?.toInt() ?? 1);
        } else if (status == 'pending') {
          pendingOrders++;
        }
      }
    } catch (_) {}
    try {
      final offers = await _client
          .from('product_offers')
          .select('id')
          .eq('seller_id', user.id)
          .eq('status', 'pending')
          .timeout(const Duration(seconds: 10));
      pendingOffers = offers.length;
    } catch (_) {}
    return SellerStatsSummary(
      soldCount: sold,
      revenue: revenue,
      pendingOrders: pendingOrders,
      pendingOffers: pendingOffers,
    );
  }

  /// Best-effort view counting; silently no-ops until the migration
  /// reaches the environment (RPC absent on PROD before approval).
  Future<void> recordProductView(String productId) async {
    try {
      await _client.rpc(
        'increment_product_view',
        params: {'p_product_id': productId},
      );
    } catch (_) {}
  }

  Future<void> setMyProductStatus(String productId, String status) async {
    final user = _client.auth.currentUser;
    if (user == null) throw Exception('Authentication required');
    final updated = await _client
        .from('products')
        .update({'status': status})
        .eq('id', productId)
        .eq('owner_id', user.id)
        .select('id');
    if (updated.isEmpty) throw Exception('Product not found');
  }

  /// Renew: bump the listing back to the top of newest-first ordering
  /// (created_at is the ordering field; there is no updated_at) and
  /// republish it if it was hidden/archived. Drafts still need review,
  /// so they cannot be renewed into published from here.
  Future<void> renewProduct(Product product) async {
    if (product.status == 'draft') {
      throw Exception('Draft listings must pass review before publishing');
    }
    final user = _client.auth.currentUser;
    if (user == null) throw Exception('Authentication required');
    final updated = await _client
        .from('products')
        .update({
          'status': 'published',
          'created_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', product.id)
        .eq('owner_id', user.id)
        .select('id');
    if (updated.isEmpty) throw Exception('Product not found');
  }

  /// Copy a listing as a new draft. Image objects are duplicated in
  /// storage (not shared), so deleting either listing can never strip
  /// the other's photos.
  Future<String> copyProductAsDraft(Product product) async {
    final user = _client.auth.currentUser;
    if (user == null) throw Exception('Authentication required');
    final created = await _client
        .from('products')
        .insert({
          'owner_id': user.id,
          'category_id': product.categoryId,
          'title': product.title,
          'description': product.description,
          'custom_category_name': product.customCategoryName,
          'price': product.price,
          'currency': product.currency,
          'status': 'draft',
          'audience': product.audience,
          'condition': product.condition,
          'location': product.location,
          'service_area_id': product.serviceAreaId,
          'size': product.size,
          'brand': product.brand,
          'material': product.material,
          'defects': product.defects,
          'quantity': product.hasVariants ? 1 : product.quantity,
          'has_variants': product.hasVariants,
        })
        .select('id')
        .single();
    final newId = created['id'] as String;
    final uploaded = <String>[];
    try {
      if (product.hasVariants && product.variants.isNotEmpty) {
        await _client.from('product_variants').insert([
          for (final v in product.variants)
            ProductVariant(color: v.color, size: v.size, quantity: v.quantity)
                .toInsertMap(newId),
        ]);
      }
      final imageRows = <Map<String, dynamic>>[];
      for (var i = 0; i < product.imagePaths.length; i++) {
        final bytes =
            await _client.storage.from(bucket).download(product.imagePaths[i]);
        final path =
            '${user.id}/$newId/copy_${DateTime.now().microsecondsSinceEpoch}_$i.jpg';
        await _uploadBinaryWithRetry(path, bytes);
        uploaded.add(path);
        await _uploadThumbnail(path, bytes);
        imageRows.add({
          'product_id': newId,
          'storage_path': path,
          'sort_order': i,
        });
      }
      if (imageRows.isNotEmpty) {
        await _client.from('product_images').insert(imageRows);
      }
      return newId;
    } catch (_) {
      try {
        await _client.from('products').delete().eq('id', newId);
      } catch (_) {}
      if (uploaded.isNotEmpty) {
        try {
          await _client.storage.from(bucket).remove([
            ...uploaded,
            ...uploaded.map(thumbnailPathFor),
          ]);
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Deletes a product, or archives it when history rows (orders, bundle
  /// items, offers, conversations) reference it and block a hard delete.
  /// Returns true when archived. Storage images are removed only after
  /// the database step succeeds, so a failed delete never leaves a
  /// published product without images.
  Future<bool> deleteProduct(String productId) async {
    final strings = await _localizedStrings();
    final user = _client.auth.currentUser;
    if (user == null) throw Exception(strings.loginRequired);

    final ownedProduct = await _client
        .from('products')
        .select('id')
        .eq('id', productId)
        .eq('owner_id', user.id)
        .maybeSingle();

    if (ownedProduct == null) {
      throw Exception(strings.productNotFoundOrNoDeletePermission);
    }

    final rows = await _client
        .from('product_images')
        .select('storage_path')
        .eq('product_id', productId);
    final paths = <String>{
      for (final row in rows) ...[
        row['storage_path'] as String,
        thumbnailPathFor(row['storage_path'] as String),
      ],
    }.toList();

    Future<void> removeImages() async {
      if (paths.isEmpty) return;
      try {
        await _client.storage.from(bucket).remove(paths);
      } catch (_) {
        // Best effort: orphaned files are harmless, a published
        // imageless product is not.
      }
    }

    Future<bool> archive() async {
      final updated = await _client
          .from('products')
          .update({'status': 'archived'})
          .eq('id', productId)
          .eq('owner_id', user.id)
          .select('id');
      if (updated.isEmpty) throw Exception(strings.productDeleteFailed);
      await removeImages();
      return true;
    }

    var hasHistory = false;
    for (final table in const [
      'product_orders',
      'bundle_order_items',
      'product_offers',
      'conversations',
    ]) {
      try {
        final refs = await _client
            .from(table)
            .select('id')
            .eq('product_id', productId)
            .limit(1);
        if (refs.isNotEmpty) {
          hasHistory = true;
          break;
        }
      } catch (_) {
        // Unreadable table: fall through to the delete attempt below,
        // which archives on FK failure instead.
      }
    }
    if (hasHistory) return archive();

    try {
      final deleted = await _client
          .from('products')
          .delete()
          .eq('id', productId)
          .eq('owner_id', user.id)
          .select('id');
      if (deleted.isEmpty) throw Exception(strings.productDeleteFailed);
    } on Exception catch (error) {
      if (error.toString().contains(strings.productDeleteFailed)) rethrow;
      // FK restrict from a history row we could not see: archive.
      return archive();
    }
    await removeImages();
    return false;
  }
}
