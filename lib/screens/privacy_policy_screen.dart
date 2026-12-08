import 'package:material_ui/material_ui.dart';

import '../data/privacy_policy_ar.dart';
import '../widgets/kenza_page_brand_header.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('سياسة الخصوصية')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const KenzaPageBrandHeader(),
            const Text(
              'توضح هذه المسودة أنواع البيانات التي يتعامل معها التطبيق وأغراض استخدامها والجهات التقنية التي قد تتلقاها. تخضع الصياغة القانونية النهائية لمراجعة واعتماد مالك المنصة.',
              style: TextStyle(height: 1.8),
            ),
            const SizedBox(height: 8),
            ...PrivacyPolicyAr.sections.map((section) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ExpansionTile(
                initiallyExpanded: true,
                title: Text(section.$1, style: const TextStyle(fontWeight: FontWeight.w700)),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                children: [Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(section.$2, style: const TextStyle(height: 1.9)),
                )],
              ),
            )),
            const SizedBox(height: 8),
            Text('إصدار السياسة: ${PrivacyPolicyAr.version}'),
          ],
        ),
      ),
    );
  }
}
