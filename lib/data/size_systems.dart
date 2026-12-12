/// Canonical size systems for Kanza.
///
/// Every product size is one value from the system of its leaf category
/// (see `systemForSlug`). Sizes are stored as plain text in
/// `products.size`; free-text sizes are legacy data only — the add-product
/// form no longer accepts them for categories that have a system.
///
/// Stored sizes may carry an optional measurements suffix appended by the
/// form, e.g. `"M (الطول 70 سم، الصدر 56 سم)"`. [baseOf] returns the
/// canonical part and [measurementsOf] the text inside the parentheses, so
/// editing a listing never drops the measurements.
///
/// Reference: `kanza-sizes-inventory.md` (goal documents). Shoe conversions
/// follow ISO/TS 19407; kids clothing sizes are the EU height-in-cm system.
class SizeSystems {
  /// Adult shoes, men and women: EU sizes with halves, 34–49.5.
  static const List<String> shoesAdult = [
    '34', '34.5', '35', '35.5', '36', '36.5', '37', '37.5',
    '38', '38.5', '39', '39.5', '40', '40.5', '41', '41.5',
    '42', '42.5', '43', '43.5', '44', '44.5', '45', '45.5',
    '46', '46.5', '47', '47.5', '48', '48.5', '49', '49.5',
  ];

  /// Kids shoes: EU sizes, 16–36.
  static const List<String> shoesKids = [
    '16', '17', '18', '19', '20', '21', '22', '23', '24', '25',
    '26', '27', '28', '29', '30', '31', '32', '33', '34', '35', '36',
  ];

  /// Men's tops (shirts, T-shirts, jackets, sportswear, sleepwear,
  /// underwear): international letters.
  static const List<String> intlMen = [
    'XS', 'S', 'M', 'L', 'XL', 'XXL', '3XL', '4XL', '5XL',
  ];

  /// Women's tops (blouses, tops, sportswear, sleepwear, underwear):
  /// international letters.
  static const List<String> intlWomen = [
    'XS', 'S', 'M', 'L', 'XL', 'XXL', '3XL', '4XL',
  ];

  /// Men's suits and formalwear: EU numeric sizes.
  static const List<String> menSuits = [
    '44', '46', '48', '50', '52', '54', '56', '58', '60',
  ];

  /// Men's trousers and jeans: waist in inches.
  static const List<String> menWaist = [
    '28', '29', '30', '31', '32', '33', '34', '35', '36',
    '37', '38', '39', '40', '41', '42', '43', '44',
  ];

  /// Women's dresses, skirts, trousers, jeans, abayas and outerwear:
  /// EU numeric sizes.
  static const List<String> womenNumeric = [
    '32', '34', '36', '38', '40', '42', '44', '46', '48', '50', '52', '54',
  ];

  /// Kids clothing, stored as compact age-range codes. The displayed labels
  /// are localized by [labelFor]; age ranges are practical seller-facing
  /// choices and are not interchangeable with EU height-in-cm numeric sizes.
  static const List<String> kidsAge = [
    '0-3M', '3-6M', '6-9M', '9-12M', '12-18M', '18-24M',
    '2-3Y', '3-4Y', '4-5Y', '5-6Y', '6-7Y', '7-8Y', '8-9Y',
    '9-10Y', '10-11Y', '11-12Y', '12-13Y', '13-14Y',
  ];

  /// Fallback suggestions for categories without a size system.
  static const List<String> oneSize = ['One size', 'Free size'];

  /// The size system for a leaf-category [slug], or `null` when the
  /// category has no sizes (free text stays allowed there).
  static List<String>? systemForSlug(String slug) {
    if (slug.startsWith('shoes-kids')) return shoesKids;
    if (slug.startsWith('shoes')) return shoesAdult;
    if (slug == 'clothes-men-suits') return menSuits;
    if (slug == 'clothes-men-trousers' ||
        slug == 'clothes-men-jeans' ||
        slug == 'clothes-men-shorts' ||
        slug == 'clothes-men-chinos' ||
        slug == 'clothes-men-joggers') {
      return menWaist;
    }
    if (slug.startsWith('clothes-men')) return intlMen;
    if (slug == 'clothes-women-dresses' ||
        slug == 'clothes-women-evening-dresses' ||
        slug == 'clothes-women-skirts' ||
        slug == 'clothes-women-shorts' ||
        slug == 'clothes-women-trousers' ||
        slug == 'clothes-women-jeans' ||
        slug == 'clothes-women-abayas' ||
        slug == 'clothes-women-outerwear' ||
        slug == 'clothes-women-jumpsuits' ||
        slug == 'clothes-women-blazers' ||
        slug == 'clothes-women-coats') {
      return womenNumeric;
    }
    if (slug.startsWith('clothes-women')) return intlWomen;
    if (slug.startsWith('clothes-kids')) return kidsAge;
    return null;
  }

  /// Canonical form of a size value. Sellers, legacy data and AI
  /// suggestions commonly write `2XL` where the system stores `XXL`
  /// (likewise `XXXL`/`3XL`); without this, a complete-looking range
  /// such as L -> 2XL was rejected as invalid and publishing stayed
  /// disabled with a misleading message.
  static String canonicalSize(String value) {
    final compact = value.trim().toUpperCase().replaceAll(' ', '');
    return _sizeAliases[compact] ?? value.trim();
  }

