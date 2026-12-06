import 'dart:math' as math;

/// Chart coordinates are in whole steps so the library cannot add a second
/// endpoint tick due to floating-point rounding in currency values.
class WealthAxis {
  const WealthAxis._(this.center, this.step, this.ticks);

  final double center, step;
  final int ticks;
  double get min => 0;
  double get max => ticks.toDouble();
  int get decimals => step < .1 ? 2 : (step < 1 ? 1 : 0);

  double position(double amount) => (amount - center) / step;
  double amountAt(double position) => center + position * step;

  factory WealthAxis.fromValues(Iterable<double> values) {
    final points = values.where((value) => value.isFinite);
    if (points.isEmpty) return const WealthAxis._(-1, 1, 2);
    final opening = points.first;
    var low = opening, high = opening;
    for (final value in points) {
      low = math.min(low, value);
      high = math.max(high, value);
    }

    final spread = high - low;
    final padding = spread == 0 ? 1.0 : math.max(.01, spread * .03);
    final rawStep = math.max(.01, (spread + 2 * padding) / 5);
    final magnitude = math
        .pow(10, (math.log(rawStep) / math.ln10).floor())
        .toDouble();
    final step =
        magnitude *
        [
          1,
          2,
          5,
          10,
        ].firstWhere((factor) => factor * magnitude >= rawStep * (1 - 1e-10));
    final lower = ((low - padding) / step).floor();
    final upper = ((high + padding) / step).ceil();
    return WealthAxis._(lower * step, step, math.max(1, upper - lower));
  }
}
