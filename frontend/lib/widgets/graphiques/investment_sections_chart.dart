import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/models/month_operation_charts.dart';
import 'package:mysold/models/investment_type.dart';
import 'app_charts.dart';
import 'chart_tooltip.dart';
import 'month_money_axis.dart';

Color investmentSectionColor(
  String type, {
  List<InvestmentTypeOption> options = investmentTypeOptions,
}) => investmentTypeOption(type, options: options).color;

class InvestmentSectionsChart extends StatefulWidget {
  final List<InvestmentSection> sections;
  final Widget Function(BuildContext, int) detailBuilder;
  final String Function(int) money;
  final List<InvestmentTypeOption> options;
  const InvestmentSectionsChart({
    super.key,
    required this.sections,
    required this.detailBuilder,
    required this.money,
    this.options = investmentTypeOptions,
  });
  @override
  State<InvestmentSectionsChart> createState() =>
      _InvestmentSectionsChartState();
}

class _InvestmentSectionsChartState extends State<InvestmentSectionsChart> {
  int? _selected;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tooltip = ChartTooltipStyle(colors);
    if (_selected != null) {
      final index = _selected!, section = widget.sections[index];
      return Column(
        children: [
          Row(
            children: [
              IconButton(
                key: const ValueKey('investment-sections-back'),
                tooltip: context.tr('Retour aux sections'),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                padding: EdgeInsets.zero,
                onPressed: () => setState(() => _selected = null),
                icon: const Icon(Icons.arrow_back, size: 18),
              ),
              Expanded(
                child: Text(
                  '${section.firstDay}–${section.lastDay}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  widget.money(section.total),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          Expanded(child: widget.detailBuilder(context, index)),
        ],
      );
    }
    final types = widget.options
        .map((o) => o.value)
        .where((t) => widget.sections.any((s) => (s.types[t] ?? 0) > 0))
        .toList();
    final axis = MonthMoneyAxis(widget.sections.map((s) => s.total));
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, bounds) {
              final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
              final left = axis.width(context, widget.money),
                  bottom = 28.0 * scale;
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Stack(
                  children: [
                    AppBarChart(
                      BarChartData(
                        alignment: BarChartAlignment.spaceAround,
                        minY: 0,
                        maxY: axis.maximum,
                        barTouchData: BarTouchData(enabled: false),
                        borderData: FlBorderData(show: false),
                        gridData: FlGridData(
                          drawVerticalLine: false,
                          horizontalInterval: axis.interval,
                          getDrawingHorizontalLine: (_) => FlLine(
                            color: colors.outlineVariant.withValues(alpha: .5),
                            strokeWidth: .7,
                            dashArray: [3, 5],
                          ),
                        ),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          rightTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          leftTitles: axis.titles(context, widget.money),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: bottom,
                              interval: 1,
                              getTitlesWidget: (v, meta) {
                                final i = v.toInt();
                                if (i < 0 || i >= 4 || v != i)
                                  return const SizedBox.shrink();
                                final section = widget.sections[i];
                                return SideTitleWidget(
                                  axisSide: meta.axisSide,
                                  child: Text(
                                    '${section.firstDay}–${section.lastDay}',
                                    style: const TextStyle(fontSize: 10),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        barGroups: [
                          for (var i = 0; i < 4; i++)
                            () {
                              final section = widget.sections[i];
                              var from = 0;
                              final stacks = <BarChartRodStackItem>[];
                              for (final type in types) {
                                final cents = section.types[type] ?? 0;
                                if (cents == 0) continue;
                                final to = from + cents;
                                stacks.add(
                                  BarChartRodStackItem(
                                    from / 100,
                                    to / 100,
                                    investmentSectionColor(
                                      type,
                                      options: widget.options,
                                    ),
                                  ),
                                );
                                from = to;
                              }
                              return BarChartGroupData(
                                x: i,
                                barRods: [
                                  BarChartRodData(
                                    toY: section.total / 100,
                                    rodStackItems: stacks,
                                    width: ((bounds.maxWidth - left) / 4 * .42)
                                        .clamp(12.0, 40.0),
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(3),
                                    ),
                                  ),
                                ],
                              );
                            }(),
                        ],
                      ),
                    ),
                    Positioned.fill(
                      left: left,
                      bottom: bottom,
                      child: Row(
                        children: [
                          for (var i = 0; i < 4; i++)
                            Expanded(
                              child: Semantics(
                                identifier: 'investment-section-$i',
                                button: true,
                                label:
                                    '${widget.sections[i].firstDay}–${widget.sections[i].lastDay}, ${widget.money(widget.sections[i].total)}',
                                child: Tooltip(
                                  excludeFromSemantics: true,
                                  decoration: tooltip.decoration,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  verticalOffset: ChartTooltipStyle.gap * 2,
                                  preferBelow: false,
                                  textAlign: TextAlign.center,
                                  richMessage: TextSpan(
                                    text:
                                        '${widget.sections[i].firstDay}–${widget.sections[i].lastDay}\n',
                                    style: tooltip.label,
                                    children: [
                                      TextSpan(
                                        text: widget.money(
                                          widget.sections[i].total,
                                        ),
                                        style: tooltip.amount,
                                      ),
                                    ],
                                  ),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => setState(() => _selected = i),
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final type in types)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: investmentSectionColor(
                        type,
                        options: widget.options,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    investmentCategoryLabel(
                      context,
                      investmentTypeOption(type, options: widget.options),
                    ),
                    style: const TextStyle(fontSize: 10),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
