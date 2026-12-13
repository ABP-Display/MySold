import 'package:flutter/material.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:flutter/gestures.dart';

abstract final class AppDesign {
  static const contentWidth = 1280.0;
  static const mobileBreakpoint = 760.0;
  static const radius = 12.0;
  static const pageInsets = EdgeInsets.fromLTRB(20, 24, 20, 28);
  static bool compact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < mobileBreakpoint;
  static TextStyle pageTitle(BuildContext context) => Theme.of(context)
      .textTheme
      .headlineMedium!
      .copyWith(fontSize: 28, fontWeight: FontWeight.w600, letterSpacing: 0);
  static Color border(BuildContext context) =>
      Theme.of(context).colorScheme.outline.withValues(alpha: 0.38);
  static BoxDecoration panel(BuildContext context) => BoxDecoration(
    color: Theme.of(context).colorScheme.surface,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: border(context)),
  );
}

/// Clearance used by scroll content, not a fixed strip reducing its viewport.
class WorkspaceOverlayInsets extends InheritedWidget {
  final double bottom;
  const WorkspaceOverlayInsets({
    super.key,
    required this.bottom,
    required super.child,
  });
  static double bottomOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<WorkspaceOverlayInsets>()
          ?.bottom ??
      0;
  @override
  bool updateShouldNotify(WorkspaceOverlayInsets oldWidget) =>
      bottom != oldWidget.bottom;
}

/// An opaque menu surface without an opaque strip around the floating controls.
class AppMenuSurface extends StatelessWidget {
  final Widget child;
  final bool floating;
  final double radius;
  const AppMenuSurface({
    super.key,
    required this.child,
    required this.floating,
    this.radius = 24,
  });
  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: AppDesign.border(context)),
    );
    if (!floating)
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: decoration,
        child: child,
      );
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(child: DecoratedBox(decoration: decoration)),
        child,
      ],
    );
  }
}

/// Keep long navigation titles readable, including with enlarged system text.
AppBar appPageBar(
  BuildContext context, {
  required Text title,
  Widget? leading,
  List<Widget>? actions,
  PreferredSizeWidget? bottom,
  Color? backgroundColor,
  bool translateTitle = true,
}) {
  final label = translateTitle
      ? context.tr(title.data ?? '')
      : title.data ?? '';
  final style = AppDesign.pageTitle(context);
  final actionsInset = (actions?.isNotEmpty ?? false) ? 12.0 : 0.0;
  final measurement =
      TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout(
        maxWidth:
            (MediaQuery.sizeOf(context).width -
                    88 -
                    48 * (actions?.length ?? 0) -
                    actionsInset)
                .clamp(1, double.infinity),
      );
  final compact = AppDesign.compact(context);
  final height = (measurement.height + (compact ? 16 : 24)).clamp(
    compact ? 57.0 : 76.0,
    double.infinity,
  );
  measurement.dispose();
  return AppBar(
    leading: leading,
    actions: actions,
    actionsPadding: EdgeInsetsDirectional.only(end: actionsInset),
    title: Semantics(
      header: true,
      child: Text(
        label,
        key: title.key,
        style: style,
        softWrap: true,
        overflow: TextOverflow.visible,
        textScaler: MediaQuery.textScalerOf(context),
      ),
    ),
    titleTextStyle: style,
    centerTitle: false,
    titleSpacing: 16,
    toolbarHeight: height,
    bottom: bottom,
    backgroundColor: backgroundColor,
  );
}

Widget entityArchiveButton(BuildContext context, WidgetBuilder builder) =>
    IconButton(
      tooltip: context.tr('Archives'),
      icon: const Icon(Icons.inventory_2_outlined),
      onPressed: () => Navigator.of(
        context,
      ).push<void>(MaterialPageRoute<void>(builder: builder)),
    );

/// Page headings share the same size on phones and desktop.
class PageIntro extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? eyebrow;
  final Widget? action;
  final Key? titleKey;
  const PageIntro({
    super.key,
    required this.title,
    required this.subtitle,
    this.eyebrow,
    this.action,
    this.titleKey,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked =
              constraints.maxWidth <
              240 * MediaQuery.textScalerOf(context).scale(14) / 14;
          final heading = Semantics(
            header: true,
            child: Text(
              context.tr(title),
              key: titleKey,
              style: AppDesign.pageTitle(context),
            ),
          );
          final text = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading,
              const SizedBox(height: 8),
              Text(
                context.tr(subtitle),
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  height: 1.6,
                  fontSize: 13,
                ),
              ),
            ],
          );
          final Widget content;
          if (action == null) {
            content = text;
          } else if (stacked) {
            content = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                text,
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerRight, child: action!),
              ],
            );
          } else {
            // Controls never vertically center or displace the heading text.
            content = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: text),
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.52,
                  ),
                  child: action!,
                ),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (eyebrow != null) ...[
                Text(
                  context.tr(eyebrow!).toUpperCase(),
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.6,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              content,
            ],
          );
        },
      ),
    );
  }
}

class AppPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const AppPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: AppDesign.panel(context),
    child: child,
  );
}

class AppDialogHeader extends StatelessWidget {
  final String title;
  final IconData icon;
  const AppDialogHeader({super.key, required this.title, required this.icon});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: Theme.of(context).colorScheme.primary, size: 22),
      const SizedBox(width: 12),
      Expanded(
        child: Text(title, style: Theme.of(context).textTheme.titleLarge),
      ),
      IconButton(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        onPressed: () => Navigator.maybePop(context),
        icon: const Icon(Icons.close, size: 20),
      ),
    ],
  );
}

