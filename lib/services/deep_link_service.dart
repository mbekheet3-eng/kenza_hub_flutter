import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../config/app_environment.dart';
import '../screens/product_detail_screen.dart';

/// Product deep links: `com.kenza.hub://product/<product-id>`
/// (`com.kenza.hub.test://...` in TEST builds, matching the auth
/// redirect scheme split).
///
/// Sharing includes this link; opening it lands on the product page.
/// Android delivers the link through MainActivity's `kenza/deep_link`
/// method channel (initial intent + onNewIntent). A link that arrives
/// while the splash is still showing is held as pending and opened once
/// the splash hands over to the app, so the splash replacement cannot
/// swallow it.
///
/// Note: a custom scheme only opens for people who already have the app
/// installed, and some chat apps do not make it tappable. A public
/// https link needs the confirmed kenzahub.com domain + app-link
/// verification files; swap [productLink] to that URL when it exists.
abstract final class DeepLinkService {
  static const MethodChannel _channel = MethodChannel('kenza/deep_link');

  static String? _pendingProductId;
  static bool _appReady = false;
  static bool _initialized = false;

  static String get _scheme =>
      AppEnvironment.name == 'test' ? 'com.kenza.hub.test' : 'com.kenza.hub';

  static String productLink(String productId) =>
      '$_scheme://product/$productId';

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Extract the product id from a deep link, or null if the link is
  /// not a Kenza product link (auth callbacks included).
  static String? productIdFromLink(String? link) {
    if (link == null || link.isEmpty) return null;
    final uri = Uri.tryParse(link);
    if (uri == null) return null;
    if (uri.scheme != 'com.kenza.hub' && uri.scheme != 'com.kenza.hub.test') {
      return null;
    }
    if (uri.host != 'product') return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length != 1) return null;
    final id = segments.single;
    return _uuidPattern.hasMatch(id) ? id : null;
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
    if (productId == null) return;
    _pendingProductId = productId;
    if (_appReady) _openPending();
  }

  static void _openPending() {
    final productId = _pendingProductId;
    if (productId == null) return;
    final navigator = rootNavigatorKey.currentState;
    if (navigator == null) return;
    _pendingProductId = null;
    navigator.push(
      MaterialPageRoute(
        builder: (_) => ProductDetailScreen(productId: productId),
      ),
    );
  }
}
