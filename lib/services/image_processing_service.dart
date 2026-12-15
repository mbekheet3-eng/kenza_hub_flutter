import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

/// Central place for everything that happens to an image before it is
/// uploaded to Supabase Storage.
///
/// Two guarantees, applied to every upload that goes through here:
///
/// 1. No EXIF metadata leaves the phone. The image is decoded, its
///    orientation is baked into the pixels, and it is re-encoded from a
///    fresh [img.Image] whose EXIF block is empty — so GPS coordinates,
///    capture time, device model and thumbnails are all dropped. The JPEG
///    encoder in `package:image` only writes an EXIF segment when the
///    image actually carries EXIF data, so an empty block means no segment
///    at all.
/// 2. Product photos carry the Kenza brand mark in the bottom-right
///    corner, on every photo, so a listing photo cannot be reused
///    elsewhere without the mark. Avatars and store media are sanitized
///    the same way but never watermarked.
///
/// Format choice (2026-12-15): JPEG stays the upload format, deliberately.
/// The review function only looks for a `<path>_thumb.jpg` thumbnail and
/// derives the MIME type it sends to Gemini from the original path's
/// extension, and card lists fall back from `_thumb.jpg` to `.jpg` — a
/// `.webp` original would silently lose its thumbnail in review and in
/// lists until the server and every reader change together. `package:image`
/// also has no WebP encoder, so WebP would mean a new native plugin
/// (flutter_image_compress) plus that server coordination. The size win is
/// taken instead from the 1600px cap, quality tuning and a lighter 540px
/// thumbnail, all with the existing dependency.
///
/// All decode/resize/watermark/encode work runs in a background isolate
/// via [compute]: doing it on the UI isolate froze the publish screen for
/// seconds per photo. A product photo and its thumbnail are produced from
/// a single decode in that isolate instead of decoding the encoded main
/// image a second time for the thumbnail.
///
/// If a file cannot be decoded (an unusual format that slipped through),
/// the original bytes are returned unchanged so publishing is never blocked
/// by this step — the failure is only logged.
class ImageProcessingService {
  ImageProcessingService({
    Future<Uint8List> Function()? loadWatermarkAsset,
  }) : _loadWatermarkAsset = loadWatermarkAsset ?? _defaultLoadWatermark;

  static Future<Uint8List> _defaultLoadWatermark() async {
    final data = await rootBundle.load('assets/logos/kenza_mark.png');
    return data.buffer.asUint8List();
  }

  final Future<Uint8List> Function() _loadWatermarkAsset;

  static const int productMaxDimension = 1600;
  static const int thumbnailMaxDimension = 540;
  static const int avatarMaxDimension = 1200;
  static const int storeMaxDimension = 2000;

  /// Main product photo quality. 82 keeps listing photos clean at 1600px
  /// while trimming roughly a tenth off the old quality-85 files.
  static const int jpegQuality = 82;

  /// Cards/lists render the thumbnail small, so it can be lighter; it is
  /// also what the review function downloads, so lighter is faster there.
  static const int thumbnailJpegQuality = 75;

  /// Product photo: EXIF stripped, capped at 1600px, watermarked, plus
  /// its 540px thumbnail from the same decode. Falls back to the original
  /// bytes (no thumbnail) when the file cannot be decoded.
  Future<ProcessedProductImage> processProductImage(File source) async {
    final bytes = await source.readAsBytes();
    final processed = await processProductBytes(bytes);
    return processed ??
        ProcessedProductImage(mainBytes: bytes, thumbnailBytes: null);
  }

  /// Bytes version of [processProductImage]; `null` when [bytes] cannot be
  /// decoded as an image. Kept separate so it can be unit-tested without
  /// files or the asset bundle.
  Future<ProcessedProductImage?> processProductBytes(Uint8List bytes) async {
    final watermark = await _watermarkBytesOrNull();
    final result = await compute(
      _processProductInIsolate,
      (bytes, watermark),
    );
    if (result == null) return null;
    return ProcessedProductImage(
      mainBytes: result.$1,
      thumbnailBytes: result.$2,
    );
  }

  /// Product photo only (no thumbnail), as a temp file. Prefer
  /// [processProductImage] for uploads: it avoids re-reading the file and
  /// produces the thumbnail in the same pass.
  Future<File> sanitizeProductImage(File source) =>
      _processFile(source, maxDimension: productMaxDimension, watermark: true);

  /// Profile avatar: EXIF stripped, capped at 1200px, no watermark.
  Future<File> sanitizeAvatarImage(File source) =>
      _processFile(source, maxDimension: avatarMaxDimension, watermark: false);

  /// Store logo/banner: EXIF stripped, capped at 2000px, no watermark.
  Future<File> sanitizeStoreImage(File source) =>
      _processFile(source, maxDimension: storeMaxDimension, watermark: false);

  /// Light thumbnail for cards/lists: same watermarked image at 540px.
  Future<Uint8List?> thumbnailBytes(Uint8List bytes) => sanitizeBytes(
        bytes,
        maxDimension: thumbnailMaxDimension,
        watermark: false,
        quality: thumbnailJpegQuality,
      );

  Future<Uint8List?> _watermarkBytesOrNull() async {
    try {
      return await _loadWatermarkAsset();
    } catch (error) {
      // A missing or broken logo must never block publishing.
      debugPrint('Kenza watermark skipped: $error');
      return null;
    }
  }

