import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/friendly_error.dart';
import 'first_login_consent_screen.dart';
import 'gender_onboarding_screen.dart';

/// Deferred verification: a new member enters with email + OTP only and
/// browses freely. Name, privacy consent, date of birth (18+) and gender
/// are collected here, the first time they actually buy, sell or offer.
Future<bool> ensureProfileComplete(BuildContext context) async {
  if (await _isComplete()) return true;
  if (!context.mounted) return false;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => const CompleteProfileScreen()),
  );
  return _isComplete();
}

Future<bool> _isComplete() async {
  final client = Supabase.instance.client;
  final user = client.auth.currentUser;
  if (user == null) return false;
  try {
    final profile = await client
        .from('profiles')
        .select('display_name, gender, adult_confirmed, date_of_birth')
        .eq('id', user.id)
        .maybeSingle();
    final consent = await client
        .from('user_consents')
        .select('id')
        .eq('user_id', user.id)
        .eq('consent_type', 'privacy')
        .isFilter('withdrawn_at', null)
        .limit(1)
        .maybeSingle();
    return consent != null &&
        profile?['adult_confirmed'] == true &&
        profile?['date_of_birth'] != null &&
        (profile?['display_name'] as String?)?.trim().isNotEmpty == true &&
        (profile?['gender'] == 'male' || profile?['gender'] == 'female');
  } catch (_) {
    return false;
  }
}

class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({super.key});

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  int _step = 0; // 0 name, 1 consent+dob, 2 gender
  bool _loading = true;
  final _name = TextEditingController();
  bool _savingName = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    try {
      final profile = await client
          .from('profiles')
          .select('display_name, gender, adult_confirmed, date_of_birth')
          .eq('id', user.id)
          .maybeSingle();
      final consent = await client
          .from('user_consents')
          .select('id')
          .eq('user_id', user.id)
          .eq('consent_type', 'privacy')
          .isFilter('withdrawn_at', null)
          .limit(1)
          .maybeSingle();
      final hasName =
          (profile?['display_name'] as String?)?.trim().isNotEmpty == true;
      final consented = consent != null &&
          profile?['adult_confirmed'] == true &&
          profile?['date_of_birth'] != null;
      final hasGender =
          profile?['gender'] == 'male' || profile?['gender'] == 'female';
      if (!mounted) return;
      if (hasName && consented && hasGender) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _step = !hasName ? 0 : (!consented ? 1 : 2);
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'تعذر تحميل بيانات حسابك. حاول مرة أخرى.';
        });
      }
    }
  }

  Future<void> _saveName() async {
    final name = _name.text.trim();
    if (name.isEmpty || _savingName) {
      setState(() => _error = 'اكتب اسمك عشان نكمل.');
      return;
    }
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return;
    setState(() {
      _savingName = true;
      _error = null;
    });
    try {
      await Supabase.instance.client
          .from('profiles')
          .upsert({'id': user.id, 'display_name': name}, onConflict: 'id');
      if (mounted) setState(() => _step = 1);
    } catch (error) {
      if (mounted) {
        setState(() => _error = friendlyError(
              error,
              Localizations.localeOf(context).languageCode,
              fallback: 'تعذر حفظ الاسم الآن. حاول مرة أخرى.',
            ));
      }
    } finally {
      if (mounted) setState(() => _savingName = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_step == 1) {
      return FirstLoginConsentScreen(
        onCompleted: () => setState(() => _step = 2),
      );
    }
    if (_step == 2) {
      return GenderOnboardingScreen(
        onCompleted: () => Navigator.of(context).pop(),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('استكمال بياناتك')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'قبل أول بيع أو شراء، محتاجين نعرفك.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text('بياناتك دي للتحقق وحماية التعامل بينك وبين الطرف التاني.'),
            const SizedBox(height: 20),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'الاسم',
                prefixIcon: Icon(Icons.person_outline),
              ),
              onSubmitted: (_) => _saveName(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _savingName ? null : _saveName,
              child: _savingName
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('متابعة'),
            ),
          ],
        ),
      ),
    );
  }
}
