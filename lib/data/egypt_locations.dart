/// Egyptian governorates, cities and districts for the cascading
/// location selectors (governorate -> city -> district).
///
/// Why this lives in code: `service_areas` in the database is the
/// *delivery coverage* catalog, not a gazetteer. On 2026-12-08 it held
/// 7 rows (3 active, all Cairo) in both TEST and PROD, so it cannot
/// populate a general "where is this item?" picker. This dataset is
/// the picker source; `service_areas` stays the source of truth for
/// delivery eligibility (`products.service_area_id`,
/// order `service_area_id`) and active areas are merged into the
/// selector options at runtime so a newly activated area is always
/// selectable even if its district is missing here.
///
/// Coverage (honest): all 27 governorates; the major cities/centers
/// (مراكز) of each governorate; districts/areas for the capitals and
/// large cities (Cairo, Giza, Alexandria, Mansoura, Tanta, Port Said,
/// Suez, Ismailia, Aswan, Hurghada, Sharm El Sheikh, Arish and a few
/// others). Small cities have no district list yet — the district
/// step is optional and simply does not appear for them. This is a
/// curated picker list, not an official administrative register.
///
/// Stored values do not change shape:
/// - `products.location` keeps receiving one composed Arabic string,
///   e.g. "المعادي، القاهرة" or "التجمع الخامس، القاهرة الجديدة، القاهرة".
/// - `seller_public_locations` keeps receiving governorate/city/area
///   as Arabic names.
/// - `service_area_id` is only set when the chosen district matches
///   an active `service_areas` row (see [EgyptLocations.matchesServiceArea]).
class EgyptCity {
  const EgyptCity(this.nameAr, {this.nameEn, this.districts = const []});

  final String nameAr;
  final String? nameEn;
  final List<String> districts;
}

class EgyptGovernorate {
  const EgyptGovernorate(this.nameAr, this.nameEn, this.cities);

  final String nameAr;
  final String nameEn;
  final List<EgyptCity> cities;
}

/// One cascading selection. Any level may be null (location is
/// optional on the product form); a deeper level is only set when
/// the levels above it are set.
class EgyptLocationSelection {
  const EgyptLocationSelection({this.governorate, this.city, this.district});

  static const empty = EgyptLocationSelection();

  final String? governorate;
  final String? city;
  final String? district;

  bool get isEmpty => governorate == null && city == null && district == null;

  /// Composed Arabic location string for `products.location`:
  /// district, city, governorate — each part once, so a Cairo-city
  /// district reads "المعادي، القاهرة", not "المعادي، القاهرة، القاهرة".
  String compose() {
    final parts = <String>[];
    for (final part in [district, city, governorate]) {
      final value = part?.trim() ?? '';
      if (value.isEmpty) continue;
      if (parts.any(
        (p) =>
            EgyptLocations.normalizeKey(p) ==
            EgyptLocations.normalizeKey(value),
      )) {
        continue;
      }
      parts.add(value);
    }
    return parts.join('، ');
  }

  @override
  bool operator ==(Object other) =>
      other is EgyptLocationSelection &&
      other.governorate == governorate &&
      other.city == city &&
      other.district == district;

  @override
  int get hashCode => Object.hash(governorate, city, district);

  @override
  String toString() => 'EgyptLocationSelection($governorate, $city, $district)';
}

class EgyptLocations {
  EgyptLocations._();