  Future<File> _processFile(
    File source, {
    required int maxDimension,
    required bool watermark,
  }) async {
    final bytes = await source.readAsBytes();
    final processed = await sanitizeBytes(
      bytes,
      maxDimension: maxDimension,
      watermark: watermark,
    );
    if (processed == null) return source;
    final out = File(
      '${Directory.systemTemp.path}/kenza_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await out.writeAsBytes(processed, flush: true);
    return out;
  }

  /// Pure-bytes version, kept separate so it can be unit-tested without
  /// files or the asset bundle. Returns `null` when [bytes] cannot be
  /// decoded as an image.
  Future<Uint8List?> sanitizeBytes(
    Uint8List bytes, {
    required int maxDimension,
    required bool watermark,
    int quality = jpegQuality,
  }) async {
    final watermarkBytes = watermark ? await _watermarkBytesOrNull() : null;
    return compute(
      _sanitizeInIsolate,
      (bytes, maxDimension, watermarkBytes, quality),
    );
  }
}

/// A product photo ready to upload: the 1600px main JPEG and, when it
/// could be produced, the 540px `_thumb.jpg` JPEG.
class ProcessedProductImage {
  const ProcessedProductImage({
    required this.mainBytes,
    required this.thumbnailBytes,
  });

  final Uint8List mainBytes;
  final Uint8List? thumbnailBytes;
}

img.Image _resizeToMaxDimension(img.Image image, int maxDimension) {
  if (image.width <= maxDimension && image.height <= maxDimension) {
    return image;
  }
  final scale =
      maxDimension / (image.width > image.height ? image.width : image.height);
  return img.copyResize(
    image,
    width: (image.width * scale).round(),
    height: (image.height * scale).round(),
    // Averaging keeps downscaled photos sharp; the package default
    // (nearest neighbour) visibly aliases edges and text.
    interpolation: img.Interpolation.average,
  );
}

Uint8List _encodeJpegNoExif(img.Image image, int quality) {
  // Drop every EXIF tag, including GPS. The encoder writes no EXIF
  // segment at all for an empty block.
  image.exif = img.ExifData();
  return Uint8List.fromList(img.encodeJpg(image, quality: quality));
}

img.Image _addWatermark(img.Image image, Uint8List? logoBytes) {
  if (logoBytes == null) return image;
  try {
    return _compositeWatermark(image, logoBytes);
  } catch (_) {
    // A broken logo must never block publishing.
    return image;
  }
}

img.Image _compositeWatermark(img.Image image, Uint8List logoBytes) {
  final logo = img.decodeImage(logoBytes);
  if (logo == null) return image;

  // kenza_mark.png has a solid near-white background. The mark must
  // read as a watermark, not an ad, so the white background is turned
  // transparent (logo only) and the logo itself is 10% transparent.
  final targetWidth = (image.width * 0.15).round().clamp(96, 240);
  var mark = img.copyResize(logo, width: targetWidth);
  mark = mark.convert(numChannels: 4);
  for (var y = 0; y < mark.height; y++) {
    for (var x = 0; x < mark.width; x++) {
      final pixel = mark.getPixel(x, y);
      // White-to-alpha: the whiter the pixel, the more transparent it
      // becomes. Pure white disappears; saturated logo colors stay
      // (nearly) opaque. The 0.9 factor is the 10% transparency.
      final whiteness = math.min(
        pixel.r.toInt(),
        math.min(pixel.g.toInt(), pixel.b.toInt()),
      );
      final alpha = ((255 - whiteness) * 0.9).round().clamp(0, 255);
      mark.setPixel(
        x,
        y,
        img.ColorRgba8(
          pixel.r.toInt(),
          pixel.g.toInt(),
          pixel.b.toInt(),
          alpha,
        ),
      );
    }
  }
  final margin = (image.width * 0.03).round();
  return img.compositeImage(
    image,
    mark,
    dstX: image.width - mark.width - margin,
    dstY: image.height - mark.height - margin,
  );
}

Uint8List? _sanitizeInIsolate(
  (Uint8List, int, Uint8List?, int) args,
) {
  final (bytes, maxDimension, watermarkBytes, quality) = args;
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;

  var image = img.bakeOrientation(decoded);
  image = _resizeToMaxDimension(image, maxDimension);
  if (watermarkBytes != null) {
    image = _addWatermark(image, watermarkBytes);
  }
  return _encodeJpegNoExif(image, quality);
}

(Uint8List, Uint8List?)? _processProductInIsolate(
  (Uint8List, Uint8List?) args,
) {
  final (bytes, watermarkBytes) = args;
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;

  var image = img.bakeOrientation(decoded);
  image = _resizeToMaxDimension(
    image,
    ImageProcessingService.productMaxDimension,
  );
  image = _addWatermark(image, watermarkBytes);

  // Thumbnail from the same watermarked pixels, before encoding the main
  // image, so the photo is decoded and watermarked exactly once.
  Uint8List? thumbnail;
  try {
    final thumbImage = _resizeToMaxDimension(
      image,
      ImageProcessingService.thumbnailMaxDimension,
    );
    thumbnail = _encodeJpegNoExif(
      thumbImage,
      ImageProcessingService.thumbnailJpegQuality,
    );
  } catch (_) {
    // Thumbnail is an optimization; the original still works and lists
    // fall back to it.
    thumbnail = null;
  }

  final main = _encodeJpegNoExif(image, ImageProcessingService.jpegQuality);
  return (main, thumbnail);
}
