import 'package:mysold/widgets/app_design.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/models/transaction_model.dart';
import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/screens/settings/privacy_provider.dart';
import 'package:mysold/services/shared_accounts_service.dart';
import 'package:mysold/widgets/transactions/dialog/add_transaction_dialog.dart';
import 'package:mysold/widgets/transactions/dialog/transaction_delete_dialog.dart';

class TransactionTile extends StatelessWidget {
  final TransactionModel t;
  final VoidCallback onChanged;
  final Map<String, Map<String, dynamic>> categories;
  final Map<String, String> accounts;

  const TransactionTile({
    super.key,
    required this.t,
    required this.onChanged,
    this.categories = const {},
    this.accounts = const {},
  });

  @override
  Widget build(BuildContext context) {
    final personalCurrency = context.watch<CurrencyProvider>().currency;
    final currency = t.sharedAccount?.currencyCode ?? personalCurrency;
    final privacy = context.watch<PrivacyProvider>();
    final formattedDate = DateFormat('dd/MM/yyyy').format(t.date);
    final data = t.categoryId == null ? null : categories[t.categoryId];
    final categoryName = data?['name'] ?? context.tr('Autre');
    final categoryColor = data?['color'] != null
        ? Color(data!['color'])
        : Colors.grey;
    final categoryIcon = data?['icon'] != null
        ? IconData(data!['icon'], fontFamily: 'MaterialIcons')
        : Icons.category;
    final accountName =
        accounts[t.fromAccountId] ?? context.tr('Compte inconnu');
    final amountText =
        "${t.type == 'expense' ? '-' : '+'}${privacy.money(t.amount, currency)}";
    final subtitleText = [
      accountName,
      categoryName,
      if (t.sharedActorName != null) t.sharedActorName!,
      formattedDate,
    ].join(' - ');
    return AppOperationCard(
      title: t.sharedAccount != null && t.description.isEmpty
          ? context.trType(t.type)
          : t.description,
      subtitle: subtitleText,
      amount: amountText,
      icon: categoryIcon,
      color: categoryColor,
      onTap: () => _showOptions(context),
    );
  }

  void _showOptions(BuildContext context) {
    final currency =
        t.sharedAccount?.currencyCode ??
        context.read<CurrencyProvider>().currency;
    final privacy = context.read<PrivacyProvider>();
    final data = t.categoryId == null ? null : categories[t.categoryId];
    final categoryName = data?['name'] ?? context.tr('Autre');
    final formattedDate = DateFormat('dd/MM/yyyy').format(t.date);
    final accountName =
        accounts[t.fromAccountId] ?? context.tr('Compte inconnu');
    final accountLabel = t.type == 'income'
        ? context.tr('Compte crédité')
        : context.tr('Compte débité');

    showAppSheet(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t.description,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 14),
                _detailRow(context, context.tr('Type'), context.trType(t.type)),
                _detailRow(context, context.tr('Date'), formattedDate),
                _detailRow(context, context.tr('Categorie'), categoryName),
                _detailRow(context, accountLabel, accountName),
                if (t.sharedAccount != null)
                  _detailRow(
                    context,
                    context.tr('Enregistrée par'),
                    t.sharedActorName ?? context.tr('Membre non identifié'),
                  ),
                _detailRow(
                  context,
                  context.tr('Montant'),
                  privacy.money(t.amount, currency),
                ),
                if (t.sharedAccount?.canWrite ?? true) ...[
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.edit_outlined),
                          label: Text(context.tr('Modifier')),
                          onPressed: () async {
                            Navigator.pop(ctx);
                            final result = await showDialog(
                              context: context,
                              builder: (_) =>
                                  AddTransactionDialog(existingTransaction: t),
                            );
                            if (result == true) onChanged();
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          icon: const Icon(Icons.delete_outline),
                          label: Text(context.tr('Supprimer')),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _confirmDelete(context);
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _detailRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).hintColor,
              ),
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) =>
      confirmTransactionDeletion(
        context,
        confirmation: 'Voulez-vous vraiment supprimer cette transaction ?',
        delete: (service) {
          final shared = t.sharedAccount;
          if (shared != null && t.id != null) {
            return SharedAccountsService.deleteEntry(shared, t.id!);
          }
          return service.deleteTransaction(t);
        },
        onChanged: onChanged,
      );
}
