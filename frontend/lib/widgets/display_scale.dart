import 'package:flutter/material.dart';

/// Scale layout and type independently; reflow at the available logical width.
class DisplayScale extends StatelessWidget {
  const DisplayScale({
    super.key,
    required this.interfaceFactor,
    required this.fontFactor,
    required this.child,
  });
  final double interfaceFactor, fontFactor;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final media = MediaQuery.of(context);
      final size = Size(
        bounds.maxWidth / interfaceFactor,
        bounds.maxHeight / interfaceFactor,
      );
      return ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: size.width,
          maxWidth: size.width,
          minHeight: size.height,
          maxHeight: size.height,
          child: Transform.scale(
            alignment: Alignment.topLeft,
            scale: interfaceFactor,
            child: MediaQuery(
              data: media.copyWith(
                size: size,
                padding: media.padding / interfaceFactor,
                viewPadding: media.viewPadding / interfaceFactor,
                viewInsets: media.viewInsets / interfaceFactor,
                textScaler: _DisplayTextScaler(
                  media.textScaler,
                  fontFactor / interfaceFactor,
                ),
              ),
              child: child,
            ),
          ),
        ),
      );
    },
  );
}

class _DisplayTextScaler extends TextScaler {
  const _DisplayTextScaler(this.system, this.factor);
  final TextScaler system;
  final double factor;
  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;
  @override
  double get textScaleFactor => scale(14) / 14;
  @override
  bool operator ==(Object other) =>
      other is _DisplayTextScaler &&
      other.system == system &&
      other.factor == factor;
  @override
  int get hashCode => Object.hash(system, factor);
}
