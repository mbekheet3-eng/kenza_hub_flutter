import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, debugPrintStack;

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_locale.dart';
import '../l10n/app_strings.dart';

class MarketplaceTransactionService {
  MarketplaceTransactionService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<String> _requireUserId() async {
    final id = _client.auth.currentUser?.id;
    if (id == null) {
      final strings = await AppStrings.delegate.load(AppLocale.notifier.value);
      throw Exception(strings.loginRequired);
    }
    return id;
  }

  /// Invokes an Edge Function. When the gateway cannot reach the function
  /// at all (e.g. HTTP 502, routing_temporarily_unavailable), [invoke]
  /// throws [FunctionsHttpException] instead of returning a response, so
  /// the JSON error-code mapping below never runs. Turn that into the
  /// friendly [routingMessage] instead of showing the raw exception.
  Future<FunctionResponse> _invokeFunction(
    String name, {
    required Map<String, dynamic> body,
    required String routingMessage,
  }) async {
    try {
      return await _client.functions.invoke(name, body: body);
    } on FunctionsHttpException catch (e) {
      final code = e.details is Map
          ? (e.details as Map)['error_code']?.toString()
          : null;
      // Raw gateway failure is logged for diagnosis; the buyer only ever
      // sees the friendly routing message below.
      debugPrint(
          'Edge function $name failed: status=${e.status} code=$code details=${e.details}');
      if (e.status == 502 ||
          code == 'routing_temporarily_unavailable' ||
          code == 'routing_quota_exceeded') {
        throw Exception(routingMessage);
      }
      // Any other gateway/function failure is also shown to the buyer
      // only as the friendly routing message; the raw
      // FunctionsHttpException (status, details, error codes) must
      // never reach the checkout screen.
      throw Exception(routingMessage);
    }
  }

  /// Checks driving-road distance from an operational area center to the
  /// buyer's delivery point. The center is resolved server-side.
  Future<Map<String, dynamic>> checkDeliveryDistance({
    required String serviceAreaId,
    required double deliveryLatitude,
    required double deliveryLongitude,
  }) async {
    await _requireUserId();
    final response = await _client.functions.invoke(
      'check-delivery-distance',
      body: {
        'service_area_id': serviceAreaId,
        'delivery_latitude': deliveryLatitude,
        'delivery_longitude': deliveryLongitude,
      },
    );
    final data = response.data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw Exception('Invalid delivery-distance response');
  }

  Future<String> createOrder({
    required String productId,
    required String sellerId,
    required double price,
    required String serviceAreaId,
    required String deliveryAddress,
    String? deliveryLandmark,
    required double deliveryLatitude,
    required double deliveryLongitude,
    String? variantId,
    int quantity = 1,
    bool buyerProtectionSelected = false,
    String checkoutPaymentMethod = "card",
  }) async {
    final userId = await _requireUserId();
    final strings = await AppStrings.delegate.load(AppLocale.notifier.value);
    if (userId == sellerId) throw Exception(strings.ownProductCannotBuy);
    final activeOffer = await _client.from('product_offers').select('id')
        .eq('product_id', productId).eq('buyer_id', userId).eq('status', 'pending').maybeSingle();
    if (activeOffer != null) throw Exception(AppLocale.notifier.value.languageCode == 'ar'
        ? 'عندك عرض قائم على المنتج ده. تابع حالة العرض قبل إرسال طلب شراء جديد.'
        : 'You already have a pending offer for this product.');
    if (price <= 0) throw Exception(strings.priceMustBePositive);
    final response = await _invokeFunction(
      'create-delivery-order',
      body: {
        'product_id': productId, 'variant_id': variantId, 'quantity': quantity,
        'service_area_id': serviceAreaId, 'delivery_address': deliveryAddress,
        'delivery_landmark': deliveryLandmark, 'delivery_latitude': deliveryLatitude,
        'delivery_longitude': deliveryLongitude,
        'buyer_protection_selected': buyerProtectionSelected,
        'checkout_payment_method': checkoutPaymentMethod,
      },
      routingMessage: AppLocale.notifier.value.languageCode == 'ar'
          ? 'تعذر التحقق من مسافة الطريق حاليًا. لم يتم إرسال الطلب.'
          : 'Road distance could not be verified. The order was not submitted.',
    );
    final data = response.data;
    if (response.status < 200 || response.status >= 300 || data is! Map || data['success'] != true) {
      final code = data is Map ? data['error_code']?.toString() : null;
      debugPrint(
          'create-delivery-order rejected: status=${response.status} code=$code data=$data');
      if (code == 'outside_delivery_coverage') throw Exception(AppLocale.notifier.value.languageCode == 'ar'
          ? 'العنوان خارج نطاق توصيل كنزا حاليًا.' : 'This address is currently outside Kenza delivery coverage.');
      if (code == 'routing_temporarily_unavailable' || code == 'routing_quota_exceeded' || code == 'delivery_not_configured')
        throw Exception(AppLocale.notifier.value.languageCode == 'ar'
            ? 'تعذر التحقق من مسافة الطريق حاليًا. لم يتم إرسال الطلب.' : 'Road distance could not be verified. The order was not submitted.');
      throw Exception(AppLocale.notifier.value.languageCode == 'ar'
          ? 'تعذر إرسال الطلب حاليًا. لم يتم إرسال الطلب، حاول مرة أخرى.'
          : 'The order could not be sent right now. No order was submitted; please try again.');
    }
    final orderId = data['order_id'];
    if (orderId is! String || orderId.isEmpty) throw Exception(AppLocale.notifier.value.languageCode == 'ar'
        ? 'تعذر تأكيد إرسال الطلب. تابع طلباتك قبل المحاولة مرة أخرى.'
        : 'The order submission could not be confirmed. Check your orders before trying again.');
    return orderId;
  }

