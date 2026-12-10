/// Short, unambiguous date label for message/notification lists:
/// time for today, "yesterday" for yesterday, otherwise a full
/// "28 نوفمبر 2025" style date that never truncates into ambiguity.
String formatMessageDate(DateTime date, String languageCode, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final day = DateTime(date.year, date.month, date.day);
  final today = DateTime(reference.year, reference.month, reference.day);
  final diff = today.difference(day).inDays;

  if (diff == 0) {
    final hour24 = date.hour;
    final minute = date.minute.toString().padLeft(2, '0');
    if (languageCode == 'ar') {
      final period = hour24 < 12 ? 'ص' : 'م';
      var hour = hour24 % 12;
      if (hour == 0) hour = 12;
      return '$hour:$minute $period';
    }
    return '${hour24.toString().padLeft(2, '0')}:$minute';
  }
  if (diff == 1) {
    return languageCode == 'ar'
        ? 'أمس'
        : languageCode == 'fr'
            ? 'Hier'
            : 'Yesterday';
  }
  const monthsAr = [
    'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
    'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
  ];
  const monthsEn = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  const monthsFr = [
    'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
    'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
  ];
  final months = languageCode == 'ar'
      ? monthsAr
      : languageCode == 'fr'
          ? monthsFr
          : monthsEn;
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}
