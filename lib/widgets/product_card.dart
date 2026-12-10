import 'package:material_ui/material_ui.dart';

import '../data/egypt_locations.dart';
import '../data/size_systems.dart';
import '../models/product.dart';
import '../l10n/app_strings.dart';
import '../utils/price_format.dart';

class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.onTap,
    this.isFavorite = false,
    this.onFavoriteTap,
  });

  final Product product;
  final VoidCallback onTap;
  final bool isFavorite;
  final VoidCallback? onFavoriteTap;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    final language = Localizations.localeOf(context).languageCode;
    final locationLine = _locationLine(product);
    // Decode grid thumbnails near their rendered physical size instead of
    // keeping the full-resolution upload in memory for every visible card.
    final imageDecodeSize = (MediaQuery.sizeOf(context).width *
            MediaQuery.devicePixelRatioOf(context) /
            2)
        .round()
        .clamp(320, 540);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 3 / 4,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  product.primaryImage == null
                      ? const ColoredBox(
                          color: Color(0xFFEDEDF4),
                          child: Icon(Icons.image_outlined, size: 42),
                        )
                      : Image.network(
                          product.primaryImage!,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.medium,
                          gaplessPlayback: true,
                          cacheWidth: imageDecodeSize,
                          cacheHeight: (imageDecodeSize * 4 / 3).round(),
                          // Skeleton box while the image loads, so the
                          // card never floats as text on white.
                          loadingBuilder: (context, child, progress) =>
                              progress == null
                                  ? child
                                  : const ColoredBox(
                                      color: Color(0xFFEDEDF4),
                                    ),
                          errorBuilder: (_, __, ___) => const ColoredBox(
                            color: Color(0xFFEDEDF4),
                            child: Icon(Icons.broken_image_outlined, size: 42),
                          ),
                        ),
                  if (onFavoriteTap != null)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: IconButton(
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            foregroundColor: isFavorite ? Colors.red : Colors.white,
                            side: BorderSide.none,
                          ),
                          tooltip: isFavorite
                              ? strings.removeFavoriteTooltip
                              : strings.addFavoriteTooltip,
                          visualDensity: VisualDensity.compact,
                          onPressed: onFavoriteTap,
                          icon: Icon(
                            isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: isFavorite ? Colors.red : Colors.white,
                          ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            product.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              height: 1.25,
            ),
          ),
          if (product.condition != null || product.size?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 4),
            Text(
              _conditionSizeLine(product, language),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.secondary,
              ),
            ),
          ],
          if (locationLine != null) ...[
            const SizedBox(height: 3),
            Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 14,
                  color: Theme.of(context).colorScheme.secondary,
                ),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(
                    locationLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.secondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (product.hasVariants) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 2,
              children: product.variants.map((v) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('${v.colorLabel(language)}${v.color != null && v.size != null ? ' / ' : ''}${v.size ?? ''}', style: const TextStyle(fontSize: 10)),
              )).toList(),
            ),
            Text(
              product.availableQuantity == 0
                  ? (language == 'ar' ? 'نفد المخزون' : language == 'fr' ? 'Épuisé' : 'Out of stock')
                  : '${language == 'ar' ? 'المتاح' : language == 'fr' ? 'Disponible' : 'Available'}: ${product.availableQuantity}',
              style: TextStyle(fontSize: 11, color: product.availableQuantity == 0 ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.secondary),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            formatPrice(product.price),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  /// Product place as shown on the card, e.g. "القاهرة / الزمالك":
  /// governorate first, then the district (or the city when no
  /// district is saved). Legacy free text that does not parse is
  /// shown as stored, and an unrecognised district part is kept
  /// rather than dropped.
  String? _locationLine(Product product) {
    final stored = product.location?.trim();
    if (stored == null || stored.isEmpty) return null;
    final selection = EgyptLocations.parse(stored);
    final governorate = selection.governorate;
    if (governorate == null) return stored;
    var area = selection.district;
    if (area == null) {
      final known = {
        EgyptLocations.normalizeKey(governorate),
        if (selection.city != null)
          EgyptLocations.normalizeKey(selection.city!),
      };
      for (final part in stored.split(RegExp(r'[،,]|\s-\s'))) {
        final value = part.trim();
        if (value.isNotEmpty &&
            !known.contains(EgyptLocations.normalizeKey(value))) {
          area = value;
          break;
        }
      }
    }
    area ??= selection.city != governorate ? selection.city : null;
    return area == null ? governorate : '$governorate / $area';
  }

  /// Condition and size as shown on the card, e.g. "مستعمل • مقاس M".
  String _conditionSizeLine(Product product, String language) {
    final parts = <String>[];
    if (product.condition != null) {
      parts.add(product.condition == 'new'
          ? (language == 'ar' ? 'جديد' : language == 'fr' ? 'Neuf' : 'New')
          : (language == 'ar' ? 'مستعمل' : language == 'fr' ? 'Occasion' : 'Used'));
    }
    final size = product.size?.trim() == null
        ? null
        : SizeSystems.labelFor(product.size!.trim(), language);
    if (size != null && size.isNotEmpty) {
      parts.add(size == 'مقاس واحد' || size == 'Taille unique'
          ? size
          : language == 'ar'
              ? 'مقاس $size'
              : language == 'fr'
                  ? 'Taille $size'
                  : 'Size $size');
    }
    return parts.join(' • ');
  }
}

/// Placeholder with the same shape as [ProductCard] (image box, title
/// lines, price line) shown while products load, so the grid reads as
/// loading instead of broken.
class ProductCardSkeleton extends StatelessWidget {
  const ProductCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget bar(double widthFactor, double height) => FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: widthFactor,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: const Color(0xFFEDEDF4),
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 3 / 4,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFFEDEDF4),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
        const SizedBox(height: 7),
        bar(0.9, 14),
        const SizedBox(height: 6),
        bar(0.6, 14),
        const SizedBox(height: 8),
        bar(0.45, 15),
      ],
    );
  }
}
