import 'package:material_ui/material_ui.dart';
import '../utils/friendly_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/price_format.dart';

class BundleOrderDetailsScreen extends StatefulWidget {
  const BundleOrderDetailsScreen({
    super.key,
    required this.bundleOrderId,
  });

  final String bundleOrderId;

  @override
  State<BundleOrderDetailsScreen> createState() => _BundleOrderDetailsScreenState();
}

class _BundleOrderDetailsScreenState extends State<BundleOrderDetailsScreen> {
  late Future<Map<String, dynamic>?> _order;

  bool get _isArabic => Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _order = _loadOrder();
  }

  Future<Map<String, dynamic>?> _loadOrder() async {
    return Supabase.instance.client
        .from('bundle_orders')
        .select('id,buyer_id,seller_id,status,subtotal,discount_percent,discount_amount,total_price,currency,total_pieces,created_at,expires_at,hold_expires_at,postponement_requested_at,postponement_requested_until,postponement_extension_count,cancellation_reason,cancellation_note,delivery_address,bundle_order_items(id,product_id,variant_id,quantity,unit_price,line_total,products(title))')
        .eq('id', widget.bundleOrderId)
        .maybeSingle();
  }

  String _status(String value) {
    if (_isArabic) {
      switch (value) {
        case 'pending': return 'في انتظار رد البائع';
        case 'accepted': return 'مقبول';
        case 'rejected': return 'مرفوض';
        case 'cancelled': return 'ملغي';
        case 'expired': return 'منتهي الصلاحية';
        case 'delivered': return 'تم الشحن';
        case 'completed': return 'مكتمل';
      }
    } else {
      switch (value) {
        case 'pending': return 'Pending seller response';
        case 'accepted': return 'Accepted';
        case 'rejected': return 'Rejected';
        case 'cancelled': return 'Cancelled';
        case 'expired': return 'Expired';
        case 'delivered': return 'Delivered';
        case 'completed': return 'Completed';
      }
    }
    return value;
  }

  String _date(dynamic value) {
    if (value is! String) return '—';
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return '—';
    return '${date.day}/${date.month}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  String _money(dynamic value) {
    final amount = value is num ? value.toDouble() : 0.0;
    return formatPrice(amount);
  }

  Widget _summaryRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 12),
          Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.w500),
          ),
        ],
      ),
    );
  }



  Future<void> _requestPostponement(Map<String, dynamic> order) async {
    final hold = DateTime.tryParse(order['hold_expires_at']?.toString() ?? '');
    if (hold == null) return;
    final hours = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_isArabic ? 'طلب تأجيل' : 'Request more time'),
        content: Text(_isArabic ? 'اختر مدة التمديد بعد موعد الحجز الحالي.' : 'Choose an extension after the current hold deadline.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(_isArabic ? 'إلغاء' : 'Cancel')),
          for (final value in [24, 48, 72])
            TextButton(onPressed: () => Navigator.pop(dialogContext, value), child: Text('$value')),
        ],
      ),
    );
    if (hours == null) return;
    try {
      await Supabase.instance.client.rpc('request_bundle_order_postponement', params: {
        'p_bundle_order_id': order['id'],
        'p_requested_until': hold.add(Duration(hours: hours)).toUtc().toIso8601String(),
      });
      if (!mounted) return;
      setState(() => _order = _loadOrder());
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode))));
    }
  }

  Future<void> _respondPostponement(String id, bool approve) async {
    try {
      await Supabase.instance.client.rpc('respond_bundle_order_postponement', params: {
        'p_bundle_order_id': id,
        'p_approve': approve,
      });
      if (!mounted) return;
      setState(() => _order = _loadOrder());
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode))));
    }
  }

  Future<void> _cancelAccepted(Map<String, dynamic> order, {required bool sellerSide}) async {
    String reason = 'buyer_request';
    String? note;
    if (sellerSide) {
      final selected = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(_isArabic ? 'سبب إلغاء الطلب' : 'Cancellation reason'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(title: Text(_isArabic ? 'المنتج تالف' : 'Item damaged'), onTap: () => Navigator.pop(dialogContext, 'item_damaged')),
            ListTile(title: Text(_isArabic ? 'المنتج غير موجود' : 'Item missing'), onTap: () => Navigator.pop(dialogContext, 'item_missing')),
            ListTile(title: Text(_isArabic ? 'خطأ في المخزون' : 'Stock error'), onTap: () => Navigator.pop(dialogContext, 'stock_error')),
          ]),
        ),
      );
      if (selected == null) return;
      reason = selected;
      final controller = TextEditingController();
      note = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(_isArabic ? 'وضح السبب' : 'Explain the reason'),
          content: TextField(controller: controller, minLines: 2, maxLines: 4),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(_isArabic ? 'رجوع' : 'Back')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: Text(_isArabic ? 'تأكيد' : 'Confirm')),
          ],
        ),
      );
      controller.dispose();
      if (note == null || note.trim().length < 8) return;
    }
    try {
      await Supabase.instance.client.rpc('cancel_accepted_bundle_order', params: {
        'p_bundle_order_id': order['id'],
        'p_reason': reason,
        'p_note': note,
      });
      if (!mounted) return;
      setState(() => _order = _loadOrder());
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode))));
    }
  }

  Future<void> _setStatus(String id, String status, String expectedStatus) async {
    try {
      final updated = await Supabase.instance.client.from('bundle_orders')
          .update({'status': status})
          .eq('id', id).eq('status', expectedStatus)
          .select('id').maybeSingle();
      if (updated == null) throw StateError('Order status was not changed');
      if (!mounted) return;
      setState(() => _order = _loadOrder());
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_isArabic ? 'تم تحديث حالة طلب المجموعة.' : 'Bundle order updated.'),
      ));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(friendlyError(error, Localizations.localeOf(context).languageCode)),
      ));
    }
  }

  Widget _content(Map<String, dynamic> order) {
    final items = (order['bundle_order_items'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final status = order['status']?.toString() ?? '';
    final buyerId = Supabase.instance.client.auth.currentUser?.id;
    final isBuyer = buyerId != null && buyerId == order['buyer_id'];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isArabic ? 'حالة طلب الباندل' : 'Bundle order status',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  _status(status),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${_isArabic ? 'رقم الطلب' : 'Order ID'}: ${order['id']}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                _summaryRow(
                  _isArabic ? 'تاريخ الإنشاء' : 'Created',
                  _date(order['created_at']),
                ),
                if (status == 'pending')
                  _summaryRow(
                    _isArabic ? 'آخر موعد للرد' : 'Response deadline',
                    _date(order['expires_at']),
                  ),
                if (status == 'accepted')
                  _summaryRow(
                    _isArabic ? 'نهاية مهلة الحجز' : 'Hold deadline',
                    _date(order['hold_expires_at']),
                  ),
                _summaryRow(
                  _isArabic ? 'دورك' : 'Your role',
                  isBuyer ? (_isArabic ? 'المشتري' : 'Buyer') : (_isArabic ? 'البائع' : 'Seller'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          _isArabic ? 'منتجات الباندل' : 'Bundle items',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        ...items.map((item) {
          final product = item['products'];
          final title = product is Map
              ? product['title']?.toString() ?? (_isArabic ? 'منتج' : 'Product')
              : (_isArabic ? 'منتج' : 'Product');
          final quantity = (item['quantity'] as num?)?.toInt() ?? 0;
          final unitPrice = item['unit_price'];
          final lineTotal = item['line_total'] ??
              ((unitPrice is num ? unitPrice : 0) * quantity);
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${_isArabic ? 'الكمية' : 'Quantity'}: $quantity • ${_isArabic ? 'سعر القطعة' : 'Unit price'}: ${_money(unitPrice)}',
              ),
              trailing: Text(
                _money(lineTotal),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          );
        }),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _summaryRow(
                  _isArabic ? 'عدد القطع' : 'Total pieces',
                  '${order['total_pieces'] ?? 0}',
                ),
                _summaryRow(
                  _isArabic ? 'الإجمالي قبل الخصم' : 'Subtotal',
                  _money(order['subtotal']),
                ),
                _summaryRow(
                  '${_isArabic ? 'خصم الباندل' : 'Bundle discount'} (${order['discount_percent'] ?? 0}%)',
                  '-${_money(order['discount_amount'])}',
                ),
                const Divider(),
                _summaryRow(
                  _isArabic ? 'الإجمالي' : 'Total',
                  _money(order['total_price']),
                  bold: true,
                ),
              ],
            ),
          ),
        ),
        if (order['delivery_address'] is String &&
            (order['delivery_address'] as String).isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isArabic ? 'عنوان التوصيل' : 'Delivery address',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(order['delivery_address'] as String),
                ],
              ),
            ),
          ),
        ],
        if (status == 'pending' && !isBuyer) ...[
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: FilledButton(
              onPressed: () => _setStatus(order['id'] as String, 'accepted', 'pending'),
              child: Text(_isArabic ? 'قبول الطلب' : 'Accept order'),
            )),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(
              onPressed: () => _setStatus(order['id'] as String, 'rejected', 'pending'),
              child: Text(_isArabic ? 'رفض الطلب' : 'Reject order'),
            )),
          ]),
        ],
        if (status == 'pending' && isBuyer) ...[
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => _setStatus(order['id'] as String, 'cancelled', 'pending'),
            child: Text(_isArabic ? 'إلغاء الطلب' : 'Cancel order'),
          ),
        ],
        if (status == 'accepted' && !isBuyer) ...[
          const SizedBox(height: 16),
          if (order['postponement_requested_until'] != null) ...[
            Text(_isArabic ? 'المشتري طلب تأجيل الموعد إلى: ${_date(order['postponement_requested_until'])}' : 'Buyer requested an extension until: ${_date(order['postponement_requested_until'])}'),
            Row(children: [
              Expanded(child: TextButton(
                onPressed: () => _respondPostponement(order['id'] as String, true),
                child: Text(_isArabic ? 'موافقة على التأجيل' : 'Approve delay'),
              )),
              Expanded(child: TextButton(
                onPressed: () => _respondPostponement(order['id'] as String, false),
                child: Text(_isArabic ? 'رفض التأجيل' : 'Decline delay'),
              )),
            ]),
          ],
          FilledButton(
            onPressed: () => _setStatus(order['id'] as String, 'delivered', 'accepted'),
            child: Text(_isArabic ? 'تأكيد الشحن' : 'Mark as delivered'),
          ),
          OutlinedButton(
            onPressed: () => _cancelAccepted(order, sellerSide: true),
            child: Text(_isArabic ? 'إلغاء لسبب حقيقي' : 'Cancel for valid reason'),
          ),
        ],
        if (status == 'accepted' && isBuyer) ...[
          const SizedBox(height: 16),
          if (order['postponement_requested_at'] != null)
            Text(_isArabic ? 'طلب التأجيل في انتظار رد البائع.' : 'Your extension request is awaiting the seller.'),
          if (order['postponement_requested_at'] == null &&
              ((order['postponement_extension_count'] as num?)?.toInt() ?? 0) < 1)
            OutlinedButton(
              onPressed: () => _requestPostponement(order),
              child: Text(_isArabic ? 'طلب تأجيل' : 'Request delay'),
            ),
          OutlinedButton(
            onPressed: () => _cancelAccepted(order, sellerSide: false),
            child: Text(_isArabic ? 'إلغاء الطلب' : 'Cancel order'),
          ),
        ],
        if (status == 'delivered' && isBuyer) ...[
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => _setStatus(order['id'] as String, 'completed', 'delivered'),
            child: Text(_isArabic ? 'تأكيد الاستلام وإكمال الطلب' : 'Confirm receipt and complete'),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isArabic ? 'تفاصيل طلب الباندل' : 'Bundle order details'),
      ),
      body: FutureBuilder<Map<String, dynamic>?>(
        future: _order,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _isArabic
                      ? 'تعذر تحميل تفاصيل الطلب. حاول مرة أخرى.'
                      : 'Could not load the order details. Please try again.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final order = snapshot.data;
          if (order == null) {
            return Center(
              child: Text(
                _isArabic
                    ? 'الطلب غير موجود أو لا تملك صلاحية عرضه.'
                    : 'The order was not found or you do not have permission to view it.',
                textAlign: TextAlign.center,
              ),
            );
          }
          return _content(order);
        },
      ),
    );
  }
}
