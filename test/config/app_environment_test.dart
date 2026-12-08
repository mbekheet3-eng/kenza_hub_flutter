import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/config/app_environment.dart';

void main() {
  group('AppEnvironment Supabase target guard', () {
    test('TEST accepts only the TEST Supabase project', () {
      expect(
        AppEnvironment.isAllowedSupabaseUrl(
          'https://zmsqdmctgmquxfnyzzvl.supabase.co',
          environment: 'test',
        ),
        isTrue,
      );
      expect(
        AppEnvironment.isAllowedSupabaseUrl(
          'https://mxdcfewkajwvtwtjoeia.supabase.co',
          environment: 'test',
        ),
        isFalse,
      );
    });

    test('PROD accepts only the production Supabase project', () {
      expect(
        AppEnvironment.isAllowedSupabaseUrl(
          'https://mxdcfewkajwvtwtjoeia.supabase.co',
          environment: 'prod',
        ),
        isTrue,
      );
      expect(
        AppEnvironment.isAllowedSupabaseUrl(
          'https://zmsqdmctgmquxfnyzzvl.supabase.co',
          environment: 'prod',
        ),
        isFalse,
      );
    });

    test('OAuth callback scheme must match the selected environment', () {
      expect(
        AppEnvironment.isAllowedAuthRedirectUrl(
          'com.kenza.hub.test://login-callback/',
          environment: 'test',
        ),
        isTrue,
      );
      expect(
        AppEnvironment.isAllowedAuthRedirectUrl(
          'com.kenza.hub://login-callback/',
          environment: 'test',
        ),
        isFalse,
      );
      expect(
        AppEnvironment.isAllowedAuthRedirectUrl(
          'com.kenza.hub://login-callback/',
          environment: 'prod',
        ),
        isTrue,
      );
    });

    test('rejects unknown environments and non-HTTPS URLs', () {
      expect(
        AppEnvironment.isAllowedSupabaseUrl(
          'https://zmsqdmctgmquxfnyzzvl.supabase.co',
          environment: 'staging',
        ),
        isFalse,
      );
      expect(
        AppEnvironment.isAllowedSupabaseUrl(
          'http://zmsqdmctgmquxfnyzzvl.supabase.co',
          environment: 'test',
        ),
        isFalse,
      );
    });
  });
}
