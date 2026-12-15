import 'dart:async';
import 'dart:io';
import '../widgets/kenza_asset_icon.dart';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:geolocator/geolocator.dart';

import '../l10n/app_strings.dart';
import '../utils/friendly_error.dart';

import '../data/category_labels.dart';
import '../data/egypt_locations.dart';
import '../data/size_systems.dart';
import '../models/category.dart';
import '../models/product.dart';
import '../models/service_area.dart';
import '../config/feature_flags.dart';
import '../services/auction_service.dart';
import '../services/marketplace_service.dart';
import '../utils/auction_logic.dart';
import '../services/product_ai_suggestion_service.dart';
import '../utils/price_format.dart';
import '../utils/product_condition.dart';
import '../widgets/egypt_location_selector.dart';
import 'pro_seller_request_screen.dart';

class ProductFormScreen extends StatefulWidget {
  const ProductFormScreen({super.key, this.product});

  final Product? product;

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final _service = MarketplaceService();
  StreamSubscription<ServiceStatus>? _serviceStatusSub;
  final _aiService = ProductAiSuggestionService();
  final _picker = ImagePicker();
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _price = TextEditingController();
  // Location is picked from cascading governorate/city/district
  // dropdowns and stored composed in products.location (unchanged
  // column). A legacy free-text value that does not parse into the
  // dataset is kept in _legacyLocation and re-saved verbatim until
  // the seller picks a location or clears it.
  EgyptLocationSelection _locationSelection = EgyptLocationSelection.empty;
  String? _legacyLocation;
  // Until the seller touches the picker, saving re-writes the stored
  // location verbatim (preselection from the delivery area is
  // display-only and must not silently backfill the column).
  String? _originalLocation;
  bool _locationTouched = false;
  final _quantity = TextEditingController(text: '1');
  String? _condition;
  // Seller confirmation that one of the product photos clearly shows
  // the declared defect (required for used_with_defect).
  bool _defectPhotoConfirmed = false;
  final _size = TextEditingController();
  // Measurements suffix preserved from an edited listing (the text inside
  // the "(...)" of a stored size), so re-saving never drops it. See
  // _splitStoredSizeForSystem and _composedSize.
  String? _legacySizeMeasurements;
  final _sizeLengthCm = TextEditingController();
  final _sizeWaistCm = TextEditingController();
  final _sizeChestCm = TextEditingController();
  // Per-category cm measurements (shown only for the leaves that need
  // them): neck for men's shirts, suit length for men's suits, insole
  // length for shoes. Composed into the size suffix by _composedSize.
  final _sizeNeckCm = TextEditingController();
  final _sizeSuitLengthCm = TextEditingController();
  final _sizeInsoleCm = TextEditingController();
  final _brand = TextEditingController();
  final _material = TextEditingController();
  final _defects = TextEditingController();
  final _customCategoryName = TextEditingController();
  final _miscCategorySearch = TextEditingController();
  String _miscCategoryQuery = '';
  List<Category> _categories = [];
  final List<Category> _selectionPath = [];
  String? _gender;
  String _audience = 'all';
  final List<File> _images = [];
  final List<String> _existingImagePaths = [];
  final List<String> _existingImageUrls = [];
  final List<String> _removedImagePaths = [];
  int _primaryImageIndex = 0;
  int _selectedImageIndex = 0;
  bool _loading = false;
  bool _isProSeller = false;
  bool _hasVariants = false;
  List<ServiceArea> _serviceAreas = [];
  String? _serviceAreaId;
  double? _pickupLatitude;
  double? _pickupLongitude;
  bool _pickupPointExists = false;
  bool _pickupPointLoading = false;
  final List<_VariantDraft> _variantDrafts = [];
  bool _variantDraftsGrouped = false;
  bool _saving = false;
  // Per-photo upload progress while saving, keyed by the photo's index in
  // the whole grid (existing photos first, then newly picked ones).
  final Map<int, ImageUploadState> _uploadStates = {};
  int _uploadTotal = 0;
  bool _aiLoading = false;
  Map<String, dynamic>? _aiSuggestion;
  String? _aiError;
  String? _error;
  // Persistent pickup-point warning: stays on screen (with retry)
  // instead of a transient snackbar after the form closes.
  String? _pickupWarning;
  String? _savedProductId;
  bool _categoryTouched = false;
  // Auction listing (flag-gated): the price field is the starting
  // price; reserve / buy-now / increment are optional.
  bool _sellByAuction = false;
  final _auctionReserve = TextEditingController();
  final _auctionBuyNow = TextEditingController();
  final _auctionIncrement = TextEditingController();
  int _auctionDurationDays = 3;
  String? _autoCategoryName;

  bool get _isEditing => widget.product != null;

  @override
  void initState() {
    super.initState();
    _serviceStatusSub = Geolocator.getServiceStatusStream().listen((status) {
      if (status == ServiceStatus.enabled && mounted && _error != null) {
        setState(() => _error = null);
      }
    });
    final product = widget.product;
    if (product != null) {
      _title.text = product.title;
      _description.text = product.description;
      _price.text = product.price.toStringAsFixed(0);
      _originalLocation = product.location;
      _locationSelection = EgyptLocations.parse(product.location);
      if (_locationSelection.isEmpty &&
          (product.location?.trim().isNotEmpty ?? false)) {
        _legacyLocation = product.location!.trim();
      }
      _quantity.text = product.quantity.toString();
      // Legacy 'used' is readable everywhere but no longer selectable:
      // editing asks the seller to declare the precise condition.
      _condition = ProductCondition.isSelectable(product.condition)
          ? product.condition
          : null;
      _defectPhotoConfirmed =
          product.condition == ProductCondition.usedWithDefect;
      // The stored size may carry a "(measurements)" suffix; it is split
      // into base + measurements once the category path is known (see
      // _splitStoredSizeForSystem in _loadCategories).
      _size.text = product.size ?? '';
      _brand.text = product.brand ?? '';
      _material.text = product.material ?? '';
      _defects.text = product.defects ?? '';
      _serviceAreaId = product.serviceAreaId;
      _audience = product.audience;
      _hasVariants = product.hasVariants;
      _variantDrafts.addAll(product.variants.map((v) => _VariantDraft.fromVariant(v)));
      _customCategoryName.text = product.customCategoryName ?? '';
      _existingImagePaths.addAll(product.imagePaths);
      _existingImageUrls.addAll(product.imageUrls);
    }
    _title.addListener(_applyAutoCategory);
    for (final controller in [
      _title, _description, _price, _quantity, _defects,
      _customCategoryName,
    ]) {
      controller.addListener(_refreshMissing);
    }
    _loadCategories();
  }

  @override
  void dispose() {
    _title.removeListener(_applyAutoCategory);
    for (final controller in [
      _title, _description, _price, _quantity, _defects,
      _customCategoryName,
    ]) {
      controller.removeListener(_refreshMissing);
    }
    _serviceStatusSub?.cancel();
    _title.dispose();
    _description.dispose();
    _price.dispose();
    _quantity.dispose();
    _size.dispose();
    _sizeLengthCm.dispose();
    _sizeWaistCm.dispose();
    _sizeChestCm.dispose();
    _sizeNeckCm.dispose();
    _sizeSuitLengthCm.dispose();
    _sizeInsoleCm.dispose();
    _brand.dispose();
    _material.dispose();
    _defects.dispose();
    _customCategoryName.dispose();
    _miscCategorySearch.dispose();
    _auctionReserve.dispose();
    _auctionBuyNow.dispose();
    _auctionIncrement.dispose();
    for (final row in _variantDrafts) { row.dispose(); }
    super.dispose();
  }