  static const List<EgyptGovernorate> governorates = [
    EgyptGovernorate('القاهرة', 'Cairo', [
      EgyptCity(
        'القاهرة',
        nameEn: 'Cairo',
        districts: [
          'المعادي',
          'زهراء المعادي',
          'مدينة نصر',
          'مصر الجديدة',
          'النزهة',
          'عين شمس',
          'المطرية',
          'الزيتون',
          'حدائق القبة',
          'الوايلي',
          'شبرا',
          'روض الفرج',
          'الساحل',
          'الشرابية',
          'الزاوية الحمراء',
          'الأميرية',
          'المرج',
          'السلام',
          'بولاق أبو العلا',
          'وسط البلد',
          'الزمالك',
          'عابدين',
          'الأزبكية',
          'الموسكي',
          'باب الشعرية',
          'الجمالية',
          'الدرب الأحمر',
          'الخليفة',
          'السيدة زينب',
          'مصر القديمة',
          'المنيل',
          'دار السلام',
          'البساتين',
          'طرة',
          'المقطم',
        ],
      ),
      EgyptCity(
        'القاهرة الجديدة',
        nameEn: 'New Cairo',
        districts: [
          'التجمع الأول',
          'التجمع الثالث',
          'التجمع الخامس',
          'الرحاب',
          'مدينتي',
          'القطامية',
          'النرجس',
          'اللوتس',
          'الأندلس',
        ],
      ),
      EgyptCity(
        'العاصمة الإدارية الجديدة',
        nameEn: 'New Administrative Capital',
      ),
      EgyptCity(
        'حلوان',
        nameEn: 'Helwan',
        districts: ['حلوان', 'حدائق حلوان', 'المعصرة', 'وادي حوف', 'عين حلوان'],
      ),
      EgyptCity('مدينة 15 مايو', nameEn: '15th of May City'),
      EgyptCity('بدر', nameEn: 'Badr City'),
      EgyptCity('الشروق', nameEn: 'El Shorouk'),
    ]),
    EgyptGovernorate('الجيزة', 'Giza', [
      EgyptCity(
        'الجيزة',
        nameEn: 'Giza',
        districts: [
          'الدقي',
          'المهندسين',
          'العجوزة',
          'إمبابة',
          'الوراق',
          'بولاق الدكرور',
          'فيصل',
          'الهرم',
          'العمرانية',
          'الطالبية',
          'المنيب',
          'ساقية مكي',
          'حدائق الأهرام',
          'المنصورية',
          'أرض اللواء',
          'ميت عقبة',
          'الكيت كات',
        ],
      ),
      EgyptCity(
        'مدينة 6 أكتوبر',
        nameEn: '6th of October City',
        districts: [
          'الحي الأول',
          'الحي الثاني',
          'الحي الثالث',
          'الحي الرابع',
          'الحي الخامس',
          'الحي السادس',
          'الحي السابع',
          'الحي الثامن',
          'الحي التاسع',
          'الحي العاشر',
          'الحي الحادي عشر',
          'الحي الثاني عشر',
          'ابني بيتك',
          'التوسعات الشمالية',
          'حدائق أكتوبر',
        ],
      ),
      EgyptCity(
        'الشيخ زايد',
        nameEn: 'Sheikh Zayed',
        districts: [
          'الحي الأول',
          'الحي الثاني',
          'الحي الثالث',
          'الحي الرابع',
          'الحي الخامس',
          'الحي السادس',
          'الحي السابع',
          'الحي الثامن',
          'الحي التاسع',
          'الحي العاشر',
          'الحي الحادي عشر',
          'الحي الثاني عشر',
          'الحي الثالث عشر',
          'الحي السادس عشر',
          'زايد الجديدة',
        ],
      ),
      EgyptCity('أكتوبر الجديدة', nameEn: 'New October'),
      EgyptCity('العياط', nameEn: 'El Ayat'),
      EgyptCity('البدرشين', nameEn: 'El Badrasheen'),
      EgyptCity('الحوامدية', nameEn: 'El Hawamdeya'),
      EgyptCity('أوسيم', nameEn: 'Oseem'),
      EgyptCity('كرداسة', nameEn: 'Kerdasa'),
      EgyptCity('أبو النمرس', nameEn: 'Abu El Nomros'),
      EgyptCity('الصف', nameEn: 'El Saff'),
      EgyptCity('أطفيح', nameEn: 'Atfih'),
      EgyptCity('منشأة القناطر', nameEn: 'Manshaat El Kanater'),
      EgyptCity('الواحات البحرية', nameEn: 'Bahariya Oasis'),
    ]),
    EgyptGovernorate('القليوبية', 'Qalyubia', [
      EgyptCity('بنها', nameEn: 'Banha'),
      EgyptCity(
        'شبرا الخيمة',
        nameEn: 'Shubra El Kheima',
        districts: ['حي شرق', 'حي غرب', 'بهتيم', 'مسطرد'],
      ),
      EgyptCity('قليوب', nameEn: 'Qalyub'),
      EgyptCity('القناطر الخيرية', nameEn: 'El Qanater El Khayreya'),
      EgyptCity('الخانكة', nameEn: 'El Khanka'),
      EgyptCity('الخصوص', nameEn: 'El Khosous'),
      EgyptCity(
        'العبور',
        nameEn: 'Obour',
        districts: [
          'الحي الأول',
          'الحي الثاني',
          'الحي الثالث',
          'الحي الرابع',
          'الحي الخامس',
          'الحي السادس',
          'الحي السابع',
          'الحي الثامن',
          'الحي التاسع',
          'العبور الجديدة',
        ],
      ),
      EgyptCity('كفر شكر', nameEn: 'Kafr Shukr'),
      EgyptCity('طوخ', nameEn: 'Toukh'),
      EgyptCity('شبين القناطر', nameEn: 'Shebin El Qanater'),
      EgyptCity('قها', nameEn: 'Qaha'),
    ]),
    EgyptGovernorate('الإسكندرية', 'Alexandria', [
      EgyptCity(
        'الإسكندرية',
        nameEn: 'Alexandria',
        districts: [
          'سموحة',
          'سيدي جابر',
          'محرم بك',
          'العطارين',
          'المنشية',
          'الجمرك',
          'اللبان',
          'كرموز',
          'مينا البصل',
          'الدخيلة',
          'العجمي',
          'العامرية',
          'المنتزه',
          'المندرة',
          'العصافرة',
          'ميامي',
          'سيدي بشر',
          'لوران',
          'جليم',
          'سان ستيفانو',
          'رشدي',
          'بولكلي',
          'فلمنج',
          'باكوس',
          'الحضرة',
          'الشاطبي',
          'الأزاريطة',
          'كامب شيزار',
          'الإبراهيمية',
          'سبورتنج',
          'كليوباترا',
          'مصطفى كامل',
          'ستانلي',
          'أبو قير',
          'خورشيد',
          'السيوف',
          'غيط العنب',
          'القباري',
          'الورديان',
          'المكس',
          'الهانوفيل',
          'البيطاش',
          'أبو يوسف',
          'الرمل',
        ],
      ),
      EgyptCity('برج العرب الجديدة', nameEn: 'New Borg El Arab'),
    ]),
    EgyptGovernorate('البحيرة', 'Beheira', [
      EgyptCity('دمنهور', nameEn: 'Damanhour'),
      EgyptCity('كفر الدوار', nameEn: 'Kafr El Dawar'),
      EgyptCity('رشيد', nameEn: 'Rosetta'),
      EgyptCity('إدكو', nameEn: 'Edku'),
      EgyptCity('أبو حمص', nameEn: 'Abu Hummus'),
      EgyptCity('أبو المطامير', nameEn: 'Abu El Matamir'),
      EgyptCity('الدلنجات', nameEn: 'El Delengat'),
      EgyptCity('كوم حمادة', nameEn: 'Kom Hamada'),
      EgyptCity('بدر', nameEn: 'Badr'),
      EgyptCity('وادي النطرون', nameEn: 'Wadi El Natrun'),
      EgyptCity('حوش عيسى', nameEn: 'Hosh Essa'),
      EgyptCity('شبراخيت', nameEn: 'Shubrakhit'),
      EgyptCity('إيتاي البارود', nameEn: 'Itay El Barud'),
      EgyptCity('المحمودية', nameEn: 'El Mahmoudia'),
      EgyptCity('الرحمانية', nameEn: 'El Rahmaniya'),
      EgyptCity('النوبارية الجديدة', nameEn: 'New Nubaria'),
    ]),
    EgyptGovernorate('مطروح', 'Matrouh', [
      EgyptCity('مرسى مطروح', nameEn: 'Marsa Matrouh'),
      EgyptCity('العلمين', nameEn: 'El Alamein'),
      EgyptCity('الحمام', nameEn: 'El Hammam'),
      EgyptCity('الضبعة', nameEn: 'El Dabaa'),
      EgyptCity('سيدي عبد الرحمن', nameEn: 'Sidi Abdel Rahman'),
      EgyptCity('سيدي براني', nameEn: 'Sidi Barrani'),
      EgyptCity('السلوم', nameEn: 'El Salloum'),
      EgyptCity('سيوة', nameEn: 'Siwa'),
      EgyptCity('النجيلة', nameEn: 'El Negila'),
    ]),
    EgyptGovernorate('الغربية', 'Gharbia', [
      EgyptCity(
        'طنطا',
        nameEn: 'Tanta',
        districts: ['حي أول طنطا', 'حي ثان طنطا', 'سيجر', 'الاستاد', 'الجلاء'],
      ),
      EgyptCity(
        'المحلة الكبرى',
        nameEn: 'El Mahalla El Kubra',
        districts: [
          'حي أول المحلة',
          'حي ثان المحلة',
          'الشعبية',
          'الجمهورية',
          'السبع بنات',
        ],
      ),
      EgyptCity('كفر الزيات', nameEn: 'Kafr El Zayat'),
      EgyptCity('زفتى', nameEn: 'Zefta'),
      EgyptCity('السنطة', nameEn: 'El Santa'),
      EgyptCity('قطور', nameEn: 'Qutur'),
      EgyptCity('بسيون', nameEn: 'Basyoun'),
      EgyptCity('سمنود', nameEn: 'Samannoud'),
    ]),
    EgyptGovernorate('المنوفية', 'Monufia', [
      EgyptCity('شبين الكوم', nameEn: 'Shebin El Kom'),
      EgyptCity('منوف', nameEn: 'Menouf'),
      EgyptCity('أشمون', nameEn: 'Ashmoun'),
      EgyptCity('الباجور', nameEn: 'El Bagour'),
      EgyptCity('قويسنا', nameEn: 'Quesna'),
      EgyptCity('بركة السبع', nameEn: 'Birket El Sab'),
      EgyptCity('تلا', nameEn: 'Tala'),
      EgyptCity('الشهداء', nameEn: 'El Shohada'),
      EgyptCity('السادات', nameEn: 'Sadat City'),
      EgyptCity('سرس الليان', nameEn: 'Sers El Layan'),
    ]),
    EgyptGovernorate('الدقهلية', 'Dakahlia', [
      EgyptCity(
        'المنصورة',
        nameEn: 'Mansoura',
        districts: [
          'حي شرق المنصورة',
          'حي غرب المنصورة',
          'توريل',
          'جديلة',
          'قولنجيل',
          'المجزر',
          'الدراسات',
          'سندوب',
          'حي الجامعة',
        ],
      ),
      EgyptCity('طلخا', nameEn: 'Talkha'),
      EgyptCity('ميت غمر', nameEn: 'Mit Ghamr'),
      EgyptCity('دكرنس', nameEn: 'Dekernes'),
      EgyptCity('أجا', nameEn: 'Aga'),
      EgyptCity('منية النصر', nameEn: 'Menyet El Nasr'),
      EgyptCity('السنبلاوين', nameEn: 'El Senbellawein'),
      EgyptCity('بلقاس', nameEn: 'Belqas'),
      EgyptCity('شربين', nameEn: 'Sherbin'),
      EgyptCity('المطرية', nameEn: 'El Matareya'),
      EgyptCity('المنزلة', nameEn: 'El Manzala'),
      EgyptCity('الجمالية', nameEn: 'El Gamaleya'),
      EgyptCity('نبروه', nameEn: 'Nabaroh'),
      EgyptCity('تمي الأمديد', nameEn: 'Temi El Amdid'),
      EgyptCity('بني عبيد', nameEn: 'Bani Ebeid'),
      EgyptCity('ميت سلسيل', nameEn: 'Mit Salsil'),
      EgyptCity('الكردي', nameEn: 'El Kurdi'),
      EgyptCity('جمصة', nameEn: 'Gamasa'),
    ]),
    EgyptGovernorate('كفر الشيخ', 'Kafr El Sheikh', [
      EgyptCity('كفر الشيخ', nameEn: 'Kafr El Sheikh'),
      EgyptCity('دسوق', nameEn: 'Desouk'),
      EgyptCity('فوه', nameEn: 'Fuwwah'),
      EgyptCity('مطوبس', nameEn: 'Motobas'),
      EgyptCity('بيلا', nameEn: 'Biyala'),
      EgyptCity('الحامول', nameEn: 'El Hamoul'),
      EgyptCity('بلطيم', nameEn: 'Baltim'),
      EgyptCity('الرياض', nameEn: 'El Reyad'),
      EgyptCity('سيدي سالم', nameEn: 'Sidi Salem'),
      EgyptCity('قلين', nameEn: 'Qellin'),
    ]),
    EgyptGovernorate('دمياط', 'Damietta', [
      EgyptCity('دمياط', nameEn: 'Damietta'),
      EgyptCity('دمياط الجديدة', nameEn: 'New Damietta'),
      EgyptCity('رأس البر', nameEn: 'Ras El Bar'),
      EgyptCity('فارسكور', nameEn: 'Faraskour'),
      EgyptCity('الزرقا', nameEn: 'El Zarqa'),
      EgyptCity('كفر سعد', nameEn: 'Kafr Saad'),
      EgyptCity('كفر البطيخ', nameEn: 'Kafr El Batikh'),
      EgyptCity('عزبة البرج', nameEn: 'Ezbet El Borg'),
      EgyptCity('الروضة', nameEn: 'El Rawda'),
      EgyptCity('السرو', nameEn: 'El Sarw'),
    ]),
    EgyptGovernorate('بورسعيد', 'Port Said', [
      EgyptCity(
        'بورسعيد',
        nameEn: 'Port Said',
        districts: [
          'حي الشرق',
          'حي العرب',
          'حي المناخ',
          'حي الضواحي',
          'حي الزهور',
          'حي الجنوب',
        ],
      ),
      EgyptCity('بورفؤاد', nameEn: 'Port Fouad'),
    ]),
    EgyptGovernorate('الإسماعيلية', 'Ismailia', [
      EgyptCity(
        'الإسماعيلية',
        nameEn: 'Ismailia',
        districts: [
          'حي أول الإسماعيلية',
          'حي ثان الإسماعيلية',
          'حي ثالث الإسماعيلية',
          'الشيخ زايد',
          'الخامسة',
          'السابعة',
          'أرض الجمعيات',
        ],
      ),
      EgyptCity('فايد', nameEn: 'Fayed'),
      EgyptCity('القنطرة شرق', nameEn: 'Qantara Sharq'),
      EgyptCity('القنطرة غرب', nameEn: 'Qantara Gharb'),
      EgyptCity('التل الكبير', nameEn: 'El Tal El Kabir'),
      EgyptCity('أبو صوير', nameEn: 'Abu Suwir'),
      EgyptCity('القصاصين', nameEn: 'El Qassasin'),
    ]),
    EgyptGovernorate('السويس', 'Suez', [
      EgyptCity(
        'السويس',
        nameEn: 'Suez',
        districts: [
          'حي السويس',
          'حي الأربعين',
          'حي عتاقة',
          'حي فيصل',
          'حي الجناين',
          'السلام',
          'الصباح',
          'الملاحة',
        ],
      ),
      EgyptCity('العين السخنة', nameEn: 'Ain Sokhna'),
    ]),
    EgyptGovernorate('الشرقية', 'Sharqia', [
      EgyptCity('الزقازيق', nameEn: 'Zagazig'),
      EgyptCity('العاشر من رمضان', nameEn: '10th of Ramadan City'),
      EgyptCity('منيا القمح', nameEn: 'Minya El Qamh'),
      EgyptCity('بلبيس', nameEn: 'Belbeis'),
      EgyptCity('ههيا', nameEn: 'Hehia'),
      EgyptCity('أبو كبير', nameEn: 'Abu Kabir'),
      EgyptCity('فاقوس', nameEn: 'Faqous'),
      EgyptCity('الحسينية', nameEn: 'El Husseiniya'),
      EgyptCity('ديرب نجم', nameEn: 'Deirb Negm'),
      EgyptCity('الإبراهيمية', nameEn: 'El Ibrahimiya'),
      EgyptCity('كفر صقر', nameEn: 'Kafr Saqr'),
      EgyptCity('أولاد صقر', nameEn: 'Awlad Saqr'),
      EgyptCity('مشتول السوق', nameEn: 'Mashtoul El Souq'),
      EgyptCity('القرين', nameEn: 'El Qurein'),
      EgyptCity('القنايات', nameEn: 'El Qanayat'),
      EgyptCity('صان الحجر', nameEn: 'San El Hagar'),
      EgyptCity('أبو حماد', nameEn: 'Abu Hammad'),
      EgyptCity('الصالحية الجديدة', nameEn: 'New Salhia'),
    ]),
    EgyptGovernorate('الفيوم', 'Fayoum', [
      EgyptCity('الفيوم', nameEn: 'Fayoum'),
      EgyptCity('الفيوم الجديدة', nameEn: 'New Fayoum'),
      EgyptCity('سنورس', nameEn: 'Sinnuris'),
      EgyptCity('إطسا', nameEn: 'Itsa'),
      EgyptCity('طامية', nameEn: 'Tamiya'),
      EgyptCity('يوسف الصديق', nameEn: 'Youssef El Seddik'),
      EgyptCity('أبشواي', nameEn: 'Abshway'),
    ]),
    EgyptGovernorate('بني سويف', 'Beni Suef', [
      EgyptCity('بني سويف', nameEn: 'Beni Suef'),
      EgyptCity('بني سويف الجديدة', nameEn: 'New Beni Suef'),
      EgyptCity('الواسطى', nameEn: 'El Wasta'),
      EgyptCity('ناصر', nameEn: 'Nasser'),
      EgyptCity('إهناسيا', nameEn: 'Ihnasia'),
      EgyptCity('ببا', nameEn: 'Beba'),
      EgyptCity('سمسطا', nameEn: 'Samasta'),
      EgyptCity('الفشن', nameEn: 'El Fashn'),
    ]),
    EgyptGovernorate('المنيا', 'Minya', [
      EgyptCity('المنيا', nameEn: 'Minya'),
      EgyptCity('المنيا الجديدة', nameEn: 'New Minya'),
      EgyptCity('ملوي', nameEn: 'Mallawi'),
      EgyptCity('سمالوط', nameEn: 'Samalut'),
      EgyptCity('مغاغة', nameEn: 'Maghagha'),
      EgyptCity('بني مزار', nameEn: 'Bani Mazar'),
      EgyptCity('أبو قرقاص', nameEn: 'Abu Qurqas'),
      EgyptCity('دير مواس', nameEn: 'Deir Mawas'),
      EgyptCity('العدوة', nameEn: 'El Edwa'),
      EgyptCity('مطاي', nameEn: 'Matay'),
    ]),
    EgyptGovernorate('أسيوط', 'Assiut', [
      EgyptCity(
        'أسيوط',
        nameEn: 'Assiut',
        districts: ['حي شرق أسيوط', 'حي غرب أسيوط', 'الوليدية', 'الأربعين'],
      ),
      EgyptCity('أسيوط الجديدة', nameEn: 'New Assiut'),
      EgyptCity('ديروط', nameEn: 'Dayrut'),
      EgyptCity('القوصية', nameEn: 'El Qusiya'),
      EgyptCity('منفلوط', nameEn: 'Manfalut'),
      EgyptCity('أبو تيج', nameEn: 'Abu Tig'),
      EgyptCity('صدفا', nameEn: 'Sidfa'),
      EgyptCity('الغنايم', nameEn: 'El Ghanaim'),
      EgyptCity('ساحل سليم', nameEn: 'Sahel Selim'),
      EgyptCity('البداري', nameEn: 'El Badari'),
      EgyptCity('أبنوب', nameEn: 'Abnoub'),
      EgyptCity('الفتح', nameEn: 'El Fath'),
    ]),
    EgyptGovernorate('سوهاج', 'Sohag', [
      EgyptCity(
        'سوهاج',
        nameEn: 'Sohag',
        districts: ['حي شرق سوهاج', 'حي غرب سوهاج', 'الكوثر'],
      ),
      EgyptCity('سوهاج الجديدة', nameEn: 'New Sohag'),
      EgyptCity('أخميم', nameEn: 'Akhmim'),
      EgyptCity('طهطا', nameEn: 'Tahta'),
      EgyptCity('طما', nameEn: 'Tema'),
      EgyptCity('جرجا', nameEn: 'Girga'),
      EgyptCity('البلينا', nameEn: 'El Balyana'),
      EgyptCity('المنشاة', nameEn: 'El Monshah'),
      EgyptCity('دار السلام', nameEn: 'Dar El Salam'),
      EgyptCity('جهينة', nameEn: 'Guhayna'),
      EgyptCity('المراغة', nameEn: 'El Maragha'),
      EgyptCity('ساقلتة', nameEn: 'Saqlta'),
    ]),
    EgyptGovernorate('قنا', 'Qena', [
      EgyptCity('قنا', nameEn: 'Qena'),
      EgyptCity('قنا الجديدة', nameEn: 'New Qena'),
      EgyptCity('نجع حمادي', nameEn: 'Nag Hammadi'),
      EgyptCity('دشنا', nameEn: 'Dishna'),
      EgyptCity('قوص', nameEn: 'Qus'),
      EgyptCity('نقادة', nameEn: 'Naqada'),
      EgyptCity('أبو تشت', nameEn: 'Abu Tesht'),
      EgyptCity('فرشوط', nameEn: 'Farshut'),
      EgyptCity('الوقف', nameEn: 'El Waqf'),
    ]),
    EgyptGovernorate('الأقصر', 'Luxor', [
      EgyptCity(
        'الأقصر',
        nameEn: 'Luxor',
        districts: ['الكرنك', 'العوامية', 'شرق السكة', 'الكرنك الجديد'],
      ),
      EgyptCity('الأقصر الجديدة', nameEn: 'New Luxor'),
      EgyptCity('طيبة الجديدة', nameEn: 'New Tiba'),
      EgyptCity('إسنا', nameEn: 'Esna'),
      EgyptCity('أرمنت', nameEn: 'Armant'),
      EgyptCity('القرنة', nameEn: 'El Qurna'),
      EgyptCity('البياضية', nameEn: 'El Bayadiya'),
      EgyptCity('الزينية', nameEn: 'El Ziniya'),
      EgyptCity('الطود', nameEn: 'El Tod'),
    ]),
    EgyptGovernorate('أسوان', 'Aswan', [
      EgyptCity(
        'أسوان',
        nameEn: 'Aswan',
        districts: [
          'حي شرق أسوان',
          'حي غرب أسوان',
          'حي جنوب أسوان',
          'حي شمال أسوان',
          'العقاد',
          'المحمودية',
          'السيل',
          'كيما',
          'الصداقة الجديدة',
        ],
      ),
      EgyptCity('أسوان الجديدة', nameEn: 'New Aswan'),
      EgyptCity('إدفو', nameEn: 'Edfu'),
      EgyptCity('كوم أمبو', nameEn: 'Kom Ombo'),
      EgyptCity('دراو', nameEn: 'Daraw'),
      EgyptCity('نصر النوبة', nameEn: 'Nasr El Nuba'),
      EgyptCity('أبو سمبل', nameEn: 'Abu Simbel'),
      EgyptCity('كلابشة', nameEn: 'Kalabsha'),
    ]),
    EgyptGovernorate('البحر الأحمر', 'Red Sea', [
      EgyptCity(
        'الغردقة',
        nameEn: 'Hurghada',
        districts: [
          'الدهار',
          'السقالة',
          'الأحياء',
          'الهضبة',
          'الكوثر',
          'مبارك',
        ],
      ),
      EgyptCity('سفاجا', nameEn: 'Safaga'),
      EgyptCity('القصير', nameEn: 'El Quseir'),
      EgyptCity('مرسى علم', nameEn: 'Marsa Alam'),
      EgyptCity('رأس غارب', nameEn: 'Ras Gharib'),
      EgyptCity('الشلاتين', nameEn: 'Shalateen'),
      EgyptCity('حلايب', nameEn: 'Halayeb'),
    ]),
    EgyptGovernorate('الوادي الجديد', 'New Valley', [
      EgyptCity('الخارجة', nameEn: 'El Kharga'),
      EgyptCity('الداخلة', nameEn: 'El Dakhla'),
      EgyptCity('الفرافرة', nameEn: 'El Farafra'),
      EgyptCity('باريس', nameEn: 'Baris'),
      EgyptCity('بلاط', nameEn: 'Balat'),
    ]),
    EgyptGovernorate('شمال سيناء', 'North Sinai', [
      EgyptCity(
        'العريش',
        nameEn: 'Arish',
        districts: [
          'حي أول العريش',
          'حي ثان العريش',
          'حي ثالث العريش',
          'حي رابع العريش',
          'المساعيد',
          'الريسة',
          'ضاحية السلام',
        ],
      ),
      EgyptCity('بئر العبد', nameEn: 'Bir El Abd'),
      EgyptCity('الشيخ زويد', nameEn: 'Sheikh Zuweid'),
      EgyptCity('رفح', nameEn: 'Rafah'),
      EgyptCity('الحسنة', nameEn: 'El Hasana'),
      EgyptCity('نخل', nameEn: 'Nekhel'),
    ]),
    EgyptGovernorate('جنوب سيناء', 'South Sinai', [
      EgyptCity(
        'شرم الشيخ',
        nameEn: 'Sharm El Sheikh',
        districts: [
          'خليج نعمة',
          'الهضبة',
          'نبق',
          'الرويسات',
          'حي النور',
          'السوق القديم',
        ],
      ),
      EgyptCity('دهب', nameEn: 'Dahab'),
      EgyptCity('نويبع', nameEn: 'Nuweiba'),
      EgyptCity('طابا', nameEn: 'Taba'),
      EgyptCity('الطور', nameEn: 'El Tor'),
      EgyptCity('رأس سدر', nameEn: 'Ras Sedr'),
      EgyptCity('سانت كاترين', nameEn: 'Saint Catherine'),
      EgyptCity('أبو رديس', nameEn: 'Abu Rudeis'),
      EgyptCity('أبو زنيمة', nameEn: 'Abu Zenima'),
    ]),
  ];

