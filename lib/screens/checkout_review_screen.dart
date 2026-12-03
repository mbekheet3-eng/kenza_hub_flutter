import 'package:material_ui/material_ui.dart';

import '../utils/price_format.dart';

/// Final review step for the pilot purchase flow.
/// This screen never collects or charges money; it only confirms an order
/// request that is stored through the existing server-side order function.
class CheckoutReviewScreen extends StatelessWidget {
  const CheckoutReviewScreen({
    super.key,
    required this.productTitle,
    required this.unitPrice,
    required this.quantity,
    required this.delivery,
    this.variantLabel,
  });

  final String productTitle;
  final double unitPrice;
  final int quantity;
  final Map<String, dynamic> delivery;
  final String? variantLabel;

  bool get _ar => true;

  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    final isArabic = language == 'ar';
    final isFrench = language == 'fr';
    String text(String ar, String en, [String? fr]) =>
        isArabic ? ar : isFrench ? (fr ?? en) : en;
    final subtotal = unitPrice * quantity;
    final address = (delivery['address'] as String? ?? '').trim();
    final landmark = (delivery['landmark'] as String? ?? '').trim();
    final option = variantLabel?.trim() ?? '';

    return Scaffold(
      appBar: AppBar(title: Text(text('مراجعة الطلب', 'Review order', 'Vérifier la commande'))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text('ملخص المنتج', 'Product summary', 'Résumé du produit'),
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  Text(productTitle, style: Theme.of(context).textTheme.titleSmall),
                  if (option.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(option),
                  ],
                  const SizedBox(height: 8),
                  Text('${formatPrice(unitPrice)} × $quantity'),
                  const Divider(height: 24),
                  _SummaryLine(
                    label: text('إجمالي المنتجات', 'Items subtotal', 'Sous-total'),
                    value: formatPrice(subtotal),
                  ),
                  const SizedBox(height: 8),
                  _SummaryLine(
                    label: text('الشحن', 'Shipping', 'Livraison'),
                    value: text('يُحدد لاحقًا', 'To be determined', 'À déterminer'),
                  ),
                  const Divider(height: 24),
                  _SummaryLine(
                    label: text('الإجمالي المبدئي', 'Provisional total', 'Total provisoire'),
                    value: formatPrice(subtotal),
                    emphasized: true,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    text(
                      'الإجمالي المبدئي لا يشمل الشحن أو أي رسوم مستقبلية.',
                      'The provisional total excludes shipping and any future fees.',
                      'Le total provisoire exclut la livraison et tout frais futur.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text('بيانات التوصيل', 'Delivery details', 'Détails de livraison'),
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  Text(address),
                  if (landmark.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('${text('علامة مميزة', 'Landmark', 'Repère')}: $landmark'),
                  ],
                  const SizedBox(height: 6),
                  Text(text('تم تحديد موقع التوصيل على الخريطة',
                      'Delivery location selected on the map',
                      'Emplacement de livraison sélectionné sur la carte')),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(text(
                    'وضع الاختبار: تأكيد الطلب يسجل طلبًا تجريبيًا فقط. لا يوجد دفع إلكتروني أو تحصيل أموال أو شحن فعلي.',
                    'Test mode: confirming creates a test order request only. No online payment, money collection, or real shipment takes place.',
                    'Mode test : la confirmation crée uniquement une demande de commande de test. Aucun paiement ni envoi réel.',
                  )),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(text('تأكيد الطلب التجريبي', 'Confirm test order', 'Confirmer la commande test')),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(text('العودة لتعديل البيانات', 'Back to edit details', 'Retour pour modifier')),
          ),
        ],
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final style = emphasized
        ? Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)
        : Theme.of(context).textTheme.bodyMedium;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: Text(label, style: style)),
        const SizedBox(width: 12),
        Text(value, style: style),
      ],
    );
  }
}
