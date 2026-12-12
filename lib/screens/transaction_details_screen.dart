import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/feature_flags.dart';
import '../l10n/app_strings.dart';
import '../services/marketplace_transaction_service.dart';
import '../utils/price_format.dart';
import '../utils/product_condition.dart';

class TransactionDetailsScreen extends StatefulWidget {
  const TransactionDetailsScreen({
    super.key,
    required this.transaction,
    required this.isOffer,
    required this.currentUserId,
  });

  final Map<String, dynamic> transaction;
  final bool isOffer;
  final String currentUserId;

  @override
  State<TransactionDetailsScreen> createState() =>
      _TransactionDetailsScreenState();
}

class _TransactionDetailsScreenState extends State<TransactionDetailsScreen> {
  late Map<String, dynamic> transaction;
  bool _busy = false;

  bool get isOffer => widget.isOffer;
  String get currentUserId => widget.currentUserId;

  @override
  void initState() {
    super.initState();
    transaction = Map<String, dynamic>.of(widget.transaction);
  }

  String _t(String ar, String en, String fr) {
    final l = Localizations.localeOf(context).languageCode;
    return l == 'ar' ? ar : l == 'fr' ? fr : en;
  }

  bool get _isSeller => transaction['seller_id'] == currentUserId;
  String get _statusValue => transaction['status']?.toString() ?? '';

  /// Same gate as the orders screen, extended server-side to every
  /// online method and every auction order: no delivery/completion
  /// before payment. COD/offline keep their existing paths.
  bool get _requiresPaidBeforeDelivery =>
      !isOffer &&
      (const {'card', 'wallet', 'instapay'}
              .contains(transaction['checkout_payment_method']) ||
          transaction['source_auction_id'] != null);

  bool get _canMarkDelivered =>
      !_requiresPaidBeforeDelivery ||
      transaction['payment_status'] == 'paid';

