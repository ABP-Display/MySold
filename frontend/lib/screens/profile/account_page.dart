import 'package:mysold/widgets/app_design.dart';
import 'package:mysold/widgets/annual_analysis_scope.dart';
import 'package:mysold/widgets/annual_entity_row.dart';
import 'package:mysold/screens/profile/entity_evolution_page.dart';
import 'package:mysold/data/document_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:provider/provider.dart';

import 'package:mysold/widgets/entity_lifecycle.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/screens/profile/add_account_page.dart';
import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/screens/settings/privacy_provider.dart';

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

  @override
  void initState() {
    super.initState();
    _accountsStream = _accountsRef.snapshots();
  }

  @override
  void didUpdateWidget(covariant ComptePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId)
      _accountsStream = _accountsRef.snapshots();
  }

  CollectionReference<Map<String, dynamic>> get _accountsRef {
    return DocumentStore.instance
        .collection('users')
        .doc(widget.userId)
        .collection('accounts');
  }

  Future<void> _openAddCompte({DocumentSnapshot? doc}) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AddAccountPage(
          userId: widget.userId,
          existingData: doc?.data() as Map<String, dynamic>?,
          accountId: doc?.id,
        ),
      ),
    );

    if (result == true && mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = context.watch<CurrencyProvider>().currency;
    final privacy = context.watch<PrivacyProvider>();

    return Scaffold(
      appBar: appPageBar(
        context,
        title: Text(_showArchives ? 'Archives' : 'Gestion des comptes'),
        actions: [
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

          final totalBalance = accounts.fold(0.0, (sum, account) {
            return sum + account.balance;
          });

          if (accounts.isEmpty) {
            if (_showArchives)
              return Center(child: Text(context.tr('Aucun élément archivé')));
            return _buildEmptyState();
          }

          return AnnualAnalysisScope(
            key: ValueKey(widget.userId),
            builder: (context, analysis) => ListView(
              dragStartBehavior: DragStartBehavior.down,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              children: [
                if (!_showArchives) ...[
                  _buildHeader(
                    accounts.length,
                    totalBalance,
                    currency,
                    privacy,
                  ),
                  const SizedBox(height: 16),
                ],
                ...accounts.map(
                  (account) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _buildAccountCard(
                      account: account,
                      analysis: analysis,
                      currency: currency,
                      privacy: privacy,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(
    int accountCount,
    double totalBalance,
    String currency,
    PrivacyProvider privacy,
  ) {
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
                      context.tr('Solde total'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withOpacity(0.65),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      privacy.money(totalBalance, currency),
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
            '$accountCount compte${accountCount > 1 ? 's' : ''} bancaire${accountCount > 1 ? 's' : ''}',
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
      name: account.name,
      subtitle: account.managedByInvestments
          ? context.tr('Compte investissement auto')
          : account.description,
      amount: annualEntityAmount(
        context,
        account.balance,
        currency,
        hidden: privacy.hideAmounts,
      ),
      percent: analysis['accounts/${account.id}']?['percent'] as num?,
      hidden: privacy.hideAmounts,
      icon: Icons.account_balance_outlined,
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
