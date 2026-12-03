import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../utils/price_format.dart';

class TransactionDetailsScreen extends StatelessWidget {
  const TransactionDetailsScreen({
    super.key,
    required this.transaction,
    required this.isOffer,
    required this.currentUserId,
  });

  final Map<String, dynamic> transaction;
  final bool isOffer;
  final String currentUserId;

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
