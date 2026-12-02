import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/models/account_balance_totals.dart';

void main() {
  test(
    'Personal and shared balances are added exactly within each currency',
    () {
      expect(
        accountBalanceTotals([
          (currencyCode: 'EUR', cents: 10023),
          (currencyCode: 'EUR', cents: -48),
          (currencyCode: 'EUR', cents: 2875),
          (currencyCode: 'USD', cents: 900),
        ]),
        {'EUR': 12850, 'USD': 900},
      );
    },
  );

  test('The summary works with only shared accounts and zero balances', () {
    expect(accountBalanceTotals([(currencyCode: 'CHF', cents: 0)]), {'CHF': 0});
    expect(accountBalanceTotals([]), isEmpty);
  });
}
