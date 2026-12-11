import 'package:material_ui/material_ui.dart';
import '../widgets/kenza_logo.dart';
import '../l10n/app_strings.dart';

class AboutKenzaScreen extends StatelessWidget {
  const AboutKenzaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(s.aboutTitle)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const KenzaLogo(width: 56, height: 56),
                ),
                const SizedBox(height: 18),
                Text(s.brandName, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(s.brandTagline, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Text(s.brandSubtitle, style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.7)),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _section(s.ideaTitle, s.ideaBody),
          _section(s.whatYouFindTitle, s.whatYouFindBody),
          _section(s.howItWorksTitle, s.howItWorksBody),
          _section(
            Localizations.localeOf(context).languageCode == 'ar'
                ? 'الدفع والتوصيل والحماية'
                : Localizations.localeOf(context).languageCode == 'fr'
                    ? 'Paiement, livraison et protection'
                    : 'Payment, delivery and protection',
            Localizations.localeOf(context).languageCode == 'ar'
                ? 'تظهر خيارات الدفع والتوصيل المتاحة وأي رسوم قبل تأكيد الطلب. كنزا وسيط بين البائع والمشتري، وعقد البيع بينهما. عند اختيار حماية المشتري يبقى المبلغ محميًا خلال فترة الحماية بعد تأكيد الاستلام وفق الشروط والسياسات المنشورة.'
                : Localizations.localeOf(context).languageCode == 'fr'
                    ? 'Les options de paiement et de livraison disponibles et les frais éventuels sont affichés avant la confirmation. Kenza est un intermédiaire entre vendeur et acheteur ; le contrat de vente les lie. Avec la protection acheteur, le montant reste protégé pendant la période prévue après confirmation de réception, selon les conditions publiées.'
                    : 'Available payment and delivery options and any fees are shown before you confirm an order. Kenza is an intermediary between seller and buyer; the sale contract is between them. With buyer protection, the amount stays protected during the protection period after receipt is confirmed, under the published terms and policies.',
          ),
          _section(s.missionTitle, s.missionBody),
          const SizedBox(height: 8),
          Text(s.aboutThanks, style: const TextStyle(height: 1.8, color: Color(0xFF475569))),
          const SizedBox(height: 20),
          Center(child: Text(s.copyright, style: const TextStyle(color: Colors.grey, fontSize: 12))),
        ],
      ),
    );
  }

  static Widget _section(String title, String body) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
        const SizedBox(height: 8),
        Text(body, style: const TextStyle(height: 1.8, color: Color(0xFF475569))),
      ],
    ),
  );
}