  Future<void> _confirmStatusChange(String status) async {
    final delivering = status == 'delivered';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(delivering
            ? _t('تأكيد التسليم؟', 'Confirm delivery?', 'Confirmer la livraison ?')
            : _t('تأكيد الاستلام؟', 'Confirm receipt?', 'Confirmer la réception ?')),
        content: Text(delivering
            ? _t('أكد إنك سلّمت المنتج للمشتري فعلًا.',
                'Confirm you have actually handed the item to the buyer.',
                'Confirmez la remise de l’article à l’acheteur.')
            : _t('أكد إنك استلمت المنتج وعاينته.',
                'Confirm you received and checked the item.',
                'Confirmez la réception et la vérification de l’article.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('رجوع', 'Back', 'Retour')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_t('تأكيد', 'Confirm', 'Confirmer')),
          ),
        ],
      ),
    );
    if (confirmed == true) await _setStatus(status);
  }

  bool get _canPay =>
      !isOffer &&
      !_isSeller &&
      _statusValue == 'accepted' &&
      FeatureFlags.paymentsEnabled &&
      transaction['payment_status'] == 'unpaid' &&
      transaction['checkout_payment_method'] != 'cash_on_delivery' &&
      transaction['checkout_payment_method'] != 'offline';

  bool get _protectionClaimable =>
      !isOffer &&
      !_isSeller &&
      _statusValue == 'completed' &&
      transaction['buyer_protection_selected'] == true &&
      transaction['protection_status'] == 'active' &&
      DateTime.tryParse(transaction['protection_expires_at']?.toString() ?? '')
              ?.isAfter(DateTime.now()) ==
          true;

  String? get _requiredAction {
    String? sentence;
    if (_protectionClaimable) {
      sentence = _t('الإبلاغ عن أي مشكلة في المنتج قبل انتهاء مدة الحماية',
          'Report any problem before protection ends',
          'Signalez tout problème avant la fin de la protection');
    } else if (_isSeller && _statusValue == 'pending') {
      sentence = isOffer
          ? _t('قبول أو رفض عرض السعر', 'Accept or reject the price offer',
              "Accepter ou refuser l'offre de prix")
          : _t('قبول أو رفض الطلب', 'Accept or reject the order',
              'Accepter ou refuser la commande');
    } else if (_isSeller &&
        _statusValue == 'accepted' &&
        !isOffer &&
        transaction['postponement_requested_at'] != null) {
      sentence = _t('الرد على طلب التأجيل بالموافقة أو الرفض',
          'Approve or decline the postponement request',
          'Approuver ou refuser la demande de délai');
    } else if (_isSeller && _statusValue == 'accepted' && !isOffer) {
      sentence = _t('تسليم الطلب للمشتري، ثم الضغط على «تأكيد التسليم»',
          'Deliver the order, then tap "Mark as delivered"',
          'Livrez la commande, puis touchez « Marquer comme livré »');
    } else if (isOffer &&
        !_isSeller &&
        _statusValue == 'pending' &&
        transaction['counter_price'] != null) {
      sentence = _t('قبول أو رفض العرض المضاد من البائع',
          "Accept or decline the seller's counteroffer",
          'Accepter ou refuser la contre-offre du vendeur');
    } else if (_canPay) {
      sentence = _t('دفع قيمة الطلب حتى لا يُلغى ويُفك الحجز',
          'Pay for the order so it is not cancelled',
          'Payer la commande pour éviter son annulation');
    } else if (!_isSeller && !isOffer && _statusValue == 'delivered') {
      sentence = _t('تأكيد استلام المنتج بعد معاينته',
          'Confirm receipt after checking the item',
          "Confirmer la réception après vérification");
    }
    if (sentence == null) return null;
    return '${_t('المطلوب منك', 'Action needed from you', 'Action requise de votre part')}: $sentence';
  }

  Future<void> _run(Future<void> Function() action, {String? newStatus}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      if (newStatus != null) {
        setState(() => transaction = {...transaction, 'status': newStatus});
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_t('تم تنفيذ الإجراء بنجاح', 'Done successfully',
              'Action effectuée'))));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppStrings.of(context)!.statusUpdateFailed)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setStatus(String status) => _run(() async {
        if (isOffer && status == 'accepted') {
          await MarketplaceTransactionService()
              .acceptOffer(transaction['id'] as String);
          return;
        }
        final table = isOffer ? 'product_offers' : 'product_orders';
        final updated = await Supabase.instance.client
            .from(table)
            .update({'status': status})
            .eq('id', transaction['id'])
            .select('id')
            .maybeSingle();
        if (updated == null) throw StateError('not updated');
      }, newStatus: status);

  Future<void> _pay() => _run(() async {
        final response = await Supabase.instance.client.functions
            .invoke('payment-checkout', body: {'order_id': transaction['id']});
        final data = response.data;
        if (response.status < 200 ||
            response.status >= 300 ||
            data is! Map ||
            data['success'] != true ||
            data['checkout_url'] is! String) {
          throw StateError('checkout unavailable');
        }
        final uri = Uri.tryParse(data['checkout_url'] as String);
        if (uri == null ||
            uri.scheme != 'https' ||
            !const {'payments.kashier.io', 'accept.paymob.com'}
                .contains(uri.host)) {
          throw StateError('invalid checkout url');
        }
        if (!await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) {
          throw StateError('could not open checkout');
        }
      });

  Future<void> _respondPostponement(bool approve) => _run(() async {
        await MarketplaceTransactionService().respondOrderPostponement(
            orderId: transaction['id'] as String, approve: approve);
        transaction = {...transaction, 'postponement_requested_at': null};
      });

  Future<void> _reportIssue() async {
    final controller = TextEditingController();
    var reason = 'not_as_photographed';
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(_t('الإبلاغ عن مشكلة في المنتج', 'Report an item issue',
              'Signaler un problème')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            // The seller-declared condition is the claim reference.
            Builder(builder: (context) {
              final language = Localizations.localeOf(context).languageCode;
              final product = transaction['products'] is Map
                  ? Map<String, dynamic>.from(transaction['products'] as Map)
                  : const <String, dynamic>{};
              final conditionLabel = ProductCondition.label(
                  product['condition']?.toString(), language);
              final defects = product['defects']?.toString().trim();
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_t(
                  'الحالة المعلنة من البائع: ${conditionLabel ?? 'غير محددة'}${defects != null && defects.isNotEmpty ? ' — العيوب المعلنة: $defects' : ''}. الحالة دي هي مرجع مراجعة المطالبة؛ اكتب أي اختلاف بينها وبين المنتج اللي استلمته.',
                  'Seller-declared condition: ${conditionLabel ?? 'not specified'}${defects != null && defects.isNotEmpty ? ' — declared defects: $defects' : ''}. This condition is the reference for reviewing your claim; describe any difference from the item you received.',
                  'État déclaré par le vendeur : ${conditionLabel ?? 'non précisé'}${defects != null && defects.isNotEmpty ? ' — défauts déclarés : $defects' : ''}. Cet état est la référence pour examiner votre réclamation ; décrivez toute différence avec l’article reçu.',
                )),
              );
            }),
            DropdownButtonFormField<String>(
              value: reason,
              items: [
                DropdownMenuItem(value: 'not_as_photographed', child: Text(_t('مخالف للصور', 'Different from photos', 'Différent des photos'))),
                DropdownMenuItem(value: 'quality_mismatch', child: Text(_t('مشكلة في الجودة', 'Quality mismatch', 'Problème de qualité'))),
                DropdownMenuItem(value: 'agreement_mismatch', child: Text(_t('مخالف للاتفاق', 'Different from agreement', "Différent de l'accord"))),
                DropdownMenuItem(value: 'other', child: Text(_t('سبب آخر', 'Other', 'Autre'))),
              ],
              onChanged: (v) => setDialogState(() => reason = v ?? reason),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              minLines: 3,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: _t('اشرح المشكلة (10 أحرف على الأقل)',
                    'Describe the issue (at least 10 characters)',
                    'Décrivez le problème (10 caractères min.)'),
                border: const OutlineInputBorder(),
              ),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(_t('إلغاء', 'Cancel', 'Annuler'))),
            FilledButton(
              onPressed: () {
                final d = controller.text.trim();
                if (d.length < 10) return;
                Navigator.pop(dialogContext, {'reason': reason, 'description': d});
              },
              child: Text(_t('إرسال الاعتراض', 'Submit claim', 'Envoyer')),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (result == null) return;
    await _run(() async {
      await Supabase.instance.client.from('buyer_protection_claims').insert({
        'order_id': transaction['id'],
        'buyer_id': currentUserId,
        'seller_id': transaction['seller_id'],
        'reason': result['reason'],
        'description': result['description'],
      });
    });
  }


  bool get _isFinished =>
      ['rejected', 'cancelled', 'expired', 'withdrawn', 'completed']
          .contains(_statusValue);

  Future<void> _hideFromList() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('إخفاء من قائمتك؟', 'Hide from your list?',
            'Masquer de votre liste ?')),
        content: Text(_t(
            'هيختفي من قائمتك بس، ومش هيتمسح أي سجل مالي أو تاريخ للطلب.',
            'It will only be hidden from your list. No financial record or history will be deleted.',
            'Il sera seulement masqué de votre liste. Aucun enregistrement financier ne sera supprimé.')),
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
    final prefs = await SharedPreferences.getInstance();
    final hidden =
        (prefs.getStringList('hidden_finished_transactions') ?? []).toSet()
          ..add('${isOffer ? 'offer' : 'order'}:${transaction['id']}');
    await prefs.setStringList('hidden_finished_transactions', hidden.toList());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_t('تم إخفاؤه من قائمتك', 'Hidden from your list',
            'Masqué de votre liste'))));
    Navigator.of(context).pop();
  }

  List<Widget> _actionButtons() {
    final strings = AppStrings.of(context)!;
    final buttons = <Widget>[];
    void primary(String label, VoidCallback onPressed) => buttons.add(
        FilledButton(onPressed: _busy ? null : onPressed, child: Text(label)));
    void secondary(String label, VoidCallback onPressed) => buttons.add(
        OutlinedButton(onPressed: _busy ? null : onPressed, child: Text(label)));

    if (_isSeller && _statusValue == 'pending') {
      primary(strings.acceptLabel, () => _setStatus('accepted'));
      secondary(strings.rejectLabel, () => _setStatus('rejected'));
    } else if (_isSeller &&
        _statusValue == 'accepted' &&
        !isOffer &&
        transaction['postponement_requested_at'] != null) {
      primary(strings.approveDelayLabel, () => _respondPostponement(true));
      secondary(strings.declineDelayLabel, () => _respondPostponement(false));
      if (_canMarkDelivered) {
        primary(strings.markDeliveredLabel,
            () => _confirmStatusChange('delivered'));
      }
    } else if (_isSeller && _statusValue == 'accepted' && !isOffer) {
      if (_canMarkDelivered) {
        primary(strings.markDeliveredLabel,
            () => _confirmStatusChange('delivered'));
      }
    } else if (isOffer &&
        !_isSeller &&
        _statusValue == 'pending' &&
        transaction['counter_price'] != null) {
      primary(strings.acceptCounterLabel, () => _setStatus('accepted'));
      secondary(strings.declineCounterLabel, () => _setStatus('withdrawn'));
    } else if (_canPay) {
      primary(strings.payNowLabel, _pay);
    } else if (!_isSeller && !isOffer && _statusValue == 'delivered') {
      if (_canMarkDelivered) {
        primary(strings.completeOrderLabel,
            () => _confirmStatusChange('completed'));
      }
    } else if (_protectionClaimable) {
      primary(strings.reportIssueLabel, _reportIssue);
    }
    return buttons;
  }

  bool _isFrench(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'fr';

  String _status(BuildContext context, String value) {
    if (_isFrench(context)) {
      const frenchStatuses = {
        'pending': 'En attente',
        'accepted': 'Acceptée',
        'rejected': 'Refusée',
        'cancelled': 'Annulée',
        'delivered': 'Livrée',
        'completed': 'Terminée',
        'expired': 'Expirée',
      };
      return frenchStatuses[value] ?? value;
    }

    final strings = AppStrings.of(context)!;
    switch (value) {
      case 'pending':
        return strings.statusPending;
      case 'accepted':
        return strings.statusAccepted;
      case 'rejected':
        return strings.statusRejected;
      case 'cancelled':
        return strings.statusCancelled;
      case 'delivered':
        return strings.statusDelivered;
      case 'completed':
        return strings.statusCompleted;
      case 'expired':
        return strings.statusExpired;
      default:
        return value;
    }
  }

  String _date(dynamic value) {
    if (value is! String) return '—';
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return '—';
    return '${date.day}/${date.month}/${date.year}  ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    final isArabic = language == 'ar';
    final isFrench = language == 'fr';
    final isBuyer = transaction['buyer_id'] == currentUserId;
    final product = transaction['products'];
    final productTitle = product is Map && product['title'] is String
        ? product['title'] as String
        : (isArabic ? 'منتج' : (isFrench ? 'Produit' : 'Product'));
    final price = transaction[isOffer ? 'offered_price' : 'agreed_price'];
    final priceText = price is num ? formatPrice(price.toDouble()) : '—';
    final status = transaction['status']?.toString() ?? '';
    final title = isOffer
        ? (isArabic
            ? 'تفاصيل العرض'
            : (isFrench ? 'Détails de l’offre' : 'Offer details'))
        : (isArabic
            ? 'تفاصيل الطلب'
            : (isFrench ? 'Détails de la commande' : 'Order details'));
    final priceLabel = isArabic ? 'السعر' : (isFrench ? 'Prix' : 'Price');
    final statusLabel = isArabic ? 'الحالة' : (isFrench ? 'Statut' : 'Status');
    final roleLabel = isArabic ? 'دورك' : (isFrench ? 'Votre rôle' : 'Your role');
    final roleValue = isBuyer
        ? (isArabic ? 'المشتري' : (isFrench ? 'Acheteur' : 'Buyer'))
        : (isArabic ? 'البائع' : (isFrench ? 'Vendeur' : 'Seller'));
    final createdLabel = isArabic
        ? 'تاريخ الإنشاء'
        : (isFrench ? 'Créée' : 'Created');
    final updatedLabel = isArabic
        ? 'آخر تحديث'
        : (isFrench ? 'Dernière mise à jour' : 'Last updated');
    final offerMessageLabel = isArabic
        ? 'رسالة العرض'
        : (isFrench ? 'Message de l’offre' : 'Offer message');

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: CircleAvatar(
              radius: 30,
              child: Icon(
                isOffer ? Icons.local_offer_outlined : Icons.shopping_bag_outlined,
                size: 30,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            productTitle,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .titleLarge
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 24),
          _detailRow(context, priceLabel, priceText),
          _detailRow(context, statusLabel, _status(context, status)),
          _detailRow(context, roleLabel, roleValue),
          _detailRow(context, createdLabel, _date(transaction['created_at'])),
          if (transaction['updated_at'] != null)
            _detailRow(
              context,
              updatedLabel,
              _date(transaction['updated_at']),
            ),
          if (_requiredAction != null) ...[
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .primary
                    .withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.bolt,
                      color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _requiredAction!,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: _actionButtons()),
          ],
          if (isOffer &&
              (transaction['message']?.toString().trim().isNotEmpty ?? false)) ...[
            const SizedBox(height: 18),
            Text(
              offerMessageLabel,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(transaction['message'].toString()),
              ),
            ),
          ],
          if (_isFinished) ...[
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: _hideFromList,
              icon: const Icon(Icons.visibility_off_outlined),
              label: Text(_t('إخفاء من قائمتي', 'Hide from my list',
                  'Masquer de ma liste')),
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: Theme.of(context)
                  .textTheme
                  .bodyLarge
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
