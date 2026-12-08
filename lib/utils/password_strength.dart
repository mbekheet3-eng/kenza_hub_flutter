/// Password strength rules shared by signup and password change/reset.
///
/// Owner requirement: at least 8 characters, including at least one
/// uppercase letter, one lowercase letter, and one special symbol.
/// Digits are allowed but not required.
abstract final class PasswordStrength {
  static const minLength = 8;

  static final _uppercase = RegExp(r'[A-Z]');
  static final _lowercase = RegExp(r'[a-z]');
  // Any character that is not a letter, digit, or whitespace counts as a
  // special symbol (e.g. ! @ # $ % ^ & * - _ .).
  static final _specialSymbol = RegExp(r'[^\w\s]|_');

  static bool hasMinLength(String password) => password.length >= minLength;
  static bool hasUppercase(String password) => _uppercase.hasMatch(password);
  static bool hasLowercase(String password) => _lowercase.hasMatch(password);
  static bool hasSpecialSymbol(String password) =>
      _specialSymbol.hasMatch(password);

  static bool isStrong(String password) =>
      hasMinLength(password) &&
      hasUppercase(password) &&
      hasLowercase(password) &&
      hasSpecialSymbol(password);
}
