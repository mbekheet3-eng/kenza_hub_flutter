import 'package:material_ui/material_ui.dart';
import '../utils/friendly_error.dart';

import '../config/feature_flags.dart';
import '../models/product.dart';
import '../services/admin_dashboard_service.dart';
import '../services/marketplace_service.dart';
import '../utils/price_format.dart';
import '../utils/product_condition.dart';
import 'admin_gender_requests_screen.dart';
import 'admin_pro_seller_requests_screen.dart';
import 'product_detail_screen.dart';

/// Platform-admin dashboard: overview, users (suspend/reactivate),
/// products (archive/republish), orders needing review, buyer-protection
/// claims, user reports, pending admin requests and feature-flag status.
/// All data and actions are re-checked server-side by admin RPCs.
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final _service = AdminDashboardService();
  Map<String, dynamic>? _overview;
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _claims = [];
  List<Map<String, dynamic>> _reports = [];
  List<Map<String, dynamic>> _deletions = [];
  List<Map<String, dynamic>> _pendingAuctions = [];
  // Review enrichment per pending auction: the full product (all
  // images, category, brand/material/defects for authenticity) and
  // category names. Best-effort: the RPC row alone still renders.
  final _marketplace = MarketplaceService();
  Map<String, Product> _auctionProducts = {};
  Map<String, String> _categoryNames = {};
  bool _loading = true;
  String? _error;
  final _userSearch = TextEditingController();
  final _productSearch = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _userSearch.dispose();
    _productSearch.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.overview(),
        _service.users(search: _userSearch.text.trim()),
        _service.products(search: _productSearch.text.trim()),
        _service.orders(),
        _service.claims(),
        _service.reports(),
        _service.deletionRequests(),
        _service.pendingAuctions().catchError((_) => <Map<String, dynamic>>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _overview = results[0] as Map<String, dynamic>;
        _users = results[1] as List<Map<String, dynamic>>;
        _products = results[2] as List<Map<String, dynamic>>;
        _orders = results[3] as List<Map<String, dynamic>>;
        _claims = results[4] as List<Map<String, dynamic>>;
        _reports = results[5] as List<Map<String, dynamic>>;
        _deletions = results[6] as List<Map<String, dynamic>>;
        _pendingAuctions = results[7] as List<Map<String, dynamic>>;
      });
      _enrichPendingAuctions();
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error, Localizations.localeOf(context).languageCode));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<String?> _askReason(String title, {bool required = true}) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          maxLines: 3,
          maxLength: 1000,
          decoration: InputDecoration(
            labelText: required ? 'السبب (إلزامي)' : 'ملاحظة (اختياري)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (required && text.isEmpty) return;
              Navigator.pop(dialogContext, text);
            },
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  Future<void> _act(Future<void> Function() action, String done) async {
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(done)));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('تعذر تنفيذ الإجراء')));
    }
  }

  String _date(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '';
    final local = parsed.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }

  Widget _countCard(String label, dynamic value, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon),
            const SizedBox(height: 8),
            Text('${value ?? 0}',
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            Text(label),
          ],
        ),
      ),
    );
  }

  Widget _overviewTab() {
    final o = _overview ?? {};
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.35,
          children: [
            _countCard('مستخدم', o['users'], Icons.people_outline),
            _countCard('محظور', o['suspended_users'], Icons.block_outlined),
            _countCard('منتج منشور', o['published_products'],
                Icons.inventory_2_outlined),
            _countCard('بلاغ مفتوح', o['open_reports'], Icons.flag_outlined),
            _countCard('مطالبة حماية مفتوحة', o['open_claims'],
                Icons.shield_outlined),
            _countCard('طلب يحتاج مراجعة', o['orders_needing_review'],
                Icons.receipt_long_outlined),
            _countCard('طلب بائع محترف معلق',
                o['pending_pro_seller_requests'], Icons.storefront_outlined),
            _countCard('طلب تعديل نوع معلق', o['pending_gender_requests'],
                Icons.person_outline),
            _countCard('طلب حذف حساب معلق', o['pending_deletion_requests'],
                Icons.delete_outline),
            _countCard('تسوية محتجزة', o['settlements_on_hold'],
                Icons.lock_clock_outlined),
            _countCard('تسوية مستحقة', o['settlements_eligible'],
                Icons.payments_outlined),
          ],
        ),
        const SizedBox(height: 16),
        const Text('طلبات الإدارة',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        ListTile(
          leading: const Icon(Icons.storefront_outlined),
          title: const Text('طلبات البائع المحترف'),
          trailing: Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(
                  builder: (_) => const AdminProSellerRequestsScreen()))
              .then((_) => _load()),
        ),
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: const Text('طلبات تعديل النوع'),
          trailing: Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(
                  builder: (_) => const AdminGenderRequestsScreen()))
              .then((_) => _load()),
        ),
        const SizedBox(height: 16),
        const Text('أعلام الميزات (الحالة الحالية)',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const Text(
            'التفعيل والإيقاف من Firebase Remote Config، وليس من التطبيق، حتى لا تتغير حالة الإطلاق بالخطأ من الهاتف.'),
        _flagTile('الدفع الإلكتروني', FeatureFlags.paymentsEnabled),
        _flagTile('شحن كنزا', FeatureFlags.shippingPricingEnabled),
        _flagTile('حماية المشتري', FeatureFlags.buyerProtectionEnabled),
        _flagTile('رسوم حماية المشتري', FeatureFlags.buyerFeeEnabled),
        _flagTile('الباندلز', FeatureFlags.bundlesEnabled),
        _flagTile('السلة', FeatureFlags.cartEnabled),
        if (_deletions.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text('طلبات حذف الحساب',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const Text('التنفيذ يدوي حسب دليل الحذف، ولا يتم من هنا.'),
          for (final row in _deletions)
            ListTile(
              title: Text(row['display_name']?.toString() ?? 'مستخدم'),
              subtitle: Text('${row['status']} • ${_date(row['requested_at'])}'),
            ),
        ],
      ],
    );
  }

  Widget _flagTile(String label, bool enabled) {
    return ListTile(
      leading: Icon(enabled ? Icons.toggle_on : Icons.toggle_off_outlined,
          color: enabled ? Colors.green : null),
      title: Text(label),
      trailing: Text(enabled ? 'مفعلة' : 'موقوفة'),
    );
  }

  Widget _searchField(TextEditingController controller, String hint) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(
            icon: const Icon(Icons.arrow_forward),
            onPressed: _load,
          ),
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => _load(),
      ),
    );
  }

  Widget _usersTab() {
    return Column(
      children: [
        _searchField(_userSearch, 'ابحث باسم المستخدم'),
        Expanded(
          child: _users.isEmpty
              ? const Center(child: Text('لا يوجد مستخدمون'))
              : ListView.builder(
                  itemCount: _users.length,
                  itemBuilder: (context, index) {
                    final user = _users[index];
                    final status = user['account_status']?.toString();
                    final isAdmin = user['is_admin'] == true;
                    return ListTile(
                      leading: Icon(isAdmin
                          ? Icons.admin_panel_settings_outlined
                          : Icons.person_outline),
                      title: Text(
                          user['display_name']?.toString() ?? 'بدون اسم'),
                      subtitle: Text(
                          '${AdminLabels.accountStatus(status)} • ${user['product_count'] ?? 0} منتج • ${_date(user['created_at'])}'),
                      trailing: isAdmin
                          ? const Chip(label: Text('أدمن'))
                          : status == 'suspended'
                              ? TextButton(
                                  onPressed: () async {
                                    final reason = await _askReason(
                                        'إعادة تفعيل الحساب',
                                        required: false);
                                    if (reason == null) return;
                                    await _act(
                                      () => _service.setUserSuspension(
                                          userId: user['id'].toString(),
                                          suspend: false,
                                          reason: reason),
                                      'تمت إعادة تفعيل الحساب',
                                    );
                                  },
                                  child: const Text('إعادة تفعيل'),
                                )
                              : TextButton(
                                  onPressed: () async {
                                    final reason =
                                        await _askReason('حظر الحساب');
                                    if (reason == null) return;
                                    await _act(
                                      () => _service.setUserSuspension(
                                          userId: user['id'].toString(),
                                          suspend: true,
                                          reason: reason),
                                      'تم حظر الحساب وإخفاء منتجاته',
                                    );
                                  },
                                  child: const Text('حظر'),
                                ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _productsTab() {
    return Column(
      children: [
        _searchField(_productSearch, 'ابحث بعنوان المنتج'),
        Expanded(
          child: _products.isEmpty
              ? const Center(child: Text('لا توجد منتجات'))
              : ListView.builder(
                  itemCount: _products.length,
                  itemBuilder: (context, index) {
                    final product = _products[index];
                    final status = product['status']?.toString();
                    return ListTile(
                      title: Text(product['title']?.toString() ?? ''),
                      subtitle: Text(
                          '${AdminLabels.productStatus(status)} • ${product['price']} ج.م • ${product['owner_name'] ?? ''} • ${_date(product['created_at'])}'),
                      trailing: status == 'published'
                          ? TextButton(
                              onPressed: () async {
                                final reason = await _askReason('أرشفة المنتج');
                                if (reason == null) return;
                                await _act(
                                  () => _service.setProductStatus(
                                      productId: product['id'].toString(),
                                      status: 'archived',
                                      reason: reason),
                                  'تمت أرشفة المنتج',
                                );
                              },
                              child: const Text('أرشفة'),
                            )
                          : status == 'archived'
                              ? TextButton(
                                  onPressed: () => _act(
                                    () => _service.setProductStatus(
                                        productId: product['id'].toString(),
                                        status: 'published'),
                                    'تمت إعادة نشر المنتج',
                                  ),
                                  child: const Text('إعادة نشر'),
                                )
                              : null,
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _ordersClaimsTab() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('مطالبات حماية المشتري',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        if (_claims.isEmpty) const ListTile(title: Text('لا توجد مطالبات')),
        for (final claim in _claims)
          Card(
            child: ListTile(
              title: Text(
                  '${claim['product_title'] ?? 'طلب'} • ${AdminLabels.claimStatus(claim['status']?.toString())}'),
              subtitle: Text(
                  '${AdminLabels.claimReason(claim['reason']?.toString())}\n${claim['description'] ?? ''}\nالمشتري: ${claim['buyer_name'] ?? ''} • البائع: ${claim['seller_name'] ?? ''} • ${_date(claim['created_at'])}'),
              isThreeLine: true,
              trailing: (claim['status'] == 'open' ||
                      claim['status'] == 'under_review')
                  ? PopupMenuButton<bool>(
                      onSelected: (upheld) async {
                        final note = await _askReason(
                            upheld ? 'قبول المطالبة' : 'رفض المطالبة',
                            required: false);
                        if (note == null) return;
                        await _act(
                          () => _service.resolveClaim(
                              claimId: claim['id'].toString(),
                              upheld: upheld,
                              note: note),
                          upheld
                              ? 'تم قبول المطالبة، والطلب يحتاج مراجعة رد المبلغ'
                              : 'تم رفض المطالبة',
                        );
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                            value: true, child: Text('قبول لصالح المشتري')),
                        PopupMenuItem(value: false, child: Text('رفض')),
                      ],
                    )
                  : null,
            ),
          ),
        const SizedBox(height: 16),
        const Text('الطلبات',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        if (_orders.isEmpty) const ListTile(title: Text('لا توجد طلبات')),
        for (final order in _orders)
          Card(
            child: ListTile(
              title: Text(
                  '${order['product_title'] ?? 'منتج'} • ${order['agreed_price']} ج.م'),
              subtitle: Text(
                  'الحالة: ${order['status']} • الدفع: ${order['payment_status']} • الحماية: ${order['protection_status']}\nالمشتري: ${order['buyer_name'] ?? ''} • البائع: ${order['seller_name'] ?? ''} • ${_date(order['created_at'])}'
                  '${order['admin_review_required'] == true ? '\nيحتاج مراجعة: ${order['admin_review_reason'] ?? ''}' : ''}'),
              isThreeLine: true,
              trailing: order['admin_review_required'] == true
                  ? TextButton(
                      onPressed: () async {
                        final note =
                            await _askReason('إنهاء مراجعة الطلب', required: false);
                        if (note == null) return;
                        await _act(
                          () => _service.clearOrderReview(
                              order['id'].toString(),
                              note: note),
                          'تم إنهاء مراجعة الطلب',
                        );
                      },
                      child: const Text('تمت المراجعة'),
                    )
                  : null,
            ),
          ),
      ],
    );
  }

  Widget _reportsTab() {
    if (_reports.isEmpty) {
      return const Center(child: Text('لا توجد بلاغات'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _reports.length,
      itemBuilder: (context, index) {
        final report = _reports[index];
        final open =
            report['status'] == 'open' || report['status'] == 'under_review';
        return Card(
          child: ListTile(
            title: Text(
                '${AdminLabels.reportReason(report['reason']?.toString())} • ${AdminLabels.reportStatus(report['status']?.toString())}'),
            subtitle: Text(
                '${report['product_title'] ?? ''}\n${report['details'] ?? ''}\nالمُبلِّغ: ${report['reporter_name'] ?? ''} • المُبلَّغ عنه: ${report['reported_name'] ?? ''} • ${_date(report['created_at'])}'),
            isThreeLine: true,
            trailing: open
                ? PopupMenuButton<String>(
                    onSelected: (status) async {
                      final note = await _askReason('مراجعة البلاغ',
                          required: false);
                      if (note == null) return;
                      await _act(
                        () => _service.reviewReport(
                            reportId: report['id'].toString(),
                            status: status,
                            note: note),
                        'تم تحديث البلاغ',
                      );
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                          value: 'under_review', child: Text('قيد المراجعة')),
                      PopupMenuItem(value: 'resolved', child: Text('تم الحل')),
                      PopupMenuItem(value: 'rejected', child: Text('رفض البلاغ')),
                    ],
                  )
                : null,
          ),
        );
      },
    );
  }

  /// Load the full product + category names behind each pending
  /// auction so review sees every image and the authenticity
  /// details (brand / material / defects / condition), not just the
  /// single thumbnail path the pending RPC returns. Failures keep
  /// the RPC row rendering as before.
  Future<void> _enrichPendingAuctions() async {
    try {
      final categories = await _marketplace.getCategories();
      if (mounted) {
        setState(() => _categoryNames = {
              for (final category in categories)
                category.id: category.nameFor('ar'),
            });
      }
    } catch (_) {
      // Category names are decoration for the review card.
    }
    final entries = await Future.wait(_pendingAuctions.map((a) async {
      final productId = a['product_id']?.toString();
      if (productId == null) return null;
      try {
        final product = await _marketplace.getProduct(productId);
        return MapEntry(a['id'].toString(), product);
      } catch (_) {
        return null;
      }
    }));
    if (!mounted) return;
    setState(() => _auctionProducts =
        Map.fromEntries(entries.whereType<MapEntry<String, Product>>()));
  }

  Widget _reviewRow(String label, String? value) {
    if (value == null || value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text('$label: ${value.trim()}'),
    );
  }

  void _showReviewImage(String url) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: InteractiveViewer(
          child: Image.network(url, fit: BoxFit.contain),
        ),
      ),
    );
  }

  Widget _auctionsTab() {
    if (_pendingAuctions.isEmpty) {
      return const Center(child: Text('لا توجد مزادات بانتظار المراجعة'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _pendingAuctions.length,
      itemBuilder: (context, index) {
        final a = _pendingAuctions[index];
        final product = _auctionProducts[a['id'].toString()];
        final images = product?.imageUrls ?? const <String>[];
        // Authenticity/condition info: prefer the full product, fall
        // back to any fields a richer pending RPC may add later.
        String? field(String key, String? fromProduct) =>
            fromProduct ?? a[key]?.toString();
        final categoryName = product?.categoryId != null
            ? _categoryNames[product!.categoryId]
            : a['product_category_name']?.toString() ??
                a['category_name']?.toString();
        final condition = ProductCondition.label(
                field('product_condition', product?.condition), 'ar') ??
            field('product_condition', product?.condition);
        double? money(Object? value) =>
            value is num ? value.toDouble() : double.tryParse('$value');
        final starting = money(a['starting_price']);
        final buyNow = money(a['buy_now_price']);
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${a['product_title'] ?? product?.title ?? ''}',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16)),
              const Text(
                'مزادات على منتجات ومقتنيات تستحق الاقتناء — الإدارة تقرر القبول',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              // All product images, tap to inspect full-size.
              if (images.isNotEmpty)
                SizedBox(
                  height: 120,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: images.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => InkWell(
                      onTap: () => _showReviewImage(images[i]),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          images[i],
                          width: 120,
                          height: 120,
                          fit: BoxFit.cover,
                          cacheWidth: 360,
                          errorBuilder: (_, __, ___) => Container(
                            width: 120,
                            height: 120,
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            child: const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else if (a['product_image_path'] != null)
                const Text('الصور غير متاحة للعرض هنا — افتح المنتج لمراجعتها',
                    style: TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              _reviewRow('الوصف',
                  field('product_description', product?.description)),
              _reviewRow('التصنيف', categoryName),
              if (product?.customCategoryName?.isNotEmpty == true)
                _reviewRow('تصنيف مخصص', product!.customCategoryName),
              _reviewRow('البائع', a['seller_name']?.toString()),
              const SizedBox(height: 6),
              const Text('معلومات الأصالة والحالة',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              _reviewRow('الحالة المعلنة', condition),
              _reviewRow('الماركة', field('product_brand', product?.brand)),
              _reviewRow(
                  'الخامة', field('product_material', product?.material)),
              _reviewRow('المقاس', field('product_size', product?.size)),
              _reviewRow(
                  'العيوب المعلنة', field('product_defects', product?.defects)),
              _reviewRow('الأصالة / الإثبات',
                  a['authenticity_info']?.toString() ??
                      a['product_authenticity']?.toString()),
              const SizedBox(height: 6),
              const Text('أسعار المزاد',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              _reviewRow('سعر المنتج المعلن',
                  product == null ? null : formatPrice(product.price)),
              _reviewRow('سعر بداية المزاد',
                  starting == null ? null : formatPrice(starting)),
              _reviewRow(
                  'الحد الأدنى السري',
                  a['has_reserve'] == true
                      ? 'يوجد (قيمته سرية ولا تظهر)'
                      : 'لا يوجد'),
              _reviewRow('الشراء الفوري',
                  buyNow == null ? 'لا يوجد' : formatPrice(buyNow)),
              _reviewRow('مدة المزاد', '${a['duration_days'] ?? ''} يوم'),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ProductDetailScreen(
                          productId: a['product_id'].toString()),
                    ),
                  ),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('فتح المنتج'),
                ),
              ),
              Row(children: [
                FilledButton(
                  onPressed: () => _act(
                      () => _service.reviewAuction(
                          auctionId: a['id'].toString(), approve: true),
                      'تمت الموافقة ونشر المزاد'),
                  child: const Text('موافقة ونشر'),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () async {
                    final note = await _askReason('رفض المزاد');
                    if (note == null) return;
                    await _act(
                        () => _service.reviewAuction(
                            auctionId: a['id'].toString(),
                            approve: false,
                            note: note),
                        'تم رفض المزاد');
                  },
                  child: const Text('رفض'),
                ),
              ]),
            ]),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('لوحة إدارة كنزا'),
          actions: [
            IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'نظرة عامة'),
              Tab(text: 'المستخدمون'),
              Tab(text: 'المنتجات'),
              Tab(text: 'الطلبات والمطالبات'),
              Tab(text: 'البلاغات'),
              Tab(text: 'مراجعة المزادات'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton(
                            onPressed: _load, child: const Text('إعادة المحاولة')),
                      ]),
                    ),
                  )
                : TabBarView(
                    children: [
                      _overviewTab(),
                      _usersTab(),
                      _productsTab(),
                      _ordersClaimsTab(),
                      _reportsTab(),
                      _auctionsTab(),
                    ],
                  ),
      ),
    );
  }
}
