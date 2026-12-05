import 'dart:math' as math;

import 'monthly_analytics.dart';

const forecastHistoryLimit = 3;
const _forecastSeries = [
  MonthlySeries.income,
  MonthlySeries.expense,
  MonthlySeries.investment,
];

List<DateTime> forecastReferenceMonths(DateTime month) => [
  for (var offset = 1; offset <= forecastHistoryLimit; offset++)
    if (month.year > 1 || month.month > offset)
      DateTime(month.year, month.month - offset),
];

class MonthEndForecast {
  const MonthEndForecast._(this.available, this.historyCount);

  final double? available;
  final int historyCount;

  factory MonthEndForecast.estimate(
    MonthlyAnalytics current,
    Iterable<MonthlyAnalytics> history,
  ) {
    if (!current.isCurrent || current.elapsedDays == current.daysInMonth) {
      return MonthEndForecast._(current.projectedAvailable, 0);
    }

    final references =
        history
            .where(
              (month) =>
                  month.month.isBefore(current.month) &&
                  !month.isCurrent &&
                  !month.isFuture &&
                  month.financialOperationCount > 0,
            )
            .toList()
          ..sort((a, b) => b.month.compareTo(a.month));
    final distinctMonths = <DateTime>{};
    final samples = references
        .where((month) => distinctMonths.add(month.month))
        .take(forecastHistoryLimit)
        .toList();
    if (samples.isEmpty)
      return MonthEndForecast._(current.projectedAvailable, 0);

    double expectedRemainder(MonthlySeries series) {
      final tails = <double>[];
      final totals = <double>[];
      for (final reference in samples) {
        final total = reference.current.value(series);
        final days = math.min(current.elapsedDays, reference.daysInMonth);
        final observed = days == 0 ? 0.0 : reference.values(series)[days - 1];
        tails.add(math.max(0, total - observed));
        totals.add(total);
      }
      final typicalTail = _median(tails);
      // Avoid counting a salary or contribution twice when it lands early.
      if (series != MonthlySeries.expense) {
        return math.min(
          typicalTail,
          math.max(0, _median(totals) - current.current.value(series)),
        );
      }
      return typicalTail;
    }

    final remaining = [
      for (final series in _forecastSeries) expectedRemainder(series),
    ];
    final available =
        current.current.available + remaining[0] - remaining[1] - remaining[2];
    return MonthEndForecast._((available * 100).round() / 100, samples.length);
  }
}

double _median(List<double> values) {
  values.sort();
  final mid = values.length ~/ 2;
  return values.length.isOdd
      ? values[mid]
      : (values[mid - 1] + values[mid]) / 2;
}
