import 'package:mysold/widgets/active_page_builder.dart';
import 'package:mysold/widgets/page_pending_content.dart';
import 'package:mysold/widgets/scroll_item_retention.dart';
import 'package:flutter/gestures.dart';
import 'package:mysold/widgets/page_activity_listener.dart';
import 'package:mysold/widgets/cached_page_stack.dart';
import 'package:mysold/widgets/month_page_header.dart';
import 'package:mysold/widgets/month_year_picker.dart';
import 'package:mysold/widgets/app_choice_tabs.dart';
import 'package:mysold/widgets/app_select_field.dart';
import 'package:mysold/widgets/app_design.dart';
// month_manager.dart
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:provider/provider.dart';

import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/models/transaction_model.dart';
import 'package:mysold/models/account_balance_totals.dart';
import 'package:mysold/models/shared_operation_account.dart';
import 'package:mysold/services/shared_accounts_service.dart';
import 'package:mysold/providers/user_data_provider.dart';
import 'package:mysold/screens/month/month_dialog.dart';
import 'package:mysold/screens/month/month_graph.dart';
import 'package:mysold/widgets/transactions/tile/transaction_tile.dart';
import 'package:mysold/widgets/transactions/tile/transfer_tile.dart';
import 'package:mysold/widgets/transactions/tile/investment_tile.dart';
import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/screens/settings/privacy_provider.dart';

class MonthManagerScreen extends StatefulWidget {
  final VoidCallback? onInitialLoad;
  const MonthManagerScreen({super.key, this.onInitialLoad});

  @override
  State<MonthManagerScreen> createState() => _MonthManagerState();
}

class _MonthManagerState extends State<MonthManagerScreen> {
  DateTime _currentMonth = DateTime.now();
  List<TransactionModel> _transactions = [];
  bool _isLoadingTransactions = true;
  Object? _transactionsError;
  bool _sharedUnavailable = false;
  List<SharedOperationAccount> _sharedAccounts = [];
  final user = LocalAuth.instance.currentUser;
  bool _initialLoadNotified = false;
  Map<String, Map<String, dynamic>> _categories = {};
  Map<String, String> _accountIds = {};
  Map<String, String> _investmentIds = {};
  Map<String, String> _investmentTypes = {};
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedCategoryId;
  String? _selectedAccountId;
  double? _minAmount;
  double? _maxAmount;
  String _sortField = 'date';
  bool _sortAscending = false;
  int _selectedIndex = 0;
  int? _lastFinancialDataVersion;
  bool _reloadScheduled = false;
  int _transactionLoad = 0;

  @override
  void initState() {
    super.initState();
    final currentUser = user;
    if (currentUser == null) {
      _isLoadingTransactions = false;
      _notifyInitialLoad();
      return;
    }
    _loadTransactionsForSelectedMonth(showLoader: true);
  }

  Future<void> _refresh({bool forceRefresh = false}) async {
    await _loadTransactionsForSelectedMonth(
      forceRefresh: forceRefresh,
      showLoader: !forceRefresh,
    );
  }

  Future<void> _loadTransactionsForSelectedMonth({
    bool forceRefresh = false,
    bool showLoader = false,
    bool refreshShared = false,
  }) async {
    if (user == null) return;
    final month = _monthStart(_currentMonth);
    final request = ++_transactionLoad;
    final references = context.read<UserDataProvider>();
    final cached = references.cachedMonthTransactions(month);
    final sharedLoad = references
        .getSharedMonth(month, refresh: refreshShared)
        .then<SharedMonth?>((month) => month, onError: (Object _) => null);

    if (showLoader && cached == null && mounted) {
      setState(() {
        _isLoadingTransactions = true;
        _transactionsError = null;
      });
    }

    try {
      final transactions =
          cached ?? await references.getMonthTransactions(month);
      final shared = await sharedLoad;

      if (!mounted || request != _transactionLoad) return;
      setState(() {
        _sharedAccounts = shared?.accounts ?? [];
        _sharedUnavailable = shared == null;
        _transactions = [...transactions, ...?shared?.entries];
        if ((_selectedAccountId?.startsWith('shared:') ?? false) &&
            !_sharedAccounts.any(
              (account) => account.selectionKey == _selectedAccountId,
            )) {
          _selectedAccountId = null;
        }
        _isLoadingTransactions = false;
        _transactionsError = null;
      });

      _notifyInitialLoad();
    } catch (e) {
      if (!mounted || request != _transactionLoad) return;
      setState(() {
        _isLoadingTransactions = false;
        _transactionsError = e;
      });
      _notifyInitialLoad();
    }
  }

