import 'package:mysold/widgets/active_page_builder.dart';
import 'package:mysold/widgets/app_design.dart';
import 'package:mysold/data/bounded_async_cache.dart';
import 'package:mysold/widgets/page_pending_content.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:mysold/data/document_store.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/models/monthly_analytics.dart';
import 'package:mysold/models/month_end_forecast.dart';
import 'package:mysold/models/month_comparison.dart';
import 'package:mysold/models/transaction_model.dart';
import 'package:mysold/providers/user_data_provider.dart';
import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/screens/settings/privacy_provider.dart';
import 'package:mysold/widgets/lazy_section_list.dart';
import 'package:mysold/widgets/month_page_header.dart';
import 'package:mysold/widgets/month_year_picker.dart';
import 'package:mysold/widgets/analytics/monthly_analytics_sections.dart';
import 'package:mysold/widgets/analytics/monthly_analysis_chart.dart';

DateTime _month(DateTime value) => DateTime(value.year, value.month);

DateTime _prior(DateTime value) => value.year == 1 && value.month == 1
    ? value
    : DateTime(value.year, value.month - 1);

class AnalyticsPage extends StatefulWidget {
  final VoidCallback? onInitialLoad;
  const AnalyticsPage({super.key, this.onInitialLoad});
  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage>
    with WidgetsBindingObserver {
  DateTime _selected = _month(DateTime.now()),
      _calendar = _month(DateTime.now());
  late DateTime _reference = _prior(_selected);
  final _cache = BoundedAsyncCache<DateTime, _MonthSource>(capacity: 14);
  Future<List<_MonthSource>>? _references;
  Future<List<_MonthSource>>? _forecastHistory;
  bool _average = false;
  bool _followPrevious = true;
  // Keep chart preferences while a newly selected month is loading.
  MonthlySeries _series = MonthlySeries.expense;
  bool _cumulative = true;
  int? _financialVersion;
  bool _initialLoadNotified = false;

  void _notifyInitialLoad() {
    if (_initialLoadNotified) return;
    _initialLoadNotified = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onInitialLoad?.call();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    final current = _month(DateTime.now());
    setState(() {
      if (_selected == _calendar) {
        _selected = current;
        if (_followPrevious) _reference = _prior(current);
      }
      if (_calendar != current) {
        _references = null;
        _forecastHistory = null;
      }
      _calendar = current;
    });
  }

  Future<_MonthSource> _load(DateTime month) {
    return _cache.load(month, () async {
      final transactions = await context
          .read<UserDataProvider>()
          .getMonthTransactions(month);
      return _MonthSource.fromTransactions(month, transactions);
    });
  }

  _MonthSource? _readySource(DateTime month) {
    final ready = _cache.peek(month);
    if (ready != null) return ready;
    final transactions = context
        .read<UserDataProvider>()
        .cachedMonthTransactions(month);
    if (transactions == null) return null;
    final source = _MonthSource.fromTransactions(month, transactions);
    _cache.store(month, source);
    return source;
  }

  List<DateTime> get _referenceMonths => _average
      ? yearToDateReferenceMonths(_selected, DateTime.now())
      : [_reference];

  Future<List<_MonthSource>> _sources() => _references ??= () async {
    final months = _referenceMonths;
    final result = <_MonthSource>[];
    // Bound request concurrency on small self-hosted servers. Cached months
    // resolve immediately; historical transactions are fetched only on demand.
    for (final month in months) {
      result.add(await _load(month));
    }
    return result;
  }();

  void _selectComparison(bool average) {
    if (_average == average) return;
    setState(() {
      _average = average;
      _references = null;
    });
  }

  void _selectMonth(DateTime value) {
    final month = _month(value);
    if (month.year < 1 || month.year > 9998 || month == _selected) return;
    setState(() {
      _selected = month;
      if (_followPrevious) _reference = _prior(month);
      _references = null;
    });
  }

  Future<void> _chooseMonth({bool reference = false}) async {
    final value = await showMonthYearPicker(
      context,
      reference ? _reference : _selected,
    );
    if (!mounted || value == null || value.year > 9998) return;
    if (!reference) {
      _selectMonth(value);
      return;
    }
    if (_reference == value) return;
    setState(() {
      _reference = _month(value);
      _followPrevious = false;
      _references = null;
    });
  }

  void _previousMonth() => setState(() {
    _reference = _prior(_selected);
    _followPrevious = true;
    _references = null;
  });
  Future<void> _refresh() async {
    DocumentStore.instance.clear();
    context.read<UserDataProvider>().markFinancialDataChanged();
    setState(() {
      _cache.clear();
      _references = null;
      _forecastHistory = null;
    });
    await _load(_selected);
    await _sources();
  }

  @override
  Widget build(BuildContext context) => ActivePageBuilder(builder: _buildPage);

  Widget _buildPage(BuildContext context) {
    final user = context.watch<UserDataProvider>();
    final hidden = context.watch<PrivacyProvider>().hideAmounts;
    final currency = context.watch<CurrencyProvider>().currency;
    final locale = Localizations.localeOf(context).toString();
    if (_financialVersion != user.financialDataVersion) {
      _financialVersion = user.financialDataVersion;
      _cache.clear();
      _references = null;
      _forecastHistory = null;
    }
    Widget header() => MonthPageHeader(
      title: context.tr('Stats mensuelles'),
      eyebrow: context.tr('ANALYSE'),
      subtitle: context.tr('Votre mois, résumé et comparé.'),
      monthLabel: DateFormat.yMMMM(locale).format(_selected),
      compactMonthLabel: DateFormat.yMMM(locale).format(_selected),
      previousLabel: context.tr('Mois précédent'),
      nextLabel: context.tr('Mois suivant'),
      onPrevious: () => _selectMonth(_prior(_selected)),
      onNext: () => _selectMonth(DateTime(_selected.year, _selected.month + 1)),
      onChoose: () => _chooseMonth(),
    );
    return FutureBuilder<_MonthSource>(
      key: ValueKey(_selected),
      initialData: _readySource(_selected),
      future: _load(_selected),
      builder: (context, snapshot) {
        if (snapshot.hasData || snapshot.hasError) _notifyInitialLoad();
        if (!snapshot.hasData) {
          if (!snapshot.hasError) return PagePendingContent(header: header());
          return ListView(
            dragStartBehavior: DragStartBehavior.down,
            padding: EdgeInsets.fromLTRB(
              AppDesign.pageInsets.left,
              AppDesign.pageInsets.top,
              AppDesign.pageInsets.right,
              AppDesign.pageInsets.bottom +
                  WorkspaceOverlayInsets.bottomOf(context),
            ),
            children: [
              header(),
              if (snapshot.hasError) ...[
                Text(context.tr('Impossible de charger les statistiques.')),
                FilledButton(
                  onPressed: _refresh,
                  child: Text(context.tr('Réessayer')),
                ),
              ],
            ],
          );
        }
        final first = snapshot.data!.derive(DateTime.now());
        final sections = <WidgetBuilder>[
          (_) => header(),
          (_) =>
              MonthlyOverview(data: first, currency: currency, hidden: hidden),
          (_) => _projection(first, currency: currency, hidden: hidden),
          (_) => _comparison(first, currency: currency, hidden: hidden),
        ];
        return RefreshIndicator(
          onRefresh: _refresh,
          child: LazySectionList(gaps: const [16, 16, 16], sections: sections),
        );
      },
    );
  }

  Widget _projection(
    MonthlyAnalytics data, {
    required String currency,
    required bool hidden,
  }) {
    Widget panel(Iterable<_MonthSource> samples, {bool loading = false}) {
      final now = DateTime.now();
      return MonthlyProjection(
        data: data,
        forecast: MonthEndForecast.estimate(
          data,
          samples.map((s) => s.derive(now)),
        ),
        forecastLoading: loading,
        currency: currency,
        hidden: hidden,
      );
    }

    if (!data.isCurrent || data.elapsedDays == data.daysInMonth) {
      return panel(const []);
    }
    final months = forecastReferenceMonths(data.month);
    final ready = months.map(_readySource).nonNulls.toList();
    if (ready.length == months.length) return panel(ready);
    _forecastHistory ??= () async {
      final samples = <_MonthSource>[];
      for (final month in months) {
        if (!mounted) break;
        try {
          samples.add(await _load(month));
        } catch (_) {
          // Other months may still provide a forecast if one request fails.
        }
      }
      return samples;
    }();
    return FutureBuilder<List<_MonthSource>>(
      key: ValueKey(data.month),
      future: _forecastHistory,
      builder: (context, snapshot) => panel(
        snapshot.data ?? ready,
        loading: snapshot.connectionState != ConnectionState.done,
      ),
    );
  }

  Widget _comparison(
    MonthlyAnalytics first, {
    required String currency,
    required bool hidden,
  }) {
    final months = _referenceMonths;
    final ready = [for (final month in months) _readySource(month)];
    return FutureBuilder<List<_MonthSource>>(
      key: ValueKey((_selected, _reference, _average)),
      initialData: ready.every((source) => source != null)
          ? ready.cast<_MonthSource>()
          : null,
      future: _sources(),
      builder: (context, snapshot) {
        final now = DateTime.now();
        final comparison = _average
            ? MonthComparison.yearToDate(
                first,
                (snapshot.data ?? const <_MonthSource>[]).map(
                  (s) => s.derive(now),
                ),
              )
            : MonthComparison(
                first,
                snapshot.hasData && snapshot.data!.isNotEmpty
                    ? snapshot.data!.first.derive(now)
                    : MonthlyAnalytics.build(
                        month: _reference,
                        now: now,
                        transactions: const [],
                      ),
              );
        return MonthlyAnalysisChart(
          data: comparison,
          currency: currency,
          hidden: hidden,
          referenceLoading: !snapshot.hasData && !snapshot.hasError,
          referenceFailed: snapshot.hasError,
          onRetryReference: () => setState(() => _references = null),
          onAverageChanged: _selectComparison,
          initialSeries: _series,
          initialCumulative: _cumulative,
          onSeriesChanged: (value) => _series = value,
          onCumulativeChanged: (value) => _cumulative = value,
          onChooseReference: () => _chooseMonth(reference: true),
          onResetReference: _followPrevious ? null : _previousMonth,
        );
      },
    );
  }
}

class _MonthSource {
  final DateTime month;
  final List<MonthlyOperation> transactions;
  MonthlyAnalytics? _data;
  DateTime? _day;
  _MonthSource(this.month, this.transactions);
  factory _MonthSource.fromTransactions(
    DateTime month,
    List<TransactionModel> transactions,
  ) => _MonthSource(
    month,
    transactions
        .map(
          (transaction) => MonthlyOperation(
            id: transaction.id ?? '',
            type: transaction.type,
            amount: transaction.amount,
            date: transaction.date,
          ),
        )
        .toList(),
  );
  MonthlyAnalytics derive(DateTime now) {
    final day = DateTime(now.year, now.month, now.day);
    if (_data == null || _day != day) {
      _data = MonthlyAnalytics.build(
        month: month,
        now: now,
        transactions: transactions,
      );
      _day = day;
    }
    return _data!;
  }
}
