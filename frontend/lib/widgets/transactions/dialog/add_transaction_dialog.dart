import 'package:mysold/widgets/app_select_field.dart';
import 'package:mysold/widgets/app_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/data/document_store.dart';

import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/models/transaction_model.dart';
import 'package:mysold/models/shared_operation_account.dart';
import 'package:mysold/services/budget_service.dart';
import 'package:mysold/services/shared_accounts_service.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/providers/user_data_provider.dart';
import 'transaction_choice_routes.dart';
import 'account_balances.dart';

/// --- DIALOG PRINCIPAL POUR CHOISIR LE TYPE ---
Future<void> showAddOperationDialog(BuildContext context) async {
  await showDialog(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(context.tr('Ajouter une operation')),
      children: [
        SimpleDialogOption(
          child: Text(context.tr('Transaction')),
          onPressed: () {
            Navigator.pop(ctx);
            showDialog(
              context: context,
              builder: (_) => const AddTransactionDialog(),
            );
          },
        ),
      ],
    ),
  );
}

/// --- TRANSACTION CLASSIQUE ---
class AddTransactionDialog extends StatefulWidget {
  final TransactionModel? existingTransaction;

  const AddTransactionDialog({super.key, this.existingTransaction});

  @override
  State<AddTransactionDialog> createState() => _AddTransactionDialogState();
}

