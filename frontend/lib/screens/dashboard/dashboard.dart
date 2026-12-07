import 'dart:math' as math;

import 'package:mysold/widgets/active_page_builder.dart';
import 'package:mysold/widgets/page_pending_content.dart';
import 'package:mysold/services/budget_service.dart';
import 'package:mysold/widgets/lazy_section_list.dart';
import 'package:mysold/widgets/graphiques/app_charts.dart';
import 'package:mysold/widgets/graphiques/chart_tooltip.dart';
import 'package:mysold/widgets/graphiques/annual_flow_chart.dart';
import 'package:mysold/widgets/app_design.dart';

import 'package:mysold/data/document_store.dart';
import 'package:mysold/data/bounded_async_cache.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/models/transaction_model.dart';
import 'package:mysold/models/wealth_axis.dart';
import 'package:mysold/providers/user_data_provider.dart';
import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/screens/settings/privacy_provider.dart';
import 'package:mysold/widgets/privacy/privacy_chart_mask.dart';

class DashboardScreen extends StatefulWidget {
  final VoidCallback? onInitialLoad;
  const DashboardScreen({super.key, this.onInitialLoad});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _yearCache = BoundedAsyncCache<int, _AnnualDashboardData>(capacity: 3);
  int _selectedYear = DateTime.now().year;
  int? _lastFinancialDataVersion;
  int? _lastReferenceDataVersion;
  bool _initialLoadNotified = false;

