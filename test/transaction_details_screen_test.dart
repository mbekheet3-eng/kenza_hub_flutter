import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/l10n/app_strings.dart';
import 'package:kenza_hub_marketplace/l10n/kenza_localizations.dart';
import 'package:kenza_hub_marketplace/screens/transaction_details_screen.dart';

void main() {
  testWidgets('localizes transaction details in Arabic, English and French',
      (tester) async {
    const cases = <({Locale locale, String title, String status, String role})>[
      (locale: Locale('ar'), title: 'تفاصيل الطلب', status: 'منتهي الصلاحية', role: 'المشتري'),
      (locale: Locale('en'), title: 'Order details', status: 'Expired', role: 'Buyer'),
      (locale: Locale('fr'), title: 'Détails de la commande', status: 'Expirée', role: 'Acheteur'),
    ];

    for (final item in cases) {
      await tester.pumpWidget(
        MaterialApp(
          locale: item.locale,
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: KenzaLocalizations.delegates,
          home: TransactionDetailsScreen(
            transaction: {
              'buyer_id': 'buyer-1',
              'status': 'expired',
              'agreed_price': 125,
              'created_at': '2026-12-01T10:00:00Z',
              'products': {'title': 'Test product'},
            },
            isOffer: false,
            currentUserId: 'buyer-1',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(item.title), findsOneWidget);
      expect(find.text(item.status), findsOneWidget);
      expect(find.text(item.role), findsOneWidget);
    }
  });

  testWidgets('localizes offer details labels in French', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('fr'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: KenzaLocalizations.delegates,
        home: TransactionDetailsScreen(
          transaction: {
            'buyer_id': 'buyer-1',
            'status': 'pending',
            'offered_price': 125,
            'created_at': '2026-12-01T10:00:00Z',
            'message': 'Is this available?',
            'products': {'title': 'Test product'},
          },
          isOffer: true,
          currentUserId: 'buyer-1',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Détails de l’offre'), findsOneWidget);
    expect(find.text('Message de l’offre'), findsOneWidget);
    expect(find.text('Votre rôle'), findsOneWidget);
  });
}
