import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/utils/friendly_error.dart';

void main() {
  group('isEmailNotConfirmedError', () {
    test('matches Supabase code and message', () {
      expect(
        isEmailNotConfirmedError(
          Exception('AuthException(message: Email not confirmed, '
              'statusCode: 400, code: email_not_confirmed)'),
        ),
        isTrue,
      );
      expect(isEmailNotConfirmedError(Exception('Email not confirmed')),
          isTrue);
    });

    test('does not match other login failures', () {
      expect(
        isEmailNotConfirmedError(Exception('Invalid login credentials')),
        isFalse,
      );
    });
  });

  group('isRateLimitError', () {
    test('matches rate-limit refusals', () {
      expect(
        isRateLimitError(Exception(
            'For security purposes, you can only request this after 42 seconds.')),
        isTrue,
      );
      expect(
        isRateLimitError(
            Exception('AuthException(code: over_email_send_rate_limit)')),
        isTrue,
      );
      expect(isRateLimitError(Exception('429 Too Many Requests')), isTrue);
    });

    test('network failure is not a rate limit (resend stays available)', () {
      expect(
        isRateLimitError(Exception('SocketException: Failed host lookup')),
        isFalse,
      );
      expect(isRateLimitError(Exception('Connection timed out')), isFalse);
    });
  });

  group('friendlyError auth wording', () {
    test('unconfirmed email talks about a code, not a link', () {
      final ar = friendlyError(
        Exception('code: email_not_confirmed'),
        'ar',
      );
      expect(ar, contains('رمز التأكيد'));
      expect(ar, isNot(contains('رسالة التأكيد')));
      final en = friendlyError(
        Exception('code: email_not_confirmed'),
        'en',
      );
      expect(en, contains('6-digit confirmation code'));
      final fr = friendlyError(
        Exception('code: email_not_confirmed'),
        'fr',
      );
      expect(fr, contains('code de confirmation'));
    });

    test('captcha refusal is clear and never raw in ar/en/fr', () {
      const raw = 'AuthException(message: captcha protection: request '
          'disallowed (no captcha_token found), statusCode: 400, '
          'code: captcha_failed)';
      for (final lang in ['ar', 'en', 'fr']) {
        final message = friendlyError(Exception(raw), lang);
        expect(message, isNot(contains('captcha')));
        expect(message.length, greaterThan(20));
      }
      expect(
        friendlyError(Exception(raw), 'ar'),
        contains('التحقق الأمني'),
      );
    });

    test('already-registered is precise in ar/en/fr', () {
      for (final lang in ['ar', 'en', 'fr']) {
        final message = friendlyError(
          Exception('AuthException(message: User already registered, '
              'code: user_already_exists)'),
          lang,
        );
        expect(message, isNot(contains('User already registered')));
        expect(message.length, greaterThan(20));
      }
      expect(
        friendlyError(Exception('user_already_exists'), 'ar'),
        contains('مسجل بالفعل'),
      );
    });
  });
}
