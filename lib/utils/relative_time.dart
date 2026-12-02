import '../l10n/app_strings.dart';

String formatRelativeTime(DateTime dateTime, AppStrings strings) {
  final diff = DateTime.now().difference(dateTime.toLocal());
  if (diff.isNegative || diff.inMinutes < 1) return strings.timeJustNow;
  if (diff.inMinutes < 60) return _minutes(diff.inMinutes, strings);
  if (diff.inHours < 24) return _hours(diff.inHours, strings);
  if (diff.inDays < 30) return _days(diff.inDays, strings);
  return strings.timeLongAgo;
}
String _minutes(int n, AppStrings s) => n == 1 ? s.timeOneMinuteAgo : n == 2 ? s.timeTwoMinutesAgo : n <= 10 ? s.timeMinutesAgo(n) : s.timeMinutesAgoMany(n);
String _hours(int n, AppStrings s) => n == 1 ? s.timeOneHourAgo : n == 2 ? s.timeTwoHoursAgo : n <= 10 ? s.timeHoursAgo(n) : s.timeHoursAgoMany(n);
String _days(int n, AppStrings s) => n == 1 ? s.timeOneDayAgo : n == 2 ? s.timeTwoDaysAgo : n <= 10 ? s.timeDaysAgo(n) : s.timeDaysAgoMany(n);