class AppOperationCard extends StatelessWidget {
  final String title, subtitle, amount;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  const AppOperationCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.icon,
    required this.color,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = Color.alphaBlend(
      color.withValues(alpha: theme.brightness == Brightness.dark ? .18 : .10),
      theme.cardTheme.color ?? theme.colorScheme.surface,
    );
    final textContrast =
        (theme.colorScheme.onSurfaceVariant.computeLuminance() + .05) /
        (background.computeLuminance() + .05);
    final subtitleColor = textContrast >= 4.5 || textContrast <= 1 / 4.5
        ? theme.colorScheme.onSurfaceVariant
        : theme.colorScheme.onSurface;
    return Card(
      color: background,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final colors = Theme.of(context).colorScheme;
              final amountText = Text(
                amount,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              );
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      icon,
                      size: 20,
                      color: Theme.of(context).brightness == Brightness.light
                          ? Color.lerp(color, colors.onSurface, 0.35)
                          : color,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: TextStyle(fontSize: 12, color: subtitleColor),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: (constraints.maxWidth * 0.37).clamp(88.0, 180.0),
                    child: amountText,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class AppMetricGrid extends StatelessWidget {
  final List<AppMetricCard> children;
  final bool equalHeight;
  const AppMetricGrid({
    super.key,
    required this.children,
    this.equalHeight = false,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final largeText = MediaQuery.textScalerOf(context).scale(14) > 20;
      final columns = constraints.maxWidth >= 900
          ? (largeText ? 2 : 4)
          : constraints.maxWidth >= 560 || !largeText
          ? 2
          : 1;
      final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
      double? height;
      if (equalHeight && children.isNotEmpty) {
        // Measure the text at the real column width, including system scaling.
        height = children
            .map((card) => card._heightAt(context, width))
            .reduce((a, b) => a > b ? a : b)
            .ceilToDouble();
      }
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: children
            .map(
              (child) => SizedBox(width: width, height: height, child: child),
            )
            .toList(),
      );
    },
  );
}

class AppMetricCard extends StatelessWidget {
  static const _padding = EdgeInsets.all(16);
  static const _gap = 16.0;
  static const _iconSize = 18.0;
  static const _iconGap = 8.0;
  final String label, value;
  final IconData icon;
  final Color color;
  const AppMetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  TextStyle _labelStyle(BuildContext context) => TextStyle(
    fontSize: 12,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );

  TextStyle _valueStyle(double contentWidth) => TextStyle(
    fontSize: contentWidth < 160 ? 18 : 22,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );

  double _heightAt(BuildContext context, double width) {
    final padding = _padding.add(AppDesign.panel(context).padding);
    final contentWidth = (width - padding.horizontal).clamp(
      0.0,
      double.infinity,
    );
    final defaults = DefaultTextStyle.of(context);
    final bold = MediaQuery.boldTextOf(context);
    final painter = TextPainter(
      textAlign: defaults.textAlign ?? TextAlign.start,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: defaults.maxLines,
      textHeightBehavior: defaults.textHeightBehavior,
      textWidthBasis: defaults.textWidthBasis,
    );
    double measure(String text, TextStyle style, double width) {
      final merged = defaults.style.merge(style);
      painter.text = TextSpan(
        text: text,
        style: bold ? merged.copyWith(fontWeight: FontWeight.bold) : merged,
      );
      painter.layout(maxWidth: width);
      return painter.height;
    }

    final labelHeight = measure(
      label,
      _labelStyle(context),
      (contentWidth - _iconSize - _iconGap).clamp(0.0, double.infinity),
    );
    final valueHeight = measure(value, _valueStyle(contentWidth), contentWidth);
    painter.dispose();
    return padding.vertical +
        (labelHeight > _iconSize ? labelHeight : _iconSize) +
        _gap +
        valueHeight;
  }

  @override
  Widget build(BuildContext context) => AppPanel(
    padding: _padding,
    child: LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(label, style: _labelStyle(context))),
              const SizedBox(width: _iconGap),
              Icon(icon, color: color, size: _iconSize),
            ],
          ),
          const SizedBox(height: _gap),
          Text(value, style: _valueStyle(constraints.maxWidth)),
        ],
      ),
    ),
  );
}

/// Compact desktop dialog; full-width bottom sheet on mobile. Existing builders
/// keep ownership of their forms and scrolling, including keyboard insets.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool showDragHandle = true,
  Color? backgroundColor,
  ShapeBorder? shape,
}) {
  if (MediaQuery.sizeOf(context).width >= 760) {
    return showDialog<T>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 600,
            maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.86,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: MaterialLocalizations.of(
                    dialogContext,
                  ).closeButtonTooltip,
                  onPressed: () => Navigator.pop(dialogContext),
                  icon: const Icon(Icons.close, size: 20),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  dragStartBehavior: DragStartBehavior.down,
                  child: builder(dialogContext),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    builder: (sheetContext) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.90,
      ),
      child: SingleChildScrollView(
        dragStartBehavior: DragStartBehavior.down,
        child: builder(sheetContext),
      ),
    ),
    isScrollControlled: isScrollControlled,
    showDragHandle: showDragHandle,
    useSafeArea: true,
  );
}
