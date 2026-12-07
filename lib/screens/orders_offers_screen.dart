import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../widgets/kenza_asset_icon.dart';
import '../l10n/app_strings.dart';
import '../models/product.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'conversation_screen.dart';
import 'bundle_order_details_screen.dart';
import 'transaction_details_screen.dart';
import '../services/marketplace_service.dart';
import '../services/marketplace_transaction_service.dart';
import '../utils/price_format.dart';
import '../config/feature_flags.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Incoming and outgoing orders and offers, split out of the messages inbox.
///
/// The incoming tab holds everything addressed to me as the seller (received
/// orders + received offers); the outgoing tab holds everything I sent as the
/// buyer. Each row carries its own kind so prices, labels and actions resolve
/// per row. All transaction behaviour is moved here unchanged from
/// MessagesInboxScreen; only the presentation (cards with product thumbnails)
/// is new.
class OrdersOffersScreen extends StatefulWidget {
  const OrdersOffersScreen({
    super.key,
    this.initialTab = 0,
    this.targetTransactionId,
    this.targetIsOffer = false,
  });

  /// The tab to open on: 0 = واردة (received), 1 = صادرة (sent).
  /// Used when a notification deep-links to a specific order or offer.
  final int initialTab;
  final String? targetTransactionId;
  final bool targetIsOffer;

  @override
  State<OrdersOffersScreen> createState() => _OrdersOffersScreenState();
}

