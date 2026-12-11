import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'config/app_environment.dart';
import 'config/app_locale.dart';
import 'config/feature_flags.dart';
import 'l10n/app_strings.dart';
import 'l10n/kenza_localizations.dart';
import 'services/auth_service.dart';
import 'services/deep_link_service.dart';
import 'services/push_notification_service.dart';

/// True only after Firebase initialized successfully in PROD. Crash
/// reporting must never touch Crashlytics before that (TEST builds never
/// initialize the production Firebase project at all).
bool _crashlyticsReady = false;

void main() {
  // Zone guard: uncaught async errors anywhere in startup/app are logged
  // and, in PROD, reported as fatal Crashlytics errors instead of dying
  // silently. The app itself is unchanged (_bootstrap is the old main).
  runZonedGuarded(
    () async {
      await _bootstrap();
    },
    (error, stackTrace) {
      debugPrint('Uncaught zone error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (_crashlyticsReady) {
        FirebaseCrashlytics.instance
            .recordError(error, stackTrace, fatal: true);
      }
    },
  );
}

Future<void> _bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  // White status/navigation bars with dark icons, matching the app
  // background instead of the default grey system bar.
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.white,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  const appEnvironment = AppEnvironment.name;
  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  // Reject cross-environment configuration before initializing any backend
  // SDK, including Firebase, so a misconfigured TEST build cannot touch PROD.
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

  // Firebase is configured only for the production Android app. TEST must
  // never initialize the production Firebase project or send its analytics/FCM.
  final List<NavigatorObserver> analyticsObservers = <NavigatorObserver>[];
  if (appEnvironment == 'prod' &&
      defaultTargetPlatform == TargetPlatform.android) {
    try {
      await Firebase.initializeApp();
      // Crash monitoring (PROD Android only, same gate as Analytics/FCM):
      // framework errors and platform-dispatcher errors go to Crashlytics;
      // the zone guard in main() covers uncaught async errors.
      await FirebaseCrashlytics.instance
          .setCrashlyticsCollectionEnabled(true);
      FlutterError.onError =
          FirebaseCrashlytics.instance.recordFlutterFatalError;
      PlatformDispatcher.instance.onError = (error, stackTrace) {
        FirebaseCrashlytics.instance
            .recordError(error, stackTrace, fatal: true);
        return true;
      };
      _crashlyticsReady = true;
      analyticsObservers.add(
        FirebaseAnalyticsObserver(analytics: FirebaseAnalytics.instance),
      );
      FirebaseMessaging.onBackgroundMessage(
        firebaseMessagingBackgroundHandler,
      );
    } catch (error, stackTrace) {
      debugPrint('Firebase initialization failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  // Feature flags initialize in every environment. In TEST this never
  // touches Firebase/Remote Config (see FeatureFlags.initialize); in PROD
  // it runs after the Firebase attempt above, exactly as before.
  await FeatureFlags.initialize();

  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabasePublishableKey,
  );

  // Listen before showing the splash screen so password-recovery deep links
  // are not missed while the splash screen is visible.
  AuthService.initializeRecoveryListener();

  await DeepLinkService.initialize();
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
