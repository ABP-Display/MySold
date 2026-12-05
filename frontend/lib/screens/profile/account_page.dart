import 'package:mysold/widgets/app_design.dart';
import 'package:mysold/widgets/annual_analysis_scope.dart';
import 'package:mysold/widgets/annual_entity_row.dart';
import 'package:mysold/screens/profile/entity_evolution_page.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/data/document_store.dart';
import 'package:mysold/models/account_balance_totals.dart';
import 'package:mysold/models/category_filter.dart';
import 'package:mysold/widgets/management_search_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:mysold/widgets/entity_lifecycle.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/screens/profile/add_account_page.dart';
import 'package:mysold/screens/profile/shared_accounts_page.dart';
import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/screens/settings/privacy_provider.dart';
import 'package:mysold/services/shared_accounts_service.dart';

class ComptePage extends StatefulWidget {
  final String userId;
  final bool showArchives;
  const ComptePage({
    super.key,
    required this.userId,
    this.showArchives = false,
  });

  @override
  State<ComptePage> createState() => _ComptePageState();
}

class _ComptePageState extends State<ComptePage> {
  bool get _showArchives => widget.showArchives;
  late Stream<QuerySnapshot<Map<String, dynamic>>> _accountsStream;
  late Future<List<SharedAccountSummary>> _sharedAccounts =
      SharedAccountsService.list();
  bool _joining = false;
  final _search = TextEditingController();
  CategoryOrder _order = CategoryOrder.amountDescending;
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _accountsStream = _accountsRef.snapshots();
  }

  @override
  void didUpdateWidget(covariant ComptePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _search.clear();
      _order = CategoryOrder.amountDescending;
      _accountsStream = _accountsRef.snapshots();
      _sharedAccounts = SharedAccountsService.list();
    }
  }

  CollectionReference<Map<String, dynamic>> get _accountsRef {
    return DocumentStore.instance
        .collection('users')
        .doc(widget.userId)
        .collection('accounts');
  }

  Future<void> _openAddCompte({DocumentSnapshot? doc}) async {
    final result = await Navigator.push<Object>(
      context,
      MaterialPageRoute(
        builder: (context) => AddAccountPage(
          userId: widget.userId,
          existingData: doc?.data() as Map<String, dynamic>?,
          accountId: doc?.id,
        ),
      ),
    );

    if (!mounted) return;
    if (result is SharedAccountSummary) {
      await _openSharedAccount(result);
    } else if (result is String) {
      setState(() {});
    }
  }

  void _reloadShared() =>
      setState(() => _sharedAccounts = SharedAccountsService.list());

  Future<void> _openSharedAccount(SharedAccountSummary account) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SharedAccountPage(id: account.id, name: account.name),
      ),
    );
    if (mounted) _reloadShared();
  }

  Future<void> _joinSharedAccount() async {
    if (_joining) return;
    final code = await askSharedInvitationCode(context);
    if (!mounted || code == null || _joining) return;
    setState(() => _joining = true);
    try {
      await SharedAccountsService.join(code);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Demande envoyée au propriétaire.'))),
      );
      _reloadShared();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(error is ApiException ? error.message : 'Erreur'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedCurrency = context.watch<CurrencyProvider>().selectedCurrency;
    final currency = selectedCurrency.symbol;
    final privacy = context.watch<PrivacyProvider>();

    return Scaffold(
      appBar: appPageBar(
        context,
        title: Text(_showArchives ? 'Archives' : 'Gestion des comptes'),
        actions: [
          if (!_showArchives)
            PopupMenuButton<String>(
              tooltip: context.tr('Comptes partagés'),
              icon: const Icon(Icons.group_outlined),
              enabled: !_joining,
              onSelected: (action) {
                if (action == 'join') {
                  _joinSharedAccount();
                } else {
                  _reloadShared();
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'join',
                  child: Text(context.tr('Rejoindre un compte')),
                ),
                PopupMenuItem(
                  value: 'refresh',
                  child: Text(context.tr('Actualiser')),
                ),
              ],
            ),
          if (!_showArchives)
            entityArchiveButton(
              context,
              (_) => ComptePage(userId: widget.userId, showArchives: true),
            ),
        ],
      ),
      floatingActionButton: _showArchives
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openAddCompte(),
              icon: const Icon(Icons.add),
              label: Text(context.tr('Compte')),
            ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _accountsStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Text('${context.tr('Erreur')} : ${snapshot.error}'),
            );
          }

          final accounts =
              (snapshot.data?.docs ?? [])
                  .where(
                    (doc) => (doc.data()['archived'] == true) == _showArchives,
                  )
                  .map((doc) {
                    final data = doc.data();
                    return _AccountViewModel(
                      id: doc.id,
                      name: data['name'] ?? 'Sans nom',
                      description: data['description'] ?? '',
                      balance: (data['balance'] ?? 0).toDouble(),
                      managedByInvestments:
                          data['managedByInvestments'] == true,
                      archived: data['archived'] == true,
                      snapshot: doc,
                    );
                  })
                  .toList()
                ..sort((a, b) => b.balance.compareTo(a.balance));

          return FutureBuilder<List<SharedAccountSummary>>(
            future: _sharedAccounts,
            builder: (context, sharedSnapshot) {
              final shared =
                  (sharedSnapshot.data ?? const <SharedAccountSummary>[])
                      .where((account) => account.archived == _showArchives)
                      .toList()
                    ..sort(
                      (a, b) =>
                          a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                    );
              final totals = accountBalanceTotals([
                for (final account in accounts)
                  (
                    currencyCode: selectedCurrency.code,
                    cents: (account.balance * 100).round(),
                  ),
                for (final account in shared)
                  (
                    currencyCode: account.currencyCode,
                    cents: account.balanceCents,
                  ),
              ]);
              final filter = CategoryFilter(query: _search.text, order: _order);
              final entries =
                  [
                        for (final account in accounts)
                          (
                            name: account.name,
                            amount: account.balance,
                            personal: account,
                            joint: null as SharedAccountSummary?,
                          ),
                        for (final account in shared)
                          (
                            name: account.name,
                            amount: account.balanceCents / 100,
                            personal: null as _AccountViewModel?,
                            joint: account,
                          ),
                      ]
                      .where(
                        (entry) => filter.matches(entry.name, entry.amount),
                      )
                      .toList()
                    ..sort(
                      (a, b) =>
                          filter.compare(a.name, a.amount, b.name, b.amount),
                    );
              if (accounts.isEmpty &&
                  shared.isEmpty &&
                  sharedSnapshot.hasData &&
                  !sharedSnapshot.hasError) {
                if (_showArchives) {
                  return Center(
                    child: Text(context.tr('Aucun élément archivé')),
                  );
                }
                return _buildEmptyState();
              }
              Widget accountList(
                Map<String, Map<String, dynamic>> analysis,
              ) => ListView(
                dragStartBehavior: DragStartBehavior.down,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  if (!_showArchives && totals.isNotEmpty) ...[
                    _buildHeader(
                      accounts.length + shared.length,
                      totals,
                      privacy,
                      personalOnly: !sharedSnapshot.hasData,
                    ),
                    const SizedBox(height: 16),
                  ],
                  ManagementSearchBar(
                    searchLabel: 'Rechercher un compte',
                    controller: _search,
                    order: _order,
                    onSearch: (_) => setState(() {}),
                    onOrder: (order) => setState(() => _order = order),
                  ),
                  const SizedBox(height: 16),
                  if (entries.isEmpty &&
                      (accounts.isNotEmpty || shared.isNotEmpty))
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(child: Text(context.tr('Aucun résultat'))),
                    ),
                  for (final entry in entries)
                    if (entry.personal case final account?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _buildAccountCard(
                          account: account,
                          analysis: analysis,
                          currency: currency,
                          privacy: privacy,
                        ),
                      )
                    else
                      _buildSharedAccount(entry.joint!, privacy),
                  if (!sharedSnapshot.hasData &&
                      sharedSnapshot.connectionState == ConnectionState.waiting)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (sharedSnapshot.hasError)
                    ListTile(
                      title: Text(
                        context.tr(
                          'Impossible de charger les comptes partagés.',
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: context.tr('Actualiser'),
                        onPressed: _reloadShared,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                ],
              );
              if (accounts.isEmpty) return accountList(const {});
              return AnnualAnalysisScope(
                key: ValueKey(widget.userId),
                builder: (context, analysis) => accountList(analysis),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildSharedAccount(
    SharedAccountSummary account,
    PrivacyProvider privacy,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AnnualEntityRow(
        key: ValueKey('shared-account-${account.id}'),
        name: account.name.toUpperCase(),
        subtitle: context.tr('Partagé'),
        amount: annualEntityAmount(
          context,
          account.balanceCents / 100,
          _currencySymbol(account.currencyCode),
          hidden: privacy.hideAmounts,
        ),
        percent: null,
        hidden: privacy.hideAmounts,
        icon: Icons.group_outlined,
        color: Theme.of(context).colorScheme.primary,
        onTap: () => _openSharedAccount(account),
        menu: PopupMenuButton<String>(
          onSelected: (action) async {
            if (action == 'open') {
              await _openSharedAccount(account);
              return;
            }
            if (await changeSharedAccountLifecycle(
                  context,
                  account.id,
                  action,
                ) &&
                mounted) {
              _reloadShared();
            }
          },
          itemBuilder: (context) => [
            entityMenuItem(context, 'open'),
            ...sharedAccountLifecycleItems(
              context,
              owner: account.role == 'owner',
              archived: account.archived,
              hasHistory: account.hasHistory,
            ),
          ],
        ),
      ),
    );
  }

  String _currencySymbol(String code) {
    for (final option in CurrencyProvider.currencies) {
      if (option.code == code) return option.symbol;
    }
    return code;
  }

  Widget _buildHeader(
    int accountCount,
    Map<String, int> totals,
    PrivacyProvider privacy, {
    required bool personalOnly,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                height: 44,
                width: 44,
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  Icons.account_balance_wallet_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr(
                        personalOnly
                            ? 'Solde des comptes personnels'
                            : 'Solde total',
                      ),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withOpacity(0.65),
                      ),
                    ),
                    const SizedBox(height: 2),
                    for (final entry in totals.entries)
                      Text(
                        annualEntityAmount(
                          context,
                          entry.value / 100,
                          totals.length > 1
                              ? entry.key
                              : _currencySymbol(entry.key),
                          hidden: privacy.hideAmounts,
                        ),
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            context.trParams(
              accountCount == 1 ? '{count} compte' : '{count} comptes',
              {
                'count': NumberFormat.decimalPattern(
                  Localizations.localeOf(context).toString(),
                ).format(accountCount),
              },
            ),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurface.withOpacity(0.65),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountCard({
    required _AccountViewModel account,
    required Map<String, Map<String, dynamic>> analysis,
    required String currency,
    required PrivacyProvider privacy,
  }) {
    return AnnualEntityRow(
      key: ValueKey('account-${account.id}'),
      name: account.name.toUpperCase(),
      subtitle: account.managedByInvestments
          ? context.tr('Compte investissement auto')
          : context.tr('Classique'),
      amount: annualEntityAmount(
        context,
        account.balance,
        currency,
        hidden: privacy.hideAmounts,
      ),
      percent: analysis['accounts/${account.id}']?['percent'] as num?,
      hidden: privacy.hideAmounts,
      icon: account.managedByInvestments
          ? Icons.trending_up
          : Icons.account_balance_wallet_outlined,
      color: Theme.of(context).colorScheme.primary,
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            settings: RouteSettings(name: '/accounts/${account.id}'),
            builder: (_) => EntityEvolutionPage(
              userId: widget.userId,
              entityPath: 'accounts/${account.id}',
              name: account.name,
              onEdit: (doc) => _openAddCompte(doc: doc),
            ),
          ),
        );
        if (mounted) setState(() {});
      },
      menu: EntityActionsMenu(
        onEdit: account.archived
            ? null
            : () => _openAddCompte(doc: account.snapshot),
        onArchive: account.archived
            ? null
            : () => changeEntityLifecycle(
                context,
                reference: _accountsRef.doc(account.id),
                name: account.name,
                action: EntityAction.archive,
              ),
        onRestore: !account.archived
            ? null
            : () => changeEntityLifecycle(
                context,
                reference: _accountsRef.doc(account.id),
                name: account.name,
                action: EntityAction.restore,
              ),
        onDelete: () => changeEntityLifecycle(
          context,
          reference: _accountsRef.doc(account.id),
          name: account.name,
          action: EntityAction.delete,
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 72,
              width: 72,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary.withOpacity(0.12),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(
                Icons.account_balance_wallet_outlined,
                color: Theme.of(context).colorScheme.primary,
                size: 34,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              context.tr('Aucun compte'),
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Ajoutez votre premier compte bancaire pour commencer a suivre votre solde.',
              ),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withOpacity(0.65),
              ),
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: () => _openAddCompte(),
              icon: const Icon(Icons.add),
              label: Text(context.tr('Ajouter un compte')),
            ),
          ],
        ),
      ),
    );
  }

  BoxDecoration _panelDecoration() {
    return BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.30),
      ),
    );
  }
}

class _AccountViewModel {
  final String id;
  final String name;
  final String description;
  final double balance;
  final bool managedByInvestments;
  final bool archived;
  final DocumentSnapshot? snapshot;

  const _AccountViewModel({
    required this.id,
    required this.name,
    required this.description,
    required this.balance,
    required this.managedByInvestments,
    required this.archived,
    this.snapshot,
  });
}