class _OrdersOffersScreenState extends State<OrdersOffersScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _client = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _transactions;
  bool _targetTabResolved = false;
  DateTime _clock = DateTime.now();
  Timer? _clockTimer;

  String get _userId => _client.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    _reload();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _clock = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  void _reload() {
    final future = _loadTransactions();
    _transactions = future;
    final targetId = widget.targetTransactionId;
    if (targetId == null || targetId.isEmpty || _targetTabResolved) return;

    future.then((rows) {
      if (!mounted || _targetTabResolved) return;
      final expectedKind = widget.targetIsOffer ? 'offer' : 'order';
      for (final row in rows) {
        if (row['id'] == targetId && row['_kind'] == expectedKind) {
          _targetTabResolved = true;
          final targetTab = row['seller_id'] == _userId ? 0 : 1;
          if (_tabs.index != targetTab) _tabs.animateTo(targetTab);
          return;
        }
      }
    }).catchError((_) {
      // Keep the default tab if the referenced transaction cannot be loaded.
    });
  }

  Future<List<Map<String, dynamic>>> _attachOtherMemberNames(
    List<dynamic> rawRows,
  ) async {
    final rows = rawRows.cast<Map<String, dynamic>>();
    final otherMemberIds = rows.map((row) {
      return row['buyer_id'] == _userId
          ? row['seller_id'] as String
          : row['buyer_id'] as String;
    }).toSet().toList();

    if (otherMemberIds.isEmpty) return [];

    final profiles = await _client
        .from('member_public_profiles')
        .select('id,first_name')
        .inFilter('id', otherMemberIds);
    final names = {
      for (final profile in profiles)
        profile['id'] as String: profile['first_name'] as String?,
    };

    return rows.map((row) {
      final otherId = row['buyer_id'] == _userId
          ? row['seller_id'] as String
          : row['buyer_id'] as String;
      return {
        ...row,
        '_other_member_name': names[otherId],
      };
    }).toList();
  }

  Future<List<Map<String, dynamic>>> _loadOffers() async {
    final rows = await _client.from('product_offers')
        .select('id,product_id,buyer_id,seller_id,offered_price,counter_price,counter_message,countered_at,currency,status,message,created_at,products(title,product_images(storage_path,sort_order))')
        .or('buyer_id.eq.$_userId,seller_id.eq.$_userId')
        .order('created_at', ascending: false);
    return _attachOtherMemberNames(rows);
  }

  Future<List<Map<String, dynamic>>> _loadOrders() async {
    final rows = await _client.from('product_orders')
        .select('id,product_id,buyer_id,seller_id,agreed_price,currency,status,payment_status,buyer_protection_selected,checkout_payment_method,fulfillment_method,pickup_address_snapshot,payment_due_at,protection_expires_at,protection_status,cash_collection_status,created_at,expires_at,hold_expires_at,postponement_requested_at,postponement_requested_until,postponement_extension_count,quantity,variant_id,variant_color,variant_size,products(title,product_images(storage_path,sort_order))')
        .or('buyer_id.eq.$_userId,seller_id.eq.$_userId')
        .order('created_at', ascending: false);
    return _attachOtherMemberNames(rows);
  }

  Future<List<Map<String, dynamic>>> _loadBundles() async {
    final rows = await _client.from('bundle_orders')
        .select('id,buyer_id,seller_id,total_price,currency,status,created_at,expires_at,hold_expires_at,bundle_order_items(product_id,products(title))')
        .or('buyer_id.eq.$_userId,seller_id.eq.$_userId')
        .order('created_at', ascending: false);
    return _attachOtherMemberNames(rows);
  }

  Future<List<Map<String, dynamic>>> _loadTransactions() async {
    final results = await Future.wait([_loadOffers(), _loadOrders()]);
    final offers = results[0];
    final orders = results[1];

    // Bundle tables are not part of MAIN until the bundle backend is approved
    // and deployed. Keep the normal orders/offers list independent of them,
    // even if Remote Config is accidentally switched on too early.
    var bundles = <Map<String, dynamic>>[];
    if (FeatureFlags.bundlesEnabled) {
      try {
        bundles = await _loadBundles();
      } catch (error) {
        debugPrint('Bundle orders unavailable; showing orders and offers only: $error');
      }
    }

    final rows = <Map<String, dynamic>>[
      for (final row in offers) {...row, '_kind': 'offer'},
      for (final row in orders) {...row, '_kind': 'order'},
      for (final row in bundles)
        {
          ...row,
          '_kind': 'bundle',
          'products': {
            'title': Localizations.localeOf(context).languageCode == 'ar'
                ? 'طلب مجموعة (${(row['bundle_order_items'] as List? ?? const []).length} منتجات)'
                : 'Bundle order (${(row['bundle_order_items'] as List? ?? const []).length} products)',
            'product_images': const [],
          },
        },
    ];
    rows.sort((a, b) => (b['created_at'] ?? '')
        .toString()
        .compareTo((a['created_at'] ?? '').toString()));
    await _attachThumbnails(rows);
    return rows;
  }

  /// Resolve the first product image of each row to a signed URL, in one
  /// batched Storage request (same pattern as MarketplaceService._mapProducts).
  /// A signing failure never blocks the list: those rows fall back to the
  /// generic icon.
  Future<void> _attachThumbnails(List<Map<String, dynamic>> rows) async {
    final pathsByRow = <Map<String, dynamic>, String>{};
    final paths = <String>[];
    for (final row in rows) {
      final product = row['products'];
      final images = product is Map
          ? (product['product_images'] as List?)?.cast<Map<String, dynamic>>()
          : null;
      if (images == null || images.isEmpty) continue;
      images.sort(
        (a, b) => ((a['sort_order'] as num?)?.toInt() ?? 0).compareTo(
          (b['sort_order'] as num?)?.toInt() ?? 0,
        ),
      );
      final path = images.first['storage_path'] as String?;
      if (path == null || path.isEmpty) continue;
      pathsByRow[row] = path;
      paths.add(path);
    }
    if (paths.isEmpty) return;
    try {
      final urls = await MarketplaceService().signedImageUrls(paths);
      for (final entry in pathsByRow.entries) {
        final url = urls[entry.value];
        if (url != null) entry.key['_thumbnail_url'] = url;
      }
    } catch (error) {
      debugPrint('Could not sign transaction thumbnails: $error');
    }
  }

  String _otherMemberName(Map<String, dynamic> row) {
    final name = row['_other_member_name'] as String?;
    return name?.trim().isNotEmpty == true
        ? name!.trim()
        : AppStrings.of(context)!.memberFallback;
  }

  Future<void> _payOrder(Map<String, dynamic> row) async {
    if (!FeatureFlags.paymentsEnabled) return;
    final language = Localizations.localeOf(context).languageCode;
    final provider = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(language == 'ar' ? 'اختار بوابة الدفع' : 'Choose payment provider'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('Kashier'),
              subtitle: Text(language == 'ar' ? 'الدفع المستضاف – اختبار' : 'Hosted checkout – test'),
              onTap: () => Navigator.pop(dialogContext, 'kashier'),
            ),
            ListTile(
              title: const Text('Paymob'),
              subtitle: Text(language == 'ar' ? 'الدفع المستضاف – اختبار' : 'Hosted checkout – test'),
              onTap: () => Navigator.pop(dialogContext, 'paymob'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(language == 'ar' ? 'إلغاء' : 'Cancel'),
          ),
        ],
      ),
    );
    if (provider == null || !mounted) return;
    try {
      final functionName = provider == 'kashier' ? 'kashier-checkout' : 'paymob-checkout';
      final response = await _client.functions.invoke(functionName, body: {'order_id': row['id']});
      final data = response.data;
      if (response.status < 200 || response.status >= 300 ||
          data is! Map || data['success'] != true || data['checkout_url'] is! String) {
        final code = data is Map ? data['error_code']?.toString() : null;
        throw Exception(code ?? 'checkout_unavailable');
      }
      final uri = Uri.tryParse(data['checkout_url'] as String);
      final allowedHost = provider == 'kashier'
          ? uri?.host == 'payments.kashier.io'
          : uri?.host == 'accept.paymob.com';
      if (uri == null || uri.scheme != 'https' || !allowedHost) {
        throw Exception('invalid_checkout_url');
      }
      final opened = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
      if (!opened) throw Exception('could_not_open_checkout');
    } catch (error) {
      if (!mounted) return;
      final message = language == 'ar'
          ? 'تعذر فتح الدفع الآن: $error'
          : language == 'fr'
              ? 'Impossible de lancer le paiement : $error'
              : 'Could not start payment: $error';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _openProtectionClaim(Map<String, dynamic> row) async {
    final language = Localizations.localeOf(context).languageCode;
    final descriptionController = TextEditingController();
    var reason = 'not_as_photographed';
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(language == 'ar' ? 'الإبلاغ عن مشكلة في المنتج' : 'Report an item issue'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: reason,
                decoration: InputDecoration(labelText: language == 'ar' ? 'سبب الاعتراض' : 'Reason'),
                items: [
                  DropdownMenuItem(value: 'not_as_photographed', child: Text(language == 'ar' ? 'مخالف للصور' : 'Different from photos')),
                  DropdownMenuItem(value: 'quality_mismatch', child: Text(language == 'ar' ? 'مشكلة في الجودة' : 'Quality mismatch')),
                  DropdownMenuItem(value: 'agreement_mismatch', child: Text(language == 'ar' ? 'مخالف للاتفاق' : 'Different from agreement')),
                  DropdownMenuItem(value: 'other', child: Text(language == 'ar' ? 'سبب آخر' : 'Other')),
                ],
                onChanged: (value) => setDialogState(() => reason = value ?? reason),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descriptionController,
                minLines: 3,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: language == 'ar' ? 'اشرح المشكلة (10 أحرف على الأقل)' : 'Describe the issue (at least 10 characters)',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(language == 'ar' ? 'إلغاء' : 'Cancel')),
            FilledButton(
              onPressed: () {
                final description = descriptionController.text.trim();
                if (description.length < 10) return;
                Navigator.pop(dialogContext, {'reason': reason, 'description': description});
              },
              child: Text(language == 'ar' ? 'إرسال الاعتراض' : 'Submit claim'),
            ),
          ],
        ),
      ),
    );
    descriptionController.dispose();
    if (result == null || !mounted) return;
    try {
      await _client.from('buyer_protection_claims').insert({
        'order_id': row['id'],
        'buyer_id': _userId,
        'seller_id': row['seller_id'],
        'reason': result['reason'],
        'description': result['description'],
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(language == 'ar' ? 'تم تسجيل الاعتراض وتعليق التسوية لحين مراجعته.' : 'Claim submitted. Seller settlement is on hold for review.')),
      );
      await _refresh();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(language == 'ar' ? 'تعذر تسجيل الاعتراض: ' + error.toString() : 'Could not submit claim: ' + error.toString())),
      );
    }
  }

  Future<void> _refresh() async {
    setState(() {
      _reload();
    });
    await _transactions;
  }

  String _productTitle(Map<String, dynamic> row) {
    final product = row['products'];
    if (product is Map && product['title'] is String) return product['title'] as String;
    return AppStrings.of(context)!.productFallback;
  }

  String _date(dynamic value) {
    if (value is! String) return '';
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return '';
    return '${date.day}/${date.month}/${date.year}';
  }

  String _dateTime(dynamic value) {
    if (value is! String) return '';
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return '';
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '${date.day}/${date.month}/${date.year} $hour:$minute';
  }

  String _remainingTime(dynamic value) {
    if (value is! String) return '';
    final deadline = DateTime.tryParse(value)?.toLocal();
    if (deadline == null) return '';
    final remaining = deadline.difference(_clock);
    final language = Localizations.localeOf(context).languageCode;
    if (remaining.inSeconds <= 0) {
      return language == 'ar' ? 'انتهت المهلة' : language == 'fr' ? 'Délai expiré' : 'Time expired';
    }
    final days = remaining.inDays;
    final hours = remaining.inHours % 24;
    final minutes = remaining.inMinutes % 60;
    if (language == 'ar') return 'متبقي $days يوم $hours ساعة $minutes دقيقة';
    if (language == 'fr') return 'Temps restant : $days j $hours h $minutes min';
    return 'Time left: $days d $hours h $minutes min';
  }

  bool _deadlineActive(dynamic value) {
    final deadline = value is String ? DateTime.tryParse(value)?.toLocal() : null;
    return deadline != null && deadline.isAfter(_clock);
  }

  String _status(dynamic value) {
    switch (value) {
      case 'pending': return AppStrings.of(context)!.statusPending;
      case 'accepted': return AppStrings.of(context)!.statusAccepted;
      case 'rejected': return AppStrings.of(context)!.statusRejected;
      case 'cancelled': return AppStrings.of(context)!.statusCancelled;
      case 'completed': return AppStrings.of(context)!.statusCompleted;
      case 'delivered': return AppStrings.of(context)!.statusDelivered;
      case 'expired': return AppStrings.of(context)!.statusExpired;
      default: return value?.toString() ?? '';
    }
  }

  Future<void> _updateStatus({
    required String table,
    required String id,
    required String status,
    bool buyerProtectionSelected = false,
  }) async {
    try {
      if (table == 'product_orders' && status == 'accepted' && buyerProtectionSelected) {
        final language = Localizations.localeOf(context).languageCode;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(language == 'ar' ? 'موافقة مطلوبة على حماية المشتري' : 'Buyer protection acknowledgement'),
            content: Text(language == 'ar'
                ? 'هذا الطلب مشمول بحماية المشتري. إذا وصل المنتج مخالفًا للصور أو الجودة أو لما تم الاتفاق عليه بينك وبين المشتري، يحق للمشتري تقديم اعتراض خلال 48 ساعة من تأكيد الاستلام. عند ثبوت المخالفة، يتم تعليق مستحقاتك وتتحمل أنت رسوم إرجاع المنتج أو الشحن المرتبط بإعادته. لا يتحمل المشتري هذه التكاليف.'
                : language == 'fr'
                    ? 'Cette commande est protégée. Si le produit diffère des photos, de la qualité ou de ce qui a été convenu, l’acheteur peut ouvrir une réclamation dans les 48 heures suivant la confirmation de réception. Si le manquement est confirmé, vos fonds restent bloqués et vous prenez en charge les frais de retour ou de réexpédition.'
                    : 'This order is protected. If the item differs from its photos, quality, or what was agreed, the buyer may open a claim within 48 hours after confirming receipt. If the mismatch is upheld, your proceeds remain on hold and you bear the return or return-shipping costs.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(language == 'ar' ? 'رجوع' : 'Back'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(language == 'ar' ? 'أوافق وأقبل الطلب' : 'I agree and accept'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        await MarketplaceTransactionService().acceptProtectedOrder(id);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context)!.acceptedToast)),
        );
        await _refresh();
        return;
      }
      if (table == 'product_offers' && status == 'accepted') {
        await MarketplaceTransactionService().acceptOffer(id);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context)!.acceptedToast)),
        );
        await _refresh();
        return;
      }
      final updated = await _client
          .from(table)
          .update({'status': status})
          .eq('id', id)
          .select('id')
          .maybeSingle();
      if (updated == null) throw StateError('The status was not changed');
      if (!mounted) return;
      final strings = AppStrings.of(context)!;
      final message = switch (status) {
        'accepted' => strings.acceptedToast,
        'rejected' => strings.rejectedToast,
        'withdrawn' => Localizations.localeOf(context).languageCode == 'ar' ? 'تم سحب العرض' : Localizations.localeOf(context).languageCode == 'fr' ? 'Offre retirée' : 'Offer withdrawn',
        'delivered' => strings.orderDeliveredToast,
        'cancelled' => strings.orderCancelledToast,
        'completed' => strings.orderCompletedToast,
        _ => strings.statusUpdateFailed,
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
      await _refresh();
    } catch (error) {
      if (!mounted) return;
      final language = Localizations.localeOf(context).languageCode;
      final message = error.toString().contains('out_of_stock')
          ? (language == 'ar' ? 'الكمية المطلوبة لم تعد متاحة. حدّث المخزون أو ارفض الطلب.' : language == 'fr' ? 'Stock insuffisant. Actualisez le stock ou refusez la demande.' : 'Requested stock is no longer available. Update stock or reject the request.')
          : AppStrings.of(context)!.statusUpdateFailed;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _counterOffer(Map<String, dynamic> row) async {
    final language = Localizations.localeOf(context).languageCode;
    final priceController = TextEditingController();
    final messageController = TextEditingController();
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(language == 'ar' ? 'إرسال عرض مضاد' : language == 'fr' ? 'Faire une contre-offre' : 'Make a counteroffer'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: priceController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: language == 'ar' ? 'السعر المقترح' : language == 'fr' ? 'Prix proposé' : 'Counter price',
              ),
            ),
            TextField(
              controller: messageController,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: language == 'ar' ? 'رسالة (اختياري)' : language == 'fr' ? 'Message (facultatif)' : 'Message (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(AppStrings.of(context)!.cancelLabel),
          ),
          FilledButton(
            onPressed: () {
              final price = double.tryParse(priceController.text.trim());
              if (price != null && price > 0) {
                Navigator.pop(dialogContext, {
                  'price': price.toString(),
                  'message': messageController.text.trim(),
                });
              }
            },
            child: Text(language == 'ar' ? 'إرسال' : language == 'fr' ? 'Envoyer' : 'Send'),
          ),
        ],
      ),
    );
    priceController.dispose();
    messageController.dispose();
    if (result == null) return;
    try {
      await MarketplaceTransactionService().counterOffer(
        offerId: row['id'] as String,
        counterPrice: double.parse(result['price']!),
        message: result['message'],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(language == 'ar' ? 'تم إرسال العرض المضاد' : language == 'fr' ? 'Contre-offre envoyée' : 'Counteroffer sent')),
      );
      await _refresh();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.statusUpdateFailed)),
      );
    }
  }

  Future<void> _confirmOrderStatusChange({
    required String id,
    required String status,
  }) async {
    final strings = AppStrings.of(context)!;
    final completing = status == 'completed';
    final delivering = status == 'delivered';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(completing
            ? strings.confirmCompleteOrderTitle
            : delivering
                ? strings.confirmMarkDeliveredTitle
                : strings.confirmCancelOrderTitle),
        content: Text(completing
            ? strings.confirmCompleteOrderBody
            : delivering
                ? strings.confirmMarkDeliveredBody
                : strings.confirmCancelOrderBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.backLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.confirmAction),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _updateStatus(
        table: 'product_orders',
        id: id,
        status: status,
      );
    }
  }


  Future<void> _requestPostponement(Map<String, dynamic> row) async {
    final language = Localizations.localeOf(context).languageCode;
    final hold = DateTime.tryParse(row['hold_expires_at']?.toString() ?? '');
    if (hold == null) return;
    final hours = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(language == 'ar' ? 'طلب تأجيل' : language == 'fr' ? 'Demander un délai' : 'Request more time'),
        content: Text(language == 'ar' ? 'اختر مدة التمديد المطلوبة بعد موعد الحجز الحالي.' : language == 'fr' ? 'Choisissez la durée supplémentaire.' : 'Choose the additional time after the current reservation deadline.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, null), child: Text(AppStrings.of(context)!.backLabel)),
          for (final h in [24, 48, 72])
            TextButton(onPressed: () => Navigator.pop(dialogContext, h), child: Text('$h')),
        ],
      ),
    );
    if (hours == null) return;
    try {
      await MarketplaceTransactionService().requestOrderPostponement(orderId: row['id'] as String, requestedUntil: hold.add(Duration(hours: hours)));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(language == 'ar' ? 'تم إرسال طلب التأجيل للبائع' : language == 'fr' ? 'Demande envoyée au vendeur' : 'Postponement request sent to seller')));
      await _refresh();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context)!.statusUpdateFailed)));
    }
  }

  Future<void> _respondPostponement(String orderId, bool approve) async {
    try {
      await MarketplaceTransactionService().respondOrderPostponement(orderId: orderId, approve: approve);
      if (!mounted) return;
      final language = Localizations.localeOf(context).languageCode;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(approve
        ? (language == 'ar' ? 'وافقت على التأجيل' : language == 'fr' ? 'Prolongation acceptée' : 'Postponement approved')
        : (language == 'ar' ? 'رفضت التأجيل' : language == 'fr' ? 'Prolongation refusée' : 'Postponement declined'))));
      await _refresh();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context)!.statusUpdateFailed)));
    }
  }

  Future<void> _cancelAccepted(Map<String, dynamic> row, {required bool sellerSide}) async {
    final language = Localizations.localeOf(context).languageCode;
    final strings = AppStrings.of(context)!;
    String reason = 'buyer_request';
    String? note;
    if (sellerSide) {
      final selected = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(language == 'ar' ? 'سبب إلغاء الطلب' : language == 'fr' ? 'Motif d’annulation' : 'Cancellation reason'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(title: Text(language == 'ar' ? 'المنتج تالف' : language == 'fr' ? 'Article endommagé' : 'Item damaged'), onTap: () => Navigator.pop(dialogContext, 'item_damaged')),
            ListTile(title: Text(language == 'ar' ? 'المنتج غير موجود' : language == 'fr' ? 'Article introuvable' : 'Item missing'), onTap: () => Navigator.pop(dialogContext, 'item_missing')),
            ListTile(title: Text(language == 'ar' ? 'خطأ في المخزون' : language == 'fr' ? 'Erreur de stock' : 'Stock error'), onTap: () => Navigator.pop(dialogContext, 'stock_error')),
          ]),
        ),
      );
      if (selected == null) return;
      reason = selected;
      final controller = TextEditingController();
      note = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(language == 'ar' ? 'وضح السبب' : language == 'fr' ? 'Précisez le motif' : 'Explain the reason'),
          content: TextField(controller: controller, minLines: 2, maxLines: 4),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(strings.backLabel)),
            TextButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: Text(strings.confirmAction)),
          ],
        ),
      );
      controller.dispose();
      if (note == null || note.trim().length < 8) return;
    } else {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(language == 'ar' ? 'إلغاء الطلب المقبول؟' : language == 'fr' ? 'Annuler la commande acceptée ?' : 'Cancel accepted order?'),
          content: Text(language == 'ar' ? 'سيتم إلغاء الحجز وإعادة إتاحة المنتج.' : language == 'fr' ? 'La réservation sera annulée et l’article remis en disponibilité.' : 'The reservation will be cancelled and the item made available again.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(strings.backLabel)),
            TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(strings.confirmAction)),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    try {
      await MarketplaceTransactionService().cancelAcceptedOrder(orderId: row['id'] as String, reason: reason, note: note);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(language == 'ar' ? 'تم إلغاء الطلب وإعادة المخزون' : language == 'fr' ? 'Commande annulée et stock restauré' : 'Order cancelled and stock restored')));
      await _refresh();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.statusUpdateFailed)));
    }
  }

  Future<void> _contactSellerForAcceptedOrder(Map<String, dynamic> row) async {
    try {
      final service = MarketplaceTransactionService();
      final conversationId = await service.getOrCreateConversation(
        productId: row['product_id'] as String,
        sellerId: row['seller_id'] as String,
      );
      final title = _productTitle(row);
      final price = row['agreed_price'];
      final priceText = price is num ? formatPrice(price.toDouble()) : '$price';
      final language = Localizations.localeOf(context).languageCode;
      final message = switch (language) {
        'fr' => 'Bonjour, je souhaite finaliser l’achat de « $title » au prix de $priceText.',
        'en' => 'Hello, I would like to complete the purchase of "$title" at $priceText.',
        _ => 'مرحبًا، أرغب في استكمال طلب شراء "$title" بسعر $priceText.',
      };

      final existingMessages = await service.getMessages(conversationId);
      final alreadySent = existingMessages.any((item) => item['body'] == message);
      if (!alreadySent) {
        await service.sendMessage(conversationId, message);
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ConversationScreen(conversationId: conversationId),
        ),
      );
      if (mounted) await _refresh();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.conversationOpenFailed)),
      );
    }
  }

  Widget _empty(String message) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 110),
          Icon(Icons.inbox_outlined, size: 48, color: Theme.of(context).hintColor),
          const SizedBox(height: 12),
          Center(child: Text(message)),
        ],
      );

  Widget _loadList(
    Future<List<Map<String, dynamic>>> future,
    Widget Function(List<Map<String, dynamic>>) content,
  ) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const SizedBox(height: 80),
              Center(child: Text(AppStrings.of(context)!.inboxLoadError)),
              Center(child: TextButton(onPressed: _refresh, child: Text(AppStrings.of(context)!.retryAction))),
            ],
          );
        }
        return content(snapshot.data ?? []);
      },
    );
  }

  Widget _tab(Future<List<Map<String, dynamic>>> future, Widget Function(List<Map<String, dynamic>>) content) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: _loadList(future, content),
    );
  }

  /// Product thumbnail (first image, signed URL) or the generic icon when the
  /// product has no image or the URL failed to resolve.
  Widget _thumbnail(Map<String, dynamic> row, bool isOffer) {
    final fallback = CircleAvatar(
      child: isOffer
          ? KenzaAssetIcon('assets/icons/1795220047615-removebg-preview.png', size: 24, scale: 1.3)
          : KenzaAssetIcon('assets/orders.png', size: 24, scale: 1.3),
    );
    final url = row['_thumbnail_url'] as String?;
    if (url == null || url.isEmpty) return fallback;
    return SizedBox(
      width: 56,
      height: 56,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          url,
          width: 56,
          height: 56,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => fallback,
        ),
      ),
    );
  }

  Widget _transactionList(
    List<Map<String, dynamic>> rows, {
    required bool incoming,
  }) {
    final visibleRows = rows
        .where((row) => (row['seller_id'] == _userId) == incoming)
        .toList();
    if (visibleRows.isEmpty) {
      return _empty(AppStrings.of(context)!.noOrdersOrOffers);
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: visibleRows.length,
      itemBuilder: (context, index) {
        final row = visibleRows[index];
        // Each row carries its own kind, so prices, labels and actions
        // resolve per row rather than per tab.
        final isBundle = row['_kind'] == 'bundle';
        final isOffer = row['_kind'] == 'offer';
        final table = isOffer ? 'product_offers' : 'product_orders';
        final isSeller = row['seller_id'] == _userId;
        final pending = row['status'] == 'pending';
        final price = row[isBundle ? 'total_price' : isOffer ? 'offered_price' : 'agreed_price'];
        final priceText = price is num ? formatPrice(price.toDouble()) : '$price';
        final counterPrice = row['counter_price'];
        final counterPriceText =
            counterPrice is num ? formatPrice(counterPrice.toDouble()) : '$counterPrice';
        final variantColor = row['variant_color'] as String?;
        final variantSize = row['variant_size'] as String?;
        final quantity = (row['quantity'] as num?)?.toInt() ?? 1;
        final language = Localizations.localeOf(context).languageCode;
        final displayColor = ProductVariant(color: variantColor, size: variantSize, quantity: quantity).colorLabel(language);
        final variantSummary = variantColor == null && variantSize == null ? '' :
          '\n$displayColor${variantColor != null && variantSize != null ? ' / ' : ''}${variantSize ?? ''} • ${language == 'ar' ? 'العدد' : language == 'fr' ? 'Quantité' : 'Qty'}: $quantity';
        final paymentDeadline = row['payment_due_at'];
        final holdDeadline = paymentDeadline ?? row['hold_expires_at'];
        final holdSummary = !isOffer && row['status'] == 'accepted' && holdDeadline is String
            ? '\n${paymentDeadline is String
                ? (language == 'ar' ? 'مهلة الدفع' : language == 'fr' ? 'Délai de paiement' : 'Payment deadline')
                : (language == 'ar' ? 'الحجز حتى' : language == 'fr' ? 'Réservé jusqu’au' : 'Reserved until')}: ${paymentDeadline is String ? _remainingTime(paymentDeadline) : _dateTime(holdDeadline)}'
            : '';
        final pickupSnapshot = row['pickup_address_snapshot'];
        final pickupSummary = !isOffer && row['fulfillment_method'] == 'personal_pickup' && pickupSnapshot is Map
            ? '\n${language == 'ar' ? 'عنوان الاستلام' : 'Pickup'}: ${pickupSnapshot['address'] ?? ''}'
            : '';
        final postponementSummary = !isOffer && row['postponement_requested_until'] is String
            ? '\n${language == 'ar' ? 'طلب التأجيل حتى' : language == 'fr' ? 'Demande jusqu’au' : 'Requested until'}: ${_dateTime(row['postponement_requested_until'])}'
            : '';
        Widget? trailing;
        if (isBundle) {
          trailing = null;
        } else if (isSeller && pending) {
          trailing = PopupMenuButton<String>(
            tooltip: AppStrings.of(context)!.actionTooltipLabel,
            onSelected: (value) {
              if (value == 'counter') {
                _counterOffer(row);
              } else {
                _updateStatus(table: table, id: row['id'] as String, status: value, buyerProtectionSelected: row['buyer_protection_selected'] == true);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'accepted',
                child: Text(AppStrings.of(context)!.acceptLabel),
              ),
              PopupMenuItem(
                value: 'rejected',
                child: Text(AppStrings.of(context)!.rejectLabel),
              ),
              if (isOffer)
                PopupMenuItem(
                  value: 'counter',
                  child: Text(language == 'ar' ? 'عرض مضاد' : language == 'fr' ? 'Contre-offre' : 'Counteroffer'),
                ),
            ],
          );
        } else if (isOffer && !isSeller && pending && row['counter_price'] != null) {
          trailing = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => _updateStatus(
                  table: 'product_offers',
                  id: row['id'] as String,
                  status: 'accepted',
                ),
                child: Text(language == 'ar' ? 'قبول العرض المضاد' : language == 'fr' ? 'Accepter la contre-offre' : 'Accept counteroffer'),
              ),
              TextButton(
                onPressed: () => _updateStatus(
                  table: 'product_offers',
                  id: row['id'] as String,
                  status: 'withdrawn',
                ),
                child: Text(language == 'ar' ? 'رفض العرض المضاد' : language == 'fr' ? 'Refuser la contre-offre' : 'Decline counteroffer'),
              ),
            ],
          );
        } else if (!isOffer && isSeller && row['status'] == 'accepted') {
          final hasPostponement = row['postponement_requested_at'] != null;
          trailing = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (hasPostponement) ...[
              TextButton(onPressed: () => _respondPostponement(row['id'] as String, true), child: Text(language == 'ar' ? 'موافقة على التأجيل' : language == 'fr' ? 'Accepter' : 'Approve delay')),
              TextButton(onPressed: () => _respondPostponement(row['id'] as String, false), child: Text(language == 'ar' ? 'رفض التأجيل' : language == 'fr' ? 'Refuser' : 'Decline delay')),
            ],
            final requiresOnlinePayment = row['fulfillment_method'] == 'kenza_shipping' &&
                ['card', 'wallet', 'instapay'].contains(row['checkout_payment_method']);
            if (!requiresOnlinePayment || row['payment_status'] == 'paid')
              TextButton(onPressed: () => _confirmOrderStatusChange(id: row['id'] as String, status: 'delivered'), child: Text(AppStrings.of(context)!.markDeliveredLabel))
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(language == 'ar' ? 'بانتظار تأكيد الدفع قبل التسليم' : language == 'fr' ? 'En attente du paiement avant expédition' : 'Waiting for payment confirmation before delivery'),
              ),
            TextButton(onPressed: () => _cancelAccepted(row, sellerSide: true), child: Text(language == 'ar' ? 'إلغاء لسبب حقيقي' : language == 'fr' ? 'Annuler (motif valable)' : 'Cancel for valid reason')),
          ]);
        } else if (!isOffer && !isSeller && pending) {
          trailing = TextButton(
            onPressed: () => _confirmOrderStatusChange(
              id: row['id'] as String,
              status: 'cancelled',
            ),
            child: Text(AppStrings.of(context)!.cancelOrderLabel),
          );
        } else if (!isOffer && !isSeller && row['status'] == 'accepted') {
          final hasPostponement = row['postponement_requested_at'] != null;
          final extended = ((row['postponement_extension_count'] as num?)?.toInt() ?? 0) >= 1;
          trailing = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (FeatureFlags.paymentsEnabled && row['payment_status'] == 'unpaid' &&
                row['checkout_payment_method'] != 'cash_on_delivery' &&
                row['checkout_payment_method'] != 'offline' &&
                _deadlineActive(row['payment_due_at']))
              TextButton(
                onPressed: () => _payOrder(row),
                child: Text(language == 'ar' ? 'ادفع الآن' : language == 'fr' ? 'Payer maintenant' : 'Pay now'),
              ),
            if (row['payment_status'] == 'unpaid' && row['payment_due_at'] is String &&
                !_deadlineActive(row['payment_due_at']))
              Text(language == 'ar' ? 'انتهت مهلة الدفع' : language == 'fr' ? 'Délai de paiement expiré' : 'Payment deadline expired'),
            if (row['payment_status'] == 'paid')
              Text(row['checkout_payment_method'] == 'cash_on_delivery'
                ? (language == 'ar' ? 'تم تحصيل المبلغ نقدًا' : language == 'fr' ? 'Espèces encaissées' : 'Cash collected')
                : (language == 'ar' ? 'تم حجز المبلغ' : language == 'fr' ? 'Montant réservé' : 'Payment held securely')),
            TextButton(onPressed: () => _contactSellerForAcceptedOrder(row), child: Text(AppStrings.of(context)!.contactSellerLabel)),
            if (!extended && !hasPostponement)
              TextButton(onPressed: () => _requestPostponement(row), child: Text(language == 'ar' ? 'طلب تأجيل' : language == 'fr' ? 'Demander un délai' : 'Request delay')),
            if (hasPostponement)
              Text(language == 'ar' ? 'طلب التأجيل قيد المراجعة' : language == 'fr' ? 'Demande en attente' : 'Delay request pending'),
            TextButton(onPressed: () => _cancelAccepted(row, sellerSide: false), child: Text(AppStrings.of(context)!.cancelOrderLabel)),
          ]);
        } else if (!isOffer && !isSeller && row['status'] == 'completed' &&
            row['buyer_protection_selected'] == true &&
            row['protection_status'] == 'active' &&
            DateTime.tryParse(row['protection_expires_at']?.toString() ?? '')?.isAfter(DateTime.now()) == true) {
          trailing = TextButton(
            onPressed: () => _openProtectionClaim(row),
            child: Text(language == 'ar' ? 'الإبلاغ عن مشكلة' : language == 'fr' ? 'Signaler un problème' : 'Report an issue'),
          );
        } else if (!isOffer && !isSeller && row['status'] == 'delivered') {
          final waitingForCodCollection = row['fulfillment_method'] == 'kenza_shipping' &&
              row['checkout_payment_method'] == 'cash_on_delivery' &&
              row['cash_collection_status'] != 'collected';
          trailing = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => _contactSellerForAcceptedOrder(row),
                child: Text(AppStrings.of(context)!.contactSellerLabel),
              ),
              if (waitingForCodCollection)
                Text(language == 'ar' ? 'بانتظار تأكيد تحصيل المبلغ من شركة الشحن' : language == 'fr' ? 'En attente de la confirmation de collecte' : 'Waiting for courier cash-collection confirmation')
              else
                TextButton(
                  onPressed: () => _confirmOrderStatusChange(
                    id: row['id'] as String,
                    status: 'completed',
                  ),
                  child: Text(AppStrings.of(context)!.completeOrderLabel),
                ),
            ],
          );
        }

        final status = row['status']?.toString() ?? '';
        final statusColor = switch (status) {
          'accepted' || 'completed' || 'delivered' => Colors.green,
          'rejected' || 'cancelled' || 'expired' => Theme.of(context).colorScheme.error,
          _ => Theme.of(context).colorScheme.primary,
        };

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              final route = isBundle
                  ? MaterialPageRoute<void>(
                      builder: (_) => BundleOrderDetailsScreen(
                        bundleOrderId: row['id'] as String,
                      ),
                    )
                  : MaterialPageRoute<void>(
                      builder: (_) => TransactionDetailsScreen(
                        transaction: row,
                        isOffer: isOffer,
                        currentUserId: _userId,
                      ),
                    );
              Navigator.of(context).push(route).then((_) => _refresh());
            },
            child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _thumbnail(row, isOffer),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _productTitle(row),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text('${isOffer ? AppStrings.of(context)!.offerPriceLabel : AppStrings.of(context)!.purchaseOrderLabel}: $priceText'),
                      if (isOffer && row['counter_price'] != null)
                        Text('${language == 'ar' ? 'عرض البائع المضاد' : language == 'fr' ? 'Contre-offre du vendeur' : 'Seller counteroffer'}: $counterPriceText'),
                      if (isOffer && row['counter_message'] is String && (row['counter_message'] as String).isNotEmpty)
                        Text(row['counter_message'] as String),
                      const SizedBox(height: 4),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(_status(status)),
                          side: BorderSide(color: statusColor.withValues(alpha: 0.35)),
                          backgroundColor: statusColor.withValues(alpha: 0.08),
                          labelStyle: TextStyle(color: statusColor, fontWeight: FontWeight.w600),
                          padding: EdgeInsets.zero,
                        ),
                      ),
                      Text('${_otherMemberName(row)} • ${_date(row['created_at'])}$variantSummary$holdSummary$postponementSummary$pickupSummary'),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  trailing,
                ],
              ],
            ),
          ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(AppStrings.of(context)!.ordersAndOffersTitle),
        bottom: TabBar(
          controller: _tabs,
          labelPadding: const EdgeInsets.symmetric(horizontal: 2),
          labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          unselectedLabelStyle: const TextStyle(fontSize: 12),
          tabs: [
            Tab(text: AppStrings.of(context)!.ordersIncomingTab),
            Tab(text: AppStrings.of(context)!.ordersOutgoingTab),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              AppStrings.of(context)!.ordersAndOffersSubtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                _tab(_transactions, (rows) => _transactionList(rows, incoming: true)),
                _tab(_transactions, (rows) => _transactionList(rows, incoming: false)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