  /// Comparison key: case/diacritic/letter-form insensitive, and the
  /// definite article is dropped per word so "المعادي", "معادي" and a
  /// geocoder's spelling compare equal. Both sides always go through
  /// the same transform.
  static String normalizeKey(String value) {
    var text = value.trim().toLowerCase();
    text = text
        .replaceAll(RegExp(r'[ً-ٰٟ]'), '')
        .replaceAll('ـ', '')
        .replaceAll(RegExp(r'[إأآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .replaceAll(RegExp(r'[()\-–—/.,،]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text
        .split(' ')
        .map(
          (word) => word.length > 4 && word.startsWith('ال')
              ? word.substring(2)
              : word,
        )
        .join(' ');
  }

  static bool _sameName(String? a, String? b) =>
      a != null && b != null && normalizeKey(a) == normalizeKey(b);

  static EgyptGovernorate? governorateByName(String? name) {
    if (name == null || name.trim().isEmpty) return null;
    for (final governorate in governorates) {
      if (_sameName(governorate.nameAr, name) ||
          _sameName(governorate.nameEn, name)) {
        return governorate;
      }
    }
    return null;
  }

  static EgyptCity? cityByName(EgyptGovernorate governorate, String? name) {
    if (name == null || name.trim().isEmpty) return null;
    for (final city in governorate.cities) {
      if (_sameName(city.nameAr, name) || _sameName(city.nameEn, name)) {
        return city;
      }
    }
    return null;
  }

  /// Arabic display name for a stored English governorate/city value
  /// (e.g. `service_areas.city = 'Cairo'` -> 'القاهرة'), or null when
  /// the value is not in the dataset.
  static String? arabicNameFor(String? name) {
    final governorate = governorateByName(name);
    if (governorate != null) return governorate.nameAr;
    for (final gov in governorates) {
      final city = cityByName(gov, name);
      if (city != null) return city.nameAr;
    }
    return null;
  }

  /// Parse a stored composed location ("المعادي، القاهرة") back into a
  /// selection. Returns [EgyptLocationSelection.empty] when nothing
  /// is recognised; callers keep the original text as legacy in that
  /// case so re-saving never silently drops it.
  static EgyptLocationSelection parse(String? stored) {
    if (stored == null || stored.trim().isEmpty) {
      return EgyptLocationSelection.empty;
    }
    final parts = stored
        .split(RegExp(r'[،,]|\s-\s'))
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    return parseParts(parts);
  }

  /// Parse separate stored parts (seller_public_locations
  /// governorate/city/area, or the parts of a composed string).
  static EgyptLocationSelection parseParts(List<String?> rawParts) {
    final parts = rawParts
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return EgyptLocationSelection.empty;

    EgyptGovernorate? governorate;
    EgyptCity? city;
    String? district;

    for (final part in parts) {
      governorate ??= governorateByName(part);
    }
    if (governorate != null) {
      for (final part in parts) {
        city ??= cityByName(governorate, part);
      }
    }
    if (city == null) {
      // No governorate part: a city name still identifies its
      // governorate (first match wins for names shared by two
      // governorates, e.g. بدر in Cairo and Beheira — the composed
      // string always carries the governorate, so this only affects
      // single-word legacy values).
      outer:
      for (final gov in governorates) {
        for (final part in parts) {
          final match = cityByName(gov, part);
          if (match != null) {
            governorate = gov;
            city = match;
            break outer;
          }
        }
      }
    }
    if (governorate != null && city != null) {
      for (final part in parts) {
        for (final candidate in city.districts) {
          if (_sameName(candidate, part)) district = candidate;
        }
      }
    }
    if (district == null && city == null) {
      // A lone district name ("المعادي") still resolves — inside the
      // known governorate when there is one, so a conflicting legacy
      // string never silently moves the listing to another
      // governorate.
      final searchScope = governorate != null ? [governorate] : governorates;
      outer:
      for (final gov in searchScope) {
        for (final candidateCity in gov.cities) {
          for (final part in parts) {
            for (final candidate in candidateCity.districts) {
              if (_sameName(candidate, part)) {
                governorate = gov;
                city = candidateCity;
                district = candidate;
                break outer;
              }
            }
          }
        }
      }
    }
    if (governorate == null) return EgyptLocationSelection.empty;
    // Governorate known but city unknown: default the city only when
    // a district was recognised above; otherwise leave city unchosen
    // so the user picks it instead of us guessing the capital.
    return EgyptLocationSelection(
      governorate: governorate.nameAr,
      city: city?.nameAr,
      district: district,
    );
  }

  /// Selection equivalent of a `service_areas` row. With
  /// [exactDistrict] the district is the row's `name_ar` verbatim
  /// (delivery screen: the district choice *is* the area choice).
  /// Otherwise the longest dataset district contained in `name_ar`
  /// wins, so "وسط البلد – بولاق أبو العلا (الوكالة)" preselects
  /// "بولاق أبو العلا" on the product form instead of adding a
  /// duplicate pseudo-district.
  static EgyptLocationSelection selectionForServiceArea({
    required String governorate,
    required String city,
    required String nameAr,
    bool exactDistrict = false,
  }) {
    final gov = governorateByName(governorate);
    final cityMatch = gov == null ? null : cityByName(gov, city);
    String district = nameAr;
    if (!exactDistrict && cityMatch != null) {
      final areaKey = normalizeKey(nameAr);
      String? best;
      for (final candidate in cityMatch.districts) {
        if (areaKey.contains(normalizeKey(candidate)) &&
            (best == null || candidate.length > best.length)) {
          best = candidate;
        }
      }
      district = best ?? nameAr;
    }
    return EgyptLocationSelection(
      governorate: gov?.nameAr ?? governorate,
      city: cityMatch?.nameAr ?? arabicNameFor(city) ?? city,
      district: district,
    );
  }

  /// Does [selection] correspond to this `service_areas` row?
  /// Governorate and city must agree (Arabic or English stored
  /// values), and the district must equal the area name or be
  /// contained in it ("بولاق أبو العلا" inside
  /// "وسط البلد – بولاق أبو العلا (الوكالة)").
  static bool matchesServiceArea(
    EgyptLocationSelection selection, {
    required String governorate,
    required String city,
    required String nameAr,
  }) {
    if (selection.district == null) return false;
    final govOk =
        _sameName(selection.governorate, governorate) ||
        _sameName(selection.governorate, arabicNameFor(governorate));
    if (!govOk) return false;
    final cityOk =
        _sameName(selection.city, city) ||
        _sameName(selection.city, arabicNameFor(city));
    if (!cityOk) return false;
    final districtKey = normalizeKey(selection.district!);
    final areaKey = normalizeKey(nameAr);
    return districtKey == areaKey ||
        areaKey.contains(districtKey) ||
        districtKey.contains(areaKey);
  }
}