  void _notifyInitialLoad() {
    if (_initialLoadNotified) return;
    _initialLoadNotified = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onInitialLoad?.call();
    });
  }

  DateTime _monthStart(DateTime date) => DateTime(date.year, date.month, 1);

  Future<void> _loadReferenceData({bool forceRefresh = false}) async {
    final references = context.read<UserDataProvider>();
    await references.ensureReferences(forceRefresh: forceRefresh);
    // Reference updates notify UserDataProvider, which this page already
    // watches. A cached resume needs no second setState/rebuild of its charts.
  }

  void _resumeMonth() {
    _loadReferenceData();
    if (_initialLoadNotified && !_isLoadingTransactions) {
      _loadTransactionsForSelectedMonth(refreshShared: true);
    }
  }

  //
  // Navigation between months
  void _prevMonth() {
    _selectMonth(DateTime(_currentMonth.year, _currentMonth.month - 1, 1));
  }

  void _nextMonth() {
    _selectMonth(DateTime(_currentMonth.year, _currentMonth.month + 1, 1));
  }

  void _selectMonth(DateTime month) {
    final normalizedMonth = _monthStart(month);
    if (normalizedMonth == _monthStart(_currentMonth)) return;
    setState(() {
      _currentMonth = normalizedMonth;
    });
    _loadTransactionsForSelectedMonth(showLoader: true);
  }

  Future<void> _chooseMonth() async {
    final selected = await showMonthYearPicker(context, _currentMonth);
    if (mounted && selected != null) _selectMonth(selected);
  }

  String get _currentType =>
      const ['expense', 'income', 'investment', 'transfer'][_selectedIndex];

  String _typeLabel(String type) {
    switch (type) {
      case 'expense':
        return context.tr('Dépenses');
      case 'income':
        return context.tr('Revenus');
      case 'investment':
        return context.tr('Investissements');
      case 'transfer':
        return context.tr('Transferts');
      default:
        return context.tr('Transactions');
    }
  }

  String _t(String key) => context.tr(key);

  String _monthlyTransactionsAmount(List<TransactionModel> txs, String type) {
    final preferences = context.watch<CurrencyProvider>();
    final privacy = context.watch<PrivacyProvider>();
    final totals = accountBalanceTotals([
      for (final tx in txs)
        (
          currencyCode:
              tx.sharedAccount?.currencyCode ?? preferences.currencyCode,
          cents: (tx.amount.abs() * 100).round(),
        ),
    ]);
    if (totals.isEmpty) totals[preferences.currencyCode] = 0;
    return totals.entries
        .map((entry) {
          final symbol =
              totals.length == 1 && entry.key == preferences.currencyCode
              ? preferences.currency
              : entry.key;
          final total = entry.value / 100;
          final value = privacy.money(
            type == 'expense' ? -total : total,
            symbol,
          );
          return type == 'income' && !privacy.hideAmounts ? '+$value' : value;
        })
        .join('\n');
  }

  Color _monthlyAmountColor(String type) {
    final scheme = Theme.of(context).colorScheme;
    switch (type) {
      case 'expense':
        return scheme.error;
      case 'income':
        return Colors.green.shade600;
      case 'investment':
        return scheme.primary;
      default:
        return scheme.onSurfaceVariant;
    }
  }

  bool get _hasActiveFilters =>
      _searchQuery.trim().isNotEmpty ||
      _selectedCategoryId != null ||
      _selectedAccountId != null ||
      _minAmount != null ||
      _maxAmount != null ||
      _sortField != 'date' ||
      _sortAscending;

  List<TransactionModel> _filteredTransactions(
    List<TransactionModel> txs,
    String type,
  ) {
    final query = _searchQuery.trim().toLowerCase();
    final filtered = txs
        .where((t) {
          if (t.type != type) return false;
          if (_selectedCategoryId != null &&
              _displayTransaction(t).categoryId != _selectedCategoryId) {
            return false;
          }
          if (_selectedAccountId != null &&
              t.fromAccountId != _selectedAccountId &&
              t.toAccountId != _selectedAccountId) {
            return false;
          }
          final amount = t.amount.abs();
          if (_minAmount != null && amount < _minAmount!) return false;
          if (_maxAmount != null && amount > _maxAmount!) return false;
          if (query.isEmpty) return true;

          final searchable = [
            t.description,
            t.type,
            t.sharedActorName ?? '',
            DateFormat('dd/MM/yyyy').format(t.date),
            t.amount.toStringAsFixed(2),
            _accountIds[t.fromAccountId] ?? '',
            _accountIds[t.toAccountId] ?? '',
            _categories[t.categoryId]?['name']?.toString() ?? '',
            _investmentIds[t.investmentId] ?? '',
          ].join(' ').toLowerCase();

          return searchable.contains(query);
        })
        .map(_displayTransaction)
        .toList();

    filtered.sort((a, b) {
      final cmp = _sortField == 'amount'
          ? a.amount.abs().compareTo(b.amount.abs())
          : a.date.compareTo(b.date);
      return _sortAscending ? cmp : -cmp;
    });

    return filtered;
  }

  TransactionModel _displayTransaction(TransactionModel transaction) {
    if (transaction.sharedAccount == null ||
        _categories[transaction.categoryId]?['type'] == transaction.type) {
      return transaction;
    }
    return transaction.copyWith(
      categoryId: SharedOperationAccount.categoryKey(transaction.type),
    );
  }

  void _resetFilters() {
    setState(() {
      _searchController.clear();
      _searchQuery = '';
      _selectedCategoryId = null;
      _selectedAccountId = null;
      _minAmount = null;
      _maxAmount = null;
      _sortField = 'date';
      _sortAscending = false;
    });
  }

  void _openFilterSheet() {
    String? tempAccountId = _selectedAccountId;
    String? tempCategoryId = _selectedCategoryId;
    String tempSortField = _sortField;
    bool tempSortAscending = _sortAscending;
    final minController = TextEditingController(
      text: _minAmount?.toStringAsFixed(0) ?? '',
    );
    final maxController = TextEditingController(
      text: _maxAmount?.toStringAsFixed(0) ?? '',
    );
    final currentType = _currentType;
    final categoryEntries =
        _categories.entries
            .where((entry) => entry.value['type'] == currentType)
            .toList()
          ..sort(
            (a, b) => (a.value['name'] ?? '').toString().compareTo(
              (b.value['name'] ?? '').toString(),
            ),
          );

    showAppSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: 20,
                  right: 20,
                  bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _t('Filtres'),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    AppSelectField<String?>(
                      value: tempAccountId,
                      label: _t('Compte'),
                      icon: Icons.account_balance_wallet_outlined,
                      options: [
                        AppSelectOption<String?>(
                          value: null,
                          label: _t('Tous les comptes'),
                        ),
                        ..._accountIds.entries.map(
                          (entry) => AppSelectOption<String?>(
                            value: entry.key,
                            label: entry.value,
                          ),
                        ),
                      ],
                      onChanged: (value) =>
                          setModalState(() => tempAccountId = value),
                    ),
                    if (currentType == 'expense' || currentType == 'income')
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: AppSelectField<String?>(
                          value: tempCategoryId,
                          label: _t('Categorie'),
                          icon: Icons.category_outlined,
                          options: [
                            AppSelectOption<String?>(
                              value: null,
                              label: _t('Toutes les categories'),
                            ),
                            ...categoryEntries.map(
                              (entry) => AppSelectOption<String?>(
                                value: entry.key,
                                label:
                                    entry.value['name']?.toString() ??
                                    'Sans nom',
                                color: entry.value['color'] is int
                                    ? Color(entry.value['color'])
                                    : null,
                              ),
                            ),
                          ],
                          onChanged: (value) =>
                              setModalState(() => tempCategoryId = value),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: minController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: _t('Montant min'),
                              prefixIcon: const Icon(
                                Icons.arrow_downward_rounded,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: maxController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: _t('Montant max'),
                              prefixIcon: const Icon(
                                Icons.arrow_upward_rounded,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      _t('Tri'),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: tempSortField,
                      decoration: InputDecoration(
                        labelText: _t('Trier par'),
                        prefixIcon: const Icon(Icons.sort_rounded),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'date',
                          child: Text(_t('Date')),
                        ),
                        DropdownMenuItem(
                          value: 'amount',
                          child: Text(_t('Montant')),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setModalState(() => tempSortField = value);
                      },
                    ),
                    Material(
                      color: Colors.transparent,
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          tempSortAscending
                              ? _t('Ordre croissant')
                              : _t('Ordre decroissant'),
                        ),
                        value: tempSortAscending,
                        onChanged: (value) =>
                            setModalState(() => tempSortAscending = value),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _resetFilters();
                          },
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text(_t('Reinitialiser')),
                        ),
                        const Spacer(),
                        FilledButton.icon(
                          onPressed: () {
                            final min = double.tryParse(
                              minController.text.replaceAll(',', '.'),
                            );
                            final max = double.tryParse(
                              maxController.text.replaceAll(',', '.'),
                            );
                            if (min != null && max != null && min > max) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    _t(
                                      'Le montant minimum doit être inférieur au maximum.',
                                    ),
                                  ),
                                ),
                              );
                              return;
                            }
                            setState(() {
                              _selectedAccountId = tempAccountId;
                              _selectedCategoryId =
                                  currentType == 'expense' ||
                                      currentType == 'income'
                                  ? tempCategoryId
                                  : null;
                              _minAmount = min;
                              _maxAmount = max;
                              _sortField = tempSortField;
                              _sortAscending = tempSortAscending;
                            });
                            Navigator.pop(ctx);
                          },
                          icon: const Icon(Icons.check_rounded),
                          label: Text(_t('Appliquer')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildActiveFilterChips() {
    if (!_hasActiveFilters) return const SizedBox.shrink();

    final chips = <Widget>[];
    if (_searchQuery.trim().isNotEmpty) {
      chips.add(
        InputChip(
          label: Text('${_t('Recherche')}: $_searchQuery'),
          onDeleted: () {
            setState(() {
              _searchController.clear();
              _searchQuery = '';
            });
          },
        ),
      );
    }
    if (_selectedAccountId != null) {
      chips.add(
        InputChip(
          label: Text(_accountIds[_selectedAccountId] ?? 'Compte'),
          avatar: const Icon(Icons.account_balance_wallet_outlined, size: 18),
          onDeleted: () => setState(() => _selectedAccountId = null),
        ),
      );
    }
    if (_selectedCategoryId != null) {
      chips.add(
        InputChip(
          label: Text(
            _categories[_selectedCategoryId]?['name']?.toString() ??
                'Categorie',
          ),
          avatar: const Icon(Icons.category_outlined, size: 18),
          onDeleted: () => setState(() => _selectedCategoryId = null),
        ),
      );
    }
    if (_minAmount != null || _maxAmount != null) {
      chips.add(
        InputChip(
          label: Text(
            '${_minAmount?.toStringAsFixed(0) ?? '0'} - ${_maxAmount?.toStringAsFixed(0) ?? 'max'}',
          ),
          avatar: const Icon(Icons.euro_symbol_rounded, size: 18),
          onDeleted: () => setState(() {
            _minAmount = null;
            _maxAmount = null;
          }),
        ),
      );
    }
    if (_sortField != 'date' || _sortAscending) {
      chips.add(
        InputChip(
          label: Text(
            '${_t('Tri')}: ${_t(_sortField == 'amount' ? 'Montant' : 'Date')} · ${_t(_sortAscending ? 'Ordre croissant' : 'Ordre decroissant')}',
          ),
          avatar: const Icon(Icons.sort_rounded, size: 18),
          onDeleted: () => setState(() {
            _sortField = 'date';
            _sortAscending = false;
          }),
        ),
      );
    }

    return SizedBox(
      height: 44,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemBuilder: (_, index) => chips[index],
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemCount: chips.length,
      ),
    );
  }

  Widget _buildMonthHeader(String monthLabel) => MonthPageHeader(
    eyebrow: _t('VOTRE BUDGET'),
    title: _t('Budget mensuel'),
    subtitle: _t('Vos opérations, simplement.'),
    monthLabel: monthLabel,
    compactMonthLabel: DateFormat(
      'MMM yyyy',
      Localizations.localeOf(context).toString(),
    ).format(_currentMonth),
    previousLabel: _t('Mois précédent'),
    nextLabel: _t('Mois suivant'),
    onPrevious: _prevMonth,
    onNext: _nextMonth,
    onChoose: _chooseMonth,
  );

  Widget _buildTabContent(
    List<TransactionModel> txs,
    String type,
    String monthLabel,
    bool mobile,
  ) {
    final filtered = _filteredTransactions(txs, type);
    final monthlyAmount = _monthlyTransactionsAmount(filtered, type);
    final preferences = context.watch<CurrencyProvider>();
    String currencyOf(TransactionModel tx) =>
        tx.sharedAccount?.currencyCode ?? preferences.currencyCode;
    final currencies = filtered.map(currencyOf).toSet();
    final chartCode = currencies.contains(preferences.currencyCode)
        ? preferences.currencyCode
        : currencies.firstOrNull ?? preferences.currencyCode;
    final chartCurrency = chartCode == preferences.currencyCode
        ? preferences.currency
        : chartCode;
    final chartTransactions = currencies.length <= 1
        ? filtered
        : filtered.where((tx) => currencyOf(tx) == chartCode).toList();
    final (chartTitle, chartIcon) = switch (type) {
      'income' => ('Origine des revenus', Icons.donut_large_outlined),
      'investment' => ('Investissements', Icons.stacked_bar_chart_rounded),
      'transfer' => ('Transferts', Icons.swap_horiz_rounded),
      _ => ('Répartition des dépenses', Icons.bar_chart_outlined),
    };

    return CustomScrollView(
      dragStartBehavior: DragStartBehavior.down,
      slivers: [
        SliverToBoxAdapter(
          child: RepaintBoundary(
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppDesign.pageInsets.left,
                    AppDesign.pageInsets.top,
                    AppDesign.pageInsets.right,
                    4,
                  ),
                  child: _buildMonthHeader(monthLabel),
                ),
                if (!mobile)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: _operationTabs(),
                  ),
                if (_sharedUnavailable)
                  ListTile(
                    title: Text(
                      _t('Impossible de charger les comptes partagés.'),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.refresh),
                      tooltip: _t('Actualiser'),
                      onPressed: () => _loadTransactionsForSelectedMonth(
                        refreshShared: true,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: AppPanel(
                    padding: EdgeInsets.zero,
                    child: ExpansionTile(
                      shape: const Border(),
                      collapsedShape: const Border(),
                      minTileHeight: 44,
                      tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                      title: Text(
                        currencies.length > 1
                            ? '${_t(chartTitle)} · $chartCode'
                            : _t(chartTitle),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      leading: Icon(chartIcon, size: 18),
                      initiallyExpanded: true,
                      children: [
                        MonthGraph(
                          month: _currentMonth,
                          transactions: chartTransactions,
                          currencySymbol: chartCurrency,
                          categories: _categories,
                          accountIds: _accountIds,
                          investmentIds: _investmentIds,
                          investmentTypes: _investmentTypes,
                          investmentCategories: context
                              .watch<UserDataProvider>()
                              .investmentCategories,
                          type: type,
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: _t('Rechercher une transaction'),
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              tooltip: _t('Effacer'),
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                setState(() {
                                  _searchController.clear();
                                  _searchQuery = '';
                                });
                              },
                            ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onChanged: (value) => setState(() => _searchQuery = value),
                  ),
                ),
                _buildActiveFilterChips(),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '${_t('Transactions mensuelles')} (${filtered.length})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (monthlyAmount.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            monthlyAmount,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              color: _monthlyAmountColor(type),
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                      Row(
                        children: [
                          // Bouton filtre catégorie
                          IconButton(
                            icon: Icon(
                              _hasActiveFilters
                                  ? Icons.tune_rounded
                                  : Icons.tune_outlined,
                              size: 20,
                            ),
                            tooltip: _t('Filtrer et trier'),
                            onPressed: _openFilterSheet,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
              ],
            ),
          ),
        ),
        if (filtered.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  24,
                  24,
                  24,
                  mobile
                      ? WorkspaceOverlayInsets.bottomOf(context) +
                            AppChoiceTabs.floatingHeight(context) +
                            100
                      : 24,
                ),
                child: Text(
                  _hasActiveFilters
                      ? _t('Aucune transaction ne correspond aux filtres.')
                      : _t('Aucune transaction sur cette periode.'),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: mobile
                  ? WorkspaceOverlayInsets.bottomOf(context) +
                        AppChoiceTabs.floatingHeight(context) +
                        116
                  : 88,
            ),
            sliver: SliverList.builder(
              itemCount: filtered.length,
              itemBuilder: (_, i) {
                final t = filtered[i];
                return RetainedScrollItem(
                  key: ValueKey((t.sharedAccount?.id, t.id ?? i)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: () {
                      if (t.type == 'transfer') {
                        return TransferTransactionTile(
                          t: t,
                          accounts: _accountIds,
                          investments: _investmentIds,
                          onChanged: () {
                            _refresh(forceRefresh: true);
                          },
                        );
                      } else if (t.type == 'investment') {
                        return InvestmentTransactionTile(
                          t: t,
                          accounts: _accountIds,
                          investments: _investmentIds,
                          onChanged: () {
                            _refresh(forceRefresh: true);
                          },
                        );
                      } else {
                        return TransactionTile(
                          t: t,
                          categories: _categories,
                          accounts: _accountIds,
                          onChanged: () {
                            _refresh(forceRefresh: true);
                          },
                        );
                      }
                    }(),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ActivePageBuilder(builder: _buildPage);

  Widget _operationTabs({bool floating = false}) => AppChoiceTabs(
    floating: floating,
    labels: [
      'expense',
      'income',
      'investment',
      'transfer',
    ].map(_typeLabel).toList(),
    icons: const [
      Icons.money_off_outlined,
      Icons.attach_money,
      Icons.trending_up_outlined,
      Icons.sync_alt,
    ],
    selectedIndex: _selectedIndex,
    onSelected: (index) {
      if (index == _selectedIndex) return;
      setState(() {
        _selectedIndex = index;
        _selectedCategoryId = null;
      });
    },
  );

  Widget _buildPage(BuildContext context) {
    final mobile =
        MediaQuery.sizeOf(context).width < AppDesign.mobileBreakpoint;
    final overlayBottom = WorkspaceOverlayInsets.bottomOf(context);
    final references = context.watch<UserDataProvider>();
    final financialVersion = references.financialDataVersion;
    if (_lastFinancialDataVersion != null &&
        _lastFinancialDataVersion != financialVersion &&
        !_reloadScheduled) {
      _reloadScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _reloadScheduled = false;
        if (!mounted) return;
        _loadTransactionsForSelectedMonth(forceRefresh: true);
      });
    }
    _lastFinancialDataVersion = financialVersion;

    _categories = {
      ...references.categories,
      if (_sharedAccounts.isNotEmpty)
        for (final type in ['expense', 'income'])
          SharedOperationAccount.categoryKey(type): {
            'name': _t('Partagé'),
            'type': type,
            'color': Theme.of(context).colorScheme.primary.toARGB32(),
            'icon': Icons.group_outlined.codePoint,
          },
    };
    _accountIds = {
      ...references.accounts,
      for (final account in _sharedAccounts) account.selectionKey: account.name,
      for (final tx in _transactions)
        if (tx.isSharedTransfer) ...{
          if (tx.sharedAccountId != null &&
              !_sharedAccounts.any((a) => a.id == tx.sharedAccountId))
            'shared:${tx.sharedAccountId}':
                tx.sharedAccountName ?? _t('Partagé'),
          for (final id in [tx.fromAccountId, tx.toAccountId])
            if (id?.startsWith('shared-member:') == true)
              id!: tx.sharedActorName ?? _t('Membre'),
        },
    };
    _investmentIds = references.investments;
    _investmentTypes = references.investmentTypes;

    final monthLabel = DateFormat(
      'MMMM yyyy',
      Localizations.localeOf(context).toString(),
    ).format(_currentMonth);

    return PageActivityListener(
      onResume: _resumeMonth,
      child: Scaffold(
        floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
        floatingActionButton: Padding(
          padding: EdgeInsets.only(
            bottom: mobile
                ? overlayBottom + AppChoiceTabs.floatingHeight(context) + 20
                : 0,
          ),
          child: _MonthAddFab(onRefresh: () => _refresh(forceRefresh: true)),
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            _transactionsError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${_t('Erreur')} : $_transactionsError'),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () => _refresh(forceRefresh: true),
                            icon: const Icon(Icons.refresh),
                            label: Text(_t('Réessayer')),
                          ),
                        ],
                      ),
                    ),
                  )
                : _isLoadingTransactions
                ? PagePendingContent(header: _buildMonthHeader(monthLabel))
                : ScrollItemRetention(
                    child: CachedPageStack(
                      index: _selectedIndex,
                      itemCount: 4,
                      revision: (
                        mobile: mobile,
                        overlayBottom: overlayBottom,
                        textScaler: MediaQuery.textScalerOf(context),
                        transactions: _transactions,
                        month: (_currentMonth.year, _currentMonth.month),
                        references: references.referenceDataVersion,
                        filters: (
                          _searchQuery,
                          _selectedCategoryId,
                          _selectedAccountId,
                          _minAmount,
                          _maxAmount,
                          _sortField,
                          _sortAscending,
                        ),
                        currency: context.watch<CurrencyProvider>().currency,
                        hidden: context.watch<PrivacyProvider>().hideAmounts,
                        theme: Theme.of(context),
                        locale: Localizations.localeOf(context),
                      ),
                      itemBuilder: (_, index) => _buildTabContent(
                        _transactions,
                        ['expense', 'income', 'investment', 'transfer'][index],
                        monthLabel,
                        mobile,
                      ),
                    ),
                  ),
            if (mobile)
              Positioned(
                left: 12,
                right: 12,
                bottom: overlayBottom + 8,
                child: AppMenuSurface(
                  key: const ValueKey('month-operation-dock'),
                  floating: true,
                  radius: 22,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: _operationTabs(floating: true),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }
}

class _MonthAddFab extends StatefulWidget {
  final Future<void> Function() onRefresh;

  const _MonthAddFab({required this.onRefresh});

  @override
  State<_MonthAddFab> createState() => _MonthAddFabState();
}

class _MonthAddFabState extends State<_MonthAddFab> {
  bool _isOpen = false;

  Future<void> _openDialog(String type) async {
    setState(() => _isOpen = false);
    await openAddDialog(context, type, widget.onRefresh);
  }

  Widget _buildMiniFab(IconData icon, String tooltip, String type, int index) {
    final duration = Duration(milliseconds: 180 + (index * 55));
    return AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      height: _isOpen ? 48 : 0,
      padding: EdgeInsets.only(bottom: _isOpen ? 8 : 0),
      child: AnimatedOpacity(
        duration: duration,
        opacity: _isOpen ? 1 : 0,
        curve: Curves.easeOut,
        child: AnimatedSlide(
          duration: duration,
          curve: Curves.easeOutBack,
          offset: _isOpen ? Offset.zero : const Offset(0, 0.35),
          child: IgnorePointer(
            ignoring: !_isOpen,
            child: FloatingActionButton.small(
              heroTag: tooltip,
              tooltip: tooltip,
              onPressed: () => _openDialog(type),
              child: Icon(icon),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _buildMiniFab(Icons.attach_money, 'Transaction', 'transaction', 0),
          _buildMiniFab(Icons.trending_up, 'Investissement', 'investment', 1),
          _buildMiniFab(Icons.swap_horiz, 'Transfert', 'transfer', 2),
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: _isOpen ? 8 : 0,
          ),
          FloatingActionButton(
            onPressed: () => setState(() => _isOpen = !_isOpen),
            child: AnimatedRotation(
              turns: _isOpen ? 0.125 : 0.0,
              duration: const Duration(milliseconds: 300),
              child: const Icon(Icons.add),
            ),
          ),
        ],
      ),
    );
  }
}
