import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'config/app_environment.dart';
import 'config/app_locale.dart';
import 'config/feature_flags.dart';
import 'l10n/app_strings.dart';
import 'l10n/kenza_localizations.dart';
import 'services/auth_service.dart';
import 'services/push_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const appEnvironment = AppEnvironment.name;

  // Firebase is configured only for the production Android app. TEST must
  // never initialize the production Firebase project or send its analytics/FCM.

  // Best-effort: if Firebase fails to start, the app still continues and
  // every feature flag stays off; Supabase init below is unaffected.
  final List<NavigatorObserver> analyticsObservers = <NavigatorObserver>[];
  if (appEnvironment == 'prod' &&
      defaultTargetPlatform == TargetPlatform.android) {
    try {
      await Firebase.initializeApp();
      // Analytics collection is automatic once the plugin is linked; the
      // observer below adds per-screen screen_view events for pushed
      // routes. No custom events are logged and no user id is ever set.
      analyticsObservers.add(
        FirebaseAnalyticsObserver(analytics: FirebaseAnalytics.instance),
      );
      FirebaseMessaging.onBackgroundMessage(
        firebaseMessagingBackgroundHandler,
      );
      // Remote Config flags: best-effort, never throws, never blocks the
      // rest of startup. Offline or failed fetch leaves all flags false.
      await FeatureFlags.initialize();
    } catch (error, stackTrace) {
      debugPrint('Firebase initialization failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  if (supabaseUrl.isEmpty ||
      supabasePublishableKey.isEmpty ||
      !AppEnvironment.isAllowedSupabaseUrl(
        supabaseUrl,
        environment: appEnvironment,
      ) ||
      !AppEnvironment.isAllowedAuthRedirectUrl(
        AppEnvironment.authRedirectUrl,
        environment: appEnvironment,
      )) {
    runApp(const MissingConfigurationApp());
    return;
  }

  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabasePublishableKey,
  );

  // Listen before showing the splash screen so password-recovery deep links
  // are not missed while the splash screen is visible.
  AuthService.initializeRecoveryListener();

  await PushNotificationService.instance.initialize();
  await AppLocale.initialize();

  runApp(KenzaHubApp(navigatorObservers: analyticsObservers));
}

class MissingConfigurationApp extends StatelessWidget {
  const MissingConfigurationApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: KenzaLocalizations.delegates,
      supportedLocales: AppStrings.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                AppStrings.of(context)!.missingConfigurationMessage,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
