import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/services/admin_dashboard_service.dart';

void main() {
  test('admin labels cover suspension, reports and claims', () {
    expect(AdminLabels.accountStatus('suspended'), 'محظور من الإدارة');
    expect(AdminLabels.accountStatus('frozen'), 'مجمّد ذاتيًا');
    expect(AdminLabels.productStatus('archived'), 'مؤرشف');
    expect(AdminLabels.reportReason('scam'), 'نصب أو احتيال');
    expect(AdminLabels.reportStatus('open'), 'مفتوح');
    expect(AdminLabels.claimReason('not_as_photographed'),
        'غير مطابق للصور');
    expect(AdminLabels.claimStatus('upheld'), 'مقبولة لصالح المشتري');
    expect(AdminLabels.accountStatus('unknown_value'), 'unknown_value');
  });
}
