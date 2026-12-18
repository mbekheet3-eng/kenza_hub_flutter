import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/egypt_locations.dart';
import '../l10n/app_strings.dart';
import '../utils/friendly_error.dart';
import '../models/product.dart';
import '../services/marketplace_service.dart';
import '../services/seller_follow_service.dart';
import '../utils/relative_time.dart';
import '../widgets/egypt_location_selector.dart';
import '../widgets/member_avatar.dart';
import '../widgets/product_card.dart';
import '../services/deep_link_service.dart';
import 'product_detail_screen.dart';

class SellerProfileScreen extends StatefulWidget {
  const SellerProfileScreen({super.key, required this.sellerId});
  final String sellerId;
  @override
  State<SellerProfileScreen> createState() => _SellerProfileScreenState();
}

class _SellerProfileScreenState extends State<SellerProfileScreen> {
  final _service = MarketplaceService();
  Map<String, dynamic>? _profile;
  Map<String, dynamic>? _details;
  Map<String, dynamic>? _store;
  List<Product> _products = [];
  int _productCount = 0;
  int _soldCount = 0;
  bool _loading = true;
  bool _savingLocation = false;
  bool _following = false;
  int? _followerCount;
  final _followService = SellerFollowService();
  String? _error;
  bool get _isOwnProfile => Supabase.instance.client.auth.currentUser?.id == widget.sellerId;

  @override
  void initState() { super.initState(); _load(); _loadFollow(); }

  Future<void> _loadFollow() async {
    // Server follows with on-device fallback (see SellerFollowService).
    final results = await Future.wait<dynamic>([
      _followService.isFollowing(widget.sellerId),
      _followService.followerCount(widget.sellerId),
    ]);
    if (!mounted) return;
    setState(() {
      _following = results[0] as bool;
      _followerCount = results[1] as int?;
    });
  }

  Future<void> _shareStore() async {
    final slug = _store?['slug'] as String?;
    if (slug == null || slug.isEmpty) return;
    final name = (_store?['store_name'] as String?)?.trim();
    final displayName = name != null && name.isNotEmpty
        ? name
        : AppStrings.of(context)!.sellerOnKenza;
    final text = '$displayName\nاشترى وبيع.. فلوسك محمية\n'
        '${DeepLinkService.storeLink(slug)}';
    await SharePlus.instance.share(ShareParams(text: text));
  }

