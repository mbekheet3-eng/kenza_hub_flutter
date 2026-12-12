import '../l10n/app_strings.dart';

/// Human time-left for auction screens, e.g. "ساعتان و١٤ دقيقة" style
/// parts joined in the current language ("2 ساعة 14 دقيقة" in Arabic,
/// "2 h 14 min" otherwise). Shared by the auctions list, the product
/// page overlay and the auction panel so they never disagree.
String formatAuctionTimeLeft(
  Duration left, {
  required AppStrings strings,
  required String languageCode,
}) {
  if (left <= Duration.zero) return strings.auctionEndedLabel;
  final days = left.inDays;
  final hours = left.inHours % 24;
  final minutes = left.inMinutes % 60;
  final seconds = left.inSeconds % 60;
  final parts = <String>[
    if (days > 0) strings.auctionDurationDays(days),
    if (hours > 0 || days > 0)
      '$hours ${languageCode == 'ar' ? 'ساعة' : 'h'}',
    '$minutes ${languageCode == 'ar' ? 'دقيقة' : 'min'}',
    if (days == 0 && hours == 0)
      '$seconds ${languageCode == 'ar' ? 'ثانية' : 's'}',
  ];
  return parts.join(' ');
}