  /// Creates a multi-product bundle order after the server verifies
  /// that every line belongs to the same seller and the delivery route is
  /// inside the active service area. Prices and tier discounts are derived
  /// transactionally by the database; the client never supplies totals.
  Future<Map<String, dynamic>> createBundleOrder({
    required String sellerId,
    required List<Map<String, dynamic>> items,
    required String serviceAreaId,
    required String deliveryAddress,
    required double deliveryLatitude,
    required double deliveryLongitude,
    String? deliveryLandmark,
  }) async {
    final userId = await _requireUserId();
    final strings = await AppStrings.delegate.load(AppLocale.notifier.value);
    if (userId == sellerId) throw Exception(strings.ownProductCannotBuy);
    if (items.length < 2 || items.length > 20) {
      throw Exception(AppLocale.notifier.value.languageCode == 'ar'
          ? 'الباندل لازم يحتوي من منتجين إلى 20 منتجًا.'
          : 'A bundle must contain between 2 and 20 product lines.');
    }

    final response = await _invokeFunction(
      'create-delivery-bundle-order',
      body: {
        'seller_id': sellerId,
        'items': items,
        'service_area_id': serviceAreaId,
        'delivery_address': deliveryAddress,
        'delivery_latitude': deliveryLatitude,
        'delivery_longitude': deliveryLongitude,
        'delivery_landmark': deliveryLandmark,
      },
      routingMessage: AppLocale.notifier.value.languageCode == 'ar'
          ? 'تعذر التحقق من مسافة الطريق حاليًا. لم يتم إرسال الطلب.'
          : 'Road distance could not be verified. The bundle was not submitted.',
    );
    final data = response.data;
    if (response.status < 200 || response.status >= 300 ||
        data is! Map || data['success'] != true) {
      final code = data is Map ? data['error_code']?.toString() : null;
      debugPrint(
          'create-delivery-bundle-order rejected: status=${response.status} code=$code data=$data');
      final isArabic = AppLocale.notifier.value.languageCode == 'ar';
      if (code == 'outside_delivery_coverage') {
        throw Exception(isArabic
            ? 'عنوان التوصيل خارج نطاق كنزا الحالي.'
            : 'The delivery address is outside Kenza delivery coverage.');
      }
      if (code == 'bundle_products_must_share_one_seller') {
        throw Exception(isArabic
            ? 'لازم كل منتجات الباندل تكون من نفس البائع.'
            : 'All bundle products must belong to the same seller.');
      }
      if (code == 'bundle_not_enabled_by_seller') {
        throw Exception(isArabic
            ? 'البائع لم يفعّل الشراء الجماعي حاليًا.'
            : 'This seller has not enabled bundle orders.');
      }
      if (code == 'bundle_settings_unavailable') {
        throw Exception(isArabic
            ? 'تعذر التحقق من إعدادات الشراء الجماعي. حاول مرة أخرى.'
            : 'Bundle settings could not be checked. Please try again.');
      }
      if (code == 'routing_temporarily_unavailable' ||
          code == 'routing_quota_exceeded' ||
          code == 'delivery_not_configured') {
        throw Exception(isArabic
            ? 'تعذر التحقق من مسافة الطريق حاليًا. لم يتم إرسال الطلب.'
            : 'Road distance could not be verified. The bundle was not submitted.');
      }
      throw Exception(isArabic
          ? 'تعذر إرسال طلب الباندل حاليًا. لم يتم إرسال الطلب، حاول مرة أخرى.'
          : 'The bundle request could not be sent right now. No order was submitted; please try again.');
    }
    return Map<String, dynamic>.from(data);
  }

