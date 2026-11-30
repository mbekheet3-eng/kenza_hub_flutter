import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_strings.dart';
import '../models/product.dart';
import '../services/marketplace_service.dart';
import '../utils/relative_time.dart';
import '../widgets/member_avatar.dart';
import '../widgets/product_card.dart';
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
  List<Product> _products = [];
  int _productCount = 0;
  int _soldCount = 0;
  bool _loading = true;
  bool _savingLocation = false;
  String? _error;
  bool get _isOwnProfile => Supabase.instance.client.auth.currentUser?.id == widget.sellerId;

  @override
  void initState() { super.initState(); _load(); }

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
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editLocation() async {
    final strings = AppStrings.of(context)!;
    final location = _details?['location'] as Map<String, dynamic>?;
    final governorate = TextEditingController(text: location?['governorate'] as String? ?? '');
    final city = TextEditingController(text: location?['city'] as String? ?? '');
    final area = TextEditingController(text: location?['area'] as String? ?? '');
    final result = await showDialog<Map<String, String?>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.sellerLocationTitle),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(strings.sellerLocationPrivacy),
          const SizedBox(height: 10),
          TextField(controller: governorate, maxLength: 80, decoration: InputDecoration(labelText: strings.sellerLocationGovernorate)),
          TextField(controller: city, maxLength: 100, decoration: InputDecoration(labelText: strings.sellerLocationCity)),
          TextField(controller: area, maxLength: 100, decoration: InputDecoration(labelText: strings.sellerLocationAreaOptional)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(strings.cancelLabel)),
          if (location != null)
            TextButton(onPressed: () => Navigator.pop(dialogContext, {'action': 'hide'}), child: Text(strings.sellerLocationHide)),
          FilledButton(
            onPressed: () {
              if (governorate.text.trim().length < 2 || city.text.trim().length < 2) return;
              Navigator.pop(dialogContext, {
                'action': 'save', 'governorate': governorate.text.trim(),
                'city': city.text.trim(), 'area': area.text.trim(),
              });
            },
            child: Text(strings.sellerLocationSave),
          ),
        ],
      ),
    );
    governorate.dispose(); city.dispose(); area.dispose();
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
            leading: CircleAvatar(radius: 18, child: Text(rating.toString())),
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
        crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 16, childAspectRatio: 0.55,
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
      appBar: AppBar(title: Text(strings.sellerOnKenza)),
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
                          ])),
                        ]),
                      ),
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
