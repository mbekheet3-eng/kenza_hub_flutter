/// Cleans an address generated from a map point (reverse geocoding) so it
/// reads like an address a person would write: no plus codes, no repeated
/// segments, and no implausible building numbers.
library;

final _plusCode = RegExp(r'\b[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{2,3}\b',
    caseSensitive: false);
final _postalCode = RegExp(r'^\d{5}$');
final _leadingNumber = RegExp(r'^(\d{1,7})\s+(.+)$');

String _normalizeDigits(String value) {
  const arabicIndic = '٠١٢٣٤٥٦٧٨٩';
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    final index = arabicIndic.indexOf(char);
    buffer.write(index >= 0 ? '$index' : char);
  }
  return buffer.toString();
}

String _cleanSegment(String raw) {
  var segment = _normalizeDigits(raw)
      .replaceAll(_plusCode, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  segment = segment.replaceAll(RegExp(r'^[,،\s-]+|[,،\s-]+$'), '').trim();
  if (_postalCode.hasMatch(segment)) return '';
  // Drop an implausible trailing number (plot ID) as well, e.g.
  // "محافظة القاهرة 4211182" -> "محافظة القاهرة".
  final trailing = RegExp(r'^(.+?)\s+(\d{5,7})$').firstMatch(segment);
  if (trailing != null && !_plausibleBuildingNumber(trailing.group(2)!)) {
    segment = trailing.group(1)!.trim();
  }
  return segment;
}

/// A building number is plausible when it is 1-4 digits and not zero.
/// Reverse geocoders sometimes return plot IDs or years instead.
bool _plausibleBuildingNumber(String value) {
  final number = int.tryParse(_normalizeDigits(value.trim()));
  return number != null && number >= 1 && number <= 9999;
}

String _cleanStreet(String? street, String? thoroughfare, String? building) {
  var value = _cleanSegment(street ?? '');
  final road = _cleanSegment(thoroughfare ?? '');

  // Prefer the plain road name when the street field is only a plus code
  // or repeats the road with extra noise.
  if (value.isEmpty) value = road;

  final leading = _leadingNumber.firstMatch(value);
  if (leading != null) {
    final number = leading.group(1)!;
    final rest = leading.group(2)!.trim();
    // Drop an implausible leading number (plot ID / year), keep the road.
    value = _plausibleBuildingNumber(number) ? '$number $rest' : rest;
  } else if (building != null &&
      _plausibleBuildingNumber(building) &&
      value.isNotEmpty &&
      !value.startsWith('${building.trim()} ')) {
    value = '${building.trim()} $value';
  }
  return value;
}

/// Builds the cleaned address from reverse-geocoding placemark fields.
/// Returns an empty list when nothing readable remains.
List<String> cleanGeneratedAddressParts({
  String? street,
  String? thoroughfare,
  String? subThoroughfare,
  String? subLocality,
  String? locality,
  String? administrativeArea,
  String? country,
}) {
  final rawParts = <String>[
    _cleanStreet(street, thoroughfare, subThoroughfare),
    _cleanSegment(subLocality ?? ''),
    _cleanSegment(locality ?? ''),
    _cleanSegment(administrativeArea ?? ''),
    _cleanSegment(country ?? ''),
  ];

  final seen = <String>{};
  final parts = <String>[];
  for (final raw in rawParts) {
    // A single field can itself contain repeated comma segments.
    for (final piece in raw.split(RegExp(r'[,،]'))) {
      final segment = _cleanSegment(piece);
      if (segment.isEmpty) continue;
      // The country adds nothing inside Egypt and often repeats.
      if (segment == 'مصر' || segment.toLowerCase() == 'egypt') continue;
      final key = segment.toLowerCase();
      if (!seen.add(key)) continue;
      // Skip a segment already contained in a kept segment, and drop a
      // kept segment that the new one fully contains with more detail.
      if (parts.any((kept) => kept.toLowerCase().contains(key))) continue;
      parts.removeWhere((kept) => key.contains(kept.toLowerCase()));
      parts.add(segment);
    }
  }
  return parts;
}
