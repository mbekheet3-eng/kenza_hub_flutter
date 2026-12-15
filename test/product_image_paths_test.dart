import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/utils/product_image_paths.dart';

void main() {
  group('thumbnailPathFor', () {
    test('derives the 540px thumbnail beside a JPEG original', () {
      expect(
        thumbnailPathFor('user-1/product-1/123_0.jpg'),
        'user-1/product-1/123_0_thumb.jpg',
      );
    });

    test('is extension-agnostic and preserves the extension', () {
      expect(thumbnailPathFor('u/p/a.jpeg'), 'u/p/a_thumb.jpeg');
      expect(thumbnailPathFor('u/p/a.webp'), 'u/p/a_thumb.webp');
      expect(thumbnailPathFor('u/p/a.png'), 'u/p/a_thumb.png');
      expect(thumbnailPathFor('u/p/a.JPG'), 'u/p/a_thumb.JPG');
    });

    test('is idempotent for paths that already name a thumbnail', () {
      expect(thumbnailPathFor('u/p/a_thumb.jpg'), 'u/p/a_thumb.jpg');
      expect(thumbnailPathFor('u/p/a_thumb.webp'), 'u/p/a_thumb.webp');
    });

    test('appends the marker when there is no extension', () {
      expect(thumbnailPathFor('u/p/photo'), 'u/p/photo_thumb');
      expect(thumbnailPathFor('u/p/photo_thumb'), 'u/p/photo_thumb');
    });

    test('ignores dots in directory names', () {
      expect(thumbnailPathFor('u/v1.2/photo'), 'u/v1.2/photo_thumb');
      expect(thumbnailPathFor('u/v1.2/photo.jpg'), 'u/v1.2/photo_thumb.jpg');
    });
  });

  group('isThumbnailPath', () {
    test('recognises thumbnail paths only', () {
      expect(isThumbnailPath('u/p/a_thumb.jpg'), isTrue);
      expect(isThumbnailPath('u/p/a.jpg'), isFalse);
      expect(isThumbnailPath('u/p/thumbnail.jpg'), isFalse);
    });
  });
}
