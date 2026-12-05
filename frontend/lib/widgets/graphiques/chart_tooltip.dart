import 'dart:math' as math;

import 'package:flutter/material.dart';

class ChartTooltipStyle {
  const ChartTooltipStyle(this.colors);

  final ColorScheme colors;
  static const radius = 8.0;
  static const gap = 8.0;

  Color get background => colors.surfaceContainerHigh;
  BorderSide get border => BorderSide(color: colors.outlineVariant);
  TextStyle get label =>
      TextStyle(color: colors.onSurfaceVariant, fontSize: 11);
  TextStyle get amount => TextStyle(
    color: colors.onSurface,
    fontSize: 14,
    fontWeight: FontWeight.w700,
  );
  BoxDecoration get decoration => BoxDecoration(
    color: background,
    border: Border.fromBorderSide(border),
    borderRadius: BorderRadius.circular(radius),
  );
}

/// A pointer-transparent tooltip constrained to the chart's visible bounds.
class ChartTooltipOverlay extends StatelessWidget {
  const ChartTooltipOverlay({
    super.key,
    required this.anchor,
    required this.title,
    required this.amount,
  });

  final Offset anchor;
  final String title, amount;

  @override
  Widget build(BuildContext context) {
    final style = ChartTooltipStyle(Theme.of(context).colorScheme);
    return IgnorePointer(
      child: CustomSingleChildLayout(
        delegate: _ChartTooltipLayout(anchor),
        child: Semantics(
          container: true,
          identifier: 'chart-info-tooltip',
          child: DecoratedBox(
            key: const ValueKey('chart-info-tooltip'),
            decoration: style.decoration,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: style.label,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    amount,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: style.amount,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChartTooltipLayout extends SingleChildLayoutDelegate {
  const _ChartTooltipLayout(this.anchor);
  final Offset anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.min(240, math.max(0, constraints.maxWidth - 16)),
        maxHeight: math.max(0, constraints.maxHeight - 16),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const gap = ChartTooltipStyle.gap;
    final above = anchor.dy - childSize.height - gap;
    return Offset(
      (anchor.dx - childSize.width / 2).clamp(
        8.0,
        math.max(8, size.width - childSize.width - 8),
      ),
      (above >= 8 ? above : anchor.dy + gap).clamp(
        8.0,
        math.max(8, size.height - childSize.height - 8),
      ),
    );
  }

  @override
  bool shouldRelayout(covariant _ChartTooltipLayout oldDelegate) =>
      oldDelegate.anchor != anchor;
}
