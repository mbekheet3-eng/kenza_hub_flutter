/// Storage-path conventions for product images in the `product-images`
/// bucket.
///
/// Every uploaded original (max 1600px) may have a light 540px thumbnail
/// beside it: `user/product/photo.jpg` -> `user/product/photo_thumb.jpg`.
/// Cards and lists must load the thumbnail; only the product-page
/// gallery (and admin inspection) loads the original. Older products
/// and web uploads may have no thumbnail at all, so every thumbnail
/// lookup must fall back to the original path (see
/// `MarketplaceService.signedThumbnailUrls`).
///
/// The derivation is extension-agnostic: it works for `.jpg`, `.jpeg`,
/// `.webp`, `.png`, … and preserves the original extension, so a future
/// WebP original pairs with a WebP thumbnail of the same name shape.
library;

/// Thumbnail storage path for an original product-image [path].
///
/// Idempotent: a path that already names a thumbnail is returned
/// unchanged, so cleanup code can pass either form safely. A path
/// without a file extension gets `_thumb` appended.
String thumbnailPathFor(String path) {
  final slash = path.lastIndexOf('/');
  final dot = path.lastIndexOf('.');
  if (dot <= slash + 1) {
    // No extension (or a dotfile-style name): append the marker.
    return path.endsWith('_thumb') ? path : '${path}_thumb';
  }
  final stem = path.substring(0, dot);
  if (stem.endsWith('_thumb')) return path;
  return '${stem}_thumb${path.substring(dot)}';
}

/// Whether [path] already names a thumbnail (see [thumbnailPathFor]).
bool isThumbnailPath(String path) {
  final slash = path.lastIndexOf('/');
  final dot = path.lastIndexOf('.');
  final stem = dot > slash + 1 ? path.substring(0, dot) : path;
  return stem.endsWith('_thumb');
}