  Future<void> _loadCategories() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        _service.getCategories(),
        _service.getMyGender(),
        _service.isActiveProSeller(),
      ]);
      final categories = results[0] as List<Category>;
      final gender = results[1] as String?;
      final isProSeller = results[2] as bool;
      List<ServiceArea> serviceAreas = [];
      try {
        serviceAreas = await _service.getActiveServiceAreas();
      } catch (_) {
        // Area selection stays optional until the public service-area catalog is available.
      }
      Map<String, double>? pickupPoint;
      if (widget.product != null) {
        try {
          pickupPoint = await _service.getProductPickupPoint(widget.product!.id);
        } catch (_) {
          // A missing private point is normal for older listings.
        }
      }
      final byId = {for (final category in categories) category.id: category};
      final path = <Category>[];
      var current = byId[widget.product?.categoryId];
      while (current != null) {
        path.add(current);
        current = current.parentId == null ? null : byId[current.parentId];
      }
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _selectionPath
          ..clear()
          ..addAll(path.reversed);
        _splitStoredSizeForSystem();
        _groupVariantDrafts();
        _gender = gender;
        _isProSeller = isProSeller;
        if (isProSeller) _sellByAuction = false;
        _serviceAreas = serviceAreas;
        // Editing a listing that has a delivery area but no stored
        // location text: preselect the cascading picker from the
        // area so the seller sees (and keeps) the same place.
        if (_locationSelection.isEmpty && _legacyLocation == null) {
          for (final area in serviceAreas) {
            if (area.id == _serviceAreaId) {
              _locationSelection = EgyptLocations.selectionForServiceArea(
                governorate: area.governorate,
                city: area.city,
                nameAr: area.nameAr,
              );
              break;
            }
          }
        }
        _pickupLatitude = pickupPoint?['latitude'];
        _pickupLongitude = pickupPoint?['longitude'];
        _pickupPointExists = pickupPoint != null;
        if (gender == null) _error = AppStrings.of(context)!.genderRequiredToPublish;
        if ((gender == 'female' && _audience == 'men_only') ||
            (gender == 'male' && _audience == 'women_only')) {
          _audience = 'all';
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error, Localizations.localeOf(context).languageCode));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Category> _childrenOf(String? parentId) => _categories
      .where((category) => category.parentId == parentId)
      .toList()
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  bool get _isOtherCategory =>
      _selectionPath.isNotEmpty && _selectionPath.last.slug.endsWith('-other');

  String? get _selectedLeafCategoryId {
    if (_selectionPath.isEmpty) return null;
    final selected = _selectionPath.last;
    return _childrenOf(selected.id).isEmpty ? selected.id : null;
  }

  void _applyAutoCategory() {
    if (_isEditing || _categoryTouched || _categories.isEmpty) return;
    final candidates = CategoryLabels.suggestSlugsForTitle(_title.text);
    if (candidates.isEmpty) return;
    Category? target;
    for (final slug in candidates) {
      for (final category in _categories) {
        if (category.slug == slug) { target = category; break; }
      }
      if (target != null) break;
    }
    if (target == null) return;
    final byId = {for (final c in _categories) c.id: c};
    final path = <Category>[];
    Category? current = target;
    while (current != null) {
      path.add(current);
      current = current.parentId == null ? null : byId[current.parentId];
    }
    if (!mounted) return;
    setState(() {
      _selectionPath
        ..clear()
        ..addAll(path.reversed);
      _autoCategoryName = target!.nameAr;
      if (_isOtherCategory && _customCategoryName.text.trim().isEmpty) {
        _customCategoryName.text =
            candidates.first == 'miscellaneous-electronics'
                ? 'إلكترونيات'
                : _title.text.trim();
      }
    });
  }

  void _selectCategory(int depth, String? categoryId) {
    _categoryTouched = true;
    _autoCategoryName = null;
    setState(() {
      final nextPath = _selectionPath.take(depth).toList();
      if (categoryId != null) {
        nextPath.add(_categories.firstWhere((category) => category.id == categoryId));
      }
      _selectionPath
        ..clear()
        ..addAll(nextPath);
    });
  }



  /// Mobile-friendly option picker: a bottom-sheet modal with large tap
  /// targets and a check on the current value, instead of the native
  /// dropdown menu (Ahmed Qutb feedback 2026-12-13).
  Future<String?> _pickFromModal({
    required String title,
    required List<(String, String)> options,
    String? selected,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                title,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final (value, label) in options)
                    ListTile(
                      title: Text(
                        label,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: value == selected
                              ? FontWeight.w900
                              : FontWeight.w600,
                          color: value == selected
                              ? Theme.of(sheetContext).colorScheme.primary
                              : null,
                        ),
                      ),
                      trailing: value == selected
                          ? Icon(Icons.check_circle,
                              color: Theme.of(sheetContext).colorScheme.primary)
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(value),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _modalField({
    required String label,
    required String valueText,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.keyboard_arrow_down),
        ),
        child: Text(valueText, overflow: TextOverflow.ellipsis),
      ),
    );
  }

  Widget _buildMiscCategoryPicker(
    int depth,
    List<Category> options,
    String? selectedId, {
    VoidCallback? onPicked,
    VoidCallback? onSearchChanged,
  }) {
    final languageCode = Localizations.localeOf(context).languageCode;
    final bySlug = {for (final category in options) category.slug: category};
    final query = _miscCategoryQuery.trim().toLowerCase();
    bool matches(Category category) =>
        query.isEmpty ||
        category.nameFor(languageCode).toLowerCase().contains(query) ||
        category.nameAr.toLowerCase().contains(query);

    Widget tile(Category category, {String? subtitle}) => ListTile(
          dense: true,
          title: Text(category.nameFor(languageCode)),
          subtitle: subtitle == null ? null : Text(subtitle),
          trailing: category.id == selectedId
              ? Icon(Icons.check_circle,
                  color: Theme.of(context).colorScheme.primary)
              : null,
          onTap: _saving
              ? null
              : () {
                  _selectCategory(depth, category.id);
                  onPicked?.call();
                },
        );

    final children = <Widget>[
      TextField(
        controller: _miscCategorySearch,
        decoration: InputDecoration(
          labelText: _formText('ابحث عن فئة في متفرقات',
              'Search miscellaneous categories',
              'Rechercher une catégorie'),
          prefixIcon: const Icon(Icons.search),
        ),
        onChanged: (value) {
          setState(() => _miscCategoryQuery = value);
          onSearchChanged?.call();
        },
      ),
      const SizedBox(height: 8),
    ];

    for (final group in CategoryLabels.miscGroups) {
      final groupOptions = group.slugs
          .map((slug) => bySlug[slug])
          .whereType<Category>()
          .where(matches)
          .toList();
      // Categories not in the grouping map (future DB additions)
      // still show under the last group so nothing is hidden.
      if (group.slugs.contains('miscellaneous-other')) {
        final known = CategoryLabels.miscGroups
            .expand((g) => g.slugs)
            .toSet();
        groupOptions.insertAll(
          0,
          options.where((c) => !known.contains(c.slug) && matches(c)),
        );
      }
      if (groupOptions.isEmpty) continue;
      if (query.isNotEmpty) {
        children.addAll(groupOptions
            .map((c) => tile(c, subtitle: group.nameFor(languageCode))));
      } else if (group.slugs.contains('miscellaneous-other')) {
        children.addAll(groupOptions.map(tile));
      } else {
        children.add(
          ExpansionTile(
            title: Text(group.nameFor(languageCode)),
            initiallyExpanded:
                groupOptions.any((c) => c.id == selectedId),
            children: groupOptions.map(tile).toList(),
          ),
        );
      }
    }
    if (children.length == 2) {
      children.add(Text(_formText(
        'مش لاقي فئتك؟ اختار «أخرى» واكتبها بنفسك',
        "Can't find your category? Choose Other and write it yourself",
        'Catégorie introuvable ? Choisissez Autres et écrivez-la',
      )));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  List<Widget> _buildCategoryFields(BuildContext context) {
    final fields = <Widget>[];
    final languageCode = Localizations.localeOf(context).languageCode;
    for (var depth = 0; depth <= _selectionPath.length; depth++) {
      final parentId = depth == 0 ? null : _selectionPath[depth - 1].id;
      final options = _childrenOf(parentId);
      if (options.isEmpty) continue;
      final selectedId = depth < _selectionPath.length ? _selectionPath[depth].id : null;
      // متفرقات has 33 subcategories: grouped, searchable picker
      // instead of one long dropdown («أخرى» last, free-text name).
      if (depth > 0 && _selectionPath[depth - 1].slug == 'miscellaneous') {
        final selectedName = selectedId == null
            ? _formText('اختر فئة فرعية', 'Choose a subcategory',
                'Choisir une sous-catégorie')
            : options.firstWhere((c) => c.id == selectedId).nameFor(languageCode);
        fields.add(_modalField(
          label: AppStrings.of(context)!.categoryFieldLabel,
          valueText: selectedName,
          onTap: _saving
              ? null
              : () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    showDragHandle: true,
                    shape: const RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(24)),
                    ),
                    builder: (sheetContext) => StatefulBuilder(
                      builder: (sheetContext, setSheetState) => ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight:
                              MediaQuery.sizeOf(sheetContext).height * 0.85,
                        ),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                          child: _buildMiscCategoryPicker(
                            depth,
                            options,
                            selectedId,
                            onPicked: () => Navigator.of(sheetContext).pop(),
                            onSearchChanged: () => setSheetState(() {}),
                          ),
                        ),
                      ),
                    ),
                  ),
        ));
        fields.add(const SizedBox(height: 12));
        continue;
      }
      fields.add(
        _modalField(
          label: AppStrings.of(context)!.categoryFieldLabel,
          valueText: selectedId == null
              ? (depth == 0
                  ? _formText('اختر القسم الرئيسي', 'Choose a main category',
                      'Choisir une catégorie principale')
                  : _formText('اختر فئة فرعية', 'Choose a subcategory',
                      'Choisir une sous-catégorie'))
              : options
                  .firstWhere((c) => c.id == selectedId)
                  .nameFor(languageCode),
          onTap: _saving
              ? null
              : () async {
                  final picked = await _pickFromModal(
                    title: depth == 0
                        ? _formText('اختر القسم الرئيسي',
                            'Choose a main category',
                            'Choisir une catégorie principale')
                        : _selectionPath[depth - 1].nameFor(languageCode),
                    options: [
                      for (final category in options)
                        (category.id, category.nameFor(languageCode)),
                    ],
                    selected: selectedId,
                  );
                  if (picked != null && mounted) {
                    _selectCategory(depth, picked);
                  }
                },
        ),
      );
      fields.add(const SizedBox(height: 12));
    }
    if (_isOtherCategory) {
      fields.add(
        TextFormField(
          controller: _customCategoryName,
          maxLength: 80,
          decoration: InputDecoration(
            labelText: AppStrings.of(context)!.customProductType,
            hintText: AppStrings.of(context)!.customProductTypeHint,
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? AppStrings.of(context)!.customProductTypeRequired
              : null,
        ),
      );
      if (_selectionPath.last.slug == 'miscellaneous-other') {
        fields.add(const SizedBox(height: 8));
        fields.add(Text(_formText(
          'لو قطعتك ملابس أو أحذية أو إكسسوار، مكانها قسمها الأصلي مش متفرقات. الاسم اللي هتكتبه هيظهر على المنتج ويتفتش بيه.',
          'Clothing, shoes and accessories belong in their own sections, not Miscellaneous. The name you write shows on the product and is searchable.',
          'Vêtements, chaussures et accessoires ont leurs propres sections. Le nom saisi apparaît sur le produit et est recherchable.',
        )));
      }
      fields.add(const SizedBox(height: 12));
    }
    return fields;
  }

  int get _currentImageCount => _existingImagePaths.length + _images.length;

  Future<File?> _cropFile(File source) async {
    final strings = AppStrings.of(context)!;
    final cropped = await ImageCropper().cropImage(
      sourcePath: source.path,
      maxWidth: 1600,
      maxHeight: 1600,
      compressFormat: ImageCompressFormat.jpg,
      compressQuality: 85,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: strings.cropImageTitle,
          toolbarColor: Theme.of(context).colorScheme.surface,
          toolbarWidgetColor: Theme.of(context).colorScheme.onSurface,
          initAspectRatio: CropAspectRatioPreset.original,
          lockAspectRatio: false,
          aspectRatioPresets: [
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.square,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio16x9,
          ],
        ),
        IOSUiSettings(
          title: strings.cropImageTitle,
          aspectRatioPresets: [
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.square,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio16x9,
          ],
        ),
      ],
    );
    return cropped == null ? null : File(cropped.path);
  }

  void _showCropError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppStrings.of(context)!.cropImageFailed)),
    );
  }

  Future<void> _pickGallery() async {
    final picked = await _picker.pickMultiImage(
      imageQuality: 85,
      maxWidth: 1600,
      maxHeight: 1600,
    );
    if (!mounted || picked.isEmpty) return;

    final available = MarketplaceService.maxImages - _currentImageCount;
    if (available <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.maxEightPhotos)),
      );
      return;
    }

    final croppedFiles = <File>[];
    try {
      for (final image in picked.take(available)) {
        final cropped = await _cropFile(File(image.path));
        if (cropped != null) croppedFiles.add(cropped);
        if (!mounted) return;
      }
      if (mounted && croppedFiles.isNotEmpty) {
        setState(() {
          final wasEmpty = _currentImageCount == 0;
          _images.addAll(croppedFiles);
          if (wasEmpty) _selectedImageIndex = 0;
        });
      }
    } catch (_) {
      _showCropError();
    }
  }

  Future<void> _pickCamera() async {
    if (_currentImageCount >= MarketplaceService.maxImages) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.maxEightPhotos)),
      );
      return;
    }

    final picked = await _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
      maxWidth: 1600,
      maxHeight: 1600,
    );
    if (!mounted || picked == null) return;

    try {
      final cropped = await _cropFile(File(picked.path));
      if (mounted && cropped != null) {
        setState(() {
          final wasEmpty = _currentImageCount == 0;
          _images.add(cropped);
          if (wasEmpty) _selectedImageIndex = 0;
        });
      }
    } catch (_) {
      _showCropError();
    }
  }

  Future<void> _cropImageAt(int index) async {
    if (index < 0 || index >= _currentImageCount) return;

    if (index < _existingImagePaths.length) {
      final storagePath = _existingImagePaths[index];
      File? temporarySource;
      try {
        temporarySource = await _service.downloadImageForEditing(storagePath);
        final cropped = await _cropFile(temporarySource);
        if (!mounted || cropped == null) return;
        setState(() {
          final wasPrimary = _primaryImageIndex == index;
          _removedImagePaths.add(storagePath);
          _existingImagePaths.removeAt(index);
          _existingImageUrls.removeAt(index);
          if (_primaryImageIndex > index) {
            _primaryImageIndex--;
          } else if (wasPrimary) {
            _primaryImageIndex = _currentImageCount;
          }
          _images.add(cropped);
          _selectedImageIndex = _currentImageCount - 1;
        });
      } catch (_) {
        _showCropError();
      } finally {
        if (temporarySource != null) {
          try {
            await temporarySource.parent.delete(recursive: true);
          } catch (_) {
            // Temporary crop source cleanup is best-effort.
          }
        }
      }
      return;
    }

    final localIndex = index - _existingImagePaths.length;
    try {
      final cropped = await _cropFile(_images[localIndex]);
      if (!mounted || cropped == null) return;
      setState(() {
        _images[localIndex] = cropped;
        _selectedImageIndex = index;
      });
    } catch (_) {
      _showCropError();
    }
  }

  void _removeImageAt(int index) {
    if (index < 0 || index >= _currentImageCount) return;
    setState(() {
      if (index < _existingImagePaths.length) {
        _removedImagePaths.add(_existingImagePaths.removeAt(index));
        _existingImageUrls.removeAt(index);
      } else {
        _images.removeAt(index - _existingImagePaths.length);
      }

      if (_primaryImageIndex == index) {
        _primaryImageIndex = 0;
      } else if (_primaryImageIndex > index) {
        _primaryImageIndex--;
      }

      if (_currentImageCount == 0) {
        _selectedImageIndex = 0;
        _primaryImageIndex = 0;
      } else if (_selectedImageIndex == index) {
        _selectedImageIndex = index >= _currentImageCount ? _currentImageCount - 1 : index;
      } else if (_selectedImageIndex > index) {
        _selectedImageIndex--;
      }
    });
  }

  Widget _buildImageAt(int index, {double? width, double? height}) {
    if (index < _existingImagePaths.length) {
      return Image.network(
        _existingImageUrls[index],
        width: width,
        height: height,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Container(
          width: width,
          height: height,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: const Icon(Icons.broken_image_outlined),
        ),
      );
    }
    return Image.file(
      _images[index - _existingImagePaths.length],
      width: width,
      height: height,
      fit: BoxFit.contain,
    );
  }

  int get _uploadDoneCount => _uploadStates.values
      .where((state) => state == ImageUploadState.done)
      .length;

  /// Service reports indexes inside the newly-picked photos; the grid
  /// shows existing photos first, so offset by their count when editing.
  void _onImageUploadProgress(
    int imageIndex,
    int totalImages,
    ImageUploadState state,
  ) {
    if (!mounted) return;
    setState(() {
      _uploadTotal = totalImages;
      _uploadStates[_existingImagePaths.length + imageIndex] = state;
    });
  }

  Widget _buildImageEditor() {
    final strings = AppStrings.of(context)!;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final count = _currentImageCount;
    if (count == 0) return const SizedBox.shrink();

    final selected = _selectedImageIndex.clamp(0, count - 1).toInt();
    final isPrimary = _primaryImageIndex == selected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: _buildImageAt(selected),
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _primaryImageMarker(
                        selected: isPrimary,
                        onTap: () => _setPrimaryImage(selected),
                      ),
                      const SizedBox(width: 8),
                      _imageActionButton(
                        icon: Icons.crop_rotate,
                        tooltip: strings.cropImageTitle,
                        onTap: () => _cropImageAt(selected),
                      ),
                      const SizedBox(width: 8),
                      _imageActionButton(
                        icon: Icons.delete_outline,
                        tooltip: strings.removeImage,
                        onTap: () => _removeImageAt(selected),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  bottom: 10,
                  right: 10,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      child: Text(
                        isPrimary
                            ? (isArabic ? 'الصورة الرئيسية' : 'Main photo')
                            : (isArabic ? 'اختر النجمة لتعيينها رئيسية' : 'Tap the star to set as main'),
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                  ),
                ),
                if (_saving)
                  ColoredBox(
                    color: const Color(0x55000000),
                    child: Center(
                      child: _uploadTotal > 0
                          ? Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 32),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const CircularProgressIndicator(
                                      color: Colors.white),
                                  const SizedBox(height: 12),
                                  Text(
                                    strings.uploadingPhotosProgress(
                                      _uploadDoneCount,
                                      _uploadTotal,
                                    ),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  LinearProgressIndicator(
                                    value: _uploadTotal == 0
                                        ? null
                                        : _uploadDoneCount / _uploadTotal,
                                    color: Colors.white,
                                    backgroundColor: Colors.white38,
                                  ),
                                ],
                              ),
                            )
                          : const CircularProgressIndicator(),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(isArabic ? 'اضغط على صورة لمعاينتها' : 'Tap a photo to preview it',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        SizedBox(
          height: 76,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: count,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final active = index == selected;
              return GestureDetector(
                onTap: _saving ? null : () => setState(() => _selectedImageIndex = index),
                child: Container(
                  width: 76,
                  height: 76,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: active ? Theme.of(context).colorScheme.primary : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _buildImageAt(index, width: 72, height: 72),
                        if (_uploadStates[index] != null)
                          ColoredBox(
                            color: const Color(0x66000000),
                            child: Center(
                              child: switch (_uploadStates[index]!) {
                                ImageUploadState.uploading => const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: Colors.white,
                                    ),
                                  ),
                                ImageUploadState.done => const Icon(
                                    Icons.check_circle,
                                    color: Colors.white,
                                    size: 26,
                                  ),
                                ImageUploadState.failed => const Icon(
                                    Icons.error,
                                    color: Colors.white,
                                    size: 26,
                                  ),
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _imageActionButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: _saving ? null : onTap,
        color: Theme.of(context).colorScheme.primary,
        icon: Icon(icon),
      ),
    );
  }

  void _setPrimaryImage(int index) {
    setState(() => _primaryImageIndex = index);
  }

  Widget _primaryImageMarker({required bool selected, required VoidCallback onTap}) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return IconButton(
      tooltip: selected
          ? (isArabic ? 'الصورة الرئيسية' : 'Main photo')
          : (isArabic ? 'تعيين كصورة رئيسية' : 'Set as main photo'),
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: selected ? Theme.of(context).colorScheme.primary : Colors.white,
        foregroundColor: selected ? Colors.white : Theme.of(context).colorScheme.primary,
      ),
      onPressed: _saving ? null : onTap,
      icon: Icon(selected ? Icons.star : Icons.star_border, size: 19),
    );
  }


  Future<void> _requestAiSuggestions() async {
    if (_currentImageCount == 0 || _aiLoading || _saving) return;

    // Read inherited widget data before the first async gap.
    final languageCode = Localizations.localeOf(context).languageCode;

    setState(() {
      _aiLoading = true;
      _aiError = null;
      _aiSuggestion = null;
    });

    final files = <File>[..._images];
    final temporaryFiles = <File>[];
    try {
      for (final path in _existingImagePaths) {
        if (files.length >= 3) break;
        final temporary = await _service.downloadImageForEditing(path);
        temporaryFiles.add(temporary);
        files.add(temporary);
      }

      final suggestion = await _aiService.suggest(
        images: files,
        categories: _categories,
        title: _title.text,
        description: _description.text,
        languageCode: languageCode,
      );
      if (mounted) setState(() => _aiSuggestion = suggestion);
    } catch (error) {
      if (mounted) {
        setState(() => _aiError = friendlyError(error, Localizations.localeOf(context).languageCode).replaceFirst('Exception: ', ''));
      }
    } finally {
      for (final file in temporaryFiles) {
        try {
          await file.parent.delete(recursive: true);
        } catch (_) {
          // Temporary image cleanup is best-effort.
        }
      }
      if (mounted) setState(() => _aiLoading = false);
    }
  }

  void _applyAiSuggestion() {
    final suggestion = _aiSuggestion;
    if (suggestion == null) return;

    final categoryId = suggestion['category_id'];
    final title = suggestion['suggested_title'];
    final description = suggestion['suggested_description'];
    final price = suggestion['recommended_price'];

    final byId = {for (final category in _categories) category.id: category};
    final nextPath = <Category>[];
    var current = categoryId is String ? byId[categoryId] : null;
    while (current != null) {
      nextPath.add(current);
      current = current.parentId == null ? null : byId[current.parentId];
    }

    setState(() {
      if (title is String && title.trim().isNotEmpty) _title.text = title.trim();
      if (description is String && description.trim().isNotEmpty) {
        _description.text = description.trim();
      }
      if (nextPath.isNotEmpty) {
        _selectionPath
          ..clear()
          ..addAll(nextPath.reversed);
      }
      if (price is num && price > 0) _price.text = price.round().toString();
      _aiSuggestion = null;
    });
  }

  Widget _buildAiSuggestionCard() {
    final suggestion = _aiSuggestion!;
    final languageCode = Localizations.localeOf(context).languageCode;
    final isArabic = languageCode == 'ar';
    final isFrench = languageCode == 'fr';

    String label(String ar, String en, String fr) =>
        isArabic ? ar : isFrench ? fr : en;

    String? categoryName;
    final categoryId = suggestion['category_id'];
    if (categoryId is String) {
      for (final category in _categories) {
        if (category.id == categoryId) {
          categoryName = category.nameFor(languageCode);
          break;
        }
      }
    }

    final title = suggestion['suggested_title'] as String? ?? '';
    final description = suggestion['suggested_description'] as String? ?? '';
    final minPrice = suggestion['price_min'];
    final maxPrice = suggestion['price_max'];
    final recommendedPrice = suggestion['recommended_price'];
    final missingInfo = (suggestion['missing_info'] as List<dynamic>? ?? [])
        .whereType<String>()
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label('اقتراحات كنزا الذكية', 'Kenza AI suggestions', 'Suggestions IA Kenza'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            if (categoryName != null && categoryName.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('${label("التصنيف المقترح", "Suggested category", "Catégorie suggérée")}'),
            ],
            if (title.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('${label("العنوان", "Title", "Titre")}'),
            ],
            if (description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('${label("الوصف", "Description", "Description")}'),
            ],
            if (minPrice is num && maxPrice is num) ...[
              const SizedBox(height: 8),
              Text(
                '${label("النطاق السعري الاسترشادي", "Indicative price range", "Fourchette de prix indicative")}: '
                '${formatPrice(minPrice.toDouble())} - ${formatPrice(maxPrice.toDouble())}',
              ),
              if (recommendedPrice is num)
                Text(
                  '${label("السعر المقترح", "Suggested price", "Prix suggéré")}: '
                  '${formatPrice(recommendedPrice.toDouble())}',
                ),
              Text(
                label(
                  'السعر تقديري وليس سعرًا ملزمًا.',
                  'This is an estimate, not a required price.',
                  'Il s’agit d’une estimation, pas d’un prix imposé.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (missingInfo.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                label('معلومات ناقصة يُفضّل استكمالها:', 'Information to confirm:', 'Informations à confirmer:'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              ...missingInfo.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('• $item'),
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: _saving ? null : _applyAiSuggestion,
              child: Text(label('تطبيق الاقتراحات', 'Apply suggestions', 'Appliquer les suggestions')),
            ),
          ],
        ),
      ),
    );
  }

  String _variantText(String ar, String en, String fr) {
    final lang = Localizations.localeOf(context).languageCode;
    return lang == 'ar' ? ar : lang == 'fr' ? fr : en;
  }

  String _variantColorLabel(String value) {
    const labels = {
      'black': ['أسود', 'Black', 'Noir'], 'white': ['أبيض', 'White', 'Blanc'],
      'blue': ['أزرق', 'Blue', 'Bleu'], 'red': ['أحمر', 'Red', 'Rouge'],
      'green': ['أخضر', 'Green', 'Vert'], 'yellow': ['أصفر', 'Yellow', 'Jaune'],
      'pink': ['وردي', 'Pink', 'Rose'], 'brown': ['بني', 'Brown', 'Marron'],
      'gray': ['رمادي', 'Gray', 'Gris'], 'beige': ['بيج', 'Beige', 'Beige'],
    };
    final index = Localizations.localeOf(context).languageCode == 'ar' ? 0 : Localizations.localeOf(context).languageCode == 'fr' ? 2 : 1;
    return labels[value]![index];
  }

  /// The size system of the selected leaf category, or `null` when the
  /// category has no sizes (the size field stays free text there).
  List<String>? get _currentSizeSystem {
    if (_selectionPath.isEmpty) return null;
    return SizeSystems.systemForSlug(_selectionPath.last.slug);
  }

  /// Slug of the selected leaf category, or `null` before a category
  /// is picked. Drives the per-category measurement fields.
  String? get _currentLeafSlug {
    if (_selectionPath.isEmpty) return null;
    return _selectionPath.last.slug;
  }

  /// When editing a listing whose category has a size system, split the
  /// stored size (`"M (الطول 70 سم...)"`) into its canonical base (shown in
  /// the size dropdown) and the measurements suffix (preserved on save).
  /// Categories without a system keep the stored text untouched.
  void _splitStoredSizeForSystem() {
    if (_currentSizeSystem == null) return;
    final stored = _size.text;
    if (stored.isEmpty) return;
    _legacySizeMeasurements = SizeSystems.measurementsOf(stored);
    _size.text = SizeSystems.baseOf(stored);
  }

  /// Dropdown items for the current size system. A stored value that is
  /// not part of the system (old free-text size) is kept as a visible
  /// "legacy" item instead of being dropped silently.
  List<DropdownMenuItem<String>> _sizeDropdownItems() {
    final system = _currentSizeSystem;
    if (system == null) return const [];
    final languageCode = Localizations.localeOf(context).languageCode;
    final items = system
        .map((value) => DropdownMenuItem(
              value: value,
              child: Text(SizeSystems.labelFor(value, languageCode)),
            ))
        .toList();
    final current = SizeSystems.canonicalSize(_size.text);
    if (current.isNotEmpty && !system.contains(current)) {
      items.add(DropdownMenuItem(
        value: current,
        child: Text(_formText(
          '$current (قيمة قديمة)',
          '$current (old value)',
          '$current (ancienne valeur)',
        )),
      ));
    }
    return items;
  }

  /// The dropdown's selected value: the stored base, which is always one
  /// of [_sizeDropdownItems] (canonical or legacy), or `null` when no size
  /// is picked yet.
  String? _sizeDropdownValue() {
    final current = SizeSystems.canonicalSize(_size.text);
    return current.isEmpty ? null : current;
  }

  /// Variant-row equivalent of [_sizeDropdownItems] for a Pro seller's
  /// size draft.
  List<DropdownMenuItem<String>> _variantSizeItems(TextEditingController controller) {
    final system = _currentSizeSystem;
    if (system == null) return const [];
    final languageCode = Localizations.localeOf(context).languageCode;
    final items = system
        .map((value) => DropdownMenuItem(
              value: value,
              child: Text(SizeSystems.labelFor(value, languageCode)),
            ))
        .toList();
    final current = SizeSystems.canonicalSize(controller.text);
    if (current.isNotEmpty && !system.contains(current)) {
      items.add(DropdownMenuItem(
        value: current,
        child: Text(_variantText(
          '$current (قيمة قديمة)',
          '$current (old value)',
          '$current (ancienne valeur)',
        )),
      ));
    }
    return items;
  }

  /// Variant-row equivalent of [_sizeDropdownValue].
  String? _variantSizeValue(TextEditingController controller) {
    final current = SizeSystems.canonicalSize(controller.text);
    return current.isEmpty ? null : current;
  }

  /// Collapse stored one-row-per-size variants back into one editor row
  /// per color when they form a contiguous size range with one quantity
  /// per size, e.g. beige 42/44/46/48 x6 becomes beige 42 -> 48 x6.
  /// Existing row ids are kept per size so saving updates the same rows.
  void _groupVariantDrafts() {
    if (_variantDraftsGrouped || _variantDrafts.length < 2) return;
    _variantDraftsGrouped = true;
    final system = _currentSizeSystem;
    int orderOf(String size) {
      final index = system?.indexOf(SizeSystems.canonicalSize(size)) ?? -1;
      if (index >= 0) return index;
      return 10000 + ((double.tryParse(size) ?? 0) * 2).round();
    }
    bool contiguous(String a, String b) {
      final sizes = SizeSystems.rangeBetween(system, a, b);
      return sizes.length == 2;
    }
    final groups = <String, List<_VariantDraft>>{};
    for (final row in _variantDrafts) {
      final key = '${row.color.text.trim().toLowerCase()}|${row.quantity.text.trim()}';
      groups.putIfAbsent(key, () => []).add(row);
    }
    final grouped = <_VariantDraft>[];
    for (final rows in groups.values) {
      final sized = rows.where((r) => r.sizeFrom.text.trim().isNotEmpty).toList()
        ..sort((a, b) => orderOf(a.sizeFrom.text.trim()).compareTo(orderOf(b.sizeFrom.text.trim())));
      grouped.addAll(rows.where((r) => r.sizeFrom.text.trim().isEmpty));
      var run = <_VariantDraft>[];
      void flush() {
        if (run.isEmpty) return;
        if (run.length == 1) {
          grouped.add(run.single);
        } else {
          grouped.add(_VariantDraft(
            color: run.first.color.text,
            sizeFrom: run.first.sizeFrom.text.trim(),
            sizeTo: run.last.sizeFrom.text.trim(),
            quantity: int.tryParse(run.first.quantity.text.trim()) ?? 0,
            idsBySize: {
              for (final r in run)
                r.sizeFrom.text.trim().toLowerCase(): r.idsBySize[r.sizeFrom.text.trim().toLowerCase()],
            },
          ));
          for (final r in run) { r.dispose(); }
        }
        run = [];
      }
      for (final row in sized) {
        if (run.isNotEmpty &&
            !contiguous(run.last.sizeFrom.text.trim(), row.sizeFrom.text.trim())) {
          flush();
        }
        run.add(row);
      }
      flush();
    }
    _variantDrafts
      ..clear()
      ..addAll(grouped);
  }

  Widget _variantSizeField(TextEditingController controller, String label) {
    if (_currentSizeSystem != null) {
      return DropdownButtonFormField<String>(
        isExpanded: true,
        value: _variantSizeValue(controller),
        decoration: InputDecoration(labelText: label),
        items: _variantSizeItems(controller),
        onChanged: _saving
            ? null
            : (value) => setState(() => controller.text = value ?? ''),
      );
    }
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: _variantText('مثال: 42', 'e.g. 42', 'ex. 42'),
      ),
    );
  }

  Widget _buildVariantEditor() {
    if (!_isProSeller) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _variantText('طوّر حسابك إلى Kenza Pro', 'Upgrade to Kenza Pro', 'Passez à Kenza Pro'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(_variantText(
                'لإدارة مخزون الألوان والمقاسات وإضافة منتجات متعددة بسهولة، يمكنك طلب الانضمام إلى Kenza Pro.',
                'Request Kenza Pro to manage color and size stock and publish products more efficiently.',
                'Demandez Kenza Pro pour gérer les stocks par couleur et taille et publier plus facilement.',
              )),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _saving
                    ? null
                    : () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const ProSellerRequestScreen()),
                        ),
                icon: const Icon(Icons.storefront_outlined),
                label: Text(_variantText('اعرف مزايا Kenza Pro', 'Explore Kenza Pro', 'Découvrir Kenza Pro')),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _hasVariants,
            // Mutually exclusive with auction: stock is many pieces,
            // an auction is a single piece.
            onChanged: _saving || _sellByAuction
                ? null
                : (value) => setState(() {
                      _hasVariants = value;
                      if (value) _sellByAuction = false;
                      if (value && _variantDrafts.isEmpty) {
                        _variantDrafts.add(_VariantDraft());
                      }
                    }),
            title: Text(_variantText('إدارة مخزون الألوان والمقاسات','Manage color and size stock','Gérer le stock par couleur et taille')),
            subtitle: Text(_sellByAuction ? _variantText('غير متاح مع البيع بالمزاد، المزاد لقطعة واحدة.', 'Not available with auction selling; an auction is a single piece.', 'Indisponible avec la vente aux enchères, article unique.') : _variantText('اختياري للتجار Pro فقط. كل سطر لون واحد ونطاق مقاسات من مقاس إلى مقاس، والكمية لكل مقاس. اترك «إلى مقاس» فارغًا لمقاس واحد. السعر واحد لكل الاختيارات.','Optional for Pro Sellers. Each row is one color with a size range from/to and a quantity per size. Leave the to-size blank for a single size. One price applies to all options.','Facultatif pour les vendeurs Pro. Chaque ligne est une couleur avec une plage de tailles de/à et une quantité par taille. Laissez la taille finale vide pour une seule taille. Un seul prix pour toutes les options.')),
          ),
          if (_hasVariants) ...[
            const Divider(),
            ..._variantDrafts.asMap().entries.map((entry) {
              final i = entry.key;
              final row = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(children: [
                  Row(children: [
                    Expanded(child: TextFormField(
                      controller: row.color,
                      decoration: InputDecoration(labelText: _variantText('اللون','Color','Couleur'), hintText: _variantText('أسود','Black','Noir'), suffixIcon: PopupMenuButton<String>(icon: const Icon(Icons.palette_outlined), onSelected: (value) => setState(() => row.color.text = value), itemBuilder: (_) => ['black','white','blue','red','green','yellow','pink','brown','gray','beige'].map((value) => PopupMenuItem(value: value, child: Text(_variantColorLabel(value)))).toList())),
                    )),
                    IconButton(
                      tooltip: _variantText('حذف','Remove','Supprimer'),
                      onPressed: _saving ? null : () => setState(() {
                        final removed = _variantDrafts.removeAt(i);
                        removed.dispose();
                      }),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ]),
                  Row(children: [
                    Expanded(child: _variantSizeField(
                      row.sizeFrom,
                      _variantText('من مقاس', 'From size', 'Taille de'),
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: _variantSizeField(
                      row.sizeTo,
                      _variantText('إلى مقاس', 'To size', 'Taille à'),
                    )),
                  ]),
                  TextFormField(
                    controller: row.quantity,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: _variantText('الكمية لكل مقاس','Quantity per size','Quantité par taille')),
                    validator: (value) {
                      final q = int.tryParse((value ?? '').trim());
                      return q == null || q < 0 ? _variantText('أدخل كمية صحيحة','Enter a valid quantity','Saisissez une quantité valide') : null;
                    },
                  ),
                ]),
              );
            }),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: _saving ? null : () => setState(() => _variantDrafts.add(_VariantDraft())),
                icon: const Icon(Icons.add),
                label: Text(_variantText('إضافة لون','Add color','Ajouter une couleur')),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  String _formText(String ar, String en, String fr) {
    final language = Localizations.localeOf(context).languageCode;
    return language == 'ar' ? ar : language == 'fr' ? fr : en;
  }

  /// Stored `products.location` value for the current picker state.
  String get _composedLocation {
    if (!_locationTouched) return _originalLocation ?? '';
    final composed = _locationSelection.compose();
    return composed.isNotEmpty ? composed : (_legacyLocation ?? '');
  }

  /// Active delivery area matching the picked district, if any.
  ServiceArea? get _matchedServiceArea {
    for (final area in _serviceAreas) {
      if (EgyptLocations.matchesServiceArea(
        _locationSelection,
        governorate: area.governorate,
        city: area.city,
        nameAr: area.nameAr,
      )) {
        return area;
      }
    }
    return null;
  }

  void _onLocationChanged(EgyptLocationSelection selection) {
    setState(() {
      _locationSelection = selection;
      _locationTouched = true;
      _legacyLocation = null;
      // service_area_id follows the picked district: set only on an
      // exact active-area match, cleared when the seller moves the
      // listing outside coverage. If the area catalog failed to
      // load, keep the stored id rather than wiping it blind.
      if (_serviceAreas.isNotEmpty) {
        _serviceAreaId = _matchedServiceArea?.id;
      }
    });
  }

  Future<void> _capturePickupPoint() async {
    if (_pickupPointLoading || _saving) return;
    setState(() => _pickupPointLoading = true);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        throw Exception(_formText('فعّل خدمة الموقع على جهازك ثم حاول مرة أخرى.', 'Turn on location services and try again.', 'Activez la localisation puis réessayez.'));
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        await Geolocator.openAppSettings();
        throw Exception(_formText('فعّل صلاحية الموقع الدقيق من إعدادات التطبيق ثم أعد المحاولة.', 'Enable precise location in app settings, then try again.', 'Activez la localisation précise dans les paramètres, puis réessayez.'));
      }
      if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) {
        throw Exception(_formText('يلزم السماح لميزة الموقع أثناء استخدام التطبيق.', 'Location permission is required while using the app.', 'L’autorisation de localisation est nécessaire pendant l’utilisation.'));
      }
      final accuracy = await Geolocator.getLocationAccuracy();
      if (accuracy == LocationAccuracyStatus.reduced) {
        throw Exception(_formText('اختر الموقع الدقيق بدل الموقع التقريبي من إعدادات الهاتف.', 'Choose precise rather than approximate location in your phone settings.', 'Choisissez la localisation précise plutôt qu’approximative dans les paramètres.'));
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 25),
        ),
      );
      if (!mounted) return;
      setState(() {
        _pickupLatitude = position.latitude;
        _pickupLongitude = position.longitude;
        _pickupPointExists = true;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = friendlyError(error, Localizations.localeOf(context).languageCode).replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _pickupPointLoading = false);
    }
  }

  void _removePickupPoint() {
    setState(() {
      _pickupLatitude = null;
      _pickupLongitude = null;
      _pickupPointExists = false;
    });
  }

  /// Extra cm measurement fields, shown only for the leaf categories
  /// that need them: neck size for men's shirts, suit length for men's
  /// suits, insole length for shoes. The three conditions are mutually
  /// exclusive, so at most one field is ever shown.
  List<Widget> _extraMeasurementFields() {
    final slug = _currentLeafSlug;
    if (slug == null) return const [];
    Widget field(
      TextEditingController controller,
      String ar,
      String en,
      String fr,
    ) {
      return Expanded(
        child: TextFormField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: _formText(ar, en, fr),
            suffixText: _formText('سم', 'cm', 'cm'),
          ),
        ),
      );
    }
    if (slug == 'clothes-men-shirts') {
      return [
        const SizedBox(height: 10),
        Row(
          children: [
            field(_sizeNeckCm, 'مقاس الرقبة', 'Neck', 'Tour de cou'),
          ],
        ),
      ];
    }
    if (slug == 'clothes-men-suits') {
      return [
        const SizedBox(height: 10),
        Row(
          children: [
            field(_sizeSuitLengthCm, 'طول البدلة', 'Suit length',
                'Longueur de costume'),
          ],
        ),
      ];
    }
    if (slug.startsWith('shoes')) {
      return [
        const SizedBox(height: 10),
        Row(
          children: [
            field(_sizeInsoleCm, 'طول النعل الداخلي', 'Insole length',
                'Longueur de la semelle intérieure'),
          ],
        ),
      ];
    }
    return const [];
  }

  /// Size as stored: the size value plus any cm measurements the seller
  /// entered, e.g. "M (الطول 70 سم، الخصر 52 سم، الصدر 56 سم)".
  /// When the seller types no new measurements, the measurements that came
  /// with an edited listing ([_legacySizeMeasurements]) are kept, so
  /// re-saving never drops them.
  String _composedSize() {
    // With Pro stock on, sizes live in the variant rows; a stale
    // single size / cm measurements must not be saved alongside.
    if (_hasVariants) return '';
    final base = _size.text.trim();
    final parts = <String>[];
    final length = _sizeLengthCm.text.trim();
    final waist = _sizeWaistCm.text.trim();
    final chest = _sizeChestCm.text.trim();
    final neck = _sizeNeckCm.text.trim();
    final suitLength = _sizeSuitLengthCm.text.trim();
    final insole = _sizeInsoleCm.text.trim();
    if (length.isNotEmpty) {
      parts.add('${_formText('الطول', 'Length', 'Longueur')} $length ${_formText('سم', 'cm', 'cm')}');
    }
    if (waist.isNotEmpty) {
      parts.add('${_formText('الخصر', 'Waist', 'Tour de taille')} $waist ${_formText('سم', 'cm', 'cm')}');
    }
    if (chest.isNotEmpty) {
      parts.add('${_formText('الصدر', 'Chest', 'Poitrine')} $chest ${_formText('سم', 'cm', 'cm')}');
    }
    if (neck.isNotEmpty) {
      parts.add('${_formText('مقاس الرقبة', 'Neck', 'Tour de cou')} $neck ${_formText('سم', 'cm', 'cm')}');
    }
    if (suitLength.isNotEmpty) {
      parts.add('${_formText('طول البدلة', 'Suit length', 'Longueur de costume')} $suitLength ${_formText('سم', 'cm', 'cm')}');
    }
    if (insole.isNotEmpty) {
      parts.add('${_formText('طول النعل الداخلي', 'Insole length', 'Longueur de la semelle intérieure')} $insole ${_formText('سم', 'cm', 'cm')}');
    }
    if (parts.isNotEmpty) {
      final measurements = parts.join('، ');
      return base.isEmpty ? measurements : '$base ($measurements)';
    }
    final legacy = _legacySizeMeasurements;
    if (legacy == null || legacy.isEmpty) return base;
    return base.isEmpty ? legacy : '$base ($legacy)';
  }


  void _refreshMissing() {
    if (mounted) setState(() {});
  }

  /// One precise problem per incomplete Pro stock row, naming the row
  /// (by color when written) instead of a generic "add one valid
  /// combination" that hides which row blocks publishing while the
  /// other rows are already complete.
  List<String> _variantRowProblems() {
    final problems = <String>[];
    for (var i = 0; i < _variantDrafts.length; i++) {
      final row = _variantDrafts[i];
      final color = row.color.text.trim();
      final label = color.isEmpty
          ? _formText('سطر المخزون ${i + 1}', 'Stock row ${i + 1}',
              'Ligne de stock ${i + 1}')
          : _formText('سطر اللون $color', 'Color row $color',
              'Ligne couleur $color');
      if (color.isEmpty) {
        problems.add(_formText(
            '$label: اكتب اللون أو احذف السطر',
            '$label: write the color or remove the row',
            '$label : écrivez la couleur ou supprimez la ligne'));
      }
      final quantity = int.tryParse(row.quantity.text.trim());
      if (quantity == null || quantity < 0) {
        problems.add(_formText(
            '$label: اكتب كمية صحيحة لكل مقاس',
            '$label: enter a valid quantity per size',
            '$label : quantité valide par taille'));
      }
      final from = row.sizeFrom.text.trim();
      final to = row.sizeTo.text.trim();
      if (_currentSizeSystem != null && from.isEmpty) {
        problems.add(_formText(
            '$label: اختر «من مقاس» أو احذف السطر',
            '$label: choose a from-size or remove the row',
            '$label : choisissez une taille de début ou supprimez la ligne'));
      } else if (!row.hasValidRange(_currentSizeSystem)) {
        problems.add(_formText(
            '$label: نطاق المقاسات «$from» إلى «$to» غير صحيح، راجعه أو احذف السطر',
            '$label: size range "$from" to "$to" is not valid; fix or remove the row',
            '$label : plage de tailles « $from » à « $to » invalide'));
      }
    }
    return problems;
  }

  /// Essentials that must be complete before publishing. The publish
  /// button stays disabled and this list is shown until it is empty.
  List<String> get _missingEssentials {
    final missing = <String>[];
    if (_currentImageCount == 0) {
      missing.add(_formText('صورة واحدة على الأقل للمنتج',
          'At least one product photo', 'Au moins une photo du produit'));
    }
    if (_title.text.trim().isEmpty) {
      missing.add(_formText('عنوان المنتج', 'Product title',
          'Titre du produit'));
    }
    if (_description.text.trim().length < 20) {
      missing.add(_formText('وصف المنتج (20 حرفًا على الأقل)',
          'Product description (at least 20 characters)',
          'Description (20 caractères minimum)'));
    }
    final price = double.tryParse(_price.text.trim());
    if (price == null || price <= 0) {
      missing.add(_formText('سعر صحيح أكبر من صفر',
          'A valid price above zero', 'Un prix valide supérieur à zéro'));
    }
    if (_selectedLeafCategoryId == null) {
      missing.add(_formText('اختيار التصنيف حتى آخر مستوى',
          'Choose the category down to its last level',
          'Choisir la catégorie jusqu’au dernier niveau'));
    }
    if (_isOtherCategory && _customCategoryName.text.trim().isEmpty) {
      missing.add(_formText('اسم التصنيف المخصص',
          'Custom category name', 'Nom de catégorie personnalisé'));
    }
    if (_condition == null ||
        !ProductCondition.isSelectable(_condition)) {
      missing.add(_formText('حالة المنتج', 'Product condition',
          'État du produit'));
    }
    if (ProductCondition.requiresDefectDetails(_condition)) {
      if (!ProductCondition.hasMeaningfulDefectText(_defects.text)) {
        missing.add(_formText('كتابة العيب بوضوح',
            'Describe the defect clearly',
            'Décrire clairement le défaut'));
      }
      if (!ProductCondition.defectPhotoRequirementMet(
          imageCount: _currentImageCount,
          defectPhotoConfirmed: _defectPhotoConfirmed)) {
        missing.add(_formText(
            'صورتان على الأقل، واحدة للعيب، مع التأكيد',
            'At least two photos, one of the defect, confirmed',
            'Au moins deux photos, dont une du défaut, confirmées'));
      }
    }
    if (_hasVariants) {
      if (_variantDrafts.isEmpty) {
        missing.add(_formText('تركيبة لون/مقاس واحدة صحيحة على الأقل',
            'At least one valid color/size combination',
            'Au moins une combinaison couleur/taille valide'));
      } else {
        // Complete rows already count; only the incomplete rows are
        // named, so the seller fixes exactly those instead of being
        // told no valid combination exists.
        missing.addAll(_variantRowProblems());
        final anyPositive = _variantDrafts.any(
            (row) => (int.tryParse(row.quantity.text.trim()) ?? 0) > 0);
        if (!anyPositive) {
          missing.add(_formText(
              'سطر مخزون واحد على الأقل بكمية أكبر من صفر',
              'At least one stock row with quantity above zero',
              'Au moins une ligne de stock avec quantité supérieure à zéro'));
        }
      }
    } else {
      final quantity = int.tryParse(_quantity.text.trim());
      if (quantity == null || quantity < 1) {
        missing.add(_formText('كمية صحيحة لا تقل عن 1',
            'A quantity of at least 1', 'Une quantité d’au moins 1'));
      }
    }
    if (_sellByAuction && FeatureFlags.auctionsEnabled && !_isEditing) {
      final startPrice = double.tryParse(_price.text.trim());
      final reserve = double.tryParse(_auctionReserve.text.trim());
      if (_auctionReserve.text.trim().isNotEmpty &&
          (reserve == null ||
              (startPrice != null && reserve < startPrice))) {
        missing.add(_formText(
            'الحد الأدنى السري أكبر من سعر البداية أو يساويه',
            'Secret reserve at least the starting price',
            'Réserve secrète au moins égale au prix de départ'));
      }
      final buyNow = double.tryParse(_auctionBuyNow.text.trim());
      if (_auctionBuyNow.text.trim().isNotEmpty &&
          (buyNow == null ||
              (startPrice != null && buyNow <= startPrice) ||
              (reserve != null && buyNow < reserve))) {
        missing.add(_formText(
            'سعر شراء فوري أكبر من سعر البداية',
            'Buy-now price above the starting price',
            'Prix d’achat immédiat supérieur au prix de départ'));
      }
      if (_isProSeller ||
          _hasVariants ||
          (int.tryParse(_quantity.text.trim()) ?? 1) != 1) {
        missing.add(_formText(
            'المزاد لمنتج واحد بكمية واحدة ومن غير متغيرات',
            'Auction: single item, quantity one, no variants',
            'Enchère : article unique, quantité un, sans variantes'));
      }
    }
    if (_gender == null && !_loading) {
      missing.add(_formText('استكمال بيانات الحساب (النوع)',
          'Complete your account details (gender)',
          'Compléter les informations du compte'));
    }
    return missing.toSet().toList();
  }

  Future<void> _retryPickupPointSave() async {
    final productId = _savedProductId;
    if (productId == null ||
        _pickupLatitude == null ||
        _pickupLongitude == null) {
      return;
    }
    setState(() => _saving = true);
    try {
      await _service.saveProductPickupPoint(
        productId: productId,
        latitude: _pickupLatitude!,
        longitude: _pickupLongitude!,
      );
      if (!mounted) return;
      setState(() => _pickupWarning = null);
      Navigator.of(context).pop(true);
    } catch (error, stackTrace) {
      debugPrint('Retry pickup point save failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        setState(() => _pickupWarning = _formText(
              'لسه تعذر حفظ نقطة الاستلام. الإعلان نفسه محفوظ؛ جرّب تاني أو اقفل وعدّل الإعلان بعدين.',
              'The pickup point still could not be saved. The listing itself is saved; retry, or close and edit the listing later.',
              'Le point de retrait n’a toujours pas pu être enregistré. L’annonce est enregistrée ; réessayez ou fermez.',
            ));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final categoryId = _selectedLeafCategoryId;
    if (categoryId == null) {
      setState(() => _error = AppStrings.of(context)!.noCategoriesTryLater);
      return;
    }
    if (_currentImageCount == 0) {
      setState(() => _error = AppStrings.of(context)!.addAtLeastOnePhoto);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
      _uploadStates.clear();
      _uploadTotal = 0;
    });
    try {
      final price = double.parse(_price.text.trim());
      final condition = _condition;
      if (condition == null || !ProductCondition.isSelectable(condition)) {
        throw Exception(_formText('اختر حالة المنتج: جديد، زي الجديد، مستعمل بحالة كويسة، أو مستعمل فيه عيب', 'Choose the product condition: new, like new, used in good condition, or used with a defect', 'Choisissez l’état du produit : neuf, comme neuf, occasion en bon état, ou occasion avec un défaut'));
      }
      if (ProductCondition.requiresDefectDetails(condition)) {
        if (!ProductCondition.hasMeaningfulDefectText(_defects.text)) {
          throw Exception(_formText('اخترت «مستعمل فيه عيب»، فلازم تكتب العيب بوضوح في خانة العيوب — «لا يوجد» مش كفاية.', 'You chose "Used, with a defect", so describe the defect clearly in the defects field — "None" is not enough.', 'Vous avez choisi « Occasion, avec un défaut » ; décrivez clairement le défaut — « Aucun » ne suffit pas.'));
        }
        if (!ProductCondition.defectPhotoRequirementMet(
            imageCount: _currentImageCount,
            defectPhotoConfirmed: _defectPhotoConfirmed)) {
          throw Exception(_formText('لازم تصوّر العيب بوضوح: ضيف صورتين على الأقل للمنتج، واحدة منهم للعيب، وأكّد ده تحت خانة العيوب.', 'Photograph the defect clearly: add at least two product photos, one of them showing the defect, and confirm that below the defects field.', 'Photographiez clairement le défaut : ajoutez au moins deux photos, dont une du défaut, et confirmez-le sous le champ des défauts.'));
        }
      }
      final quantity = _hasVariants ? 1 : int.parse(_quantity.text.trim());
      if (_hasVariants) {
        final problems = _variantRowProblems();
        if (problems.isNotEmpty) throw Exception(problems.first);
      }
      final variants = _variantDrafts
          .expand((row) => row.toVariants(_currentSizeSystem))
          .toList(growable: false);
      if (_hasVariants && variants.isEmpty) {
        throw Exception(_formText('أضف تركيبة لون أو مقاس واحدة على الأقل', 'Add at least one color or size combination', 'Ajoutez au moins une combinaison de couleur ou de taille'));
      }
      if (_hasVariants) {
        final variantKeys = variants
            .map((variant) => '${(variant.color ?? '').trim().toLowerCase()}|${(variant.size ?? '').trim().toLowerCase()}')
            .toList(growable: false);
        if (variantKeys.toSet().length != variantKeys.length) {
          throw Exception(_formText('نطاقات المقاسات متداخلة لنفس اللون. عدّل النطاقات بحيث لا يتكرر مقاس لنفس اللون.', 'Size ranges overlap for the same color. Edit the ranges so no size repeats for one color.', 'Les plages de tailles se chevauchent pour la même couleur. Modifiez-les pour ne pas répéter une taille.'));
        }
      }
      final size = _composedSize();
      final brand = _brand.text.trim();
      final material = _material.text.trim();
      final defects = _defects.text.trim();
      final ProductSaveResult saveResult;
      if (_isEditing) {
        saveResult = await _service.updateProduct(
          productId: widget.product!.id,
          title: _title.text,
          description: _description.text,
          price: price,
          categoryId: categoryId,
          audience: _audience,
          condition: condition,
          location: _composedLocation,
          serviceAreaId: _serviceAreaId,
          size: size.isEmpty ? null : size,
          brand: brand.isEmpty ? null : brand,
          material: material.isEmpty ? null : material,
          defects: defects,
          quantity: quantity,
          customCategoryName: _isOtherCategory ? _customCategoryName.text.trim() : null,
          images: _images,
          removedImagePaths: _removedImagePaths,
          primaryImageIndex: _primaryImageIndex,
          hasVariants: _hasVariants,
          variants: _hasVariants ? variants : const [],
          onImageUploadProgress: _onImageUploadProgress,
        );
      } else {
        saveResult = await _service.publishProduct(
          categoryId: categoryId,
          title: _title.text,
          description: _description.text,
          price: price,
          images: _images,
          audience: _audience,
          condition: condition,
          location: _composedLocation,
          serviceAreaId: _serviceAreaId,
          size: size.isEmpty ? null : size,
          brand: brand.isEmpty ? null : brand,
          material: material.isEmpty ? null : material,
          defects: defects,
          quantity: quantity,
          customCategoryName: _isOtherCategory ? _customCategoryName.text.trim() : null,
          primaryImageIndex: _primaryImageIndex,
          hasVariants: _hasVariants,
          variants: _hasVariants ? variants : const [],
          onImageUploadProgress: _onImageUploadProgress,
        );
      }
      final productId = saveResult.productId;
      String? pickupPointWarning;
      try {
        if (_pickupLatitude != null && _pickupLongitude != null) {
          await _service.saveProductPickupPoint(
            productId: productId,
            latitude: _pickupLatitude!,
            longitude: _pickupLongitude!,
          );
        } else if (_isEditing && !_pickupPointExists) {
          await _service.removeProductPickupPoint(productId);
        }
      } catch (error, stackTrace) {
        debugPrint(
            'Listing saved but pickup point save failed: $error');
        debugPrintStack(stackTrace: stackTrace);
        pickupPointWarning = _formText(
          'تم حفظ الإعلان، لكن تعذر حفظ نقطة الاستلام. يمكنك تعديل الإعلان والمحاولة مرة أخرى.',
          'Your listing was saved, but its pickup point could not be saved. Edit the listing to retry.',
          'Votre annonce est enregistrée, mais le point de retrait n’a pas été enregistré. Modifiez l’annonce pour réessayer.',
        );
      }
      if (_sellByAuction && FeatureFlags.auctionsEnabled && !_isEditing) {
        double? optionalPrice(TextEditingController controller) =>
            controller.text.trim().isEmpty
                ? null
                : double.tryParse(controller.text.trim());
        final reservePrice = optionalPrice(_auctionReserve);
        final buyNowPrice = optionalPrice(_auctionBuyNow);
        final bidIncrement = optionalPrice(_auctionIncrement);
        final durationDays = _auctionDurationDays;
        // Capture before leaving: the auction can only start once review
        // has published the listing, which now happens in the background.
        final messenger = ScaffoldMessenger.of(context);
        final auctionFailedMessage = _formText(
          'الإعلان اتنشر، لكن المزاد ما بدأش. تقدر تبدأ المزاد من صفحة المنتج.',
          'Your listing was published, but the auction did not start. You can start it from the product page.',
          'Votre annonce est publiée, mais l’enchère n’a pas démarré. Vous pouvez la lancer depuis la page du produit.',
        );
        Future<void> startAuctionWhenPublished() async {
          final approved =
              await (saveResult.reviewCompletion ?? Future.value(true));
          if (!approved) return;
          try {
            await AuctionService().createAuction(
              productId: productId,
              startingPrice: price,
              reservePrice: reservePrice,
              buyNowPrice: buyNowPrice,
              durationDays: durationDays,
              bidIncrement: bidIncrement,
            );
          } catch (error, stackTrace) {
            debugPrint('Listing published but auction creation failed: $error');
            debugPrintStack(stackTrace: stackTrace);
            try {
              messenger.showSnackBar(
                SnackBar(content: Text(auctionFailedMessage)),
              );
            } catch (_) {
              // App already gone; the listing page still offers auction start.
            }
          }
        }

        unawaited(startAuctionWhenPublished());
      }
      if (mounted) {
        if (saveResult.reviewPending) {
          // The draft is saved and review is running in the background;
          // tell the seller and let them leave instead of waiting here.
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content:
                  Text(AppStrings.of(context)!.productUnderReviewNotice),
              duration: const Duration(seconds: 6),
            ),
          );
        }
        if (pickupPointWarning != null) {
          // Keep the form open with a persistent, visible warning and
          // a retry button instead of a transient snackbar.
          setState(() {
            _pickupWarning = pickupPointWarning;
            _savedProductId = productId;
          });
        } else {
          Navigator.of(context).pop(true);
        }
      }
    } catch (error, stackTrace) {
      debugPrint('Product save failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        setState(() => _error = error is ProductImageUploadException
            ? error.message
            : friendlyError(
                error, Localizations.localeOf(context).languageCode));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            KenzaAssetIcon('assets/add_product.png', size: 26, scale: 1.3),
            const SizedBox(width: 8),
            Flexible(
              child: Text(_isEditing ? AppStrings.of(context)!.editProductTitle : AppStrings.of(context)!.addProductTitle),
            ),
          ],
        ),
      ),
      body: _loading && _categories.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  ...[
                    const SizedBox(height: 20),
                    Text(AppStrings.of(context)!.productPhotosLimit, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _saving || _currentImageCount >= MarketplaceService.maxImages ? null : _pickGallery,
                          icon: KenzaAssetIcon('assets/gallery.png', size: 22, scale: 1.3),
                          label: Text(AppStrings.of(context)!.gallery),
                        ),
                        OutlinedButton.icon(
                          onPressed: _saving || _currentImageCount >= MarketplaceService.maxImages ? null : _pickCamera,
                          icon: KenzaAssetIcon('assets/icons/camera.png', size: 22, scale: 1.3),
                          label: Text(AppStrings.of(context)!.camera),
                        ),
                      ],
                    ),
                    _buildImageEditor(),
                  ],
                  if (_currentImageCount > 0) ...[
                    OutlinedButton.icon(
                      onPressed: _saving || _aiLoading ? null : _requestAiSuggestions,
                      icon: _aiLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome),
                      label: Text(
                        Localizations.localeOf(context).languageCode == 'ar'
                            ? 'اقتراح التصنيف والوصف والسعر بالذكاء الاصطناعي'
                            : Localizations.localeOf(context).languageCode == 'fr'
                                ? 'Suggérer catégorie, description et prix avec l’IA'
                                : 'Suggest category, description and price with AI',
                      ),
                    ),
                    if (_aiError != null)
                      Text(_aiError!, style: const TextStyle(color: Colors.red)),
                    if (_aiSuggestion != null) _buildAiSuggestionCard(),
                  ],
                  ..._buildCategoryFields(context),
                  if (_autoCategoryName != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _formText('تم اختيار الفئة تلقائيًا: $_autoCategoryName — يمكنك تغييرها', 'Category auto-selected: $_autoCategoryName — you can change it', 'Catégorie choisie automatiquement : $_autoCategoryName — modifiable'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  const SizedBox(height: 14),
                  if (_gender != null) ...[
                    _modalField(
                      label: AppStrings.of(context)!.allowedAudience,
                      valueText: _audience == 'women_only'
                          ? AppStrings.of(context)!.audienceWomenOnly
                          : _audience == 'men_only'
                              ? AppStrings.of(context)!.audienceMenOnly
                              : AppStrings.of(context)!.audienceEveryone,
                      onTap: () async {
                        final strings = AppStrings.of(context)!;
                        final picked = await _pickFromModal(
                          title: strings.allowedAudience,
                          options: [
                            ('all', strings.audienceEveryone),
                            if (_gender == 'female')
                              ('women_only', strings.audienceWomenOnly),
                            if (_gender == 'male')
                              ('men_only', strings.audienceMenOnly),
                          ],
                          selected: _audience,
                        );
                        if (picked != null && mounted) {
                          setState(() => _audience = picked);
                        }
                      },
                    ),
                    const SizedBox(height: 14),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _title,
                    maxLength: 100,
                    decoration: InputDecoration(labelText: AppStrings.of(context)!.productTitleLabel),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? AppStrings.of(context)!.productTitleRequired
                        : null,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _description,
                    maxLines: 4,
                    maxLength: 1000,
                    decoration: InputDecoration(
                      labelText: _formText('وصف المنتج (20 حرفًا على الأقل)', 'Product description (at least 20 characters)', 'Description du produit (20 caractères minimum)'),
                    ),
                    validator: (value) {
                      final description = (value ?? '').trim();
                      if (description.length < 20) {
                        return _formText(
                          'اكتب وصفًا لا يقل عن 20 حرفًا',
                          'Enter a description of at least 20 characters',
                          'Saisissez une description d’au moins 20 caractères',
                        );
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _price,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: AppStrings.of(context)!.priceEgpLabel,
                      suffixText: 'ج.م',
                    ),
                    validator: (value) {
                      final price = double.tryParse(value ?? '');
                      return price == null || price <= 0 ? AppStrings.of(context)!.priceMustBePositive : null;
                    },
                  ),
                  if (FeatureFlags.auctionsEnabled && !_isEditing && !_isProSeller && !_hasVariants && (int.tryParse(_quantity.text.trim()) ?? 1) == 1) ...[
                    const SizedBox(height: 14),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _sellByAuction,
                      // Mutually exclusive with Pro stock.
                      onChanged: _saving || _hasVariants
                          ? null
                          : (value) => setState(() {
                                _sellByAuction = value;
                                if (value) _hasVariants = false;
                              }),
                      title: Text(AppStrings.of(context)!.auctionSellByAuction),
                      subtitle: Text(_hasVariants
                          ? _formText(
                              'غير متاح مع إدارة مخزون الألوان والمقاسات، المزاد لقطعة واحدة.',
                              'Not available with color/size stock; an auction is a single piece.',
                              'Indisponible avec le stock par couleur/taille, article unique.')
                          : AppStrings.of(context)!
                              .auctionSellByAuctionHint),
                    ),
                    if (_sellByAuction) ...[
                      TextFormField(
                        controller: _auctionReserve,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                          labelText:
                              AppStrings.of(context)!.auctionReservePrice,
                          helperText:
                              AppStrings.of(context)!.auctionReserveHint,
                          helperMaxLines: 3,
                          suffixText: 'ج.م',
                        ),
                        onChanged: (_) => _refreshMissing(),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _auctionBuyNow,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                          labelText:
                              AppStrings.of(context)!.auctionBuyNowPrice,
                          helperText:
                              AppStrings.of(context)!.auctionBuyNowHint,
                          helperMaxLines: 2,
                          suffixText: 'ج.م',
                        ),
                        onChanged: (_) => _refreshMissing(),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<int>(
                        initialValue: _auctionDurationDays,
                        decoration: InputDecoration(
                            labelText:
                                AppStrings.of(context)!.auctionDuration),
                        items: [
                          for (final days in AuctionLogic.durationsDays)
                            DropdownMenuItem(
                              value: days,
                              child: Text(days == 1
                                  ? AppStrings.of(context)!
                                      .auctionDurationOneDay
                                  : AppStrings.of(context)!
                                      .auctionDurationDays(days)),
                            ),
                        ],
                        onChanged: _saving
                            ? null
                            : (value) => setState(
                                () => _auctionDurationDays = value ?? 3),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _auctionIncrement,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                          labelText:
                              AppStrings.of(context)!.auctionIncrement,
                          helperText:
                              AppStrings.of(context)!.auctionIncrementHint,
                          helperMaxLines: 3,
                          suffixText: 'ج.م',
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 14),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      _formText('حالة المنتج', 'Product condition', 'État du produit'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Text(
                    _formText('الحالة اللي هتختارها هي اللي هيشوفها المشتري قبل الدفع، وهي مرجع أي مطالبة حماية.', 'The condition you pick is what the buyer sees before paying, and the reference for any protection claim.', 'L’état choisi est celui que l’acheteur voit avant de payer, et la référence de toute réclamation de protection.'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  for (final value in ProductCondition.selectable)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: value,
                      groupValue: _condition,
                      onChanged: _saving
                          ? null
                          : (selected) =>
                              setState(() => _condition = selected),
                      title: Text(ProductCondition.label(value,
                          Localizations.localeOf(context).languageCode)!),
                      subtitle: Text(ProductCondition.definition(value,
                          Localizations.localeOf(context).languageCode)),
                    ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _defects,
                    maxLines: 2,
                    maxLength: 300,
                    decoration: InputDecoration(
                      labelText: _formText('العيوب', 'Defects', 'Défauts'),
                      hintText: _formText('اذكر أي عيوب بوضوح', 'Describe any defects clearly', 'Décrivez clairement tout défaut'),
                    ),
                    validator: (value) {
                      if (ProductCondition.requiresDefectDetails(_condition)) {
                        return ProductCondition.hasMeaningfulDefectText(value)
                            ? null
                            : _formText(
                                'اكتب العيب بوضوح — «لا يوجد» مش كفاية مع حالة «مستعمل فيه عيب»',
                                'Describe the defect clearly — "None" is not enough for "Used, with a defect"',
                                'Décrivez clairement le défaut — « Aucun » ne suffit pas');
                      }
                      return value == null || value.trim().isEmpty
                          ? _formText(
                              'اذكر العيوب، أو اكتب "لا يوجد" إن لم يكن هناك عيوب',
                              'Describe the defects, or write "None" if there are none',
                              'Décrivez les défauts, ou écrivez « Aucun » s’il n’y en a pas')
                          : null;
                    },
                  ),
                  if (ProductCondition.requiresDefectDetails(_condition))
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _defectPhotoConfirmed,
                      onChanged: _saving
                          ? null
                          : (value) => setState(
                              () => _defectPhotoConfirmed = value ?? false),
                      title: Text(_formText(
                        'صوّرت العيب بوضوح ضمن صور المنتج (صورتين على الأقل: واحدة للمنتج وواحدة للعيب)',
                        'I photographed the defect clearly among the product photos (at least two photos: one of the item, one of the defect)',
                        'J’ai photographié clairement le défaut parmi les photos du produit (au moins deux photos : une de l’article, une du défaut)')),
                    ),
                  // Pro stock toggle sits visibly before the optional
                  // details: it changes how the whole listing is
                  // entered, it is not an optional detail.
                  if (_isProSeller) ...[
                    const SizedBox(height: 14),
                    _buildVariantEditor(),
                  ],
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(_formText('تفاصيل إضافية (اختياري)', 'Additional details (optional)', 'Détails supplémentaires (facultatif)')),
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                  // Single size + cm measurements hide while Pro stock
                  // is on: sizes live in the variant rows, and one
                  // measurement set cannot describe a size range.
                  if (!_hasVariants) ...[
                  // Categories with a size system get a forced dropdown of
                  // that system's values (no free text); other categories
                  // keep the free-text field with One size / Free size.
                  if (_currentSizeSystem != null)
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: _sizeDropdownValue(),
                      decoration: InputDecoration(
                        labelText: _formText('المقاس (اختياري)', 'Size (optional)', 'Taille (facultatif)'),
                        hintText: _formText('اختره إذا كان معروفًا', 'Choose if known', 'Choisissez si connu'),
                      ),
                      items: _sizeDropdownItems(),
                      onChanged: _saving ? null : (value) => setState(() => _size.text = value ?? ''),
                    )
                  else
                    TextFormField(
                      controller: _size,
                      decoration: InputDecoration(
                        labelText: _formText('المقاس', 'Size', 'Taille'),
                        hintText: _formText('مثال: M أو 42 أو 6 سنوات', 'e.g. M, 42, age 6', 'ex. M, 42, 6 ans'),
                        suffixIcon: PopupMenuButton<String>(
                          icon: const Icon(Icons.straighten),
                          onSelected: (value) => setState(() => _size.text = value),
                          itemBuilder: (_) => SizeSystems.oneSize
                              .map((value) => PopupMenuItem(value: value, child: Text(value)))
                              .toList(),
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Text(
                    _formText('المقاسات بالسنتيمتر (اختياري)', 'Measurements in cm (optional)', 'Mesures en cm (facultatif)'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _sizeLengthCm,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: _formText('الطول', 'Length', 'Longueur'),
                            suffixText: _formText('سم', 'cm', 'cm'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: _sizeWaistCm,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: _formText('الخصر', 'Waist', 'Tour de taille'),
                            suffixText: _formText('سم', 'cm', 'cm'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: _sizeChestCm,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: _formText('الصدر', 'Chest', 'Poitrine'),
                            suffixText: _formText('سم', 'cm', 'cm'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  ..._extraMeasurementFields(),
                  ],
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _brand,
                    maxLength: 60,
                    decoration: InputDecoration(
                      labelText: _formText('الماركة (اختياري)', 'Brand (optional)', 'Marque (facultatif)'),
                      hintText: _formText('مثال: زارا', 'e.g. Zara', 'ex. Zara'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _material,
                    maxLength: 60,
                    decoration: InputDecoration(
                      labelText: _formText('الخامة (اختياري)', 'Material (optional)', 'Matière (facultatif)'),
                      hintText: _formText('مثال: قطن 100%', 'e.g. 100% cotton', 'ex. 100% coton'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      _formText('الموقع (اختياري)', 'Location (optional)', 'Lieu (facultatif)'),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(height: 8),
                  EgyptLocationSelector(
                    selection: _locationSelection,
                    enabled: !_saving,
                    // Active delivery areas are merged into the
                    // district options so coverage districts stay
                    // selectable even if the dataset lags behind.
                    extraOptions: _serviceAreas
                        .map((area) => EgyptLocations.selectionForServiceArea(
                              governorate: area.governorate,
                              city: area.city,
                              nameAr: area.nameAr,
                            ))
                        .toList(),
                    helperText: _legacyLocation != null
                        ? _formText(
                            'الموقع المحفوظ حاليًا: $_legacyLocation — اختر من القوائم لتحديثه.',
                            'Currently saved location: $_legacyLocation — pick from the lists to update it.',
                            'Lieu enregistré : $_legacyLocation — choisissez dans les listes pour le mettre à jour.')
                        : _formText(
                            'اختر المحافظة ثم المدينة ثم الحي، بدون عنوان تفصيلي.',
                            'Choose governorate, then city, then district — no street address.',
                            'Choisissez le gouvernorat, la ville, puis le quartier — sans adresse précise.'),
                    onChanged: _onLocationChanged,
                  ),
                  if (_legacyLocation != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: _saving
                            ? null
                            : () => setState(() {
                                  _legacyLocation = null;
                                  _originalLocation = null;
                                  _locationTouched = true;
                                }),
                        icon: const Icon(Icons.clear, size: 18),
                        label: Text(_formText('مسح الموقع المحفوظ', 'Clear saved location', 'Effacer le lieu enregistré')),
                      ),
                    ),
                  const SizedBox(height: 8),
                  if (_serviceAreas.isEmpty)
                    Text(
                      _formText('قائمة مناطق التوصيل قيد التجهيز؛ يمكنك إكمال الإعلان الآن.', 'Delivery areas are being configured; you can publish now.', 'Les zones de livraison sont en cours de configuration ; vous pouvez publier maintenant.'),
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else if (_matchedServiceArea != null)
                    Text(
                      _formText(
                        'منطقة توصيل متاحة: ${_matchedServiceArea!.labelFor('ar')}',
                        'Delivery area available: ${_matchedServiceArea!.labelFor('en')}',
                        'Zone de livraison disponible : ${_matchedServiceArea!.labelFor('fr')}'),
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else if (_locationSelection.district != null)
                    Text(
                      _formText(
                        'لا توجد منطقة توصيل مفعّلة مطابقة لهذا الحي حاليًا؛ يمكنك إكمال الإعلان الآن.',
                        'No active delivery area matches this district yet; you can still publish now.',
                        'Aucune zone de livraison active ne correspond à ce quartier ; vous pouvez publier maintenant.'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_formText('نقطة الاستلام الدقيقة (اختياري)', 'Exact pickup point (optional)', 'Point de retrait exact (facultatif)'), style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: 6),
                          Text(
                            _formText('تُحفظ بشكل خاص ولا تظهر للمشترين أو للزوار. استخدم موقعك وأنت موجود في مكان الاستلام.', 'Stored privately; never shown to buyers or visitors. Set it while you are at the pickup location.', 'Enregistré de façon privée, jamais affiché aux acheteurs. Définissez-le sur place.'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          if (_pickupPointExists && _pickupLatitude != null && _pickupLongitude != null)
                            Text(_formText('تم تحديد نقطة الاستلام', 'Pickup point saved', 'Point de retrait enregistré')),
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            OutlinedButton.icon(
                              onPressed: _saving || _pickupPointLoading ? null : _capturePickupPoint,
                              icon: _pickupPointLoading
                                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.my_location),
                              label: Text(_formText('استخدام موقعي الحالي', 'Use current location', 'Utiliser ma position actuelle')),
                            ),
                            if (_pickupPointExists)
                              TextButton.icon(
                                onPressed: _saving || _pickupPointLoading ? null : _removePickupPoint,
                                icon: const Icon(Icons.delete_outline),
                                label: Text(_formText('إزالة النقطة', 'Remove point', 'Supprimer le point')),
                              ),
                          ]),
                        ],
                      ),
                    ),
                  ),
                  if (!_hasVariants) ...[
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _quantity,
                        onChanged: (_) => setState(() { if ((int.tryParse(_quantity.text.trim()) ?? 1) != 1) _sellByAuction = false; }),
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: _formText('الكمية المتاحة', 'Available quantity', 'Quantité disponible'),
                      ),
                      validator: (value) {
                        if (_hasVariants) return null;
                        final quantity = int.tryParse((value ?? '').trim());
                        return quantity == null || quantity < 1
                            ? _formText('أدخل كمية صحيحة لا تقل عن 1', 'Enter a quantity of at least 1', 'Saisissez une quantité d’au moins 1')
                            : null;
                      },
                    ),
                  ],
                        ],
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],
                  if (_saving) ...[
                    const SizedBox(height: 8),
                    Text(
                      _uploadTotal > 0 &&
                              _uploadDoneCount < _uploadTotal
                          ? AppStrings.of(context)!.uploadingPhotosProgress(
                              _uploadDoneCount,
                              _uploadTotal,
                            )
                          : AppStrings.of(context)!.moderationInProgress,
                      textAlign: TextAlign.center,
                    ),
                  ],
                  if (_isEditing && widget.product!.status == 'draft') ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(_formText(
                        'الإعلان ده لسه لم يُنشر: بيتراجع (الصور والبيانات) قبل النشر للتأكد من مطابقته لسياسات كنزا. عدّل أي حاجة ناقصة وابعتُه تاني، وهيوصلك إشعار داخل التطبيق عند النشر أو الرفض مع سبب الرفض لو حصل.',
                        'This listing is not published yet: it is reviewed (photos and details) before publishing to check it follows Kanza policies. Fix anything missing and resubmit; you will get an in-app notification when it is published or rejected, with the rejection reason if any.',
                        'Cette annonce n’est pas encore publiée : elle est révisée avant publication. Corrigez ce qui manque et resoumettez ; vous serez notifié dans l’application, avec le motif en cas de refus.',
                      )),
                    ),
                  ],
                  if (_pickupWarning != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.warning_amber_outlined,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onErrorContainer),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _pickupWarning!,
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onErrorContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed:
                                    _saving ? null : _retryPickupPointSave,
                                icon: const Icon(Icons.refresh, size: 18),
                                label: Text(_formText(
                                    'إعادة حفظ نقطة الاستلام',
                                    'Retry saving pickup point',
                                    'Réessayer le point de retrait')),
                              ),
                              OutlinedButton(
                                onPressed: _saving
                                    ? null
                                    : () =>
                                        Navigator.of(context).pop(true),
                                child: Text(_formText(
                                    'إغلاق (الإعلان محفوظ)',
                                    'Close (listing is saved)',
                                    'Fermer (annonce enregistrée)')),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_missingEssentials.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _formText(
                                'قبل النشر، لسه ناقص:',
                                'Before publishing, still missing:',
                                'Avant de publier, il manque :'),
                            style:
                                const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          for (final item in _missingEssentials)
                            Text('• $item'),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _saving ||
                            _loading ||
                            _missingEssentials.isNotEmpty
                        ? null
                        : _save,
                    child: _saving
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_isEditing ? AppStrings.of(context)!.publishProductChanges : AppStrings.of(context)!.publishNewProduct),
                  ),
                ],
              ),
            ),
    );
  }
}

