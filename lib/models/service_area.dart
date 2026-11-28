class ServiceArea {
  const ServiceArea({
    required this.id,
    required this.governorate,
    required this.city,
    required this.nameAr,
    this.nameEn,
    this.nameFr,
  });

  final String id;
  final String governorate;
  final String city;
  final String nameAr;
  final String? nameEn;
  final String? nameFr;

  factory ServiceArea.fromMap(Map<String, dynamic> map) => ServiceArea(
        id: map['id'] as String,
        governorate: map['governorate'] as String,
        city: map['city'] as String,
        nameAr: map['name_ar'] as String,
        nameEn: map['name_en'] as String?,
        nameFr: map['name_fr'] as String?,
      );

  String labelFor(String languageCode) {
    final name = languageCode == 'ar'
        ? nameAr
        : languageCode == 'fr'
            ? (nameFr?.trim().isNotEmpty == true ? nameFr! : nameEn ?? nameAr)
            : (nameEn?.trim().isNotEmpty == true ? nameEn! : nameAr);
    return '$name — $city';
  }
}
