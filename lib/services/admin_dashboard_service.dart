import 'package:supabase_flutter/supabase_flutter.dart';

/// Server-checked admin operations. Every RPC re-verifies
/// `is_kenza_admin()` in the database and audits the action; this
/// service only forwards calls, it grants nothing by itself.
class AdminDashboardService {
  AdminDashboardService([SupabaseClient? client])
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<Map<String, dynamic>> overview() async {
    final result = await _client.rpc('admin_dashboard_overview');
    return Map<String, dynamic>.from(result as Map);
  }

  Future<List<Map<String, dynamic>>> _list(
    String function, [
    Map<String, dynamic>? params,
  ]) async {
    final rows = await _client.rpc(function, params: params);
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> users({String? search}) =>
      _list('admin_list_users', {'p_search': search, 'p_limit': 100});

  Future<List<Map<String, dynamic>>> products({String? search}) =>
      _list('admin_list_products', {'p_search': search, 'p_limit': 100});

  Future<List<Map<String, dynamic>>> orders({bool onlyReview = false}) =>
      _list('admin_list_orders',
          {'p_only_review': onlyReview, 'p_limit': 100});

  Future<List<Map<String, dynamic>>> claims() =>
      _list('admin_list_claims', {'p_limit': 100});

  Future<List<Map<String, dynamic>>> reports() =>
      _list('admin_list_reports', {'p_limit': 100});

  Future<List<Map<String, dynamic>>> deletionRequests() =>
      _list('admin_list_deletion_requests', {'p_limit': 100});

  Future<List<Map<String, dynamic>>> pendingAuctions() async {
    final rows = await _client.rpc('admin_list_pending_auctions',
        params: {'p_limit': 100});
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Future<void> reviewAuction({
    required String auctionId,
    required bool approve,
    String? note,
  }) =>
      _client.rpc('admin_review_auction', params: {
        'p_auction_id': auctionId,
        'p_approve': approve,
        'p_note': note,
      });

  Future<void> setUserSuspension({
    required String userId,
    required bool suspend,
    String? reason,
  }) =>
      _client.rpc('admin_set_user_suspension', params: {
        'p_user_id': userId,
        'p_suspend': suspend,
        'p_reason': reason,
      });

  Future<void> setProductStatus({
    required String productId,
    required String status,
    String? reason,
  }) =>
      _client.rpc('admin_set_product_status', params: {
        'p_product_id': productId,
        'p_status': status,
        'p_reason': reason,
      });

  Future<void> clearOrderReview(String orderId, {String? note}) =>
      _client.rpc('admin_clear_order_review', params: {
        'p_order_id': orderId,
        'p_note': note,
      });

  Future<void> reviewReport({
    required String reportId,
    required String status,
    String? note,
  }) =>
      _client.rpc('admin_review_report', params: {
        'p_report_id': reportId,
        'p_status': status,
        'p_note': note,
      });

  Future<void> resolveClaim({
    required String claimId,
    required bool upheld,
    int returnShippingFeeCents = 0,
    String? note,
  }) =>
      _client.rpc('resolve_buyer_protection_claim', params: {
        'p_claim_id': claimId,
        'p_upheld': upheld,
        'p_return_shipping_fee_cents': returnShippingFeeCents,
        'p_resolution_note': note,
      });
}

/// Arabic labels for the raw status/reason values the database returns.
abstract final class AdminLabels {
  static String accountStatus(String? value) => switch (value) {
        'active' => 'نشط',
        'frozen' => 'مجمّد ذاتيًا',
        'suspended' => 'محظور من الإدارة',
        'deletion_requested' => 'طلب حذف',
        'deleted' => 'محذوف',
        _ => value ?? '',
      };

  static String productStatus(String? value) => switch (value) {
        'published' => 'منشور',
        'archived' => 'مؤرشف',
        'draft' => 'مسودة',
        _ => value ?? '',
      };

  static String reportReason(String? value) => switch (value) {
        'scam' => 'نصب أو احتيال',
        'wrong_description' => 'وصف غير مطابق',
        'prohibited_item' => 'منتج ممنوع',
        'harassment' => 'إساءة أو مضايقة',
        'other' => 'سبب آخر',
        _ => value ?? '',
      };

  static String reportStatus(String? value) => switch (value) {
        'open' => 'مفتوح',
        'under_review' => 'قيد المراجعة',
        'resolved' => 'تم الحل',
        'rejected' => 'مرفوض',
        _ => value ?? '',
      };

  static String claimReason(String? value) => switch (value) {
        'not_as_photographed' => 'غير مطابق للصور',
        'quality_mismatch' => 'اختلاف الجودة أو الحالة',
        'agreement_mismatch' => 'مخالفة الاتفاق',
        'other' => 'سبب آخر',
        _ => value ?? '',
      };

  static String claimStatus(String? value) => switch (value) {
        'open' => 'مفتوحة',
        'under_review' => 'قيد المراجعة',
        'upheld' => 'مقبولة لصالح المشتري',
        'rejected' => 'مرفوضة',
        'resolved' => 'محسومة',
        _ => value ?? '',
      };
}
