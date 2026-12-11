/// The four seller-declared product conditions confirmed for Kanza,
/// plus the legacy `used` value that older listings still carry.
///
/// The declared condition is what the buyer sees before paying and the
/// reference a buyer-protection claim is reviewed against, so new
/// listings must pick one of the four precise values. Legacy `used`
/// stays readable (card / product page / claim) but is not selectable:
/// editing such a listing asks the seller to pick the precise state.
abstract final class ProductCondition {
  static const String newItem = 'new';
  static const String likeNew = 'like_new';
  static const String goodUsed = 'good_used';
  static const String usedWithDefect = 'used_with_defect';

  /// Legacy value from before the four states existed. Readable only.
  static const String legacyUsed = 'used';

  /// Values a seller may pick for a new or edited listing, in picker order.
  static const List<String> selectable = [
    newItem,
    likeNew,
    goodUsed,
    usedWithDefect,
  ];

  static bool isSelectable(String? value) => selectable.contains(value);

  static bool requiresDefectDetails(String? value) =>
      value == usedWithDefect;

  static String _pick(String languageCode, String ar, String en, String fr) =>
      languageCode == 'ar' ? ar : languageCode == 'fr' ? fr : en;

  /// Display label for any stored value, including legacy `used`.
  /// Returns null for null/unknown values so callers can hide the row.
  static String? label(String? value, String languageCode) {
    switch (value) {
      case newItem:
        return _pick(languageCode, 'جديد', 'New', 'Neuf');
      case likeNew:
        return _pick(languageCode, 'زي الجديد', 'Like new', 'Comme neuf');
      case goodUsed:
        return _pick(languageCode, 'مستعمل بحالة كويسة',
            'Used, in good condition', 'Occasion, bon état');
      case usedWithDefect:
        return _pick(languageCode, 'مستعمل فيه عيب', 'Used, with a defect',
            'Occasion, avec un défaut');
      case legacyUsed:
        return _pick(languageCode, 'مستعمل', 'Used', 'Occasion');
      default:
        return null;
    }
  }

  /// Short definition shown under each picker option so sellers declare
  /// the same state buyers and claim reviewers read.
  static String definition(String value, String languageCode) {
    switch (value) {
      case newItem:
        return _pick(
            languageCode,
            'لم يُستخدم من قبل، وبحالته الأصلية.',
            'Never used, in its original state.',
            'Jamais utilisé, dans son état d’origine.');
      case likeNew:
        return _pick(
            languageCode,
            'استُخدم استخدامًا بسيطًا جدًا، وبدون عيوب ظاهرة.',
            'Barely used, with no visible defects.',
            'Très peu utilisé, sans défaut visible.');
      case goodUsed:
        return _pick(
            languageCode,
            'مستعمل وبحالة كويسة، آثار استخدام بسيطة وبدون عيب مؤثر.',
            'Used and in good shape; light signs of use, no significant defect.',
            'Utilisé et en bon état ; légères traces d’usage, sans défaut important.');
      case usedWithDefect:
        return _pick(
            languageCode,
            'فيه عيب واضح — لازم تكتبه وتصوّره بوضوح ضمن صور المنتج.',
            'Has a clear defect — you must describe it and photograph it clearly among the product photos.',
            'Présente un défaut clair — décrivez-le et photographiez-le clairement parmi les photos du produit.');
      default:
        return '';
    }
  }

  static const Set<String> _noDefectPhrases = {
    'لا يوجد',
    'لايوجد',
    'لا توجد',
    'مفيش',
    'مافيش',
    'بدون عيوب',
    'none',
    'no defects',
    'no defect',
    'aucun',
    'sans défaut',
    'sans defaut',
  };

  /// For `used_with_defect` the seller must actually write the defect;
  /// "لا يوجد" / "None" style answers do not count.
  static bool hasMeaningfulDefectText(String? defects) {
    final text = (defects ?? '').trim();
    if (text.length < 3) return false;
    return !_noDefectPhrases.contains(text.toLowerCase());
  }

  /// The defect must also be photographed: at least two product photos
  /// (the item plus a clear defect shot) and the seller's explicit
  /// confirmation that one of the photos shows the defect.
  static bool defectPhotoRequirementMet({
    required int imageCount,
    required bool defectPhotoConfirmed,
  }) =>
      imageCount >= 2 && defectPhotoConfirmed;
}
