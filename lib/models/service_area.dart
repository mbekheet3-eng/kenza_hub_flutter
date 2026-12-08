import '../data/egypt_locations.dart';

class ServiceArea {
  const ServiceArea({
    required this.id,
    required this.governorate,
    required this.city,
    required this.nameAr,
    this.nameEn,
    this.nameFr,
    this.maxRoadDistanceKm,
  });

  final String id;
  final String governorate;
  final String city;
  final String nameAr;
  final String? nameEn;
  final String? nameFr;
  final double? maxRoadDistanceKm;

  factory ServiceArea.fromMap(Map<String, dynamic> map) => ServiceArea(
        id: map['id'] as String,
        governorate: map['governorate'] as String,
        city: map['city'] as String,
        nameAr: map['name_ar'] as String,
        nameEn: map['name_en'] as String?,
        nameFr: map['name_fr'] as String?,
        maxRoadDistanceKm: (map['max_road_distance_km'] as num?)?.toDouble(),
      );

  String labelFor(String languageCode) {
    final name = languageCode == 'ar'
        ? nameAr
        : languageCode == 'fr'
            ? (nameFr?.trim().isNotEmpty == true ? nameFr! : nameEn ?? nameAr)
            : (nameEn?.trim().isNotEmpty == true ? nameEn! : nameAr);
    // Stored governorate/city values are English ('Cairo'); show the
    // Arabic city name in the Arabic UI instead of "المعادي — Cairo".
    final cityLabel = languageCode == 'ar'
        ? (EgyptLocations.arabicNameFor(city) ?? city)
        : city;
    return '$name — $cityLabel';
  }
}
