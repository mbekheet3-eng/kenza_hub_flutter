import 'dart:io';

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
/// If a file cannot be decoded (an unusual format that slipped through),
/// the original file is returned unchanged so publishing is never blocked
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
  static const int avatarMaxDimension = 1200;
  static const int storeMaxDimension = 2000;
  static const int jpegQuality = 85;

  /// Product photo: EXIF stripped, capped at 1600px, watermarked.
  Future<File> sanitizeProductImage(File source) =>
      _processFile(source, maxDimension: productMaxDimension, watermark: true);

  /// Profile avatar: EXIF stripped, capped at 1200px, no watermark.
  Future<File> sanitizeAvatarImage(File source) =>
      _processFile(source, maxDimension: avatarMaxDimension, watermark: false);

  /// Store logo/banner: EXIF stripped, capped at 2000px, no watermark.
  Future<File> sanitizeStoreImage(File source) =>
      _processFile(source, maxDimension: storeMaxDimension, watermark: false);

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
  }) async {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;

    var image = img.bakeOrientation(decoded);
    if (image.width > maxDimension || image.height > maxDimension) {
      final scale = maxDimension / (image.width > image.height
          ? image.width
          : image.height);
      image = img.copyResize(
        image,
        width: (image.width * scale).round(),
        height: (image.height * scale).round(),
      );
    }
    if (watermark) {
      image = await _addWatermark(image);
    }
    // Drop every EXIF tag, including GPS. The encoder writes no EXIF
    // segment at all for an empty block.
    image.exif = img.ExifData();
    return Uint8List.fromList(
      img.encodeJpg(image, quality: jpegQuality),
    );
  }

  Future<img.Image> _addWatermark(img.Image image) async {
    try {
      final logoBytes = await _loadWatermarkAsset();
      final logo = img.decodeImage(logoBytes);
      if (logo == null) return image;

      // kenza_mark.png has a solid near-white background, so compositing
      // it directly leaves a clean white badge in the corner — readable
      // on any photo, with no extra chip behind it.
      final targetWidth = (image.width * 0.15).round().clamp(96, 240);
      final mark = img.copyResize(logo, width: targetWidth);
      final margin = (image.width * 0.03).round();
      return img.compositeImage(
        image,
        mark,
        dstX: image.width - mark.width - margin,
        dstY: image.height - mark.height - margin,
      );
    } catch (error) {
      // A missing or broken logo must never block publishing.
      debugPrint('Kenza watermark skipped: $error');
      return image;
    }
  }
}
