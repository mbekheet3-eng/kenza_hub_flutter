import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/services/deep_link_service.dart';

void main() {
  const id = '123e4567-e89b-12d3-a456-426614174000';

  test('parses prod and test product links', () {
    expect(DeepLinkService.productIdFromLink('com.kenza.hub://product/$id'), id);
    expect(
        DeepLinkService.productIdFromLink('com.kenza.hub.test://product/$id'),
        id);
  });

  test('ignores auth callbacks and junk', () {
    expect(
        DeepLinkService.productIdFromLink(
            'com.kenza.hub://login-callback/?code=abc'),
        isNull);
    expect(DeepLinkService.productIdFromLink('https://example.com/product/$id'),
        isNull);
    expect(DeepLinkService.productIdFromLink('com.kenza.hub://product/nope'),
        isNull);
    expect(DeepLinkService.productIdFromLink(null), isNull);
    expect(DeepLinkService.productIdFromLink(''), isNull);
  });

  test('shared link round-trips through the parser', () {
    expect(
        DeepLinkService.productIdFromLink(DeepLinkService.productLink(id)), id);
  });
}
