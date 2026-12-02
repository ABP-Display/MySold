Map<String, int> accountBalanceTotals(
  Iterable<({String currencyCode, int cents})> balances,
) {
  final totals = <String, int>{};
  for (final balance in balances) {
    totals.update(
      balance.currencyCode,
      (cents) => cents + balance.cents,
      ifAbsent: () => balance.cents,
    );
  }
  return totals;
}