  static const Map<String, String> _sizeAliases = {
    'XS': 'XS', 'S': 'S', 'M': 'M', 'L': 'L', 'XL': 'XL',
    'XXL': 'XXL', '2XL': 'XXL', '2X': 'XXL',
    'XXXL': '3XL', '3XL': '3XL', '3X': '3XL',
    'XXXXL': '4XL', '4XL': '4XL', '4X': '4XL',
    'XXXXXL': '5XL', '5XL': '5XL', '5X': '5XL',
  };

  /// Every size from [from] to [to] inclusive, in system order.
  ///
  /// An empty [to] means a single size. When [system] is known both ends
  /// must belong to it and [from] must not come after [to]. Without a
  /// system, a numeric range expands in whole steps (half steps when an
  /// end has a fraction). Returns an empty list for an invalid range so
  /// the form can reject it instead of silently saving one size.
  static List<String> rangeBetween(List<String>? system, String from, String to) {
    final start = canonicalSize(from);
    final end = canonicalSize(to);
    if (start.isEmpty) return const [];
    if (end.isEmpty || end == start) return [start];
    if (system != null && system.contains(start) && system.contains(end)) {
      final a = system.indexOf(start);
      final b = system.indexOf(end);
      if (a > b) return const [];
      return system.sublist(a, b + 1);
    }
    if (system != null) return const [];
    final a = double.tryParse(start);
    final b = double.tryParse(end);
    if (a == null || b == null || b < a) return const [];
    final step = (a % 1 != 0 || b % 1 != 0) ? 0.5 : 1.0;
    final count = ((b - a) / step).round() + 1;
    if (count > 60) return const [];
    return List.generate(count, (i) {
      final value = a + i * step;
      return value == value.roundToDouble()
          ? value.toInt().toString()
          : value.toString();
    });
  }

  /// The canonical size part of a stored size: everything before an
  /// optional `" (measurements)"` suffix. `"M (الطول 70 سم)"` → `"M"`.
  static String baseOf(String stored) {
    final index = stored.indexOf(' (');
    return canonicalSize(
        index == -1 ? stored : stored.substring(0, index));
  }

  /// The measurements text inside the first `"(...)"` of a stored size,
  /// or `''` when the stored size has no suffix.
  /// `"M (الطول 70 سم)"` → `"الطول 70 سم"`.
  static String measurementsOf(String stored) {
    final start = stored.indexOf(' (');
    if (start == -1) return '';
    final end = stored.indexOf(')', start);
    if (end == -1) return '';
    return stored.substring(start + 2, end).trim();
  }

  /// Display label for a size [value] in the given language code (`ar`,
  /// `en`, `fr`). Kids age codes get a localized label; every other value
  /// is shown as stored.
  static String labelFor(String rawValue, String languageCode) {
    final value = canonicalSize(rawValue);
    if (value == 'One size' || value == 'Free size') {
      return languageCode == 'ar'
          ? 'مقاس واحد'
          : languageCode == 'fr'
              ? 'Taille unique'
              : value;
    }
    final labels = _kidsAgeLabels[value];
    if (labels == null) return value;
    if (languageCode == 'ar') return labels[0];
    if (languageCode == 'fr') return labels[2];
    return labels[1];
  }

  /// Kids age code → [Arabic, English, French] labels.
  static const Map<String, List<String>> _kidsAgeLabels = {
    '0-3M': ['0–3 شهور', '0–3 months', '0–3 mois'],
    '3-6M': ['3–6 شهور', '3–6 months', '3–6 mois'],
    '6-9M': ['6–9 شهور', '6–9 months', '6–9 mois'],
    '9-12M': ['9–12 شهر', '9–12 months', '9–12 mois'],
    '12-18M': ['12–18 شهر', '12–18 months', '12–18 mois'],
    '18-24M': ['18–24 شهر', '18–24 months', '18–24 mois'],
    '2-3Y': ['2–3 سنوات', '2–3 years', '2–3 ans'],
    '3-4Y': ['3–4 سنوات', '3–4 years', '3–4 ans'],
    '4-5Y': ['4–5 سنوات', '4–5 years', '4–5 ans'],
    '5-6Y': ['5–6 سنوات', '5–6 years', '5–6 ans'],
    '6-7Y': ['6–7 سنوات', '6–7 years', '6–7 ans'],
    '7-8Y': ['7–8 سنوات', '7–8 years', '7–8 ans'],
    '8-9Y': ['8–9 سنوات', '8–9 years', '8–9 ans'],
    '9-10Y': ['9–10 سنوات', '9–10 years', '9–10 ans'],
    '10-11Y': ['10–11 سنة', '10–11 years', '10–11 ans'],
    '11-12Y': ['11–12 سنة', '11–12 years', '11–12 ans'],
    '12-13Y': ['12–13 سنة', '12–13 years', '12–13 ans'],
    '13-14Y': ['13–14 سنة', '13–14 years', '13–14 ans'],
  };
}
