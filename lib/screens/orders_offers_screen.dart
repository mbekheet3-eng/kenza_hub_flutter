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
import '../services/buyer_state_service.dart';
import '../utils/price_format.dart';
import '../utils/product_condition.dart';
import '../config/app_colors.dart';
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
  // 0 needs my action (default), 1 ongoing, 2 finished, 3 all.
  int _filterIncoming = 0;
  int _filterOutgoing = 0;
  Timer? _clockTimer;
  Set<String> _hiddenFinished = {};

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
        .select('id,product_id,buyer_id,seller_id,offered_price,counter_price,counter_message,countered_at,currency,status,message,created_at,products(title,price,product_images(storage_path,sort_order))')
        .or('buyer_id.eq.$_userId,seller_id.eq.$_userId')
        .order('created_at', ascending: false);
    return _attachOtherMemberNames(rows);
  }

  Future<List<Map<String, dynamic>>> _loadOrders() async {
    final rows = await _client.from('product_orders')
        .select('id,product_id,buyer_id,seller_id,agreed_price,currency,status,payment_status,buyer_protection_selected,checkout_payment_method,fulfillment_method,pickup_address_snapshot,payment_due_at,protection_expires_at,protection_status,cash_collection_status,source_auction_id,created_at,expires_at,hold_expires_at,postponement_requested_at,postponement_requested_until,postponement_extension_count,quantity,variant_id,variant_color,variant_size,products(title,price,condition,defects,product_images(storage_path,sort_order))')
        .or('buyer_id.eq.$_userId,seller_id.eq.$_userId')
        .order('created_at', ascending: false);
    return _attachOtherMemberNames(rows);
  }

  Future<List<Map<String, dynamic>>> _loadBundles() async {
    final rows = await _client.from('bundle_orders')
        .select('id,buyer_id,seller_id,total_price,currency,status,created_at,expires_at,hold_expires_at,bundle_order_items(product_id,quantity,products(title,product_images(storage_path,sort_order)))')
        .or('buyer_id.eq.$_userId,seller_id.eq.$_userId')
        .order('created_at', ascending: false);
    return _attachOtherMemberNames(rows);
  }

  Future<List<Map<String, dynamic>>> _loadTransactions() async {
    _hiddenFinished = await BuyerStateService().loadHiddenFinished();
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
            'title': _bundleTitle(row),
            'product_images': _bundleImages(row),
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
      // 72px rows load the 540px thumbnail, falling back to the
      // original when no thumbnail exists (older/web uploads).
      final urls = await MarketplaceService().signedThumbnailUrls(paths);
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
    try {
      final response = await _client.functions.invoke(
        'payment-checkout',
        body: {'order_id': row['id']},
      );
      final data = response.data;
      if (response.status < 200 || response.status >= 300 ||
          data is! Map || data['success'] != true || data['checkout_url'] is! String) {
        final code = data is Map ? data['error_code']?.toString() : null;
        throw Exception(code ?? 'checkout_unavailable');
      }
      final uri = Uri.tryParse(data['checkout_url'] as String);
      if (uri == null || uri.scheme != 'https' || !const {'payments.kashier.io', 'accept.paymob.com'}.contains(uri.host)) {
        throw Exception('invalid_checkout_url');
      }
      final opened = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
      if (!opened) throw Exception('could_not_open_checkout');
    } catch (error) {
      if (!mounted) return;
      debugPrint('Payment checkout failed: $error');
      final message = AppStrings.of(context)!.paymentFailedFriendly;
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
              // The seller-declared condition is the claim reference:
              // show it (and any declared defects) before the buyer
              // describes how the received item differs from it.
              Builder(builder: (context) {
                final product = row['products'] is Map
                    ? Map<String, dynamic>.from(row['products'] as Map)
                    : const <String, dynamic>{};
                final conditionLabel = ProductCondition.label(
                    product['condition']?.toString(), language);
                final defects = product['defects']?.toString().trim();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    language == 'ar'
                        ? 'الحالة المعلنة من البائع: ${conditionLabel ?? 'غير محددة'}${defects != null && defects.isNotEmpty ? ' — العيوب المعلنة: $defects' : ''}. الحالة دي هي مرجع مراجعة المطالبة؛ اكتب أي اختلاف بينها وبين المنتج اللي استلمته.'
                        : 'Seller-declared condition: ${conditionLabel ?? 'not specified'}${defects != null && defects.isNotEmpty ? ' — declared defects: $defects' : ''}. This condition is the reference for reviewing your claim; describe any difference from the item you received.',
                  ),
                );
              }),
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
                if (description.length < 10) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text(AppStrings.of(dialogContext)!.validationClaimDescription)),
                  );
                  return;
                }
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
        SnackBar(content: Text(AppStrings.of(context)!.claimFailedFriendly)),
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
      return AppStrings.of(context)!.deadlineExpiredLabel;
    }
    final days = remaining.inDays;
    final hours = remaining.inHours % 24;
    final minutes = remaining.inMinutes % 60;
    if (language == 'ar') {
      String unit(int n, String one, String two, String few, String many) =>
          n == 1 ? one : n == 2 ? two : n <= 10 ? '$n $few' : '$n $many';
      final parts = <String>[
        if (days > 0) unit(days, 'يوم', 'يومان', 'أيام', 'يومًا'),
        if (hours > 0) unit(hours, 'ساعة', 'ساعتان', 'ساعات', 'ساعة'),
        if (days == 0 && minutes > 0)
          unit(minutes, 'دقيقة', 'دقيقتان', 'دقائق', 'دقيقة'),
      ];
      if (parts.isEmpty) return 'أقل من دقيقة';
      return 'متبقي ${parts.join(' و')}';
    }
    if (language == 'fr') {
      final parts = <String>[
        if (days > 0) '$days j',
        if (hours > 0) '$hours h',
        if (days == 0 && minutes > 0) '$minutes min',
      ];
      return parts.isEmpty ? 'Moins d’une minute' : 'Temps restant : ${parts.join(' ')}';
    }
    final parts = <String>[
      if (days > 0) '$days d',
      if (hours > 0) '$hours h',
      if (days == 0 && minutes > 0) '$minutes min',
    ];
    return parts.isEmpty ? 'Less than a minute' : 'Time left: ${parts.join(' ')}';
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
      case 'withdrawn': return AppStrings.of(context)!.statusWithdrawn;
      default: return AppStrings.of(context)!.statusUnknown;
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
    } catch (error, stackTrace) {
      debugPrint(
          'Order/offer status update failed (table=$table status=$status): $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      final language = Localizations.localeOf(context).languageCode;
      final errorText = error.toString().replaceFirst('Exception: ', '');
      final message = (errorText.contains('عنوان توصيل') ||
              errorText.contains('نطاق التوصيل') ||
              errorText.contains('delivery address') ||
              errorText.contains('delivery coverage'))
          ? errorText
          : error.toString().contains('online_payment_required_before_delivery')
          ? (language == 'ar' ? 'المشتري لسه ما دفعش. تأكيد التسليم متاح بعد إتمام الدفع الإلكتروني.' : language == 'fr' ? "L'acheteur n'a pas encore payé. La livraison pourra être confirmée après le paiement en ligne." : 'The buyer has not paid yet. Delivery can be confirmed after online payment.')
          : error.toString().contains('cash_collection_required_before_completion')
          ? (language == 'ar' ? 'لسه ما تمش تأكيد تحصيل المبلغ من شركة الشحن. إتمام الطلب متاح بعد تأكيد التحصيل.' : language == 'fr' ? "L'encaissement par le transporteur n'est pas encore confirmé. La commande pourra être terminée après confirmation." : 'Cash collection by the courier is not confirmed yet. The order can be completed after collection is confirmed.')
          : error.toString().contains('paid_order_cannot_be_cancelled')
          ? (language == 'ar' ? 'الطلب ده مدفوع، فمش ممكن إلغاؤه من هنا. الاسترداد بيتم بإجراء منفصل.' : language == 'fr' ? 'Cette commande est payée et ne peut pas être annulée ici. Le remboursement suit une procédure séparée.' : 'This order is paid and cannot be cancelled here. Refunds follow a separate process.')
          : error.toString().contains('out_of_stock')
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
              if (price == null || price <= 0) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  SnackBar(content: Text(AppStrings.of(dialogContext)!.validationCounterPrice)),
                );
                return;
              }
              if (price > 0) {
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
    } catch (error, stackTrace) {
      debugPrint('Counteroffer failed: $error');
      debugPrintStack(stackTrace: stackTrace);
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
    } catch (error, stackTrace) {
      debugPrint('Order postponement request failed: $error');
      debugPrintStack(stackTrace: stackTrace);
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
    } catch (error, stackTrace) {
      debugPrint('Order postponement response failed: $error');
      debugPrintStack(stackTrace: stackTrace);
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
      if (note == null) return;
      if (note.trim().length < 8) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppStrings.of(context)!.validationCancelReason)),
          );
        }
        return;
      }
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
    } catch (error, stackTrace) {
      debugPrint('Cancel accepted order failed: $error');
      debugPrintStack(stackTrace: stackTrace);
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
    } catch (error, stackTrace) {
      debugPrint('Contact seller for accepted order failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.conversationOpenFailed)),
      );
    }
  }

  Widget _empty(String message) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 72, 24, 24),
        children: [
          Container(
            width: 76,
            height: 76,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.surfaceVariant,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.receipt_long_outlined,
              size: 36,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
          ),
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
      width: 72,
      height: 72,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.network(
          url,
          width: 72,
          height: 72,
          fit: BoxFit.cover,
          cacheWidth: 216,
          errorBuilder: (context, error, stackTrace) => fallback,
        ),
      ),
    );
  }

  String _bundleTitle(Map<String, dynamic> row) {
    final items = (row['bundle_order_items'] as List?) ?? const [];
    final names = <String>[];
    for (final item in items) {
      if (item is Map && item['products'] is Map) {
        final title = (item['products'] as Map)['title'];
        if (title is String && title.isNotEmpty) names.add(title);
      }
    }
    if (names.isEmpty) return AppStrings.of(context)!.bundleOrderLabel;
    final shown = names.take(2).join('، ');
    return names.length > 2 ? '$shown +${names.length - 2}' : shown;
  }

  List<dynamic> _bundleImages(Map<String, dynamic> row) {
    final items = (row['bundle_order_items'] as List?) ?? const [];
    for (final item in items) {
      if (item is Map && item['products'] is Map) {
        final images = (item['products'] as Map)['product_images'];
        if (images is List && images.isNotEmpty) return images;
      }
    }
    return const [];
  }

  // Server gate: online methods and auction orders must be paid
  // before delivery, whatever the fulfilment method.
  bool _requiresOnlinePayment(Map<String, dynamic> row) =>
      ['card', 'wallet', 'instapay']
          .contains(row['checkout_payment_method']) ||
      row['source_auction_id'] != null;

  bool _canPay(Map<String, dynamic> row) =>
      FeatureFlags.paymentsEnabled &&
      row['payment_status'] == 'unpaid' &&
      row['checkout_payment_method'] != 'cash_on_delivery' &&
      row['checkout_payment_method'] != 'offline' &&
      _deadlineActive(row['payment_due_at']);

  bool _protectionClaimable(Map<String, dynamic> row) =>
      row['_kind'] == 'order' &&
      row['buyer_id'] == _userId &&
      row['status'] == 'completed' &&
      row['buyer_protection_selected'] == true &&
      row['protection_status'] == 'active' &&
      DateTime.tryParse(row['protection_expires_at']?.toString() ?? '')
              ?.isAfter(_clock) ==
          true;

  /// True when the next step is mine (drives counters, filter and sorting).
  bool _needsMyAction(Map<String, dynamic> row) {
    final isSeller = row['seller_id'] == _userId;
    final status = row['status'];
    if (_protectionClaimable(row)) return true;
    if (row['_kind'] == 'offer' && status == 'accepted') return false;
    if (isSeller) {
      if (status == 'pending') return true;
      if (status == 'accepted') {
        if (row['postponement_requested_at'] != null) return true;
        return !_requiresOnlinePayment(row) ||
            row['payment_status'] == 'paid';
      }
      return false;
    }
    if (row['_kind'] == 'offer') {
      return status == 'pending' && row['counter_price'] != null;
    }
    if (status == 'accepted') return _canPay(row);
    if (status == 'delivered') {
      final waitingCod = row['fulfillment_method'] == 'kenza_shipping' &&
          row['checkout_payment_method'] == 'cash_on_delivery' &&
          row['cash_collection_status'] != 'collected';
      return !waitingCod;
    }
    return false;
  }

  bool _isFinished(Map<String, dynamic> row) =>
      ['rejected', 'cancelled', 'expired', 'withdrawn'].contains(row['status']) ||
      (row['status'] == 'completed' && !_protectionClaimable(row));

  DateTime? _deadlineOf(Map<String, dynamic> row) {
    for (final key in ['payment_due_at', 'expires_at', 'hold_expires_at', 'protection_expires_at']) {
      final value = row[key];
      if (value is String) {
        final parsed = DateTime.tryParse(value)?.toLocal();
        if (parsed != null && parsed.isAfter(_clock)) return parsed;
      }
    }
    return null;
  }

  int _compareRows(Map<String, dynamic> a, Map<String, dynamic> b) {
    int rank(Map<String, dynamic> r) =>
        _needsMyAction(r) ? 0 : _isFinished(r) ? 2 : 1;
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    final da = _deadlineOf(a);
    final db = _deadlineOf(b);
    if (da != null && db != null) return da.compareTo(db);
    if (da != null) return -1;
    if (db != null) return 1;
    return (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString());
  }

  /// "Whose turn is it" line shown at the top of each card.
  (String, bool)? _nextAction(Map<String, dynamic> row) {
    final strings = AppStrings.of(context)!;
    final isSeller = row['seller_id'] == _userId;
    final status = row['status'];
    final remaining = _remainingTime(
      row['payment_due_at'] is String ? row['payment_due_at'] : row['expires_at'],
    );
    if (_protectionClaimable(row)) {
      return ('${strings.nextProtectionActive} • ${_remainingTime(row['protection_expires_at'])}', true);
    }
    if (isSeller) {
      if (status == 'pending') {
        return (remaining.isEmpty
            ? strings.nextAwaitingYourAccept
            : '${strings.nextAwaitingYourAccept} — ${strings.expiresInLabel} ${remaining.replaceFirst('متبقي ', '')}', true);
      }
      if (status == 'accepted' && row['postponement_requested_at'] != null) {
        return (strings.nextPostponementReview, true);
      }
      if (status == 'accepted') {
        if (_requiresOnlinePayment(row) && row['payment_status'] != 'paid') {
          return (strings.nextAwaitingBuyerPayment, false);
        }
        return (strings.nextDeliverOrder, true);
      }
      return null;
    }
    if (row['_kind'] == 'offer' && status == 'pending') {
      return row['counter_price'] != null
          ? (strings.nextCounterOffer, true)
          : (strings.nextAwaitingSeller, false);
    }
    if (status == 'pending') return (strings.nextAwaitingSeller, false);
    if (status == 'accepted') {
      if (_canPay(row)) {
        return ('${strings.nextPayWithin} ${remaining.replaceFirst('متبقي ', '')} ${strings.nextPayConsequence}', true);
      }
      if (row['payment_status'] == 'paid') {
        return (strings.amountHeldLabel, false);
      }
      return (strings.nextAwaitingDelivery, false);
    }
    if (status == 'delivered') return (strings.nextConfirmReceipt, true);
    return null;
  }


  String _t(String ar, String en, String fr) {
    final l = Localizations.localeOf(context).languageCode;
    return l == 'ar' ? ar : l == 'fr' ? fr : en;
  }

  /// Explicit "what you must do" sentence for needs-action cards.
  String? _requiredAction(Map<String, dynamic> row) {
    if (!_needsMyAction(row)) return null;
    final isSeller = row['seller_id'] == _userId;
    final status = row['status'];
    final isOffer = row['_kind'] == 'offer';
    String sentence;
    if (_protectionClaimable(row)) {
      sentence = _t('الإبلاغ عن أي مشكلة في المنتج قبل انتهاء مدة الحماية',
          'Report any problem with the item before protection ends',
          'Signalez tout problème avant la fin de la protection');
    } else if (isSeller && status == 'pending') {
      sentence = isOffer
          ? _t('قبول أو رفض عرض السعر، أو إرسال عرض مضاد',
              'Accept or reject the price offer, or send a counteroffer',
              "Accepter ou refuser l'offre, ou faire une contre-offre")
          : _t('قبول أو رفض الطلب', 'Accept or reject the order',
              'Accepter ou refuser la commande');
    } else if (isSeller && status == 'accepted' &&
        row['postponement_requested_at'] != null) {
      sentence = _t('الرد على طلب التأجيل بالموافقة أو الرفض',
          'Approve or decline the postponement request',
          'Approuver ou refuser la demande de délai');
    } else if (isSeller && status == 'accepted') {
      sentence = _t('تسليم الطلب للمشتري، ثم الضغط على «تأكيد التسليم»',
          'Deliver the order to the buyer, then tap "Mark as delivered"',
          'Livrez la commande, puis touchez « Marquer comme livré »');
    } else if (isOffer && status == 'pending' && row['counter_price'] != null) {
      sentence = _t('قبول أو رفض العرض المضاد من البائع',
          "Accept or decline the seller's counteroffer",
          'Accepter ou refuser la contre-offre du vendeur');
    } else if (!isSeller && status == 'accepted') {
      sentence = _t('دفع قيمة الطلب حتى لا يُلغى ويُفك الحجز',
          'Pay for the order so it is not cancelled',
          'Payer la commande pour éviter son annulation');
    } else if (!isSeller && status == 'delivered') {
      sentence = _t('تأكيد استلام المنتج بعد معاينته',
          'Confirm receipt after checking the item',
          "Confirmer la réception après vérification de l'article");
    } else {
      return null;
    }
    return '${_t('المطلوب منك', 'Action needed from you', 'Action requise de votre part')}: $sentence';
  }

  String? _paymentFulfillmentLabel(Map<String, dynamic> row) {
    if (row['_kind'] != 'order') return null;
    final strings = AppStrings.of(context)!;
    final payment = switch (row['checkout_payment_method']) {
      'card' => strings.payCardLabel,
      'wallet' => strings.payWalletLabel,
      'instapay' => strings.payInstapayLabel,
      'cash_on_delivery' => strings.payCodLabel,
      'offline' => strings.payOfflineLabel,
      _ => null,
    };
    final fulfillment = switch (row['fulfillment_method']) {
      'kenza_shipping' => strings.fulfillKenzaShippingLabel,
      'direct_shipping' => strings.fulfillDirectLabel,
      'personal_pickup' => strings.fulfillPickupLabel,
      _ => null,
    };
    final parts = [if (payment != null) payment, if (fulfillment != null) fulfillment];
    return parts.isEmpty ? null : parts.join(' • ');
  }

  Widget _actionButtons(Map<String, dynamic> row) {
    final strings = AppStrings.of(context)!;
    final isBundle = row['_kind'] == 'bundle';
    final isOffer = row['_kind'] == 'offer';
    final table = isBundle
        ? 'bundle_orders'
        : isOffer
            ? 'product_offers'
            : 'product_orders';
    final isSeller = row['seller_id'] == _userId;
    final status = row['status'];
    final id = row['id'] as String;
    final primary = <Widget>[];
    final secondary = <Widget>[];
    final menu = <PopupMenuEntry<String>>[];

    void accept() => _updateStatus(
          table: table,
          id: id,
          status: 'accepted',
          buyerProtectionSelected: row['buyer_protection_selected'] == true,
        );

    if (isSeller && status == 'pending') {
      primary.add(FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))), onPressed: accept, child: Text(strings.acceptLabel)));
      secondary.add(OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        onPressed: () => _updateStatus(table: table, id: id, status: 'rejected'),
        child: Text(strings.rejectLabel),
      ));
      if (isOffer) {
        secondary.add(OutlinedButton(
          onPressed: () => _counterOffer(row),
          child: Text(strings.counterOfferLabel),
        ));
      }
    } else if (isOffer && !isSeller && status == 'pending' && row['counter_price'] != null) {
      primary.add(FilledButton(
        onPressed: () => _updateStatus(table: table, id: id, status: 'accepted'),
        child: Text(strings.acceptCounterLabel),
      ));
      secondary.add(OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        onPressed: () => _updateStatus(table: table, id: id, status: 'withdrawn'),
        child: Text(strings.declineCounterLabel),
      ));
    } else if (isBundle && !isSeller && status == 'pending') {
      secondary.add(OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        onPressed: () => _updateStatus(table: table, id: id, status: 'cancelled'),
        child: Text(strings.cancelOrderLabel),
      ));
    } else if (isBundle && isSeller && status == 'accepted') {
      if (!_requiresOnlinePayment(row) || row['payment_status'] == 'paid') {
        primary.add(FilledButton(
          onPressed: () => _updateStatus(table: table, id: id, status: 'delivered'),
          child: Text(strings.markDeliveredLabel),
        ));
      }
    } else if (isBundle && !isSeller && status == 'delivered') {
      primary.add(FilledButton(
        onPressed: () => _updateStatus(table: table, id: id, status: 'completed'),
        child: Text(strings.completeOrderLabel),
      ));
    } else if (!isOffer && !isBundle && isSeller && status == 'accepted') {
      if (row['postponement_requested_at'] != null) {
        primary.add(FilledButton(
          onPressed: () => _respondPostponement(id, true),
          child: Text(strings.approveDelayLabel),
        ));
        secondary.add(OutlinedButton(
          onPressed: () => _respondPostponement(id, false),
          child: Text(strings.declineDelayLabel),
        ));
      }
      if (!_requiresOnlinePayment(row) || row['payment_status'] == 'paid') {
        primary.add(FilledButton(
          onPressed: () => _confirmOrderStatusChange(id: id, status: 'delivered'),
          child: Text(strings.markDeliveredLabel),
        ));
      }
      menu.add(PopupMenuItem(value: 'cancel_valid', child: Text(strings.cancelValidReasonLabel)));
    } else if (!isOffer && !isBundle && !isSeller && status == 'pending') {
      menu.add(PopupMenuItem(value: 'cancel_pending', child: Text(strings.cancelOrderLabel)));
    } else if (!isOffer && !isBundle && !isSeller && status == 'accepted') {
      if (_canPay(row)) {
        primary.add(FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))), onPressed: () => _payOrder(row), child: Text(strings.payNowLabel)));
      }
      secondary.add(OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        onPressed: () => _contactSellerForAcceptedOrder(row),
        child: Text(strings.contactSellerLabel),
      ));
      final extended = ((row['postponement_extension_count'] as num?)?.toInt() ?? 0) >= 1;
      if (!extended && row['postponement_requested_at'] == null) {
        menu.add(PopupMenuItem(value: 'postpone', child: Text(strings.requestDelayLabel)));
      }
      menu.add(PopupMenuItem(value: 'cancel_accepted', child: Text(strings.cancelOrderLabel)));
    } else if (_protectionClaimable(row)) {
      primary.add(FilledButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        onPressed: () => _openProtectionClaim(row),
        child: Text(strings.reportIssueLabel),
      ));
    } else if (!isOffer && !isBundle && !isSeller && status == 'delivered') {
      final waitingCod = row['fulfillment_method'] == 'kenza_shipping' &&
          row['checkout_payment_method'] == 'cash_on_delivery' &&
          row['cash_collection_status'] != 'collected';
      if (!waitingCod) {
        primary.add(FilledButton(
          onPressed: () => _confirmOrderStatusChange(id: id, status: 'completed'),
          child: Text(strings.completeOrderLabel),
        ));
      }
      secondary.add(OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        onPressed: () => _contactSellerForAcceptedOrder(row),
        child: Text(strings.contactSellerLabel),
      ));
    }

    if (primary.isEmpty && secondary.isEmpty && menu.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: Wrap(spacing: 8, runSpacing: 8, children: [...primary, ...secondary]),
          ),
          if (menu.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: strings.actionTooltipLabel,
              onSelected: (value) {
                switch (value) {
                  case 'cancel_valid':
                    _cancelAccepted(row, sellerSide: true);
                  case 'cancel_accepted':
                    _cancelAccepted(row, sellerSide: false);
                  case 'cancel_pending':
                    _confirmOrderStatusChange(id: id, status: 'cancelled');
                  case 'postpone':
                    _requestPostponement(row);
                }
              },
              itemBuilder: (_) => menu,
            ),
        ],
      ),
    );
  }


  Future<void> _hideFinished(Map<String, dynamic> row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('إخفاء من قائمتك؟', 'Hide from your list?',
            'Masquer de votre liste ?')),
        content: Text(_t(
            'هيختفي الطلب/العرض المنتهي من قائمتك بس، ومش هيتمسح أي سجل مالي أو تاريخ للطلب.',
            'This finished order/offer will only be hidden from your list. No financial record or order history will be deleted.',
            "Cette commande/offre terminée sera seulement masquée de votre liste. Aucun enregistrement financier ne sera supprimé.")),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(_t('رجوع', 'Back', 'Retour'))),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(_t('إخفاء', 'Hide', 'Masquer'))),
        ],
      ),
    );
    if (confirmed != true) return;
    final key = '${row['_kind']}:${row['id']}';
    _hiddenFinished = await BuyerStateService().hideFinished(key);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_t('تم إخفاؤه من قائمتك', 'Hidden from your list',
            'Masqué de votre liste'))));
  }

  Widget _card(Map<String, dynamic> row) {
    final strings = AppStrings.of(context)!;
    final isBundle = row['_kind'] == 'bundle';
    final isOffer = row['_kind'] == 'offer';
    final price = row[isBundle ? 'total_price' : isOffer ? 'offered_price' : 'agreed_price'];
    final priceText = price is num ? formatPrice(price.toDouble()) : '$price';
    final counterPrice = row['counter_price'];
    final product = row['products'];
    final originalPrice = product is Map ? product['price'] : null;
    final showOriginal = originalPrice is num &&
        price is num &&
        (originalPrice.toDouble() - price.toDouble()).abs() > 0.009;
    final variantColor = row['variant_color'] as String?;
    final variantSize = row['variant_size'] as String?;
    final quantity = (row['quantity'] as num?)?.toInt() ?? 1;
    final language = Localizations.localeOf(context).languageCode;
    final displayColor =
        ProductVariant(color: variantColor, size: variantSize, quantity: quantity)
            .colorLabel(language);
    final status = row['status']?.toString() ?? '';
    final statusColor = switch (status) {
      'accepted' || 'completed' || 'delivered' => Colors.green,
      'rejected' || 'cancelled' || 'expired' || 'withdrawn' =>
        Theme.of(context).colorScheme.error,
      _ => Theme.of(context).colorScheme.primary,
    };
    final next = _nextAction(row);
    // For pending transactions, the single status chip reflects whose action is due.
    // Keep action buttons separate, but avoid showing a second competing status line.
    final statusLabel = status == 'pending' && next != null ? next.$1 : _status(status);
    final payFulfill = _paymentFulfillmentLabel(row);
    final pickupSnapshot = row['pickup_address_snapshot'];
    final theme = Theme.of(context);

    Widget chip(String label, Color color) => Chip(
          visualDensity: VisualDensity.compact,
          label: Text(label),
          side: BorderSide(color: color.withValues(alpha: 0.35)),
          backgroundColor: color.withValues(alpha: 0.08),
          labelStyle: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12),
          padding: EdgeInsets.zero,
        );

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          final route = isBundle
              ? MaterialPageRoute<void>(
                  builder: (_) => BundleOrderDetailsScreen(bundleOrderId: row['id'] as String),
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
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (next != null && status != 'pending' && _requiredAction(row) == null) ...[
                Row(
                  children: [
                    Icon(
                      next.$2 ? Icons.bolt : Icons.schedule,
                      size: 16,
                      color: next.$2
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        next.$1,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: next.$2
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              Row(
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
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${isBundle ? strings.bundleOrderLabel : isOffer ? strings.offerPriceLabel : strings.purchaseOrderLabel}: $priceText',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.secondary),
                            ),
                            if (showOriginal)
                              Text(
                                '${strings.originalPriceLabel}: ${formatPrice(originalPrice.toDouble())}',
                                style: TextStyle(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                          ],
                        ),
                        if (isOffer && counterPrice != null)
                          Text('${strings.sellerCounterLabel}: ${counterPrice is num ? formatPrice(counterPrice.toDouble()) : counterPrice}'),
                        if (isOffer && row['counter_message'] is String && (row['counter_message'] as String).isNotEmpty)
                          Text(row['counter_message'] as String),
                        Text(
                          '${_otherMemberName(row)} • ${_date(row['created_at'])}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (variantColor != null || variantSize != null || quantity > 1)
                          Text(
                            [
                              if (variantColor != null) displayColor,
                              if (variantSize != null) variantSize,
                              '${strings.quantityLabel}: $quantity',
                            ].join(' • '),
                            style: theme.textTheme.bodySmall,
                          ),
                        if (payFulfill != null)
                          Text(payFulfill, style: theme.textTheme.bodySmall),
                        if (!isOffer && !isBundle && row['fulfillment_method'] == 'personal_pickup' && pickupSnapshot is Map)
                          Text(
                            '${strings.fulfillPickupLabel}: ${pickupSnapshot['address'] ?? ''}',
                            style: theme.textTheme.bodySmall,
                          ),
                        if (!isOffer && row['postponement_requested_until'] is String)
                          Text(
                            '${strings.delayPendingLabel}: ${_dateTime(row['postponement_requested_until'])}',
                            style: theme.textTheme.bodySmall,
                          ),
                        if (!isOffer && !isBundle && row['status'] == 'accepted' &&
                            row['payment_status'] == 'unpaid' &&
                            row['payment_due_at'] is String &&
                            !_deadlineActive(row['payment_due_at']))
                          Text(strings.paymentDeadlineExpiredLabel,
                              style: TextStyle(color: theme.colorScheme.error)),
                        if (!isOffer && !isBundle && row['payment_status'] == 'paid')
                          Text(
                            row['checkout_payment_method'] == 'cash_on_delivery'
                                ? strings.cashCollectedLabel
                                : strings.amountHeldLabel,
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  chip(statusLabel, statusColor),
                  if (row['buyer_protection_selected'] == true)
                    chip(strings.buyerProtectionBadge, theme.colorScheme.tertiary),
                ],
              ),
              if (_requiredAction(row) != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: theme.colorScheme.primary.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.bolt, size: 20, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _requiredAction(row)!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              _actionButtons(row),
              if (_isFinished(row))
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => _hideFinished(row),
                    icon: const Icon(Icons.visibility_off_outlined, size: 18),
                    label: Text(_t('إخفاء من قائمتي', 'Hide from my list',
                        'Masquer de ma liste')),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _transactionList(
    List<Map<String, dynamic>> rows, {
    required bool incoming,
  }) {
    final strings = AppStrings.of(context)!;
    final tabRows = rows
        .where((row) =>
            !_hiddenFinished.contains('${row['_kind']}:${row['id']}'))
        .where((row) => (row['seller_id'] == _userId) == incoming)
        .toList()
      ..sort(_compareRows);
    final filter = incoming ? _filterIncoming : _filterOutgoing;
    bool matches(Map<String, dynamic> row, int f) => switch (f) {
          0 => _needsMyAction(row),
          1 => !_needsMyAction(row) && !_isFinished(row),
          2 => _isFinished(row),
          _ => true,
        };
    final labels = [
      strings.filterNeedsAction,
      strings.filterOngoing,
      strings.filterFinished,
      strings.filterAll,
    ];
    final visible = tabRows.where((row) => matches(row, filter)).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.outline),
            ),
            child: Row(
              children: [
                for (var i = 0; i < labels.length; i++)
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() {
                        if (incoming) {
                          _filterIncoming = i;
                        } else {
                          _filterOutgoing = i;
                        }
                      }),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        constraints: const BoxConstraints(minHeight: 50),
                        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                        decoration: BoxDecoration(
                          color: filter == i
                              ? AppColors.primary.withValues(alpha: 0.10)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: filter == i
                                ? AppColors.primary.withValues(alpha: 0.45)
                                : Colors.transparent,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              labels[i],
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.15,
                                fontWeight: filter == i
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: filter == i
                                    ? AppColors.primary
                                    : AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${tabRows.where((r) => matches(r, i)).length}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: filter == i
                                    ? AppColors.primary
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? _empty(switch (filter) {
                  0 => strings.emptyNeedsAction,
                  1 => strings.emptyOngoing,
                  2 => strings.emptyFinished,
                  _ => strings.noOrdersOrOffers,
                })
              : ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                  itemCount: visible.length,
                  itemBuilder: (context, index) => _card(visible[index]),
                ),
        ),
      ],
    );
  }

  Widget _tabLabel(String label, int count) {
    if (count == 0) return Tab(text: label);
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          const SizedBox(width: 6),
          Badge(label: Text('$count')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _transactions,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <Map<String, dynamic>>[];
        int needsCount(bool incoming) => rows
            .where((row) =>
                (row['seller_id'] == _userId) == incoming && _needsMyAction(row))
            .length;
        return Scaffold(
          backgroundColor: AppColors.surface,
          appBar: AppBar(
            backgroundColor: Colors.white,
            foregroundColor: AppColors.textPrimary,
            elevation: 0,
            centerTitle: true,
            title: Text(
              strings.ordersAndOffersTitle,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            bottom: TabBar(
              controller: _tabs,
              indicatorSize: TabBarIndicatorSize.tab,
              indicator: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(999),
              ),
              indicatorPadding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              dividerColor: Colors.transparent,
              labelColor: Colors.white,
              unselectedLabelColor: AppColors.textSecondary,
              labelStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              unselectedLabelStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              tabs: [
                _tabLabel(strings.ordersIncomingTab, needsCount(true)),
                _tabLabel(strings.ordersOutgoingTab, needsCount(false)),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabs,
            children: [
              RefreshIndicator(
                onRefresh: _refresh,
                child: _loadList(_transactions, (r) => _transactionList(r, incoming: true)),
              ),
              RefreshIndicator(
                onRefresh: _refresh,
                child: _loadList(_transactions, (r) => _transactionList(r, incoming: false)),
              ),
            ],
          ),
        );
      },
    );
  }
}