  Future<void> _toggleFollow() async {
    final following = await _followService.toggleFollow(widget.sellerId);
    if (!mounted) return;
    setState(() {
      _following = following;
      if (_followerCount != null) {
        _followerCount = (_followerCount! + (following ? 1 : -1))
            .clamp(0, 1 << 31);
      }
    });
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final values = await Future.wait<dynamic>([
        _service.getPublicMemberProfile(widget.sellerId),
        _service.getPublishedProductsBySeller(widget.sellerId),
        _service.getPublishedProductCountBySeller(widget.sellerId),
        _service.getSellerPublicDetails(widget.sellerId),
        // Sold count must never break the screen if the RPC is missing.
        _service.getSellerSoldCount(widget.sellerId).catchError((_) => 0),
      ]);
      if (!mounted) return;
      setState(() {
        _profile = values[0] as Map<String, dynamic>?;
        _products = values[1] as List<Product>;
        _productCount = values[2] as int;
        _details = values[3] as Map<String, dynamic>;
        _soldCount = values[4] as int;
      });
      try {
        final store = await Supabase.instance.client.from('stores').select('*').eq('owner_id', widget.sellerId).maybeSingle();
        if (mounted && store != null) setState(() => _store = Map<String, dynamic>.from(store));
      } catch (_) {}
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error, Localizations.localeOf(context).languageCode));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editLocation() async {
    final strings = AppStrings.of(context)!;
    final location = _details?['location'] as Map<String, dynamic>?;
    // Stored governorate/city/area are free text from the old dialog;
    // parse them into the cascading picker. If they do not parse,
    // keep them as legacy and re-save verbatim unless the seller
    // picks a location from the lists.
    var selection = EgyptLocations.parseParts([
      location?['governorate'] as String?,
      location?['city'] as String?,
      location?['area'] as String?,
    ]);
    final legacyGovernorate = location?['governorate'] as String?;
    final legacyCity = location?['city'] as String?;
    final legacyArea = location?['area'] as String?;
    final hasLegacy = selection.isEmpty &&
        ((legacyGovernorate?.trim().isNotEmpty ?? false) ||
            (legacyCity?.trim().isNotEmpty ?? false));
    var touched = false;
    final result = await showDialog<Map<String, String?>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(strings.sellerLocationTitle),
          content: SingleChildScrollView(
            child: SizedBox(
              width: double.maxFinite,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(strings.sellerLocationPrivacy),
                const SizedBox(height: 12),
                EgyptLocationSelector(
                  selection: selection,
                  helperText: hasLegacy && !touched
                      ? '${legacyGovernorate ?? ''}، ${legacyCity ?? ''}'
                          '${(legacyArea?.trim().isNotEmpty ?? false) ? '، $legacyArea' : ''}'
                      : null,
                  onChanged: (value) => setDialogState(() {
                    selection = value;
                    touched = true;
                  }),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(strings.cancelLabel)),
            if (location != null)
              TextButton(
                  onPressed: () =>
                      Navigator.pop(dialogContext, {'action': 'hide'}),
                  child: Text(strings.sellerLocationHide)),
            FilledButton(
              onPressed: () {
                if (!touched && location != null) {
                  // Untouched: re-save the stored parts verbatim,
                  // including a district the dataset does not know.
                  Navigator.pop(dialogContext, {
                    'action': 'save',
                    'governorate': legacyGovernorate?.trim() ?? '',
                    'city': legacyCity?.trim() ?? '',
                    'area': legacyArea?.trim() ?? '',
                  });
                  return;
                }
                // seller_public_locations requires governorate + city;
                // the district (area) stays optional.
                if (selection.governorate == null ||
                    selection.city == null) {
                  return;
                }
                Navigator.pop(dialogContext, {
                  'action': 'save',
                  'governorate': selection.governorate,
                  'city': selection.city,
                  'area': selection.district ?? '',
                });
              },
              child: Text(strings.sellerLocationSave),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    setState(() => _savingLocation = true);
    try {
      if (result['action'] == 'hide') {
        await _service.removeSellerPublicLocation();
      } else {
        await _service.saveSellerPublicLocation(
          governorate: result['governorate']!, city: result['city']!, area: result['area'],
        );
      }
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.sellerLocationSaved)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(strings.sellerLocationSaveFailed)));
    } finally {
      if (mounted) setState(() => _savingLocation = false);
    }
  }

  Widget _badge(String type, AppStrings strings) {
    final label = switch (type) {
      'phone' => strings.verifiedPhoneBadge,
      'identity' => strings.verifiedIdentityBadge,
      'store' => strings.verifiedStoreBadge,
      _ => type,
    };
    return Chip(avatar: const Icon(Icons.verified, size: 18, color: Colors.green), label: Text(label), visualDensity: VisualDensity.compact);
  }

  String _storeTypeLabel(String? type, String lang) {
    const labels = {
      'wekala_corner': ['سوق الوكالة', 'Wekala Market', 'Marché Wekala'],
      'wekala_markets': ['سوق الوكالة', 'Wekala Market', 'Marché Wekala'],
      'online_store': ['متجر أونلاين', 'Online store', 'Boutique en ligne'],
      'social_stores': ['متجر أونلاين', 'Online store', 'Boutique en ligne'],
      'physical_shop': ['متجر محلي', 'Local shop', 'Boutique locale'],
      'local_brands': ['متاجر استوك', 'Stock stores', 'Boutiques de stock'],
      'kenza_stock': ['متاجر استوك', 'Stock stores', 'Boutiques de stock'],
      'individual_seller': ['متاجر استوك', 'Stock stores', 'Boutiques de stock'],
    };
    final v = labels[type];
    if (v == null) return '';
    return lang == 'ar' ? v[0] : lang == 'fr' ? v[2] : v[1];
  }

  String _storeSinceLabel(String? iso, String lang) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    if (d == null) return '';
    const months = {
      'ar': ['يناير','فبراير','مارس','أبريل','مايو','يونيو','يوليو','أغسطس','سبتمبر','أكتوبر','نوفمبر','ديسمبر'],
      'en': ['January','February','March','April','May','June','July','August','September','October','November','December'],
      'fr': ['janvier','février','mars','avril','mai','juin','juillet','août','septembre','octobre','novembre','décembre'],
    };
    final month = (months[lang] ?? months['en']!)[d.month - 1];
    return lang == 'ar'
        ? 'على كنزا من $month ${d.year}'
        : lang == 'fr'
            ? 'Sur Kenza depuis $month ${d.year}'
            : 'On Kenza since $month ${d.year}';
  }

  Widget _storeHeader(AppStrings strings) {
    final store = _store;
    if (store == null) return const SizedBox.shrink();
    final lang = Localizations.localeOf(context).languageCode;
    final name = (store['store_name'] as String?)?.trim() ?? '';
    final logo = (store['logo_url'] as String?)?.trim() ?? '';
    final description = (store['description'] as String?)?.trim() ?? '';
    final area = (store['activity_area'] as String?)?.trim() ?? '';
    final type = _storeTypeLabel(store['store_type'] as String?, lang);
    final since = _storeSinceLabel(store['created_at']?.toString(), lang);
    final meta = <String>[
      if (type.isNotEmpty) type,
      if (area.isNotEmpty) '📍 $area',
      '$_productCount ${strings.productsCount}',
      if (since.isNotEmpty) since,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CircleAvatar(
                radius: 32,
                backgroundImage: logo.isNotEmpty ? NetworkImage(logo) : null,
                child: logo.isEmpty
                    ? Text(name.isNotEmpty ? name.substring(0, 1) : 'ك',
                        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800))
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name.isNotEmpty ? name : strings.sellerOnKenza,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final m in meta)
                    Chip(label: Text(m), visualDensity: VisualDensity.compact),
                ]),
              ])),
            ]),
            if (description.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(description),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _aboutSection(AppStrings strings) {
    final location = _details?['location'] as Map<String, dynamic>?;
    final summary = _details?['summary'] as Map<String, dynamic>?;
    final badges = (_details?['badges'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    final average = (summary?['average_rating'] as num?)?.toDouble();
    final count = (summary?['review_count'] as num?)?.toInt() ?? 0;
    // Drop repeated parts: the stored city and governorate are often the
    // same value ("المعادي، القاهرة، القاهرة"), so show each part once.
    final locationParts = location == null
        ? <String>[]
        : [location['area'], location['city'], location['governorate']]
            .whereType<String>()
            .map((v) => v.trim())
            .where((v) => v.isNotEmpty)
            .toList();
    final seenLocationParts = <String>{};
    final dedupedLocation = locationParts
        .where((part) => seenLocationParts.add(part.toLowerCase()))
        .join('، ');
    final locationText = location == null || dedupedLocation.isEmpty
        ? strings.sellerLocationNotShared
        : dedupedLocation;
    final lastActive = DateTime.tryParse(
      (_profile?['last_active_at'] as Object?)?.toString() ?? '',
    );
    final isActiveToday = lastActive != null &&
        DateTime.now().difference(lastActive.toLocal()).inHours < 24;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        if (badges.isNotEmpty) ...[
          Wrap(spacing: 6, children: badges.map((b) => _badge(b['badge_type'] as String, strings)).toList()),
          const SizedBox(height: 12),
        ],
        Row(children: [
          const Icon(Icons.location_on_outlined, size: 20), const SizedBox(width: 8),
          Expanded(child: Text(locationText)),
          if (_isOwnProfile)
            IconButton(
              tooltip: strings.sellerLocationEdit,
              onPressed: _savingLocation ? null : _editLocation,
              icon: _savingLocation
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.edit_location_alt_outlined),
            ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          const Icon(Icons.star, color: Colors.amber), const SizedBox(width: 6),
          Text(average == null ? strings.sellerNoReviews : '${average.toStringAsFixed(1)} / 5 ($count)'),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          const Icon(Icons.shopping_bag_outlined, size: 20), const SizedBox(width: 6),
          Text(strings.sellerSoldCountLabel(_soldCount)),
        ]),
        if (lastActive != null) ...[
          const SizedBox(height: 10),
          Row(children: [
            Icon(
              isActiveToday ? Icons.circle : Icons.schedule_outlined,
              size: isActiveToday ? 12 : 20,
              color: isActiveToday ? Colors.green : null,
            ),
            const SizedBox(width: 6),
            Text(isActiveToday
                ? strings.sellerActiveToday
                : '${strings.sellerLastActiveLabel} ${formatRelativeTime(lastActive, strings)}'),
          ]),
        ],
        if ((_store?['slug'] as String?)?.isNotEmpty == true) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: _shareStore, icon: const Icon(Icons.share_outlined), label: Text(strings.shareStore)),
        ],
        if ((_store?['facebook_url'] as String?)?.isNotEmpty == true) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(_store!['facebook_url'] as String), mode: LaunchMode.externalApplication), icon: const Icon(Icons.facebook), label: const Text('Facebook')),
        ],
        if ((_store?['instagram_url'] as String?)?.isNotEmpty == true) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse(_store!['instagram_url'] as String), mode: LaunchMode.externalApplication), icon: const Icon(Icons.camera_alt_outlined), label: const Text('Instagram')),
        ],
      ],
    );
  }

  Widget _reviewsSection(AppStrings strings) {
    final summary = _details?['summary'] as Map<String, dynamic>?;
    final reviews = (_details?['reviews'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    final average = (summary?['average_rating'] as num?)?.toDouble();
    final count = (summary?['review_count'] as num?)?.toInt() ?? 0;
    if (reviews.isEmpty) {
      return Center(child: Text(strings.sellerNoReviews));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(children: [
          const Icon(Icons.star, color: Colors.amber), const SizedBox(width: 6),
          Text(average == null ? strings.sellerNoReviews : '${average.toStringAsFixed(1)} / 5 ($count)'),
        ]),
        const SizedBox(height: 8),
        ...reviews.map((review) {
          final rating = (review['rating'] as num?)?.toInt() ?? 0;
          final comment = (review['comment'] as String?)?.trim() ?? '';
          final date = DateTime.tryParse(review['created_at']?.toString() ?? '')?.toLocal();
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(radius: 18, child: Text(friendlyError(rating, Localizations.localeOf(context).languageCode))),
            title: Row(children: List.generate(5, (i) => Icon(i < rating ? Icons.star : Icons.star_border, size: 16, color: Colors.amber))),
            subtitle: comment.isEmpty ? null : Text(comment, maxLines: 4, overflow: TextOverflow.ellipsis),
            trailing: date == null ? null : Text(
              '${date.day}/${date.month}/${date.year}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          );
        }),
      ],
    );
  }

  Widget _productsTab(AppStrings strings) {
    if (_products.isEmpty) {
      return Center(child: Text(strings.noPublishedProducts));
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 16, childAspectRatio: 0.50,
      ),
      itemCount: _products.length,
      itemBuilder: (context, index) {
        final product = _products[index];
        return ProductCard(product: product, onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => ProductDetailScreen(productId: product.id)),
        ));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    final sellerName = (_profile?['first_name'] as String?)?.trim();
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.sellerOnKenza),
        actions: [
          if ((_store?['slug'] as String?)?.isNotEmpty == true)
            IconButton(
              tooltip: strings.shareStore,
              onPressed: _shareStore,
              icon: const Icon(Icons.share_outlined),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(strings.sellerStoreLoadError), const SizedBox(height: 8),
                  Text(_error!, textAlign: TextAlign.center), const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: Text(strings.retryAction)),
                ])))
              : DefaultTabController(
                  length: 3,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                        child: Row(children: [
                          MemberAvatar(avatarUrl: _profile?['avatar_url'] as String?, radius: 38),
                          const SizedBox(width: 14),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(sellerName?.isNotEmpty == true ? sellerName! : strings.memberFallbackName,
                              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                            const SizedBox(height: 5), Text(strings.sellerOnKenza),
                            const SizedBox(height: 5), Text('$_productCount ${strings.productsCount}'),
                            if (_followerCount != null) ...[
                              const SizedBox(height: 5),
                              Text('$_followerCount ${Localizations.localeOf(context).languageCode == 'ar' ? 'متابِع' : Localizations.localeOf(context).languageCode == 'fr' ? 'abonnés' : 'followers'}'),
                            ],
                            Builder(builder: (context) {
                              final summary = _details?['summary'] as Map<String, dynamic>?;
                              final average = (summary?['average_rating'] as num?)?.toDouble();
                              final count = (summary?['review_count'] as num?)?.toInt() ?? 0;
                              final lastActive = DateTime.tryParse((_profile?['last_active_at'] as Object?)?.toString() ?? '');
                              final lang = Localizations.localeOf(context).languageCode;
                              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                const SizedBox(height: 5),
                                Row(children: [
                                  const Icon(Icons.star, color: Colors.amber, size: 18),
                                  const SizedBox(width: 4),
                                  Text(average == null ? strings.sellerNoReviews : '${average.toStringAsFixed(1)} ($count)'),
                                ]),
                                if (lastActive != null) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    DateTime.now().difference(lastActive.toLocal()).inHours < 24
                                        ? strings.sellerActiveToday
                                        : '${strings.sellerLastActiveLabel} ${formatRelativeTime(lastActive, strings)}',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                                if (!_isOwnProfile) ...[
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed: _toggleFollow,
                                    icon: Icon(_following ? Icons.check : Icons.person_add_outlined, size: 18),
                                    label: Text(_following
                                        ? (lang == 'ar' ? 'بتابعه' : lang == 'fr' ? 'Suivi' : 'Following')
                                        : (lang == 'ar' ? 'متابعة' : lang == 'fr' ? 'Suivre' : 'Follow')),
                                  ),
                                ],
                              ]);
                            }),
                          ])),
                        ]),
                      ),
                      _storeHeader(strings),
                      TabBar(
                        tabs: [
                          Tab(text: strings.sellerProductsTab),
                          Tab(text: strings.sellerReviewsTab),
                          Tab(text: strings.sellerAboutTab),
                        ],
                      ),
                      Expanded(
                        child: TabBarView(
                          children: [
                            _productsTab(strings),
                            _reviewsSection(strings),
                            _aboutSection(strings),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }
}