  Future<String> createPersonalPickupOrder({
    required String productId,
    String? variantId,
    int quantity = 1,
  }) async {
    await _requireUserId();
    final isArabic = AppLocale.notifier.value.languageCode == 'ar';
    try {
      final result = await _client.rpc(
        'create_personal_pickup_product_order',
        params: {
          'p_product_id': productId,
          'p_variant_id': variantId,
          'p_quantity': quantity,
        },
      );
      if (result is! String || result.isEmpty) {
        throw Exception(isArabic
            ? 'تعذر إرسال طلب الاستلام الشخصي. لم يتم إرسال الطلب، حاول مرة أخرى.'
            : 'The personal-pickup request could not be sent. No order was submitted; please try again.');
      }
      return result;
    } on PostgrestException catch (e) {
      debugPrint(
          'create_personal_pickup_product_order failed: code=${e.code} message=${e.message} details=${e.details}');
      final message = e.message;
      if (message.contains('out_of_stock') ||
          message.contains('Product unavailable') ||
          message.contains('not available')) {
        throw Exception(isArabic
            ? 'المنتج أو الكمية المطلوبة لم تعد متاحة. حدّث الصفحة وحاول مرة أخرى.'
            : 'This item or quantity is no longer available. Refresh and try again.');
      }
      if (message.contains('active purchase request already exists')) {
        throw Exception(isArabic
            ? 'عندك طلب قائم على المنتج ده بالفعل. تابعه من طلباتك.'
            : 'You already have an active request for this item. Follow it from your orders.');
      }
      // Includes the legacy seller_pickup_not_configured code: pickup
      // is agreed in chat and must not require seller configuration.
      throw Exception(isArabic
          ? 'تعذر إرسال طلب الاستلام الشخصي حاليًا. لم يتم إرسال الطلب، حاول مرة أخرى.'
          : 'The personal-pickup request could not be sent right now. No order was submitted; please try again.');
    } catch (e) {
      // Friendly Exceptions thrown above pass through unchanged;
      // anything else (network, auth, unexpected) becomes generic.
      if (e.toString().startsWith('Exception: ')) rethrow;
      debugPrint('createPersonalPickupOrder unexpected failure: $e');
      throw Exception(isArabic
          ? 'تعذر إرسال طلب الاستلام الشخصي حاليًا. لم يتم إرسال الطلب، حاول مرة أخرى.'
          : 'The personal-pickup request could not be sent right now. No order was submitted; please try again.');
    }
  }

  Future<void> createOffer({
    required String productId,
    required String sellerId,
    required double offeredPrice,
    required String serviceAreaId,
    required String deliveryAddress,
    String? deliveryLandmark,
    required double deliveryLatitude,
    required double deliveryLongitude,
    String? message,
  }) async {
    final userId = await _requireUserId();
    final strings = await AppStrings.delegate.load(AppLocale.notifier.value);
    if (userId == sellerId) throw Exception(strings.cannotOfferOwnProduct);
    if (offeredPrice <= 0) throw Exception(strings.priceMustBePositive);
    final coverage = await checkDeliveryDistance(
      serviceAreaId: serviceAreaId,
      deliveryLatitude: deliveryLatitude,
      deliveryLongitude: deliveryLongitude,
    );
    if (coverage['eligible'] != true) {
      throw Exception(AppLocale.notifier.value.languageCode == 'ar'
          ? 'العنوان خارج نطاق توصيل كنزا حاليًا.'
          : 'This address is currently outside Kenza delivery coverage.');
    }
    final roadKm = (coverage['road_distance_km'] as num).toDouble();
    await _client.from('product_offers').insert({
      'product_id': productId,
      'offered_price': offeredPrice,
      'delivery_service_area_id': serviceAreaId,
      'delivery_address': deliveryAddress,
      'delivery_landmark': deliveryLandmark,
      'delivery_latitude': deliveryLatitude,
      'delivery_longitude': deliveryLongitude,
      'delivery_road_distance_km': roadKm,
      if (message != null && message.trim().isNotEmpty) 'message': message.trim(),
    });
  }

