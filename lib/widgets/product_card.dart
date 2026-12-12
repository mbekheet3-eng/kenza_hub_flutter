import 'package:material_ui/material_ui.dart';

import '../data/size_systems.dart';
import '../models/product.dart';
import '../l10n/app_strings.dart';
import '../utils/price_format.dart';
import '../utils/product_condition.dart';

class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.onTap,
    this.isFavorite = false,
    this.onFavoriteTap,
    this.favoriteCount = 0,
  });

  final Product product;
  final VoidCallback onTap;
  final bool isFavorite;
  final VoidCallback? onFavoriteTap;

  /// Public favourite count shown beside the heart (Vinted-style).
  /// Zero hides the number; the heart alone remains.
  final int favoriteCount;

  /// Favourites at/above this mark the product «مطلوب» (in demand).
  static const int inDemandFavoriteThreshold = 10;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    final language = Localizations.localeOf(context).languageCode;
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
                  if (favoriteCount >= inDemandFavoriteThreshold)
                    PositionedDirectional(
                      start: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: const [
                            BoxShadow(color: Colors.black26, blurRadius: 4),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.local_fire_department_outlined,
                                size: 16, color: Colors.red),
                            const SizedBox(width: 4),
                            Text(
                              language == 'ar'
                                  ? 'مطلوب'
                                  : language == 'fr'
                                      ? 'En demande'
                                      : 'In demand',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.black87,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (onFavoriteTap != null)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Semantics(
                        button: true,
                        label: isFavorite
                            ? strings.removeFavoriteTooltip
                            : strings.addFavoriteTooltip,
                        child: Material(
                          color: Colors.white.withValues(alpha: 0.92),
                          elevation: 2,
                          shadowColor: Colors.black26,
                          borderRadius: BorderRadius.circular(999),
                          child: InkWell(
                            onTap: onFavoriteTap,
                            borderRadius: BorderRadius.circular(999),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: favoriteCount > 0 ? 10 : 8,
                                vertical: 7,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isFavorite
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    size: 20,
                                    color:
                                        isFavorite ? Colors.red : Colors.black54,
                                  ),
                                  if (favoriteCount > 0) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      '$favoriteCount',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.black87,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 7),
          // Fixed three lines under the image, Vinted-style: title
          // (one line, ellipsis), condition/size (one line, space
          // reserved even when empty), price always on the last line
          // at the same position on every card. Full title and variant
          // details live inside the product page.
          SizedBox(
            height: 18,
            child: Text(
              product.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.25,
              ),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 16,
            child: Text(
              _conditionSizeLine(product, language),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.3,
                color: Theme.of(context).colorScheme.secondary,
              ),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 19,
            child: Text(
              formatPrice(product.price),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
          ),
          // Price details (final price, optional protection, shipping)
          // are shown inside the product page and checkout only.
        ],
      ),
    );
  }

  String _conditionSizeLine(Product product, String language) {
    final parts = <String>[];
    final conditionLabel =
        ProductCondition.label(product.condition, language);
    if (conditionLabel != null) {
      parts.add(conditionLabel);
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
    if (product.hasVariants) {
      parts.add(product.availableQuantity == 0
          ? (language == 'ar'
              ? 'نفد المخزون'
              : language == 'fr'
                  ? 'Épuisé'
                  : 'Out of stock')
          : '${language == 'ar' ? 'المتاح' : language == 'fr' ? 'Disponible' : 'Available'}: ${product.availableQuantity}');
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
        // Same fixed three lines as the real card.
        SizedBox(height: 18, child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: bar(0.9, 14),
        )),
        const SizedBox(height: 4),
        SizedBox(height: 16, child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: bar(0.6, 12),
        )),
        const SizedBox(height: 4),
        SizedBox(height: 19, child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: bar(0.45, 15),
        )),
      ],
    );
  }
}
