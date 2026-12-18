import 'dart:io';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_strings.dart';
import '../utils/friendly_error.dart';
import '../models/product.dart';
import '../services/deep_link_service.dart';
import '../services/image_processing_service.dart';
import '../services/marketplace_service.dart';
import 'product_detail_screen.dart';

class StoreManagementScreen extends StatefulWidget {
  const StoreManagementScreen({super.key});

  @override
  State<StoreManagementScreen> createState() => _StoreManagementScreenState();
}

class _StoreManagementScreenState extends State<StoreManagementScreen> {
  final _client = Supabase.instance.client;
  final _marketplace = MarketplaceService();
  final _picker = ImagePicker();
  final _imageProcessing = ImageProcessingService();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _facebook = TextEditingController();
  final _instagram = TextEditingController();
  final _slug = TextEditingController();
  final _activityArea = TextEditingController();
  String? _activityAreaChoice;
  static const _cairoAreas = [
    "السلام أول",
    "السلام ثان",
    "المطرية",
    "المرج",
    "النزهة",
    "عين شمس",
    "شرق مدينة نصر",
    "غرب مدينة نصر",
    "مصر الجديدة",
    "الأزبكية",
    "الموسكي",
    "الوايلي",
    "باب الشعرية",
    "بولاق أبو العلا",
    "عابدين",
    "منشأة ناصر",
    "غرب القاهرة (قصر النيل/الزمالك)",
    "وسط القاهرة",
    "الأميرية",
    "الزاوية الحمراء",
    "الزيتون",
    "الساحل",
    "الشرابية",
    "حدائق القبة",
    "روض الفرج",
    "شبرا",
    "١٥ مايو",
    "البساتين",
    "التبين",
    "الخليفة",
    "السيدة زينب",
    "المعادي",
    "المعصرة",
    "المقطم",
    "حلوان",
    "طرة",
    "دار السلام",
    "مصر القديمة",
    "التجمع الأول",
    "التجمع الثالث",
    "التجمع الخامس",
    "الرحاب",
    "مدينتي",
    "الشروق",
    "بدر",
    "العاصمة الإدارية",
    "القطامية",
    "زهراء المعادي",
    "حدائق المعادي",
    "شيراتون",
    "جسر السويس",
    "العباسية",
    "المنيل",
    "وسط البلد",
    "الزمالك",
  ];
  Map<String, dynamic>? _store;
  List<Product> _products = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  String get _language => Localizations.localeOf(context).languageCode;
  String _t(String ar, String en, String fr) =>
      _language == 'ar' ? ar : _language == 'fr' ? fr : en;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _facebook.dispose();
    _instagram.dispose();
    _slug.dispose();
    _activityArea.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    setState(() { _loading = true; _error = null; });
    try {
      final store = await _client
          .from('stores')
          .select('*')
          .eq('owner_id', user.id)
          .maybeSingle();
      if (store == null) throw Exception(_t('لم يتم العثور على متجرك', 'Your store was not found', 'Votre boutique est introuvable'));
      final products = await _marketplace.getMyProducts();
      if (!mounted) return;
      setState(() {
        _store = Map<String, dynamic>.from(store);
        _name.text = store['store_name'] as String? ?? '';
        _description.text = store['description'] as String? ?? '';
        _facebook.text = store['facebook_url'] as String? ?? '';
        _instagram.text = store['instagram_url'] as String? ?? '';
        _slug.text = store['slug'] as String? ?? '';
        final savedArea = (store['activity_area'] as String? ?? '').trim();
        const cairoSuffix = '، القاهرة';
        final areaBase = savedArea.endsWith(cairoSuffix)
            ? savedArea.substring(0, savedArea.length - cairoSuffix.length)
            : '';
        if (_cairoAreas.contains(areaBase)) {
          _activityAreaChoice = areaBase;
          _activityArea.text = '';
        } else if (savedArea.isNotEmpty) {
          _activityAreaChoice = '__other';
          _activityArea.text = savedArea;
        } else {
          _activityAreaChoice = null;
          _activityArea.text = '';
        }
        _products = products;
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error, Localizations.localeOf(context).languageCode));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveDetails() async {
    final store = _store;
    final user = _client.auth.currentUser;
    if (store == null || user == null || _saving) return;
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_t('اسم المتجر مطلوب', 'Store name is required', 'Le nom de la boutique est obligatoire')),
      ));
      return;
    }
    String? social(String value, List<String> hosts) {
      var v = value.trim();
      if (v.isEmpty) return null;
      if (!v.startsWith('http')) v = 'https://$v';
      final uri = Uri.tryParse(v);
      if (uri == null || uri.scheme != 'https' || !hosts.any((h) => uri.host == h || uri.host.endsWith('.$h'))) return '';
      return uri.toString();
    }
    final facebook = social(_facebook.text, ['facebook.com', 'fb.com']);
    final instagram = social(_instagram.text, ['instagram.com']);
    if (facebook == '' || instagram == '') {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_t('راجع رابط فيسبوك أو إنستجرام، لازم يكون رابط الصفحة الصحيح', 'Check the Facebook or Instagram page link', 'Vérifiez le lien Facebook ou Instagram'))));
      return;
    }
    setState(() => _saving = true);
    try {
      await _client.from('stores').update({
        'store_name': _name.text.trim(),
        'description': _description.text.trim().isEmpty ? null : _description.text.trim(),
        'facebook_url': facebook,
        'instagram_url': instagram,
      }).eq('id', store['id']).eq('owner_id', user.id);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_t('تم حفظ بيانات المتجر', 'Store details saved', 'Informations de la boutique enregistrées')),
      ));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _shareStore() async {
    final slug = _store?['slug'] as String?;
    if (slug == null || slug.isEmpty) return;
    final name = _name.text.trim().isEmpty
        ? (_store?['store_name'] as String? ?? '')
        : _name.text.trim();
    final text = '$name\nاشترى وبيع.. فلوسك محمية\n'
        '${DeepLinkService.storeLink(slug)}';
    await SharePlus.instance.share(ShareParams(text: text));
  }

  Future<void> _saveSlug() async {
    final store = _store;
    final user = _client.auth.currentUser;
    if (store == null || user == null || _saving) return;
    final strings = AppStrings.of(context)!;
    void say(String message) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    }
    final slug = _slug.text.trim().toLowerCase();
    _slug.text = slug;
    if (!DeepLinkService.isValidSlugFormat(slug)) {
      say(strings.storeSlugInvalid);
      return;
    }
    if (DeepLinkService.isReservedSlug(slug)) {
      say(strings.storeSlugReserved);
      return;
    }
    if (slug == store['slug']) {
      say(strings.storeSlugSaved);
      return;
    }
    setState(() => _saving = true);
    try {
      final taken = await _client
          .from('stores')
          .select('id')
          .eq('slug', slug)
          .maybeSingle();
      if (taken != null && taken['id'] != store['id']) {
        say(strings.storeSlugTaken);
        return;
      }
      final rows = await _client
          .from('stores')
          .update({'slug': slug})
          .eq('id', store['id'])
          .eq('owner_id', user.id)
          .select('id, slug');
      if (rows.isEmpty) {
        say(strings.storeSlugSaveFailed);
        return;
      }
      await _load();
      say('${strings.storeSlugSaved}: kenzahub.com/s/$slug');
    } catch (error) {
      final text = error.toString();
      if (text.contains('stores_slug_key') ||
          text.contains('duplicate key') ||
          text.contains('23505')) {
        say(strings.storeSlugTaken);
      } else if (text.contains('stores_slug_format') ||
          text.contains('23514')) {
        say(strings.storeSlugReserved);
      } else {
        say(strings.storeSlugSaveFailed);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveActivityArea() async {
    final store = _store;
    final user = _client.auth.currentUser;
    if (store == null || user == null || _saving) return;
    final area = _activityAreaChoice == '__other'
        ? _activityArea.text.trim()
        : (_activityAreaChoice == null ? '' : '$_activityAreaChoice، القاهرة');
    void say(String message) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    }
    if (_activityAreaChoice == '__other' && area.isNotEmpty && (area.length < 2 || area.length > 80)) {
      say(_t('منطقة النشاط لازم تكون من حرفين لـ٨٠ حرف، أو سيبها فاضية',
          'Activity area must be 2-80 characters, or leave it empty',
          'La zone d’activité doit faire 2 à 80 caractères, ou laissez-la vide'));
      return;
    }
    setState(() => _saving = true);
    try {
      final rows = await _client
          .from('stores')
          .update({'activity_area': area.isEmpty ? null : area})
          .eq('id', store['id'])
          .eq('owner_id', user.id)
          .select('id, activity_area');
      if (rows.isEmpty) {
        say(_t('ما قدرناش نحفظ منطقة النشاط. سجّل دخولك تاني وجرّب',
            'Could not save the activity area. Sign in again and retry',
            'Impossible d’enregistrer la zone. Reconnectez-vous et réessayez'));
        return;
      }
      await _load();
      say(area.isEmpty
          ? _t('اتشالت منطقة النشاط من صفحة متجرك', 'Activity area removed from your store page', 'Zone d’activité retirée de votre boutique')
          : _t('اتحفظت منطقة النشاط وبتظهر في صفحة متجرك', 'Activity area saved and shown on your store page', 'Zone d’activité enregistrée et affichée sur votre boutique'));
    } catch (_) {
      say(_t('ما قدرناش نحفظ منطقة النشاط. جرّب تاني',
          'Could not save the activity area. Please retry',
          'Impossible d’enregistrer la zone. Réessayez'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _changeImage(String field) async {
    final store = _store;
    final user = _client.auth.currentUser;
    if (store == null || user == null || _saving) return;
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 2000,
        imageQuality: 85,
      );
      if (picked == null) return;
      // EXIF stripped, capped at 2000px; store media is never watermarked.
      // Sanitizing always outputs JPEG, whatever the picked format was.
      final sanitized = await _imageProcessing.sanitizeStoreImage(File(picked.path));
      final bytes = await sanitized.readAsBytes();
      if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
        throw Exception(_t('حجم الصورة يجب ألا يتجاوز 10 ميجابايت', 'Image must not exceed 10 MB', 'L’image ne doit pas dépasser 10 Mo'));
      }
      // Aspect validation + crop preview before anything is saved:
      // banner displays 3:1, logo displays square. Too-small images
      // are blocked; off-aspect images show exactly how they will be
      // cropped and need explicit confirmation.
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final width = frame.image.width;
      final height = frame.image.height;
      frame.image.dispose();
      final isBanner = field == 'banner_url';
      final targetAspect = isBanner ? 3.0 : 1.0;
      final minWidth = isBanner ? 600 : 200;
      final minHeight = isBanner ? 200 : 200;
      if (!mounted) return;
      if (width < minWidth || height < minHeight) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_t(
            'الصورة صغيرة جدًا ($width×$height). الحد الأدنى ${minWidth}×$minHeight عشان متبقاش مبكسلة.',
            'Image is too small ($width×$height). Minimum is ${minWidth}×$minHeight so it does not look pixelated.',
            'Image trop petite ($width×$height). Minimum ${minWidth}×$minHeight.',
          )),
        ));
        return;
      }
      final aspect = width / height;
      final offAspect = (aspect - targetAspect).abs() / targetAspect > 0.15;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(_t('معاينة القص قبل الحفظ',
              'Crop preview before saving', 'Aperçu du recadrage')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: targetAspect,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(bytes, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(height: 10),
              Text(_t(
                'دي الصورة زي ما هتظهر (${isBanner ? '٣:١' : 'مربعة'}). أبعاد الأصل $width×$height.',
                'This is how it will appear (${isBanner ? '3:1' : 'square'}). Original is $width×$height.',
                'Voici le rendu (${isBanner ? '3:1' : 'carré'}). Original $width×$height.',
              )),
              if (offAspect) ...[
                const SizedBox(height: 6),
                Text(
                  _t(
                    'تنبيه: أبعاد الصورة مش متناسبة مع مكان العرض، فأجزاء من الأطراف هتتقص زي المعاينة. خلي النص والعناصر المهمة في النص.',
                    'Warning: the image aspect does not match its display area, so edges will be cropped as shown. Keep text and key elements centered.',
                    'Attention : les bords seront recadrés comme dans l’aperçu. Centrez le texte et les éléments importants.',
                  ),
                  style: TextStyle(
                    color: Theme.of(dialogContext).colorScheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(_t('إلغاء', 'Cancel', 'Annuler')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(_t('حفظ الصورة', 'Save image', 'Enregistrer')),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final previousUrl = store[field] as String?;
      final path = '${user.id}/${store['id']}/${field}_${DateTime.now().microsecondsSinceEpoch}.jpg';
      setState(() => _saving = true);
      await _client.storage.from('store-media').uploadBinary(
        path,
        bytes,
        fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false),
      );
      final url = _client.storage.from('store-media').getPublicUrl(path);
      await _client.from('stores').update({field: url})
          .eq('id', store['id']).eq('owner_id', user.id);

      // Remove only the previous file when it is a Kenza store-media object
      // owned by this seller and this store. External URLs are left untouched.
      final previousPath = _ownedStoreMediaPath(
        previousUrl,
        user.id,
        store['id'] as String,
      );
      if (previousPath != null && previousPath != path) {
        try {
          await _client.storage.from('store-media').remove([previousPath]);
        } catch (_) {
          // The new image is already saved; old-file cleanup is best-effort.
        }
      }
      await _load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error, Localizations.localeOf(context).languageCode))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _ownedStoreMediaPath(String? url, String userId, String storeId) {
    if (url == null || url.isEmpty) return null;
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final segments = uri.pathSegments;
    final bucketIndex = segments.indexOf('store-media');
    if (bucketIndex < 0 || bucketIndex + 2 >= segments.length) return null;
    final path = segments.skip(bucketIndex + 1).join('/');
    if (!path.startsWith('$userId/$storeId/')) return null;
    return path;
  }

  Widget _imageEditor(String field, String label, IconData icon) {
    final url = _store?[field] as String?;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (url != null && url.isNotEmpty)
          field == 'banner_url' ? AspectRatio(aspectRatio: 3, child: Image.network(url, fit: BoxFit.cover)) : Image.network(url, height: 110, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => SizedBox(height: 90, child: Icon(icon, size: 36)))
        else
          SizedBox(height: 90, child: Icon(icon, size: 36)),
        TextButton.icon(
          onPressed: _saving ? null : () => _changeImage(field),
          icon: Icon(icon),
          label: Text(label),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(_t('إدارة متجري', 'Manage my store', 'Gérer ma boutique'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center),
                    TextButton(onPressed: _load, child: Text(strings.retryAction)),
                  ]),
                ))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Text(_t('بيانات المتجر', 'Store details', 'Informations de la boutique'),
                      style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(controller: _name, maxLength: 80,
                      decoration: InputDecoration(labelText: _t('اسم المتجر', 'Store name', 'Nom de la boutique'))),
                    const SizedBox(height: 8),
                    TextField(controller: _description, maxLength: 1000, maxLines: 4,
                      decoration: InputDecoration(labelText: _t('وصف المتجر', 'Store description', 'Description de la boutique'))),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String?>(
                      initialValue: _activityAreaChoice,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: _t('منطقة النشاط (اختياري)', 'Activity area (optional)', 'Zone d’activité (facultatif)'),
                        helperText: _t('اختار منطقتك في القاهرة، أو «منطقة تانية» لو بره القاهرة. بتظهر في صفحة متجرك.',
                            'Pick your Cairo area, or “Another area” outside Cairo. Shown on your store page.',
                            'Choisissez votre zone au Caire, ou « Autre zone » hors du Caire. Affichée sur votre boutique.'),
                        helperMaxLines: 3,
                      ),
                      items: [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text(_t('مش محددة', 'Not specified', 'Non précisée')),
                        ),
                        for (final area in _cairoAreas)
                          DropdownMenuItem<String?>(value: area, child: Text(area)),
                        DropdownMenuItem<String?>(
                          value: '__other',
                          child: Text(_t('منطقة تانية', 'Another area', 'Autre zone')),
                        ),
                      ],
                      onChanged: (value) => setState(() => _activityAreaChoice = value),
                    ),
                    if (_activityAreaChoice == '__other') ...[
                      const SizedBox(height: 8),
                      TextField(controller: _activityArea, maxLength: 80,
                        decoration: InputDecoration(
                          labelText: _t('اكتب منطقتك', 'Write your area', 'Écrivez votre zone'),
                          hintText: _t('مثال: الجيزة', 'e.g. Giza', 'ex. Gizeh'),
                        )),
                    ],
                    Align(alignment: AlignmentDirectional.centerEnd,
                      child: OutlinedButton.icon(
                        onPressed: _saving ? null : _saveActivityArea,
                        icon: const Icon(Icons.place_outlined),
                        label: Text(_t('حفظ منطقة النشاط', 'Save activity area', 'Enregistrer la zone')),
                      )),
                    const SizedBox(height: 8),
                    TextField(controller: _facebook, keyboardType: TextInputType.url, textDirection: TextDirection.ltr,
                      decoration: InputDecoration(labelText: _t('رابط صفحة فيسبوك (اختياري)', 'Facebook page link (optional)', 'Lien Facebook (facultatif)'), hintText: 'facebook.com/yourpage')),
                    const SizedBox(height: 8),
                    TextField(controller: _instagram, keyboardType: TextInputType.url, textDirection: TextDirection.ltr,
                      decoration: InputDecoration(labelText: _t('رابط إنستجرام (اختياري)', 'Instagram link (optional)', 'Lien Instagram (facultatif)'), hintText: 'instagram.com/yourpage')),
                    Align(alignment: AlignmentDirectional.centerEnd,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _saveDetails,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(_saving ? _t('جارٍ الحفظ…', 'Saving…', 'Enregistrement…') : _t('حفظ التعديلات', 'Save changes', 'Enregistrer')),
                      )),
                    const SizedBox(height: 16),
                    Text(strings.storeLinkTitle,
                      style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text(strings.storeLinkHint),
                    const SizedBox(height: 8),
                    SelectableText(
                      'kenzahub.com/s/${_store?['slug'] ?? ''}',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _shareStore,
                      icon: const Icon(Icons.share_outlined),
                      label: Text(strings.shareStore),
                    ),
                    const SizedBox(height: 8),
                    TextField(controller: _slug, maxLength: 30,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: strings.storeSlugLabel,
                        hintText: 'my-store',
                        prefixText: 'kenzahub.com/s/',
                        helperText: strings.storeSlugHint,
                        helperMaxLines: 3,
                      )),
                    Align(alignment: AlignmentDirectional.centerEnd,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _saveSlug,
                        icon: const Icon(Icons.link_outlined),
                        label: Text(strings.saveStoreSlug),
                      )),
                    const SizedBox(height: 16),
                    Text(_t('صور المتجر', 'Store images', 'Images de la boutique'),
                      style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: _imageEditor('logo_url', _t('تغيير الشعار', 'Change logo', 'Changer le logo'), Icons.storefront_outlined)),
                      const SizedBox(width: 12),
                      Expanded(child: _imageEditor('banner_url', _t('تغيير الغلاف', 'Change banner', 'Changer la bannière'), Icons.panorama_outlined)),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      _t('الغلاف بيظهر بمقاس ثابت ٣:١ وبيتقص تلقائيًا. ارفع صورة عريضة ١٢٠٠×٤٠٠، واكتب النص في اسم المتجر ووصفه مش جوّه الصورة.',
                          'The banner shows at a fixed 3:1 size and is cropped automatically. Upload a wide 1200x400 image, and put text in the store name and description, not inside the image.',
                          'La bannière s’affiche en 3:1 et est recadrée automatiquement. Image large 1200x400, texte dans le nom et la description, pas dans l’image.'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const Divider(height: 32),
                    Text(_t('منتجاتي', 'My products', 'Mes produits'),
                      style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text(_t('اختر منتجًا لفتح تفاصيله وتعديل بياناته أو حذفه إذا كانت هذه الخيارات متاحة له.',
                      'Open a product to edit its details or delete it when those actions are available.',
                      'Ouvrez un produit pour modifier ses détails ou le supprimer si ces actions sont disponibles.')),
                    const SizedBox(height: 8),
                    if (_products.isEmpty)
                      Padding(padding: const EdgeInsets.all(20),
                        child: Center(child: Text(strings.noProductsYet)))
                    else
                      ..._products.map((product) => Card(
                        child: ListTile(
                          leading: const Icon(Icons.inventory_2_outlined),
                          title: Text(product.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(product.status),
                          trailing: Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right),
                          onTap: () async {
                            await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => ProductDetailScreen(productId: product.id),
                            ));
                            if (mounted) await _load();
                          },
                        ),
                      )),
                  ]),
                ),
    );
  }
}
