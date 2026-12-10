import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/utils/message_date.dart';

void main() {
  final now = DateTime(2026, 12, 10, 21, 0);
  test('today shows time, yesterday shows أمس, older full date', () {
    expect(formatMessageDate(DateTime(2026, 12, 10, 15, 5), 'ar', now: now),
        '3:05 م');
    expect(formatMessageDate(DateTime(2026, 12, 9, 15, 5), 'ar', now: now),
        'أمس');
    expect(formatMessageDate(DateTime(2025, 11, 28, 15, 5), 'ar', now: now),
        '28 نوفمبر 2025');
  });
}
