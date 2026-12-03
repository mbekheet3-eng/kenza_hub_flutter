import '../l10n/app_strings.dart';

/// Human relative time ("منذ 6 ساعات" / "6 hours ago") for listing meta lines.
///
/// Arabic plural forms: 1 singular, 2 dual, 3-10 plural, 11+ singular.
String formatRelativeTime(DateTime dateTime, AppStrings strings) {
  final diff = DateTime.now().difference(dateTime.toLocal());
  if (diff.isNegative || diff.inMinutes < 1) return strings.timeJustNow;
  if (diff.inMinutes < 60) return _minutes(diff.inMinutes, strings);
  if (diff.inHours < 24) return _hours(diff.inHours, strings);
  if (diff.inDays < 30) return _days(diff.inDays, strings);
  return strings.timeLongAgo;
}

String _minutes(int count, AppStrings strings) {
  if (count == 1) return strings.timeOneMinuteAgo;
  if (count == 2) return strings.timeTwoMinutesAgo;
  if (count <= 10) return strings.timeMinutesAgo(count);
  return strings.timeMinutesAgoMany(count);
}

String _hours(int count, AppStrings strings) {
  if (count == 1) return strings.timeOneHourAgo;
  if (count == 2) return strings.timeTwoHoursAgo;
  if (count <= 10) return strings.timeHoursAgo(count);
  return strings.timeHoursAgoMany(count);
}

String _days(int count, AppStrings strings) {
  if (count == 1) return strings.timeOneDayAgo;
  if (count == 2) return strings.timeTwoDaysAgo;
  if (count <= 10) return strings.timeDaysAgo(count);
  return strings.timeDaysAgoMany(count);
}