  void _notifyInitialLoad() {
    if (_initialLoadNotified) return;
    _initialLoadNotified = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onInitialLoad?.call();
    });
  }

  final Set<_MonthlyChartSeries> _monthlyChartSeries = {
    ..._MonthlyChartSeries.values,
  };
  Future<_AnnualDashboardData> _loadYearData(int year) {
    return _yearCache.load(year, () => _fetchYearData(year));
  }

  Future<_AnnualDashboardData> _fetchYearData(int year) async {
    final uid = LocalAuth.instance.currentUser?.uid;
    if (uid == null) return _AnnualDashboardData.empty(year);

    final userDoc = DocumentStore.instance.collection('users').doc(uid);

    final accountFuture = userDoc.collection('accounts').get();
    final transactionsFuture = BudgetService(
      userId: uid,
    ).getTransactionsForYear(year);
    final (accountSnapshot, transactions) = await (
      accountFuture,
      transactionsFuture,
    ).wait;
    final accounts = accountSnapshot.docs
        .map(
          (doc) => (balance: (doc.data()['balance'] as num? ?? 0).toDouble()),
        )
        .toList();

    final monthlyIncome = List<double>.filled(12, 0);
    final monthlyExpense = List<double>.filled(12, 0);
    final monthlyInvestment = List<double>.filled(12, 0);
    for (final tx in transactions) {
      final monthIndex = tx.date.month - 1;
      if (monthIndex < 0 || monthIndex > 11) continue;

      if (tx.type == 'income') {
        monthlyIncome[monthIndex] += tx.amount;
      } else if (tx.type == 'expense') {
        monthlyExpense[monthIndex] += tx.amount;
      } else if (tx.type == 'investment') {
        monthlyInvestment[monthIndex] += tx.amount.abs();
      }
    }

    final incomeTotal = monthlyIncome.fold(0.0, (sum, value) => sum + value);
    final expenseTotal = monthlyExpense.fold(0.0, (sum, value) => sum + value);
    final investmentTotal = monthlyInvestment.fold(
      0.0,
      (sum, value) => sum + value,
    );
    final accountTotal = accounts.fold(0.0, (sum, account) {
      return sum + account.balance;
    });
    final wealthEvolution = _buildWealthEvolutionData(
      year: year,
      currentWealth: accountTotal,
      transactions: transactions,
    );

    return _AnnualDashboardData(
      year: year,
      incomeTotal: incomeTotal,
      expenseTotal: expenseTotal,
      investmentTotal: investmentTotal,
      accountTotal: accountTotal,
      monthlyIncome: monthlyIncome,
      monthlyExpense: monthlyExpense,
      monthlyInvestment: monthlyInvestment,
      actualWealthPoints: wealthEvolution.actualPoints,
      projectedWealthPoints: wealthEvolution.projectedPoints,
    );
  }

  void _changeYear(int delta) {
    setState(() => _selectedYear = (_selectedYear + delta).clamp(1, 9998));
  }

  Future<void> _refresh() async {
    setState(() {
      _yearCache.remove(_selectedYear);
    });
    await _loadYearData(_selectedYear);
  }

  String _money(double value, String currency, PrivacyProvider privacy) {
    return privacy.money(value, currency);
  }

  @override
  Widget build(BuildContext context) => ActivePageBuilder(builder: _buildPage);

  Widget _buildPage(BuildContext context) {
    final currency = context.watch<CurrencyProvider>().currency;
    final privacy = context.watch<PrivacyProvider>();
    final userData = context.watch<UserDataProvider>();
    final financialDataVersion = userData.financialDataVersion;
    final referenceDataVersion = userData.referenceDataVersion;

    if (_lastFinancialDataVersion != financialDataVersion ||
        _lastReferenceDataVersion != referenceDataVersion) {
      _yearCache.clear();
      _lastFinancialDataVersion = financialDataVersion;
      _lastReferenceDataVersion = referenceDataVersion;
    }

    Widget header() => PageIntro(
      eyebrow: context.tr('PATRIMOINE'),
      title: context.tr('Stats annuelles'),
      subtitle: context.tr(
        'Une vue d’ensemble de vos comptes et de votre année.',
      ),
      action: Container(
        decoration: AppDesign.panel(context),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: context.tr('Année précédente'),
              onPressed: () => _changeYear(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Text(
              '$_selectedYear',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            IconButton(
              tooltip: context.tr('Année suivante'),
              onPressed: () => _changeYear(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    );
    return FutureBuilder<_AnnualDashboardData>(
      key: ValueKey(_selectedYear),
      initialData: _yearCache.peek(_selectedYear),
      future: _loadYearData(_selectedYear),
      builder: (context, snapshot) {
        if (snapshot.hasData || snapshot.hasError) _notifyInitialLoad();
        if (!snapshot.hasData && !snapshot.hasError) {
          return PagePendingContent(header: header());
        }

        if (snapshot.hasError) {
          return Center(
            child: Text('${context.tr('Erreur')} : ${snapshot.error}'),
          );
        }

        final data = snapshot.data ?? _AnnualDashboardData.empty(_selectedYear);

        return RefreshIndicator(
          onRefresh: _refresh,
          child: LazySectionList(
            gaps: const [0, 16, 18, 18, 18],
            sections: [
              (_) => header(),
              (_) => _buildHeader(data, currency, privacy),
              (_) => _buildSummaryGrid(data, currency, privacy),
              (_) => _buildWealthEvolution(data, currency, privacy),
              (_) => _buildMonthlyChart(data, currency, privacy),
              (_) => _buildQuickStats(data, currency, privacy),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(
    _AnnualDashboardData data,
    String currency,
    PrivacyProvider privacy,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr('Solde global des comptes'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurface.withOpacity(0.62),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _money(data.accountTotal, currency, privacy),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 12),
          _buildBalanceChip(data.annualBalance, currency, privacy),
        ],
      ),
    );
  }

  Widget _buildSummaryGrid(
    _AnnualDashboardData data,
    String currency,
    PrivacyProvider privacy,
  ) {
    return AppMetricGrid(
      equalHeight: true,
      children: [
        AppMetricCard(
          icon: Icons.arrow_downward,
          label: context.tr('Revenus annuels'),
          value: _money(data.incomeTotal, currency, privacy),
          color: Colors.green,
        ),
        AppMetricCard(
          icon: Icons.arrow_upward,
          label: context.tr('Dépenses annuelles'),
          value: _money(data.expenseTotal, currency, privacy),
          color: Colors.redAccent,
        ),
        AppMetricCard(
          icon: Icons.trending_up_outlined,
          label: context.tr('Investissements annuels'),
          value: _money(data.investmentTotal, currency, privacy),
          color: Theme.of(context).colorScheme.primary,
        ),
        AppMetricCard(
          icon: Icons.ssid_chart,
          label: context.tr('Reste disponible'),
          value: _money(data.availableTotal, currency, privacy),
          color: _remainingColor(data.availableTotal, privacy),
        ),
      ],
    );
  }

  Widget _buildWealthEvolution(
    _AnnualDashboardData data,
    String currency,
    PrivacyProvider privacy,
  ) {
    final axis = WealthAxis.fromValues([
      for (final point in data.actualWealthPoints) point.value,
      for (final point in data.projectedWealthPoints) point.value,
    ]);
    final actualSpots = data.actualWealthPoints
        .map((point) => FlSpot(point.x, axis.position(point.value)))
        .toList();
    final projectedSpots = data.projectedWealthPoints
        .map((point) => FlSpot(point.x, axis.position(point.value)))
        .toList();
    final yearStart = DateTime(data.year, 1, 1);
    final yearEnd = DateTime(data.year, 12, 31);
    final maxX = yearEnd.difference(yearStart).inDays.toDouble();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final locale = Localizations.localeOf(context).toString();
    final dateFormat = DateFormat.yMMMd(locale);
    final tooltip = ChartTooltipStyle(colors);
    final amountFormat = NumberFormat.currency(
      locale: locale,
      symbol: currency,
      decimalDigits: 2,
    );
    final axisFormat = NumberFormat.currency(
      locale: locale,
      symbol: currency,
      decimalDigits: axis.decimals,
    );
    final axisStyle = Theme.of(
      context,
    ).textTheme.labelSmall!.copyWith(fontSize: 10);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var axisWidth = 0.0;
    for (final tick in [axis.min, axis.max]) {
      painter.text = TextSpan(
        text: axisFormat.format(axis.amountAt(tick)),
        style: axisStyle,
      );
      painter.layout();
      axisWidth = math.max(axisWidth, painter.width);
    }
    painter.dispose();
    final actualColor = isDark
        ? Colors.white
        : Theme.of(context).colorScheme.onSurface.withOpacity(0.88);
    final projectedColor = isDark
        ? Colors.white.withOpacity(0.34)
        : Theme.of(context).colorScheme.onSurface.withOpacity(0.42);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(
            'Évolution du patrimoine annuel',
            Icons.show_chart_rounded,
          ),
          const SizedBox(height: 14),
          if (privacy.hideAmounts)
            const PrivacyChartMask(height: 240)
          else ...[
            Row(
              children: [
                _LegendDot(color: actualColor, label: context.tr('Réel')),
                const SizedBox(width: 14),
                if (projectedSpots.length > 1)
                  _LegendDot(
                    color: projectedColor,
                    label: context.tr('Projection'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 240,
              child: AppLineChart(
                LineChartData(
                  minX: 0,
                  maxX: maxX,
                  minY: axis.min,
                  maxY: axis.max,
                  gridData: FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  lineTouchData: LineTouchData(
                    touchSpotThreshold: 24,
                    mouseCursorResolver: (_, response) =>
                        response?.lineBarSpots?.isNotEmpty == true
                        ? SystemMouseCursors.precise
                        : SystemMouseCursors.basic,
                    getTouchedSpotIndicator: (bar, indexes) => [
                      for (final _ in indexes)
                        TouchedSpotIndicatorData(
                          FlLine(
                            color: colors.outline,
                            strokeWidth: 1,
                            dashArray: [3, 3],
                          ),
                          FlDotData(
                            getDotPainter: (spot, percent, data, index) =>
                                FlDotCirclePainter(
                                  radius: 4,
                                  color: bar.color ?? colors.primary,
                                  strokeColor: colors.surface,
                                  strokeWidth: 2,
                                ),
                          ),
                        ),
                    ],
                    touchTooltipData: LineTouchTooltipData(
                      tooltipBgColor: tooltip.background,
                      tooltipBorder: tooltip.border,
                      tooltipRoundedRadius: ChartTooltipStyle.radius,
                      tooltipMargin: ChartTooltipStyle.gap,
                      fitInsideHorizontally: true,
                      fitInsideVertically: false,
                      maxContentWidth: 190,
                      getTooltipItems: (items) {
                        // The boundary point belongs to both lines. Only show it once.
                        final boundary = projectedSpots.firstOrNull?.x;
                        final hasActual = items.any(
                          (item) => item.barIndex == 0,
                        );
                        return items.map<LineTooltipItem?>((item) {
                          final projected = item.barIndex != 0;
                          if (projected && item.x == boundary && hasActual)
                            return null;
                          final point = (projected
                              ? data.projectedWealthPoints
                              : data.actualWealthPoints)[item.spotIndex];
                          final label = context.tr(
                            projected && item.x != boundary
                                ? 'Projection'
                                : 'Réel',
                          );
                          return LineTooltipItem(
                            '${dateFormat.format(point.date)} · $label\n',
                            tooltip.label,
                            children: [
                              TextSpan(
                                text: amountFormat.format(point.value),
                                style: tooltip.amount,
                              ),
                            ],
                          );
                        }).toList();
                      },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        interval: 1,
                        reservedSize: axisWidth + 10,
                        getTitlesWidget: (value, meta) {
                          return SideTitleWidget(
                            axisSide: meta.axisSide,
                            space: 6,
                            child: Text(
                              axisFormat.format(axis.amountAt(value)),
                              style: axisStyle,
                            ),
                          );
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        interval: 61,
                        getTitlesWidget: (value, meta) {
                          final date = yearStart.add(
                            Duration(
                              days: value
                                  .round()
                                  .clamp(0, maxX.toInt())
                                  .toInt(),
                            ),
                          );
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              DateFormat(
                                'MMM',
                                Localizations.localeOf(context).toString(),
                              ).format(date),
                              style: const TextStyle(fontSize: 10),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: actualSpots,
                      isCurved: true,
                      preventCurveOverShooting: true,
                      barWidth: 3.4,
                      color: actualColor,
                      dotData: FlDotData(show: false),
                      belowBarData: BarAreaData(
                        show: true,
                        color: actualColor.withOpacity(isDark ? 0.10 : 0.06),
                      ),
                    ),
                    if (projectedSpots.length > 1)
                      LineChartBarData(
                        spots: projectedSpots,
                        isCurved: true,
                        preventCurveOverShooting: true,
                        barWidth: 2.6,
                        color: projectedColor,
                        dotData: FlDotData(show: false),
                        belowBarData: BarAreaData(show: false),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _toggleMonthlyChartSeries(_MonthlyChartSeries series) {
    setState(() {
      if (_monthlyChartSeries.contains(series)) {
        _monthlyChartSeries.remove(series);
      } else {
        _monthlyChartSeries.add(series);
      }
    });
  }

  void _openMonthlyChartFilters(
    Map<_MonthlyChartSeries, _ChartSeriesStyle> seriesStyles,
  ) {
    showAppSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 18),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.outline.withOpacity(0.3),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    Text(
                      context.tr('Afficher sur le graphique'),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      context.tr('Choisissez les catégories à afficher'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withOpacity(0.55),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ..._MonthlyChartSeries.values.map((series) {
                      final style = seriesStyles[series]!;
                      final selected = _monthlyChartSeries.contains(series);
                      return SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: selected,
                        activeColor: style.color,
                        onChanged: (_) {
                          _toggleMonthlyChartSeries(series);
                          setModalState(() {});
                        },
                        secondary: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: style.color.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(style.icon, color: style.color, size: 18),
                        ),
                        title: Text(
                          context.tr(style.label),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      );
                    }),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMonthlyChart(
    _AnnualDashboardData data,
    String currency,
    PrivacyProvider privacy,
  ) {
    final remainingColor = _remainingChartColor();

    final seriesStyles = <_MonthlyChartSeries, _ChartSeriesStyle>{
      _MonthlyChartSeries.income: _ChartSeriesStyle(
        label: 'Revenus',
        icon: Icons.arrow_downward,
        color: Colors.green,
        values: data.monthlyIncome,
      ),
      _MonthlyChartSeries.expense: _ChartSeriesStyle(
        label: 'Dépenses',
        icon: Icons.arrow_upward,
        color: Colors.redAccent,
        values: data.monthlyExpense,
      ),
      _MonthlyChartSeries.investment: _ChartSeriesStyle(
        label: 'Investissements',
        icon: Icons.trending_up_outlined,
        color: Theme.of(context).colorScheme.primary,
        values: data.monthlyInvestment,
      ),
      _MonthlyChartSeries.remaining: _ChartSeriesStyle(
        label: 'Reste',
        icon: Icons.ssid_chart,
        color: remainingColor,
        values: data.monthlyAvailable,
      ),
    };

    final activeSeries = _MonthlyChartSeries.values
        .where((series) => _monthlyChartSeries.contains(series))
        .toList(growable: false);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: _sectionTitle(
                  'Revenus, dépenses, investissements et reste',
                  Icons.bar_chart_outlined,
                ),
              ),
              if (!privacy.hideAmounts)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _openMonthlyChartFilters(seriesStyles),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (activeSeries.length < 4)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Text(
                              '${activeSeries.length}/4',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                            ),
                          ),
                        Icon(
                          Icons.tune_rounded,
                          size: 20,
                          color: activeSeries.length < 4
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(
                                  context,
                                ).colorScheme.onSurface.withOpacity(0.6),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (privacy.hideAmounts)
            const PrivacyChartMask(height: 230)
          else if (activeSeries.isEmpty)
            SizedBox(
              height: 120,
              child: Center(
                child: Text(
                  context.tr('Sélectionnez au moins une catégorie'),
                  style: TextStyle(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withOpacity(0.55),
                  ),
                ),
              ),
            )
          else
            AnnualFlowChart(
              year: data.year,
              currency: currency,
              locale: Localizations.localeOf(context).toString(),
              series: [
                for (final series in activeSeries)
                  AnnualFlowSeries(
                    label: context.tr(seriesStyles[series]!.label),
                    color: seriesStyles[series]!.color,
                    values: seriesStyles[series]!.values,
                    dashed: series == _MonthlyChartSeries.remaining,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildQuickStats(
    _AnnualDashboardData data,
    String currency,
    PrivacyProvider privacy,
  ) {
    final bestMonthIndex = _indexOfMax(data.monthlyIncome);
    final expenseMonthIndex = _indexOfMax(data.monthlyExpense);
    final hide = privacy.hideAmounts;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Lecture rapide', Icons.insights_outlined),
          const SizedBox(height: 12),
          _statLine(
            'Moyenne revenus',
            _money(data.incomeTotal / 12, currency, privacy),
          ),
          _statLine(
            'Moyenne dépenses',
            _money(data.expenseTotal / 12, currency, privacy),
          ),
          _statLine(
            'Moyenne investissements',
            _money(data.investmentTotal / 12, currency, privacy),
          ),
          _statLine(
            'Moyenne reste disponible',
            _money(data.availableTotal / 12, currency, privacy),
          ),
          _statLine(
            'Meilleur mois',
            hide || bestMonthIndex == null
                ? '-'
                : DateFormat.MMMM(
                    Localizations.localeOf(context).toString(),
                  ).format(DateTime(data.year, bestMonthIndex + 1)),
          ),
          _statLine(
            'Mois le plus dépensier',
            hide || expenseMonthIndex == null
                ? '-'
                : DateFormat.MMMM(
                    Localizations.localeOf(context).toString(),
                  ).format(DateTime(data.year, expenseMonthIndex + 1)),
          ),
        ],
      ),
    );
  }

  Widget _buildBalanceChip(
    double balance,
    String currency,
    PrivacyProvider privacy,
  ) {
    final isPositive = balance >= 0;
    final color = privacy.hideAmounts
        ? Theme.of(context).colorScheme.onSurface.withOpacity(0.52)
        : isPositive
        ? Colors.green
        : Colors.redAccent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            privacy.hideAmounts
                ? Icons.visibility_off_outlined
                : isPositive
                ? Icons.trending_up
                : Icons.trending_down,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 6),
          Text(
            '${context.tr('Balance annuelle')}: ${_money(balance, currency, privacy)}',
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Color _remainingChartColor() {
    final scheme = Theme.of(context).colorScheme;
    return Theme.of(context).brightness == Brightness.dark
        ? Colors.white.withOpacity(0.84)
        : scheme.onSurface.withOpacity(0.62);
  }

  Color _remainingColor(double value, PrivacyProvider privacy) {
    if (privacy.hideAmounts) {
      return Theme.of(context).colorScheme.onSurface.withOpacity(0.52);
    }
    if (value < 0) return Colors.redAccent;
    return _remainingChartColor();
  }

  Widget _sectionTitle(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            context.tr(title),
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _statLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(context.tr(label))),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  BoxDecoration _panelDecoration() {
    return BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.30),
      ),
    );
  }

  _WealthEvolutionData _buildWealthEvolutionData({
    required int year,
    required double currentWealth,
    required List<TransactionModel> transactions,
  }) {
    final now = DateTime.now();
    final yearStart = DateTime(year, 1, 1);
    final yearEnd = DateTime(year, 12, 31);
    final isCurrentYear = year == now.year;
    final currentDay = isCurrentYear
        ? DateTime(now.year, now.month, now.day)
        : yearEnd;
    final cappedCurrentDay = currentDay.isAfter(yearEnd) ? yearEnd : currentDay;
    final pastTransactions = transactions.where((tx) {
      return !tx.date.isAfter(cappedCurrentDay);
    }).toList();

    final actualFlow = pastTransactions.fold(0.0, (sum, tx) {
      return sum + _wealthFlow(tx);
    });
    final estimatedStartWealth = currentWealth - actualFlow;
    final actualPoints = <_WealthPoint>[];
    final projectedPoints = <_WealthPoint>[];
    var date = yearStart;
    while (!date.isAfter(yearEnd)) {
      final x = date.difference(yearStart).inDays.toDouble();
      if (!date.isAfter(cappedCurrentDay)) {
        final value = estimatedStartWealth + _flowUntil(pastTransactions, date);
        actualPoints.add(_WealthPoint(x: x, value: value, date: date));
      }
      date = date.add(const Duration(days: 7));
    }

    final currentPoint = _WealthPoint(
      x: cappedCurrentDay.difference(yearStart).inDays.toDouble(),
      value: currentWealth,
      date: cappedCurrentDay,
    );
    if (actualPoints.isEmpty ||
        actualPoints.last.date.isBefore(cappedCurrentDay)) {
      actualPoints.add(currentPoint);
    } else {
      actualPoints[actualPoints.length - 1] = currentPoint;
    }

    if (isCurrentYear && cappedCurrentDay.isBefore(yearEnd)) {
      projectedPoints.insert(0, currentPoint);
      final weeklyDeltas = _weeklyProjectionDeltas(actualPoints);
      var projectedDate = cappedCurrentDay.add(const Duration(days: 7));
      var projectedValue = currentWealth;
      var step = 0;

      while (!projectedDate.isAfter(yearEnd)) {
        final days = projectedDate.difference(projectedPoints.last.date).inDays;
        projectedValue += _projectedDeltaForStep(weeklyDeltas, step, days);
        projectedPoints.add(
          _WealthPoint(
            x: projectedDate.difference(yearStart).inDays.toDouble(),
            value: projectedValue,
            date: projectedDate,
          ),
        );
        projectedDate = projectedDate.add(const Duration(days: 7));
        step++;
      }

      if (projectedPoints.last.date.isBefore(yearEnd)) {
        final days = yearEnd.difference(projectedPoints.last.date).inDays;
        projectedValue += _projectedDeltaForStep(weeklyDeltas, step, days);
        projectedPoints.add(
          _WealthPoint(
            x: yearEnd.difference(yearStart).inDays.toDouble(),
            value: projectedValue,
            date: yearEnd,
          ),
        );
      }
    }

    return _WealthEvolutionData(
      actualPoints: actualPoints,
      projectedPoints: projectedPoints,
    );
  }

  double _wealthFlow(TransactionModel tx) {
    if (tx.type == 'income') {
      return tx.amount.abs();
    }
    if (tx.type == 'expense') {
      return -tx.amount.abs();
    }
    return 0;
  }

  double _flowUntil(List<TransactionModel> transactions, DateTime date) {
    return transactions.where((tx) => !tx.date.isAfter(date)).fold(0.0, (
      sum,
      tx,
    ) {
      return sum + _wealthFlow(tx);
    });
  }

  List<double> _weeklyProjectionDeltas(List<_WealthPoint> actualPoints) {
    if (actualPoints.length < 2) return const [0];

    final deltas = <double>[];
    for (var i = 1; i < actualPoints.length; i++) {
      final previous = actualPoints[i - 1];
      final current = actualPoints[i];
      final days = current.date.difference(previous.date).inDays;
      if (days <= 0) continue;
      final weeklyDelta = (current.value - previous.value) / days * 7;
      deltas.add(weeklyDelta);
    }

    final meaningfulDeltas = deltas
        .where((delta) => delta.abs() > 0.005)
        .toList(growable: false);
    final recentDeltas = (meaningfulDeltas.isEmpty ? deltas : meaningfulDeltas)
        .reversed
        .take(12)
        .toList()
        .reversed
        .toList();

    if (recentDeltas.isEmpty) return const [0];
    if (recentDeltas.length >= 4) return recentDeltas;

    final average =
        recentDeltas.fold(0.0, (sum, value) => sum + value) /
        recentDeltas.length;
    return List<double>.filled(4, average);
  }

  double _projectedDeltaForStep(List<double> weeklyDeltas, int step, int days) {
    if (weeklyDeltas.isEmpty || days <= 0) return 0;

    final average =
        weeklyDeltas.fold(0.0, (sum, value) => sum + value) /
        weeklyDeltas.length;
    final pattern = weeklyDeltas[step % weeklyDeltas.length];
    final damping = (1 - (step * 0.025)).clamp(0.55, 1.0).toDouble();
    final weeklyDelta = (average * 0.45) + (pattern * 0.55 * damping);

    return weeklyDelta * (days / 7);
  }

  int? _indexOfMax(List<double> values) {
    if (values.every((value) => value == 0)) return null;
    var index = 0;
    for (var i = 1; i < values.length; i++) {
      if (values[i] > values[index]) index = i;
    }
    return index;
  }
}

enum _MonthlyChartSeries { income, expense, investment, remaining }

class _ChartSeriesStyle {
  final String label;
  final IconData icon;
  final Color color;
  final List<double> values;

  const _ChartSeriesStyle({
    required this.label,
    required this.icon,
    required this.color,
    required this.values,
  });
}

class _AnnualDashboardData {
  final int year;
  final double incomeTotal;
  final double expenseTotal;
  final double investmentTotal;
  final double accountTotal;
  final List<double> monthlyIncome;
  final List<double> monthlyExpense;
  final List<double> monthlyInvestment;
  final List<_WealthPoint> actualWealthPoints;
  final List<_WealthPoint> projectedWealthPoints;

  const _AnnualDashboardData({
    required this.year,
    required this.incomeTotal,
    required this.expenseTotal,
    required this.investmentTotal,
    required this.accountTotal,
    required this.monthlyIncome,
    required this.monthlyExpense,
    required this.monthlyInvestment,
    required this.actualWealthPoints,
    required this.projectedWealthPoints,
  });

  double get annualBalance => incomeTotal - expenseTotal;
  double get availableTotal => incomeTotal - expenseTotal - investmentTotal;
  List<double> get monthlyAvailable {
    return List.generate(
      12,
      (index) =>
          monthlyIncome[index] -
          monthlyExpense[index] -
          monthlyInvestment[index],
    );
  }

  factory _AnnualDashboardData.empty(int year) {
    return _AnnualDashboardData(
      year: year,
      incomeTotal: 0,
      expenseTotal: 0,
      investmentTotal: 0,
      accountTotal: 0,
      monthlyIncome: List<double>.filled(12, 0),
      monthlyExpense: List<double>.filled(12, 0),
      monthlyInvestment: List<double>.filled(12, 0),
      actualWealthPoints: [_WealthPoint(x: 0, value: 0, date: DateTime(year))],
      projectedWealthPoints: const [],
    );
  }
}

class _WealthEvolutionData {
  final List<_WealthPoint> actualPoints;
  final List<_WealthPoint> projectedPoints;

  const _WealthEvolutionData({
    required this.actualPoints,
    required this.projectedPoints,
  });
}

class _WealthPoint {
  final double x;
  final double value;
  final DateTime date;

  const _WealthPoint({
    required this.x,
    required this.value,
    required this.date,
  });
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  final bool dashed;

  const _LegendDot({
    required this.color,
    required this.label,
    this.dashed = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dashed)
          Row(
            children: List.generate(4, (index) {
              return Container(
                width: 5,
                height: 5,
                margin: EdgeInsets.only(right: index == 3 ? 0 : 3),
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              );
            }),
          )
        else
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onSurface.withOpacity(0.68),
          ),
        ),
      ],
    );
  }
}
