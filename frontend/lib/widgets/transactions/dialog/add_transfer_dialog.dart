import 'package:mysold/widgets/app_select_field.dart';
import 'transaction_choice_routes.dart';
import 'account_balances.dart';
import 'package:mysold/widgets/app_design.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/data/document_store.dart';

import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/models/transaction_model.dart';
import 'package:mysold/services/budget_service.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/providers/user_data_provider.dart';
import 'package:mysold/widgets/investment_asset_options.dart';
import 'package:mysold/models/shared_operation_account.dart';
import 'package:mysold/services/shared_accounts_service.dart';

/// --- DIALOG PRINCIPAL POUR CHOISIR LE TYPE ---
Future<void> showAddOperationDialog(BuildContext context) async {
  await showDialog(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(context.tr('Ajouter une operation')),
      children: [
        SimpleDialogOption(
          child: Text(context.tr('Transfert')),
          onPressed: () {
            Navigator.pop(ctx);
            showDialog(
              context: context,
              builder: (_) => const AddTransferDialog(),
            );
          },
        ),
      ],
    ),
  );
}

/// --- TRANSFERT ---
class AddTransferDialog extends StatefulWidget {
  final TransactionModel? existingTransfer;

  const AddTransferDialog({super.key, this.existingTransfer});

  @override
  State<AddTransferDialog> createState() => _AddTransferDialogState();
}

