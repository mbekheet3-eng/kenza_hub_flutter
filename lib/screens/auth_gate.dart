import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_strings.dart';
import '../services/auth_service.dart';
import 'email_confirmation_success_screen.dart';
import 'first_login_consent_screen.dart';
import 'gender_onboarding_screen.dart';
import 'main_navigation_screen.dart';
import 'password_recovery_screen.dart';
import 'welcome_screen.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final AuthService _auth = AuthService();
  bool _clearingConfirmationNotice = false;

  // False until the persisted recovery flag has been read. While it is
  // unknown and a session exists, show a loader instead of flashing the
  // normal home screen for what may be a recovery session. The live
  // AuthService flag decides afterwards, so clearing it (password
  // updated / signed out) leaves the recovery screen immediately.
  bool _recoveryFlagLoaded = false;

  @override
  void initState() {
    super.initState();
    () async {
      try {
        await AuthService.loadPasswordRecoveryPending();
      } catch (_) {
        // Unreadable preferences must not block entry forever.
      }
      if (mounted) setState(() => _recoveryFlagLoaded = true);
    }();
  }

  Future<void> _continueAfterEmailConfirmation() async {
    if (_clearingConfirmationNotice) return;
    setState(() => _clearingConfirmationNotice = true);
    try {
      await _auth.dismissEmailConfirmationNotice();
    } finally {
      if (mounted) setState(() => _clearingConfirmationNotice = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: _auth.authChanges,
      builder: (context, snapshot) {
        final user = _auth.currentUser;
        if (!_recoveryFlagLoaded && user != null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (user != null &&
            (AuthService.isPasswordRecoveryPending ||
                snapshot.data?.event == AuthChangeEvent.passwordRecovery)) {
          return const PasswordRecoveryScreen();
        }

        if (user == null) return const WelcomeScreen();

        if (user.userMetadata?['signup_confirmation_pending'] == true) {
          return EmailConfirmationSuccessScreen(
            onContinue: _continueAfterEmailConfirmation,
            busy: _clearingConfirmationNotice,
          );
        }

        return _MemberGenderGate(key: ValueKey(user.id), userId: user.id);
      },
    );
  }
}

class _MemberGenderGate extends StatefulWidget {
  const _MemberGenderGate({super.key, required this.userId});

  final String userId;

  @override
  State<_MemberGenderGate> createState() => _MemberGenderGateState();
}

class _MemberGenderGateState extends State<_MemberGenderGate> {
  late Future<({String? gender, bool consented, bool frozen, bool suspended})> _state;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _state = () async {
      final client = Supabase.instance.client;
      final profile = await client
          .from('profiles')
          .select('gender, adult_confirmed, date_of_birth, account_status')
          .eq('id', widget.userId)
          .maybeSingle();
      final consent = await client
          .from('user_consents')
          .select('id')
          .eq('user_id', widget.userId)
          .eq('consent_type', 'privacy')
          .isFilter('withdrawn_at', null)
          .limit(1)
          .maybeSingle();
      final consented = consent != null &&
          profile?['adult_confirmed'] == true &&
          profile?['date_of_birth'] != null;
      return (gender: profile?['gender'] as String?, consented: consented, frozen: profile?['account_status'] == 'frozen', suspended: profile?['account_status'] == 'suspended');
    }();
  }

  void _completed() {
    setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<({String? gender, bool consented, bool frozen, bool suspended})>(
      future: _state,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(AppStrings.of(context)!.accountDataLoadFailed),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _completed, child: const Text('إعادة المحاولة')),
                  TextButton(
                    onPressed: () => Supabase.instance.client.auth.signOut(),
                    child: const Text('تسجيل الخروج'),
                  ),
                ]),
              ),
            ),
          );
        }
        if (snapshot.data?.suspended == true) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.block_outlined, size: 48),
                  const SizedBox(height: 16),
                  const Text('تم إيقاف حسابك', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  const Text('أوقفت إدارة كنزا هذا الحساب مؤقتًا. للاستفسار تواصل معنا على info@kenzahub.com', textAlign: TextAlign.center),
                  const SizedBox(height: 20),
                  TextButton(
                    onPressed: () => Supabase.instance.client.auth.signOut(),
                    child: const Text('تسجيل الخروج'),
                  ),
                ]),
              ),
            ),
          );
        }
        if (snapshot.data?.frozen == true) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.ac_unit_outlined, size: 48),
                  const SizedBox(height: 16),
                  const Text('حسابك مجمّد مؤقتًا', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  const Text('حسابك ومنتجاتك مخفيان حاليًا. يمكنك إلغاء التجميد الآن.', textAlign: TextAlign.center),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () async {
                      await Supabase.instance.client.rpc('unfreeze_my_account');
                      _completed();
                    },
                    child: const Text('إلغاء تجميد الحساب'),
                  ),
                  TextButton(
                    onPressed: () => Supabase.instance.client.auth.signOut(),
                    child: const Text('تسجيل الخروج'),
                  ),
                ]),
              ),
            ),
          );
        }
        if (snapshot.data?.consented != true) {
          return FirstLoginConsentScreen(onCompleted: _completed);
        }
        if (snapshot.data?.gender != 'male' && snapshot.data?.gender != 'female') {
          return GenderOnboardingScreen(onCompleted: _completed);
        }
        return const MainNavigationScreen();
      },
    );
  }
}