class _VariantDraft {
  _VariantDraft({
    String? color,
    String? sizeFrom,
    String? sizeTo,
    int quantity = 1,
    Map<String, String?> idsBySize = const {},
  })  : color = TextEditingController(text: color ?? ''),
        sizeFrom = TextEditingController(text: sizeFrom ?? ''),
        sizeTo = TextEditingController(text: sizeTo ?? ''),
        quantity = TextEditingController(text: quantity.toString()),
        idsBySize = Map.of(idsBySize);

  factory _VariantDraft.fromVariant(ProductVariant variant) => _VariantDraft(
        color: variant.color,
        sizeFrom: variant.size,
        quantity: variant.quantity,
        idsBySize: {
          (variant.size ?? '').trim().toLowerCase(): variant.id,
        },
      );

  final TextEditingController color, sizeFrom, sizeTo, quantity;

  /// Stored variant row id per size (lowercase), so expanding a range
  /// on save updates the existing rows instead of deleting/recreating
  /// them (order history references variant rows).
  final Map<String, String?> idsBySize;

  bool hasValidRange(List<String>? system) {
    final from = sizeFrom.text.trim();
    final to = sizeTo.text.trim();
    if (from.isEmpty) return to.isEmpty;
    return SizeSystems.rangeBetween(system, from, to).isNotEmpty;
  }

  /// One stored variant per size in the range, each with the row's
  /// quantity, so buyers pick a single size and stock decrements
  /// per size. No size at all stays a single color-only variant.
  List<ProductVariant> toVariants(List<String>? system) {
    final colorValue = color.text.trim().isEmpty ? null : color.text.trim();
    final qty = int.tryParse(quantity.text.trim()) ?? 0;
    final from = sizeFrom.text.trim();
    if (from.isEmpty) {
      return [
        ProductVariant(id: idsBySize[''], color: colorValue, quantity: qty),
      ];
    }
    return SizeSystems.rangeBetween(system, from, sizeTo.text.trim())
        .map((size) => ProductVariant(
              id: idsBySize[size.toLowerCase()],
              color: colorValue,
              size: size,
              quantity: qty,
            ))
        .toList(growable: false);
  }

  void dispose() {
    color.dispose();
    sizeFrom.dispose();
    sizeTo.dispose();
    quantity.dispose();
  }
}