class _AddTransferDialogState extends State<AddTransferDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  DateTime _selectedDate = DateTime.now();
  String? _sourceAccountId;
  String? _destinationAccountId;
  String? _sourceInvestmentId;
  bool _isInvestmentWithdrawal = false;

  TransactionModel? get _oldTransaction => widget.existingTransfer;

  Map<String, String> _accounts = {};
  Map<String, double> _balances = {};
  Map<String, String> _investments = {};
  Map<String, String> _investmentHoldingAccounts = {};
  Map<String, String> _investmentTypes = {};

  bool _isSaving = false;
  final _requestId = newDocumentId();
  Map<String, SharedOperationAccount> _shared = {};
  Map<String, String> get _selectable => {
    ..._accounts,
    if (!_isInvestmentWithdrawal)
      for (final entry in _shared.entries)
        if (_oldTransaction == null ||
            _oldTransaction!.sharedAccountId == entry.value.id)
          entry.key: entry.value.name,
  };
  bool _isDestinationAllowed(String? id) =>
      _selectable.containsKey(id) &&
      (_isInvestmentWithdrawal ||
          (id != _sourceAccountId &&
              !(_shared.containsKey(_sourceAccountId) &&
                  _shared.containsKey(id))));

  double _parseMoney(String value) {
    final parsed = double.tryParse(value.trim().replaceAll(',', '.')) ?? 0;
    return double.parse(parsed.toStringAsFixed(2));
  }

  @override
  void initState() {
    super.initState();
    if (_oldTransaction != null) {
      _amountCtrl.text = _oldTransaction!.amount.toStringAsFixed(2);
      _selectedDate = _oldTransaction!.date;
      _sourceAccountId = _oldTransaction!.fromAccountId;
      _destinationAccountId = _oldTransaction!.toAccountId;
      _sourceInvestmentId = _oldTransaction!.investmentId;
      _isInvestmentWithdrawal = _sourceInvestmentId != null;
    }
    _loadDropdownData();
  }

  Future<void> _loadDropdownData({
    String? createdAccount,
    String? createdAsset,
    bool destination = false,
  }) async {
    final userId = LocalAuth.instance.currentUser?.uid;
    if (userId == null) return;
    final references = context.read<UserDataProvider>();
    final shared = await SharedAccountsService.operationAccounts();
    final comptes = {...await references.getManualAccounts()};
    final old = _oldTransaction;
    if (old != null) {
      final allAccounts = await references.getAccounts();
      for (final id in [
        if (old.investmentId == null) old.fromAccountId,
        old.toAccountId,
      ]) {
        if (id != null && allAccounts.containsKey(id)) {
          comptes.putIfAbsent(id, () => allAccounts[id]!);
        }
      }
    }
    final investmentsSnapshot = await DocumentStore.instance
        .collection('users')
        .doc(userId)
        .collection('investments')
        .get();
    final available = investmentsSnapshot.docs.where(
      (doc) => doc.data()['archived'] != true || doc.id == old?.investmentId,
    );
    final investments = {
      for (final doc in available)
        doc.id: (doc.data()['name'] ?? 'Sans nom').toString(),
    };
    final investmentTypes = {
      for (final doc in available)
        doc.id: (doc.data()['investmentType'] ?? 'other').toString(),
    };
    final holdingAccounts = {
      for (final doc in available)
        if ((doc.data()['holdingAccountId'] ?? '').toString().isNotEmpty)
          doc.id: doc.data()['holdingAccountId'].toString(),
    };

    final balances = await loadAccountBalances();
    if (!mounted) return;
    setState(() {
      _accounts = comptes;
      _balances = balances;
      _shared = {
        for (final a in shared)
          if (a.canWrite) a.selectionKey: a,
      };
      _investments = investments;
      _investmentHoldingAccounts = holdingAccounts;
      _investmentTypes = investmentTypes;
      if (investments.containsKey(createdAsset))
        _sourceInvestmentId = createdAsset;
      if (_selectable.containsKey(createdAccount)) {
        if (destination) {
          if (!_isInvestmentWithdrawal &&
              _shared.containsKey(createdAccount) &&
              _shared.containsKey(_sourceAccountId)) {
            _sourceAccountId = null;
          }
          _destinationAccountId = createdAccount;
        } else {
          _sourceAccountId = createdAccount;
        }
      }
      if (!_isInvestmentWithdrawal &&
          !_selectable.containsKey(_sourceAccountId)) {
        _sourceAccountId = null;
      }
      if (!_isDestinationAllowed(_destinationAccountId))
        _destinationAccountId = null;
      if (!investments.containsKey(_sourceInvestmentId))
        _sourceInvestmentId = null;
    });
  }

  Future<void> _addChoice(
    TransactionChoice choice, {
    bool destination = false,
  }) async {
    final created = await addTransactionChoice(context, choice);
    if (!mounted || created == null) return;
    await _loadDropdownData(
      createdAccount: choice == TransactionChoice.account ? created : null,
      createdAsset: choice == TransactionChoice.investment ? created : null,
      destination: destination,
    );
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => _selectedDate = d);
  }

  void _save() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    if (_isInvestmentWithdrawal) {
      await _saveInvestmentWithdrawal();
      return;
    }

    if (!_selectable.containsKey(_sourceAccountId) ||
        !_isDestinationAllowed(_destinationAccountId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Selectionnez deux comptes valides.')),
        ),
      );
      return;
    }
    if (_sourceAccountId == _destinationAccountId) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Les comptes doivent etre differents')),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    final montant = _parseMoney(_amountCtrl.text);
    if (!montant.isFinite || montant <= 0) {
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Le montant doit etre superieur a 0.')),
        ),
      );
      return;
    }
    final userId = LocalAuth.instance.currentUser?.uid;
    if (userId == null) {
      setState(() => _isSaving = false);
      return;
    }
    final service = BudgetService(userId: userId);

    try {
      final sourceShared = _shared[_sourceAccountId];
      final targetShared = _shared[_destinationAccountId];
      if (sourceShared != null ||
          targetShared != null ||
          _oldTransaction?.isSharedTransfer == true) {
        if (sourceShared != null && targetShared != null) {
          throw Exception(
            context.tr(
              'Sélectionnez un compte personnel et un compte partagé.',
            ),
          );
        }
        final shared = sourceShared ?? targetShared;
        if (shared == null)
          throw Exception(
            context.tr(
              'Sélectionnez un compte personnel et un compte partagé.',
            ),
          );
        if (_oldTransaction != null && !_oldTransaction!.isSharedTransfer) {
          throw Exception(
            context.tr(
              'Créez un nouveau transfert pour utiliser un compte partagé.',
            ),
          );
        }
        await SharedAccountsService.transfer(
          action: _oldTransaction == null ? 'create' : 'update',
          accountId: shared.id,
          id: _oldTransaction?.sharedTransferId ?? _requestId,
          personalAccountId: sourceShared == null
              ? _sourceAccountId
              : _destinationAccountId,
          toShared: targetShared != null,
          amount: montant,
          date: _selectedDate,
        );
      } else if (_oldTransaction == null) {
        await service.addTransfer(
          amount: montant,
          date: _selectedDate,
          sourceAccountId: _sourceAccountId!,
          destinationAccountId: _destinationAccountId!,
        );
      } else {
        final updated = _oldTransaction!.copyWith(
          amount: montant,
          date: _selectedDate,
          fromAccountId: _sourceAccountId!,
          toAccountId: _destinationAccountId!,
        );

        await service.updateTransfer(_oldTransaction!, updated);
      }

      if (mounted) {
        context.read<UserDataProvider>().markFinancialDataChanged();
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_errorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _saveInvestmentWithdrawal() async {
    if (_sourceInvestmentId == null || _destinationAccountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Selectionnez un investissement et un compte valides.'),
          ),
        ),
      );
      return;
    }
    if (!_investmentHoldingAccounts.containsKey(_sourceInvestmentId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Compte de detention manquant'))),
      );
      return;
    }

    setState(() => _isSaving = true);

    final montant = _parseMoney(_amountCtrl.text);
    if (montant <= 0) {
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Le montant doit etre superieur a 0.')),
        ),
      );
      return;
    }

    final userId = LocalAuth.instance.currentUser?.uid;
    if (userId == null) {
      setState(() => _isSaving = false);
      return;
    }
    final service = BudgetService(userId: userId);

    try {
      if (_oldTransaction == null) {
        await service.addInvestmentWithdrawal(
          amount: montant,
          date: _selectedDate,
          investmentId: _sourceInvestmentId!,
          destinationAccountId: _destinationAccountId!,
        );
      } else {
        final updated = _oldTransaction!.copyWith(
          amount: montant,
          date: _selectedDate,
          fromAccountId: _investmentHoldingAccounts[_sourceInvestmentId!],
          toAccountId: _destinationAccountId!,
          investmentId: _sourceInvestmentId!,
          description: 'Retrait investissement',
          type: 'transfer',
        );
        await service.updateInvestmentWithdrawal(_oldTransaction!, updated);
      }

      if (mounted) {
        context.read<UserDataProvider>().markFinancialDataChanged();
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_errorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String _errorMessage(Object error) {
    return context.tr(error.toString().replaceFirst('Exception: ', ''));
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currency = Provider.of<CurrencyProvider>(context).currency;
    final categories = context.watch<UserDataProvider>().investmentCategories;
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppDialogHeader(
                  icon: Icons.sync_alt,
                  title: widget.existingTransfer == null
                      ? context.tr('Nouveau transfert')
                      : context.tr('Modifier le transfert'),
                ),
                const SizedBox(height: 20),
                if (widget.existingTransfer == null) ...[
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          tooltip: context.tr('Compte à compte'),
                          avatar: const Icon(
                            Icons.account_balance_wallet_outlined,
                            size: 18,
                          ),
                          showCheckmark: false,
                          label: Text(context.tr('Comptes')),
                          selected: !_isInvestmentWithdrawal,
                          onSelected: (_) => setState(() {
                            _isInvestmentWithdrawal = false;
                            if (!_isDestinationAllowed(_destinationAccountId)) {
                              _destinationAccountId = null;
                            }
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          tooltip: context.tr('Actif vers compte'),
                          avatar: const Icon(Icons.trending_down, size: 18),
                          showCheckmark: false,
                          label: Text(context.tr('Actifs')),
                          selected: _isInvestmentWithdrawal,
                          onSelected: (_) => setState(() {
                            _isInvestmentWithdrawal = true;
                            if (!_isDestinationAllowed(_destinationAccountId)) {
                              _destinationAccountId = null;
                            }
                          }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                TextFormField(
                  controller: _amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr('Montant'),
                    prefixIcon: const Icon(Icons.euro),
                    suffixText: currency,
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return context.tr('Entrer un montant');
                    }
                    final parsed = double.tryParse(v.replaceAll(',', '.'));
                    if (parsed == null || !parsed.isFinite)
                      return context.tr('Montant invalide');
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    const Icon(Icons.date_range),
                    const SizedBox(width: 10),
                    Text(DateFormat('dd/MM/yyyy').format(_selectedDate)),
                    TextButton(
                      onPressed: _pickDate,
                      child: Text(context.tr('Changer la date')),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_isInvestmentWithdrawal)
                  AppSelectField<String>(
                    key: const ValueKey('withdrawal-asset'),
                    addLabel: context.tr('Ajouter un actif'),
                    onAdd: () => _addChoice(TransactionChoice.investment),
                    value: _investments.containsKey(_sourceInvestmentId)
                        ? _sourceInvestmentId
                        : null,
                    hint: context.tr('Selectionner un investissement'),
                    options: investmentAssetOptions(
                      context,
                      investments: _investments,
                      assetTypes: _investmentTypes,
                      categories: categories,
                    ),
                    onChanged: (v) => setState(() => _sourceInvestmentId = v),
                    validator: (v) {
                      if (v == null) {
                        return context.tr('Choisir un investissement');
                      }
                      if (!_investmentHoldingAccounts.containsKey(v)) {
                        return context.tr('Compte de detention manquant');
                      }
                      return null;
                    },
                    label: context.tr('Actif source'),
                    icon: Icons.trending_down,
                  )
                else
                  AppSelectField<String>(
                    key: const ValueKey('transfer-source'),
                    addLabel: context.tr('Ajouter un compte'),
                    onAdd: () => _addChoice(TransactionChoice.account),
                    value: _selectable.containsKey(_sourceAccountId)
                        ? _sourceAccountId
                        : null,
                    hint: context.tr('Selectionner un compte'),
                    options: _selectable.entries
                        .map(
                          (e) => AppSelectOption(
                            value: e.key,
                            label: e.value,
                            subtitleBuilder: (context) => Text(
                              accountBalanceLabel(
                                    context,
                                    _shared[e.key]?.balanceCents != null
                                        ? _shared[e.key]!.balanceCents! / 100
                                        : _balances[e.key],
                                    currency: _shared[e.key]?.currencyCode,
                                  ) ??
                                  '',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            icon: _shared.containsKey(e.key)
                                ? Icons.group_outlined
                                : Icons.account_balance_wallet_outlined,
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      setState(() {
                        _sourceAccountId = v;
                        if (!_isDestinationAllowed(_destinationAccountId)) {
                          _destinationAccountId = null;
                        }
                      });
                    },
                    validator: (v) => v == null
                        ? context.tr('Choisir un compte source')
                        : null,
                    label: context.tr('Compte source'),
                    icon: Icons.account_balance_wallet,
                  ),
                const SizedBox(height: 12),
                AppSelectField<String>(
                  addLabel: context.tr('Ajouter un compte'),
                  onAdd: () =>
                      _addChoice(TransactionChoice.account, destination: true),
                  value: _isDestinationAllowed(_destinationAccountId)
                      ? _destinationAccountId
                      : null,
                  hint: context.tr('Selectionner un compte'),
                  options: _selectable.entries
                      .where((e) => _isDestinationAllowed(e.key))
                      .map(
                        (e) => AppSelectOption(
                          value: e.key,
                          label: e.value,
                          subtitleBuilder: (context) => Text(
                            accountBalanceLabel(
                                  context,
                                  _shared[e.key]?.balanceCents != null
                                      ? _shared[e.key]!.balanceCents! / 100
                                      : _balances[e.key],
                                  currency: _shared[e.key]?.currencyCode,
                                ) ??
                                '',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          icon: _shared.containsKey(e.key)
                              ? Icons.group_outlined
                              : Icons.account_balance_wallet_outlined,
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _destinationAccountId = v),
                  validator: (v) => v == null
                      ? context.tr('Choisir un compte destination')
                      : null,
                  label: context.tr('Compte destination'),
                  icon: Icons.account_balance_wallet_outlined,
                ),
                const SizedBox(height: 20),
                if (!_isInvestmentWithdrawal && _selectable.length < 2)
                  Padding(
                    padding: const EdgeInsets.only(top: 8.0),
                    child: Text(
                      context.tr(
                        "Vous avez besoin d'au moins deux comptes pour effectuer un transfert.",
                      ),
                      style: TextStyle(color: Colors.red[700]),
                    ),
                  ),
                if (_isInvestmentWithdrawal && _investments.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8.0),
                    child: Text(
                      context.tr(
                        "Vous avez besoin d'au moins un investissement configure.",
                      ),
                      style: TextStyle(color: Colors.red[700]),
                    ),
                  ),

                if (_isSaving)
                  const CircularProgressIndicator()
                else
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _save,
                          icon: const Icon(Icons.save),
                          label: Text(context.tr('Enregistrer')),
                          style: ElevatedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            minimumSize: const Size.fromHeight(48),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context),
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            minimumSize: const Size.fromHeight(48),
                          ),
                          child: Text(context.tr('Annuler')),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
