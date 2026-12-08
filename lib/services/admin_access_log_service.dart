import 'package:supabase_flutter/supabase_flutter.dart';

/// Records an admin/support view or export of a member's data.
///
/// Backed by the `log_admin_user_data_access` RPC in migration
/// 20261208190000, which rejects non-admin callers server-side. Call this
/// from any admin path before showing or exporting member data.
class AdminAccessLogService {
  AdminAccessLogService([SupabaseClient? client])
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<void> logAccess({
    required String subjectUserId,
    required String action, // 'view' or 'export'
    required String reason,
  }) async {
    await _client.rpc(
      'log_admin_user_data_access',
      params: {
        'p_subject_user_id': subjectUserId,
        'p_action': action,
        'p_reason': reason,
      },
    );
  }
}