  Future<void> acceptOffer(String offerId) async {
    await _requireUserId();
    final response = await _client.functions.invoke(
      'accept-delivery-offer',
      body: {'offer_id': offerId},
    );
    final data = response.data;
    if (response.status < 200 || response.status >= 300 ||
        data is! Map || data['success'] != true) {
      final code = data is Map ? data['error_code']?.toString() : null;
      debugPrint(
          'accept-delivery-offer rejected: status=${response.status} code=$code data=$data');
      if (code == 'offer_requires_delivery_address') {
        throw Exception(AppLocale.notifier.value.languageCode == 'ar'
            ? 'هذا العرض قديم ولا يحتوي على عنوان توصيل، فلا يمكن قبوله. يلزم إرسال عرض جديد بعنوان التوصيل.'
            : 'This offer has no delivery address and cannot be accepted. A new offer with delivery details is required.');
      }
      if (code == 'outside_delivery_coverage') {
        throw Exception(AppLocale.notifier.value.languageCode == 'ar'
            ? 'عنوان المشتري خارج نطاق توصيل كنزا حاليًا.'
            : 'The buyer address is currently outside Kenza delivery coverage.');
      }
      throw Exception(data is Map
          ? (data['error'] ?? data['error_code'] ?? 'Offer could not be accepted').toString()
          : 'Invalid offer-acceptance response');
    }
  }

  Future<void> acceptProtectedOrder(String orderId) async {
    await _requireUserId();
    await _client.rpc('accept_protected_product_order', params: {
      'p_order_id': orderId,
      'p_policy_version': 'buyer-protection-v1',
    });
  }

  Future<void> counterOffer({
    required String offerId,
    required double counterPrice,
    String? message,
  }) async {
    await _requireUserId();
    await _client.rpc('counter_product_offer', params: {
      'p_offer_id': offerId,
      'p_counter_price': counterPrice,
      'p_counter_message': message?.trim().isEmpty == true ? null : message?.trim(),
    });
  }

