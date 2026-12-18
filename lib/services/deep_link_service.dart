import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app.dart';
import '../screens/product_detail_screen.dart';
import '../screens/seller_profile_screen.dart';

/// Shareable https links: products at
/// `https://kenzahub.com/app/?product=<id>&src=share` and stores at
/// `https://kenzahub.com/s/<slug>?src=share`, so anyone can open them
/// in the web app even without Kenza installed. Incoming links are
/// also understood in the custom-scheme forms
/// `com.kenza.hub://product/<id>` / `com.kenza.hub://store/<slug>`
/// (`com.kenza.hub.test://...` in TEST builds) and as https
/// kenzahub.com links when Android delivers them to the app.
abstract final class DeepLinkService {
  static const MethodChannel _channel = MethodChannel('kenza/deep_link');

  static String? _pendingProductId;
  static String? _pendingStoreSlug;
  static bool _appReady = false;
  static bool _initialized = false;

  static String productLink(String productId) =>
      'https://kenzahub.com/app/?product=$productId&src=share';

  static String storeLink(String slug) =>
      'https://kenzahub.com/s/$slug?src=share';

  static final RegExp _slugPattern = RegExp(
    r'^[a-z0-9][a-z0-9-]{1,28}[a-z0-9]$',
  );

  static const Set<String> reservedSlugs = {
    'admin', 'app', 'seller', 'api', 'kenza', 'kenzahub', 'support',
    'login', 'register', 'store', 'stores', 'product', 'products',
    'auction', 'auctions', 'about', 'terms', 'privacy', 'contact',
    'delete-account', 'www', 'mail', 'info', 'help', 'blog',
    'discover', 'home', 'account', 'messages', 'notifications',
    'cart', 'checkout', 'orders', 'favorites', 'search', 'category',
    'categories', 'vintage', 'wekala',
  };

  static bool isValidSlugFormat(String slug) => _slugPattern.hasMatch(slug);

  static bool isReservedSlug(String slug) => reservedSlugs.contains(slug);

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Extract the product id from a deep link, or null if the link is
  /// not a Kenza product link (auth callbacks included).
  static String? productIdFromLink(String? link) {
    if (link == null || link.isEmpty) return null;
    final uri = Uri.tryParse(link);
    if (uri == null) return null;
    if (uri.scheme == 'com.kenza.hub' || uri.scheme == 'com.kenza.hub.test') {
      if (uri.host != 'product') return null;
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segments.length != 1) return null;
      final id = segments.single;
      return _uuidPattern.hasMatch(id) ? id : null;
    }
    if (uri.scheme == 'https' &&
        (uri.host == 'kenzahub.com' || uri.host == 'www.kenzahub.com')) {
      final id = uri.queryParameters['product'];
      return id != null && _uuidPattern.hasMatch(id) ? id : null;
    }
    return null;
  }

  /// Extract the store slug from a deep link, or null if the link is
  /// not a Kenza store link.
  static String? storeSlugFromLink(String? link) {
    if (link == null || link.isEmpty) return null;
    final uri = Uri.tryParse(link);
    if (uri == null) return null;
    String? slug;
    if (uri.scheme == 'com.kenza.hub' || uri.scheme == 'com.kenza.hub.test') {
      if (uri.host != 'store') return null;
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segments.length != 1) return null;
      slug = segments.single;
    } else if (uri.scheme == 'https' &&
        (uri.host == 'kenzahub.com' || uri.host == 'www.kenzahub.com')) {
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segments.length == 2 && segments.first == 's') {
        slug = segments[1];
      } else {
        slug = uri.queryParameters['store'];
      }
    }
    if (slug == null) return null;
    slug = slug.toLowerCase();
    return isValidSlugFormat(slug) && !isReservedSlug(slug) ? slug : null;
  }

  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onLink') {
        _handleLink(call.arguments as String?);
      }
    });
    try {
      final initial = await _channel.invokeMethod<String>('getInitialLink');
      _handleLink(initial);
    } on MissingPluginException {
      // Non-Android platforms have no channel yet; links simply do not
      // arrive there until the platform side is added.
    } catch (_) {
      // A broken link must never block app start.
    }
  }

  /// Called by the splash screen once it has handed over to the app.
  static void markAppReady() {
    _appReady = true;
    _openPending();
  }

  static void _handleLink(String? link) {
    final productId = productIdFromLink(link);
    final storeSlug = productId == null ? storeSlugFromLink(link) : null;
    if (productId == null && storeSlug == null) return;
    _pendingProductId = productId;
    _pendingStoreSlug = storeSlug;
    if (_appReady) _openPending();
  }

  static void _openPending() {
    final productId = _pendingProductId;
    final storeSlug = _pendingStoreSlug;
    if (productId == null && storeSlug == null) return;
    final navigator = rootNavigatorKey.currentState;
    if (navigator == null) return;
    _pendingProductId = null;
    _pendingStoreSlug = null;
    if (productId != null) {
      navigator.push(
        MaterialPageRoute(
          builder: (_) => ProductDetailScreen(productId: productId),
        ),
      );
      return;
    }
    _openStore(navigator, storeSlug!);
  }

  static Future<void> _openStore(
    NavigatorState navigator,
    String slug,
  ) async {
    try {
      final row = await Supabase.instance.client
          .from('stores')
          .select('owner_id')
          .eq('slug', slug)
          .eq('status', 'active')
          .maybeSingle();
      final ownerId = row?['owner_id'] as String?;
      if (ownerId == null || ownerId.isEmpty) return;
      navigator.push(
        MaterialPageRoute(
          builder: (_) => SellerProfileScreen(sellerId: ownerId),
        ),
      );
    } catch (_) {
      // A broken or unknown store link must never break the app.
    }
  }
}
