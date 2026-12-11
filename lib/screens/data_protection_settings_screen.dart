import 'package:material_ui/material_ui.dart';
import '../utils/friendly_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_environment.dart';
import '../data/privacy_policy_ar.dart';
import '../services/auth_service.dart';
import 'privacy_policy_screen.dart';

class DataProtectionSettingsScreen extends StatefulWidget {
  const DataProtectionSettingsScreen({super.key});

  @override
  State<DataProtectionSettingsScreen> createState() => _DataProtectionSettingsScreenState();
}

class _DataProtectionSettingsScreenState extends State<DataProtectionSettingsScreen> {
  bool _loading = true;
  bool _marketingAccepted = false;
  bool _privacyAccepted = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) throw StateError('Authentication required');
      final rows = await Supabase.instance.client
          .from('user_consents')
          .select('consent_type,withdrawn_at')
          .eq('user_id', user.id)
          .order('accepted_at', ascending: false);
      var privacy = false;
      var marketing = false;
      var privacySeen = false;
      var marketingSeen = false;
      for (final row in rows) {
        if (row['consent_type'] == 'privacy' && !privacySeen) {
          privacy = row['withdrawn_at'] == null;
          privacySeen = true;
        }
        if (row['consent_type'] == 'marketing' && !marketingSeen) {
          marketing = row['withdrawn_at'] == null;
          marketingSeen = true;
        }
      }
      if (mounted) setState(() {
        _privacyAccepted = privacy;
        _marketingAccepted = marketing;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, Localizations.localeOf(context).languageCode));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setMarketing(bool accepted) async {
    if (_busy || accepted == _marketingAccepted) return;
    setState(() => _busy = true);
    try {
      if (accepted) {
        await Supabase.instance.client.rpc(
          'grant_marketing_consent',
          params: {
            'p_policy_version': PrivacyPolicyAr.version,
            'p_app_version': AppEnvironment.appVersion,
          },
        );
      } else {
        await Supabase.instance.client.rpc('withdraw_marketing_consent');
      }
      if (mounted) setState(() => _marketingAccepted = accepted);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, Localizations.localeOf(context).languageCode));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestDeletion() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('طلب حذف الحساب'),
        content: const SingleChildScrollView(
          child: Text(
            'قبل التأكيد، راجع ما يلي:\n\n'
            'سيُطلب حذف بيانات الملف الشخصي وصور الحساب ورموز الأجهزة وسجلات الموافقة التي لا يلزم الاحتفاظ بها كدليل. وستُراجع إمكانية حذف محتوى المحادثات وفق ارتباطه بالطلبات.\n\n'
            'قد تُخفى بيانات الاسم ووسائل الاتصال من الطلبات السابقة أو تُستبدل بمعرّف مرجعي مع الإبقاء على سجل الطلب.\n\n'
            'مسودة الاحتفاظ: قد تُحفظ سجلات الطلبات والفواتير لمدة خمس سنوات لأغراض محاسبية أو ضريبية. يجب اعتماد هذه المدة وسببها من المالك ومراجعتهما قانونياً قبل تطبيق الحذف.\n\n'
            'سيؤدي إرسال الطلب إلى إخفاء إعلاناتك وتعطيل رموز الإشعارات وبدء مراجعة طلب الحذف. لا يتم حذف البيانات التاريخية تلقائياً عند إرسال الطلب.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد طلب الحذف')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() { _busy = true; _error = null; });
    try {
      final response = await Supabase.instance.client.functions.invoke('request-account-deletion');
      await AuthService().signOut();
      final result = response.data is Map ? response.data as Map : const {};
      final signInBlockPending = result['sign_in_block_pending'] == true;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(signInBlockPending
              ? 'تم تسجيل الطلب، لكن حظر تسجيل الدخول يحتاج إلى استكمال إداري.'
              : 'تم تسجيل طلب حذف الحساب وحظر تسجيل الدخول.')),
        );
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, Localizations.localeOf(context).languageCode));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('الخصوصية وحماية البيانات')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  ListTile(
                    title: const Text('سياسة الخصوصية'),
                    subtitle: Text('الإصدار ${PrivacyPolicyAr.version}'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PrivacyPolicyScreen())),
                  ),
                  const Divider(),
                  SwitchListTile(
                    value: _privacyAccepted,
                    onChanged: null,
                    title: const Text('موافقة سياسة الخصوصية'),
                    subtitle: const Text('الموافقة المطلوبة عند إنشاء الحساب.'),
                  ),
                  SwitchListTile(
                    value: _marketingAccepted,
                    onChanged: _busy ? null : _setMarketing,
                    title: const Text('الرسائل والعروض التسويقية'),
                    subtitle: const Text('يمكنك سحب هذه الموافقة في أي وقت.'),
                  ),
                  const SizedBox(height: 20),
                  const Text('طلب حذف الحساب', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                  const SizedBox(height: 8),
                  const Text('راجع تفاصيل البيانات التي سيُطلب حذفها أو إخفاؤها والبيانات التي قد يلزم الاحتفاظ بها قبل إرسال الطلب.'),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: _busy ? null : _requestDeletion,
                    child: const Text('بدء طلب حذف الحساب'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ],
              ),
      ),
    );
  }
}
