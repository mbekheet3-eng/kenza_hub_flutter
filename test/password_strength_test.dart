import 'package:flutter_test/flutter_test.dart';
import 'package:kenza_hub_marketplace/utils/password_strength.dart';

void main() {
  group('PasswordStrength', () {
    test('rejects fewer than 8 characters', () {
      expect(PasswordStrength.isStrong('Abc!def'), isFalse);
      expect(PasswordStrength.isStrong(''), isFalse);
    });

    test('rejects without an uppercase letter', () {
      expect(PasswordStrength.isStrong('abcdefg!'), isFalse);
    });

    test('rejects without a lowercase letter', () {
      expect(PasswordStrength.isStrong('ABCDEFG!'), isFalse);
    });

    test('rejects without a special symbol', () {
      expect(PasswordStrength.isStrong('Abcdefgh'), isFalse);
      expect(PasswordStrength.isStrong('Abcd1234'), isFalse);
    });

    test('accepts 8+ with upper, lower and symbol; digit not required', () {
      expect(PasswordStrength.isStrong('Abcdefg!'), isTrue);
      expect(PasswordStrength.isStrong('Kenza@hub'), isTrue);
      expect(PasswordStrength.isStrong('Abcd123!'), isTrue);
    });
  });
}
