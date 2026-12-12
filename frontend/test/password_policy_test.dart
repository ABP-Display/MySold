import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/models/password_policy.dart';

void main() {
  test(
    'Every password criterion is required and symbols are not a short whitelist',
    () {
      expect(const PasswordPolicy('MySold-Test-123!').valid, isTrue);
      expect(const PasswordPolicy('Valid-test1!').valid, isTrue);
      expect(const PasswordPolicy('Valid-tes1!').valid, isFalse);
      expect(const PasswordPolicy('MySold-Test-123€').valid, isTrue);
      for (final value in [
        'Short-123!',
        'NOLOWERCASE-12345!',
        'nouppercase-12345!',
        'NoDigits-abcdefgh!',
        'NoSymbol123456789',
        'Contains Spaces 12',
      ]) {
        expect(PasswordPolicy(value).valid, isFalse, reason: value);
      }
      expect(PasswordPolicy('Aa1!${'x' * 252}').valid, isTrue);
      expect(PasswordPolicy('Aa1!${'x' * 253}').valid, isFalse);
    },
  );
}