class _AddTransactionDialogState extends State<AddTransactionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _descCtrl = TextEditingController();

  DateTime _selectedDate = DateTime.now();
  String _type = 'expense';
  String? _compteId;
  String? _categorieId;

  Map<String, String> _comptes = {};
  Map<String, double> _balances = {};
  Map<String, SharedOperationAccount> _sharedAccounts = {};
  SharedOperationAccount? get _shared => _sharedAccounts[_compteId];
  late final String _requestId = newDocumentId();
  late Future<List<SharedOperationAccount>> _availableShared = _loadShared();
  Future<List<SharedOperationAccount>> _loadShared() =>
      SharedAccountsService.operationAccounts().then(
        (accounts) => accounts,
        onError: (Object _) => const <SharedOperationAccount>[],
      );
  int _loadVersion = 0;
  Map<String, Map<String, dynamic>> _categories = {};
  bool _isSaving = false;

  double _parseMoney(String value) {
    final parsed = double.tryParse(value.trim().replaceAll(',', '.')) ?? 0;
    return double.parse(parsed.toStringAsFixed(2));
  }

  @override
  void initState() {
    super.initState();
    if (widget.existingTransaction != null) {
      final t = widget.existingTransaction!;
      _amountCtrl.text = t.amount.toStringAsFixed(2);
      _descCtrl.text = t.sharedAccount == null
          ? t.description
          : t.sharedDescription ?? '';
      _selectedDate = t.date;
      _compteId = t.fromAccountId;
      _categorieId = t.categoryId ?? (t.sharedAccount == null ? null : '');
      _type = t.type;
    }
    _loadDropdownData();
  }

  Future<void> _loadDropdownData({
    String? createdAccount,
    String? createdCategory,
  }) async {
    final userId = LocalAuth.instance.currentUser?.uid;
    if (userId == null) return;

    final references = context.read<UserDataProvider>();
    final old = widget.existingTransaction;
    final version = ++_loadVersion;
    final oldShared = old?.sharedAccount;
    final sharedFuture = old == null ? _availableShared : null;
    final comptes = oldShared == null
        ? {...await references.getManualAccounts()}
        : <String, String>{};
    final oldAccount = old?.fromAccountId;
    if (oldShared == null &&
        oldAccount != null &&
        !comptes.containsKey(oldAccount)) {
      final allAccounts = await references.getAccounts();
      if (allAccounts.containsKey(oldAccount)) {
        comptes[oldAccount] = allAccounts[oldAccount]!;
      }
    }
    final categories = {
      for (final entry in (await references.getCategories(type: _type)).entries)
        if (entry.value['archived'] != true || entry.key == old?.categoryId)
          entry.key: entry.value,
    };

    final shared = await sharedFuture ?? const <SharedOperationAccount>[];
    final balances = await loadAccountBalances();
    if (!mounted || version != _loadVersion) return;
    setState(() {
      _sharedAccounts = {
        if (oldShared != null) oldShared.selectionKey: oldShared,
        for (final account in shared)
          if (account.canWrite) account.selectionKey: account,
      };
      _comptes = {
        ...comptes,
        for (final account in _sharedAccounts.values)
          account.selectionKey: account.name,
      };
      _categories = categories;
      _balances = balances;
      if (_comptes.containsKey(createdAccount)) _compteId = createdAccount;
      if (categories.containsKey(createdCategory))
        _categorieId = createdCategory;
      if (!_comptes.containsKey(_compteId)) _compteId = null;
      if (!categories.containsKey(_categorieId) &&
          !(_shared != null && _categorieId == '')) {
        _categorieId = null;
      }
    });
  }

  Future<void> _addChoice(TransactionChoice choice) async {
    final created = await addTransactionChoice(
      context,
      choice,
      categoryType: _type,
    );
    if (!mounted || created == null) return;
    if (choice == TransactionChoice.account) _availableShared = _loadShared();
    await _loadDropdownData(
      createdAccount: choice == TransactionChoice.account ? created : null,
      createdCategory: choice == TransactionChoice.category ? created : null,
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
    final shared = _shared;
    if (!_comptes.containsKey(_compteId) ||
        !(_categories.containsKey(_categorieId) ||
            (shared != null && _categorieId == ''))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Selectionnez un compte et une categorie valides.'),
          ),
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
      // 🔹 Création de l'objet TransactionModel
      final t = TransactionModel(
        id: widget.existingTransaction?.id,
        amount: montant,
        date: _selectedDate,
        description: _descCtrl.text.trim().toUpperCase(),
        type: _type,
        fromAccountId: _compteId,
        categoryId: _categorieId == '' ? null : _categorieId,
        toAccountId: null,
        investmentId: null,
      );

      if (shared != null) {
        await SharedAccountsService.saveEntry(shared, t, requestId: _requestId);
      } else if (widget.existingTransaction == null) {
        await service.addTransaction(t);
      } else {
        await service.updateTransaction(widget.existingTransaction!, t);
      }
      if (mounted) {
        context.read<UserDataProvider>().markFinancialDataChanged();
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.tr(_errorMessage(e)))));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String _errorMessage(Object error) {
    return error.toString().replaceFirst('Exception: ', '');
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final personalCurrency = context.watch<CurrencyProvider>().currency;
    final currency = _shared?.currencyCode ?? personalCurrency;
    final isEditing = widget.existingTransaction != null;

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
                  icon: Icons.receipt_long_outlined,
                  title: isEditing
                      ? context.tr('Modifier la transaction')
                      : context.tr('Nouvelle transaction'),
                ),
                const SizedBox(height: 20),
                Card(
                  elevation: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final type in ['expense', 'income'])
                              ChoiceChip(
                                label: Text(
                                  context.tr(
                                    type == 'expense' ? 'Depense' : 'Revenu',
                                  ),
                                ),
                                selected: _type == type,
                                onSelected: (_) {
                                  if (_type == type) return;
                                  setState(() {
                                    _type = type;
                                    _categorieId = null;
                                    _categories = {};
                                  });
                                  _loadDropdownData();
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _amountCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: '${context.tr('Montant')} ($currency)',
                            prefixIcon: const Icon(Icons.euro),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return context.tr('Entrer un montant');
                            }
                            final parsed = double.tryParse(
                              v.replaceAll(',', '.'),
                            );
                            if (parsed == null) {
                              return context.tr('Montant invalide');
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _descCtrl,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: _shared == null ? null : 240,
                          maxLengthEnforcement: MaxLengthEnforcement.enforced,
                          decoration: InputDecoration(
                            counterText: _shared == null ? null : '',
                            labelText: context.tr(
                              _shared == null
                                  ? 'Description'
                                  : 'Description partagée',
                            ),
                            prefixIcon: const Icon(Icons.description),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Icon(Icons.date_range),
                            const SizedBox(width: 10),
                            Text(
                              DateFormat('dd/MM/yyyy').format(_selectedDate),
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: _pickDate,
                              child: Text(context.tr('Changer la date')),
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        AppSelectField<String>(
                          value: _compteId,
                          options: _comptes.entries
                              .map(
                                (e) => AppSelectOption(
                                  value: e.key,
                                  subtitleBuilder: (context) => Text(
                                    accountBalanceLabel(
                                          context,
                                          _sharedAccounts[e.key]
                                                      ?.balanceCents !=
                                                  null
                                              ? _sharedAccounts[e.key]!
                                                        .balanceCents! /
                                                    100
                                              : _balances[e.key],
                                          currency: _sharedAccounts[e.key]
                                              ?.currencyCode,
                                        ) ??
                                        '',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                  label: _sharedAccounts.containsKey(e.key)
                                      ? '${e.value} · ${context.tr('Partagé')}'
                                      : e.value,
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() {
                            _compteId = v;
                            if (_shared == null && _categorieId == '') {
                              _categorieId = null;
                            }
                          }),
                          validator: (v) => _comptes.containsKey(v)
                              ? null
                              : context.tr('Selectionner un compte'),
                          addLabel: context.tr('Ajouter un compte'),
                          onAdd: () => _addChoice(TransactionChoice.account),
                          label: context.tr('Compte'),
                          icon: Icons.account_balance_wallet,
                        ),
                        const SizedBox(height: 12),
                        AppSelectField<String>(
                          value: _categorieId,
                          options: [
                            if (_shared != null)
                              AppSelectOption(
                                value: '',
                                label: context.tr('Sans catégorie'),
                              ),
                            for (final entry in _categories.entries)
                              AppSelectOption(
                                value: entry.key,
                                label: (entry.value['name'] ?? '').toString(),
                                color: entry.value['color'] is int
                                    ? Color(entry.value['color'])
                                    : null,
                              ),
                          ],
                          onChanged: (v) => setState(() => _categorieId = v),
                          validator: (v) =>
                              _categories.containsKey(v) ||
                                  (_shared != null && v == '')
                              ? null
                              : context.tr('Sélectionner une catégorie'),
                          addLabel: context.tr('Ajouter une catégorie'),
                          onAdd: () => _addChoice(TransactionChoice.category),
                          label: context.tr(
                            _shared == null
                                ? 'Categorie'
                                : 'Catégorie personnelle',
                          ),
                          icon: Icons.category,
                        ),
                        const SizedBox(height: 20),
                        if (_isSaving)
                          const CircularProgressIndicator()
                        else
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: _save,
                                  icon: const Icon(Icons.save),
                                  label: Text(
                                    isEditing
                                        ? context.tr('Modifier')
                                        : context.tr('Enregistrer'),
                                  ),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
