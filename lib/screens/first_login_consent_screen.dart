import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../config/app_environment.dart';
import '../data/privacy_policy_ar.dart';
import 'privacy_policy_screen.dart';

/// Blocking first-login consent for OAuth and existing users who have no
/// stored privacy consent yet. Shown once; completion is recorded server-side.
class FirstLoginConsentScreen extends StatefulWidget {
  const FirstLoginConsentScreen({super.key, required this.onCompleted});

  final VoidCallback onCompleted;

  @override
  State<FirstLoginConsentScreen> createState() => _FirstLoginConsentScreenState();
}

class _FirstLoginConsentScreenState extends State<FirstLoginConsentScreen> {
  bool _privacy = false;
  bool _marketing = false;
  bool _saving = false;
  DateTime? _dateOfBirth;
  String? _error;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year - 25),
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (picked != null && mounted) setState(() => _dateOfBirth = picked);
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_privacy || _dateOfBirth == null) {
      setState(() => _error = 'من فضلك وافق على سياسة الخصوصية واختر تاريخ ميلادك.');
      return;
    }
    final dob = _dateOfBirth!;
    final now = DateTime.now();
    final adult = DateTime(dob.year + 18, dob.month, dob.day).isBefore(now) ||
        DateTime(dob.year + 18, dob.month, dob.day).isAtSameMomentAs(DateTime(now.year, now.month, now.day));
    if (!adult) {
      setState(() => _error = 'يجب أن يكون عمرك ١٨ سنة أو أكثر لإنشاء حساب، أو الحصول على موافقة ولي الأمر.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Supabase.instance.client.rpc('complete_first_login_consent', params: {
        'p_date_of_birth': dob.toIso8601String().split('T').first,
        'p_policy_version': PrivacyPolicyAr.version,
        'p_app_version': AppEnvironment.appVersion,
        'p_marketing_consent': _marketing,
      });
      widget.onCompleted();
    } catch (error) {
      if (mounted) setState(() => _error = 'تعذر حفظ موافقتك الآن. حاول مرة أخرى.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dob = _dateOfBirth;
    return Scaffold(
      appBar: AppBar(title: const Text('قبل ما تكمل'), automaticallyImplyLeading: false),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text('خطوة واحدة لحماية بياناتك.', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 20),
            CheckboxListTile(
              value: _privacy,
              onChanged: _saving ? null : (v) => setState(() => _privacy = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'أوافق على سياسة الخصوصية، وأفهم أن كنزا تستخدم بياناتي لتشغيل حسابي وطلباتي، وأن الدفع يتم عن طريق مزود دفع إلكتروني آمن.',
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PrivacyPolicyScreen()),
                ),
                child: const Text('قراءة سياسة الخصوصية'),
              ),
            ),
            const SizedBox(height: 12),
            const Text('تاريخ الميلاد'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _saving ? null : _pickDate,
              icon: const Icon(Icons.calendar_month, color: AppColors.secondary),
              label: Text(dob == null
                  ? 'اختر تاريخ الميلاد'
                  : '${dob.year}/${dob.month}/${dob.day}'),
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              value: _marketing,
              onChanged: _saving ? null : (v) => setState(() => _marketing = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: const Text('أوافق على الرسائل التسويقية (اختياري)'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _submit,
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
              child: _saving
                  ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('موافق ومتابعة'),
            ),
          ],
        ),
      ),
    );
  }
}
