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

  test('parses https product links', () {
    expect(
        DeepLinkService.productIdFromLink(
            'https://kenzahub.com/app/?product=$id&src=share'),
        id);
    expect(
        DeepLinkService.productIdFromLink(
            'https://www.kenzahub.com/app/?product=$id'),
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

  test('shared product link is https and round-trips through the parser', () {
    final link = DeepLinkService.productLink(id);
    expect(link, 'https://kenzahub.com/app/?product=$id&src=share');
    expect(DeepLinkService.productIdFromLink(link), id);
  });

  test('parses store links in every form', () {
    expect(DeepLinkService.storeSlugFromLink('com.kenza.hub://store/kiraz-boutiqe'),
        'kiraz-boutiqe');
    expect(
        DeepLinkService.storeSlugFromLink(
            'com.kenza.hub.test://store/store-7caed5'),
        'store-7caed5');
    expect(
        DeepLinkService.storeSlugFromLink(
            'https://kenzahub.com/s/kiraz-boutiqe?src=share'),
        'kiraz-boutiqe');
    expect(
        DeepLinkService.storeSlugFromLink(
            'https://www.kenzahub.com/s/kiraz-boutiqe/'),
        'kiraz-boutiqe');
    expect(
        DeepLinkService.storeSlugFromLink(
            'https://kenzahub.com/app/?store=kiraz-boutiqe&src=share'),
        'kiraz-boutiqe');
  });

  test('shared store link is the short https link and round-trips', () {
    final link = DeepLinkService.storeLink('kiraz-boutiqe');
    expect(link, 'https://kenzahub.com/s/kiraz-boutiqe?src=share');
    expect(DeepLinkService.storeSlugFromLink(link), 'kiraz-boutiqe');
  });

  test('rejects reserved, malformed and foreign store links', () {
    expect(DeepLinkService.storeSlugFromLink('https://kenzahub.com/s/admin'),
        isNull);
    expect(DeepLinkService.storeSlugFromLink('https://kenzahub.com/s/ab'),
        isNull);
    expect(
        DeepLinkService.storeSlugFromLink('https://kenzahub.com/s/bad_slug!'),
        isNull);
    expect(
        DeepLinkService.storeSlugFromLink('https://example.com/s/kiraz-boutiqe'),
        isNull);
    expect(DeepLinkService.storeSlugFromLink(null), isNull);
    expect(DeepLinkService.isValidSlugFormat('my-store-2'), isTrue);
    expect(DeepLinkService.isValidSlugFormat('-my-store'), isFalse);
    expect(DeepLinkService.isReservedSlug('kenza'), isTrue);
  });
}