  Future<bool> hasPendingOffer(String productId) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return false;
    final offer = await _client
        .from('product_offers')
        .select('id')
        .eq('product_id', productId)
        .eq('buyer_id', userId)
        .eq('status', 'pending')
        .maybeSingle();
    return offer != null;
  }


  Future<Map<String, dynamic>?> getMyProductRequestState(String productId) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return null;

    final offer = await _client
        .from('product_offers')
        .select('status,created_at')
        .eq('product_id', productId)
        .eq('buyer_id', userId)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    final order = await _client
        .from('product_orders')
        .select('status,created_at')
        .eq('product_id', productId)
        .eq('buyer_id', userId)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();

    if (offer == null && order == null) return null;
    if (offer == null) return {'type': 'order', 'status': order!['status']};
    if (order == null) return {'type': 'offer', 'status': offer['status']};

    final offerDate = DateTime.tryParse(offer['created_at'] as String? ?? '');
    final orderDate = DateTime.tryParse(order['created_at'] as String? ?? '');
    if (offerDate != null && orderDate != null && orderDate.isAfter(offerDate)) {
      return {'type': 'order', 'status': order['status']};
    }
    return {'type': 'offer', 'status': offer['status']};
  }

  Future<void> requestOrderPostponement({
    required String orderId,
    required DateTime requestedUntil,
  }) async {
    await _requireUserId();
    await _client.rpc('request_order_postponement', params: {
      'p_order_id': orderId,
      'p_requested_until': requestedUntil.toUtc().toIso8601String(),
    });
  }

  Future<void> respondOrderPostponement({
    required String orderId,
    required bool approve,
  }) async {
    await _requireUserId();
    await _client.rpc('respond_order_postponement', params: {
      'p_order_id': orderId,
      'p_approve': approve,
    });
  }

  Future<void> cancelAcceptedOrder({
    required String orderId,
    required String reason,
    String? note,
  }) async {
    await _requireUserId();
    await _client.rpc('cancel_accepted_order', params: {
      'p_order_id': orderId,
      'p_reason': reason,
      'p_note': note,
    });
  }

  Future<String> getOrCreateConversation({
    required String productId,
    required String sellerId,
  }) async {
    final userId = await _requireUserId();
    final strings = await AppStrings.delegate.load(AppLocale.notifier.value);
    if (userId == sellerId) throw Exception(strings.cannotMessageSelf);
    final existing = await _client
        .from('conversations')
        .select('id')
        .eq('product_id', productId)
        .eq('buyer_id', userId)
        .eq('seller_id', sellerId)
        .maybeSingle();
    if (existing != null) return existing['id'] as String;

    final created = await _client
        .from('conversations')
        .insert({
          'product_id': productId,
          'buyer_id': userId,
          'seller_id': sellerId,
        })
        .select('id')
        .single();
    return created['id'] as String;
  }

  Stream<List<Map<String, dynamic>>> watchMessages(String conversationId) {
    return _client
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', conversationId)
        .order('created_at')
        .map((rows) => rows
            .map((row) => Map<String, dynamic>.from(row))
            .toList(growable: false));
  }

  Future<List<Map<String, dynamic>>> getMessages(String conversationId) async {
    final rows = await _client
        .from('messages')
        .select('id,sender_id,body,created_at')
        .eq('conversation_id', conversationId)
        .order('created_at');
    return rows;
  }

  Future<void> sendMessage(String conversationId, String body) async {
    final text = body.trim();
    if (text.isEmpty) return;
    await _client.from('messages').insert({
      'conversation_id': conversationId,
      'sender_id': await _requireUserId(),
      'body': text,
    });
  }

  static const String messageImagesBucket = 'message-images';

  /// Upload an image to the private message-images bucket and send it as
  /// a message, with [caption] as the optional text. Throws if the
  /// backend migration (image column + bucket) is not applied yet, so
  /// the caller can tell the user it is not available instead of
  /// silently dropping the image. A failed insert removes the upload.
  Future<void> sendImageMessage(
    String conversationId, {
    required Uint8List bytes,
    required String fileExtension,
    String caption = '',
  }) async {
    final userId = await _requireUserId();
    final extension = switch (fileExtension.toLowerCase()) {
      'png' => 'png',
      'webp' => 'webp',
      _ => 'jpg',
    };
    final contentType = switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    final path =
        '$conversationId/$userId/${DateTime.now().microsecondsSinceEpoch}.$extension';
    await _client.storage.from(messageImagesBucket).uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: contentType, upsert: false),
        );
    try {
      await _client.from('messages').insert({
        'conversation_id': conversationId,
        'sender_id': userId,
        'body': caption.trim(),
        'image_storage_path': path,
      });
    } catch (error) {
      debugPrint('Message image insert failed, cleaning up upload: $error');
      try {
        await _client.storage.from(messageImagesBucket).remove([path]);
      } catch (cleanupError) {
        // Best effort cleanup; the send failure is what matters.
        debugPrint('Message image cleanup also failed: $cleanupError');
      }
      rethrow;
    }
  }

  Future<String> signedMessageImageUrl(String storagePath) {
    return _client.storage
        .from(messageImagesBucket)
        .createSignedUrl(storagePath, 3600);
  }

  /// Block another member. A database trigger then stops new messages
  /// between the pair in either direction. Throws if the user_blocks
  /// table is not applied yet (PROD before approval).
  Future<void> blockUser(String blockedUserId) async {
    final userId = await _requireUserId();
    await _client.from('user_blocks').upsert(
      {'blocker_id': userId, 'blocked_id': blockedUserId},
      onConflict: 'blocker_id,blocked_id',
      ignoreDuplicates: true,
    );
  }

  Future<bool> hasBlocked(String otherUserId) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return false;
    try {
      final row = await _client
          .from('user_blocks')
          .select('blocked_id')
          .eq('blocker_id', userId)
          .eq('blocked_id', otherUserId)
          .maybeSingle();
      return row != null;
    } catch (error) {
      // Fallback stays false (do not block the UI on a lookup failure),
      // but a broken user_blocks table must not fail silently.
      debugPrint('hasBlocked lookup failed: $error');
      return false;
    }
  }

  /// Report the other party through the existing reports RPC, keyed by
  /// the conversation's product so admins see the listing context.
  Future<void> reportConversationProduct(
    String productId, {
    String reason = 'harassment',
    String? details,
  }) async {
    await _requireUserId();
    await _client.rpc('submit_user_report', params: {
      'p_product_id': productId,
      'p_reason': reason,
      'p_details': details,
    });
  }
}
