import 'package:flutter/material.dart';
import 'app_design.dart';

/// All themes share bundled fallback fonts, including the authentication pages.
abstract final class AppTypography {
  static Widget readable(BuildContext context, Widget child) {
    final media = MediaQuery.of(context);
    if (media.size.width >= AppDesign.mobileBreakpoint) return child;
    return MediaQuery(
      data: media.copyWith(textScaler: _CompactTextScaler(media.textScaler)),
      child: child,
    );
  }

  static const family = 'Roboto';
  static const fallback = [
    'Roboto',
    'NotoSans',
    'NotoSansSymbols',
    'NotoSansJP',
    'NotoEmoji',
  ];
}

class _CompactTextScaler extends TextScaler {
  const _CompactTextScaler(this.system);
  final TextScaler system;

  // Reduce the old 115% mobile baseline by 25%, preserving system scaling.
  static const _factor = 1.15 * .75;

  @override
  double scale(double fontSize) => system.scale(fontSize * _factor);

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is _CompactTextScaler && other.system == system;

  @override
  int get hashCode => Object.hash(_CompactTextScaler, system);
}
