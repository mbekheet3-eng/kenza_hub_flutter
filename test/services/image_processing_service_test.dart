import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kenza_hub_marketplace/services/image_processing_service.dart';

Uint8List _solidJpeg({required int width, required int height, int r = 0, int g = 160, int b = 0}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodeJpg(image, quality: 95));
}

Uint8List _fakeLogoPng() {
  // White background with a blue square in the middle, like kenza_mark.png
  // (opaque near-white background that the service must make transparent).
  final logo = img.Image(width: 100, height: 100);
  img.fill(logo, color: img.ColorRgb8(255, 255, 255));
  img.fillRect(logo, x1: 25, y1: 25, x2: 75, y2: 75, color: img.ColorRgb8(0, 60, 160));
  return Uint8List.fromList(img.encodePng(logo));
}

bool _containsExif(Uint8List bytes) {
  const marker = [0x45, 0x78, 0x69, 0x66]; // 'Exif'
  for (var i = 0; i + marker.length <= bytes.length; i++) {
    var found = true;
    for (var j = 0; j < marker.length; j++) {
      if (bytes[i + j] != marker[j]) {
        found = false;
        break;
      }
    }
    if (found) return true;
  }
  return false;
}

void main() {
  test('strips EXIF and caps dimensions on product photos', () async {
    final source = img.Image(width: 2600, height: 1300);
    img.fill(source, color: img.ColorRgb8(0, 160, 0));
    source.exif.imageIfd.make = 'TestPhone';
    source.exif.imageIfd.model = 'TestModel';
    final sourceBytes = Uint8List.fromList(img.encodeJpg(source, quality: 95));
    expect(_containsExif(sourceBytes), isTrue);

    final service = ImageProcessingService(loadWatermarkAsset: () async => _fakeLogoPng());
    final out = await service.sanitizeBytes(
      sourceBytes,
      maxDimension: ImageProcessingService.productMaxDimension,
      watermark: true,
    );

    expect(out, isNotNull);
    expect(_containsExif(out!), isFalse);
    final decoded = img.decodeImage(out)!;
    expect(decoded.width, 1600);
    expect(decoded.height, 800);
    // JPEG magic bytes.
    expect(out[0], 0xFF);
    expect(out[1], 0xD8);
  });

  test('watermark is logo-only: no white box, logo lands at 10% transparency', () async {
    final sourceBytes = _solidJpeg(width: 800, height: 600);
    final service = ImageProcessingService(loadWatermarkAsset: () async => _fakeLogoPng());

    final watermarked = await service.sanitizeBytes(sourceBytes, maxDimension: 1600, watermark: true);
    final plain = await service.sanitizeBytes(sourceBytes, maxDimension: 1600, watermark: false);

    final watermarkedImage = img.decodeImage(watermarked!)!;
    final plainImage = img.decodeImage(plain!)!;
    // The mark spans roughly x 656..776, y 462..582 on an 800x600 photo;
    // the fake logo's blue square sits in its middle (x 686..746, y 492..552).
    // (770, 570) is logo background: it must show the photo, not a white chip.
    final backgroundWatermarked = watermarkedImage.getPixel(770, 570);
    final backgroundPlain = plainImage.getPixel(770, 570);
    expect(backgroundWatermarked.r, lessThan(50));
    expect(backgroundWatermarked.g, greaterThan(100));
    expect(backgroundPlain.r, lessThan(50));
    expect(backgroundPlain.g, greaterThan(100));
    // (716, 522) is inside the blue square: the logo itself must land.
    final logoPixel = watermarkedImage.getPixel(716, 522);
    expect(logoPixel.b, greaterThan(100));
    expect(logoPixel.r, lessThan(50));
  });

  test('returns null for undecodable bytes so callers can fall back', () async {
    final service = ImageProcessingService(loadWatermarkAsset: () async => _fakeLogoPng());
    expect(
      await service.sanitizeBytes(Uint8List.fromList([1, 2, 3]), maxDimension: 1600, watermark: true),
      isNull,
    );
  });

  test('product processing yields 1600px main and 540px thumbnail in one pass', () async {
    final source = img.Image(width: 3200, height: 1600);
    img.fill(source, color: img.ColorRgb8(0, 160, 0));
    source.exif.imageIfd.make = 'TestPhone';
    final sourceBytes = Uint8List.fromList(img.encodeJpg(source, quality: 95));

    final service = ImageProcessingService(loadWatermarkAsset: () async => _fakeLogoPng());
    final processed = await service.processProductBytes(sourceBytes);

    expect(processed, isNotNull);
    final main = img.decodeImage(processed!.mainBytes)!;
    expect(main.width, 1600);
    expect(main.height, 800);
    expect(_containsExif(processed.mainBytes), isFalse);
    expect(processed.thumbnailBytes, isNotNull);
    final thumb = img.decodeImage(processed.thumbnailBytes!)!;
    expect(thumb.width, 540);
    expect(thumb.height, 270);
    expect(_containsExif(processed.thumbnailBytes!), isFalse);
    // Thumbnail is the lighter file the cards and the review download.
    expect(processed.thumbnailBytes!.length, lessThan(processed.mainBytes.length));
  });

  test('product processing returns null for undecodable bytes', () async {
    final service = ImageProcessingService(loadWatermarkAsset: () async => _fakeLogoPng());
    expect(await service.processProductBytes(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('a missing logo never blocks sanitizing', () async {
    final sourceBytes = _solidJpeg(width: 800, height: 600);
    final service = ImageProcessingService(loadWatermarkAsset: () async => throw Exception('no logo'));
    final out = await service.sanitizeBytes(sourceBytes, maxDimension: 1600, watermark: true);
    expect(out, isNotNull);
    expect(img.decodeImage(out!)!.width, 800);
  });
}
