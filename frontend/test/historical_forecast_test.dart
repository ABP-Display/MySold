import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/models/month_end_forecast.dart';
import 'package:mysold/models/monthly_analytics.dart';
import 'package:mysold/models/wealth_axis.dart';

void main() {
  final now = DateTime(2026, 12, 10);
  MonthlyAnalytics month(
    int number,
    List<(int, String, double)> operations, {
    DateTime? today,
  }) => MonthlyAnalytics.build(
    month: DateTime(2026, number),
    now: today ?? now,
    transactions: [
      for (final (day, type, amount) in operations)
        MonthlyOperation(
          id: '',
          type: type,
          amount: amount,
          date: DateTime(2026, number, day),
        ),
    ],
  );

  test(
    'Median of remaining activity ignores an outlier and early receipts',
    () {
      final current = month(12, [
        (4, 'income', 2000),
        (5, 'expense', 160),
        (3, 'investment', 100),
      ]);
      final history = [
        for (final (number, expense) in [(11, 400.0), (10, 450.0), (9, 6000.0)])
          month(number, [
            (7, 'expense', 120),
            (22, 'income', 2000),
            (23, 'expense', expense),
            (27, 'investment', 100),
            (30, 'transfer', 900),
          ]),
      ];
      final forecast = MonthEndForecast.estimate(current, history);
      expect(forecast.historyCount, 3);
      expect(forecast.available, 1290);
    },
  );

  test(
    'Month without current entries still estimates from historical activity',
    () {
      final forecast = MonthEndForecast.estimate(month(12, []), [
        month(11, [
          (22, 'income', 1500),
          (15, 'expense', 700),
          (16, 'investment', 100),
        ]),
        month(10, [(15, 'transfer', 600)]),
        month(9, []),
      ]);
      expect(forecast.historyCount, 1);
      expect(forecast.available, 700);
    },
  );

  test(
    'No history keeps the fallback and closed months keep the real result',
    () {
      final recent = month(12, [(2, 'income', 800), (5, 'expense', 100)]);
      expect(MonthEndForecast.estimate(recent, []).available, 490);
      final closed = month(11, [(20, 'income', 500), (28, 'expense', 30)]);
      expect(MonthEndForecast.estimate(closed, [recent]).available, 470);
      expect(
        MonthEndForecast.estimate(month(13, []), [closed]).available,
        isNull,
      );
      final lastDay = month(12, [
        (4, 'income', 200),
      ], today: DateTime(2026, 12, 31));
      expect(MonthEndForecast.estimate(lastDay, [closed]).available, 200);
    },
  );

  test('History includes the previous year in January', () {
    expect(forecastReferenceMonths(DateTime(2026)), [
      DateTime(2025, 12),
      DateTime(2025, 11),
      DateTime(2025, 10),
    ]);
  });

  test(
    'Wealth ticks use unique values for high balances and small variations',
    () {
      for (final values in [
        [166450.0, 166465.0, 166499.0],
        [166450.00, 166450.01, 166450.03],
        [300.0, 300.0],
        [-200.0, -400.0, 30.0],
      ]) {
        final axis = WealthAxis.fromValues(values);
        expect(axis.position(values.first).abs(), lessThanOrEqualTo(.501));
        expect(
          values.every((value) => axis.position(value).abs() < axis.max),
          isTrue,
        );
        final labels = {
          for (var tick = -axis.halfSteps; tick <= axis.halfSteps; tick++)
            axis.amountAt(tick.toDouble()).toStringAsFixed(axis.decimals),
        };
        expect(labels.length, axis.halfSteps * 2 + 1);
      }
    },
  );
}
