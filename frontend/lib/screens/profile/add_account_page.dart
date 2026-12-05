import 'package:mysold/widgets/app_design.dart';
import 'package:mysold/data/document_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:mysold/providers/user_data_provider.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/services/shared_accounts_service.dart';
import 'package:mysold/widgets/account_mode_picker.dart';

class AddAccountPage extends StatefulWidget {
  final String userId;
  final String? accountId;
  final Map<String, dynamic>? existingData;

  const AddAccountPage({
    super.key,
    required this.userId,
    this.accountId,
    this.existingData,
  });

  @override
  State<AddAccountPage> createState() => _AddAccountPageState();
}

class _AddAccountPageState extends State<AddAccountPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _balanceCtrl = TextEditingController();
  AccountMode _mode = AccountMode.classic;
  bool _isSaving = false;

  bool get _isEditing => widget.accountId != null;
  bool get _managedByInvestments => _mode == AccountMode.investment;
  bool get _shared => _mode == AccountMode.shared;

  double _roundMoney(double value) {
    return double.parse(value.toStringAsFixed(2));
  }

  double _parseMoney(String value) {
    return _roundMoney(double.tryParse(value.trim().replaceAll(',', '.')) ?? 0);
  }

  int? _parseSharedOpeningBalance(String input) {
    final value = input.trim().replaceAll(',', '.');
    if (value.isEmpty) return 0;
    final match = RegExp(
      r'^([+-]?)([0-9]{1,10})(?:\.([0-9]{1,2}))?$',
    ).firstMatch(value);
    if (match == null) return null;
    final cents =
        int.parse(match[2]!) * 100 +
        int.parse((match[3] ?? '').padRight(2, '0'));
    if (cents > 100000000000) return null;
    return match[1] == '-' ? -cents : cents;
  }

  Future<double> _investmentBalanceForAccount(String accountId) async {
    final snapshot = await DocumentStore.instance
        .collection('users')
        .doc(widget.userId)
        .collection('investments')
        .where('holdingAccountId', isEqualTo: accountId)
        .get();

    final total = snapshot.docs.fold<double>(0, (total, doc) {
      return total + ((doc.data()['balance'] ?? 0) as num).toDouble();
    });
    return _roundMoney(total);
  }

  @override
  void initState() {
    super.initState();

    final data = widget.existingData;
    if (data != null) {
      _nameCtrl.text = data['name'] ?? '';
      _descCtrl.text = data['description'] ?? '';
      _balanceCtrl.text = ((data['balance'] ?? 0) as num)
          .toDouble()
          .toStringAsFixed(2);
      if (data['managedByInvestments'] == true) {
        _mode = AccountMode.investment;
      }
    }
  }

  Future<void> _saveAccount() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    final name = _nameCtrl.text.trim().toUpperCase();
    final desc = _descCtrl.text.trim();
    final data = <String, dynamic>{
      'name': name,
      'description': desc,
      'managedByInvestments': _managedByInvestments,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    final ref = DocumentStore.instance
        .collection('users')
        .doc(widget.userId)
        .collection('accounts');

    try {
      if (_shared) {
        final account = await SharedAccountsService.create(
          name: _nameCtrl.text.trim(),
          currencyCode: context.read<CurrencyProvider>().currencyCode,
          description: desc,
          openingBalanceCents: _parseSharedOpeningBalance(_balanceCtrl.text)!,
        );
        if (mounted) Navigator.pop(context, account);
        return;
      }
      final saved = ref.doc(widget.accountId);
      if (_isEditing) {
        if (_managedByInvestments) {
          data['balance'] = await _investmentBalanceForAccount(
            widget.accountId!,
          );
        } else {
          data['balance'] = _parseMoney(_balanceCtrl.text);
        }
        await saved.update(data);
      } else {
        data['balance'] = _managedByInvestments
            ? 0.0
            : _parseMoney(_balanceCtrl.text);
        data['createdAt'] = FieldValue.serverTimestamp();
        await saved.set(data);
      }

      if (!mounted) return;
      final userData = context.read<UserDataProvider>();
      userData.invalidateReferences();
      userData.markFinancialDataChanged();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('Compte enregistre'))));
      Navigator.pop(context, saved.id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${context.tr('Erreur')} : $e')));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _balanceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currency = context.watch<CurrencyProvider>().currency;

    return Scaffold(
      appBar: appPageBar(
        context,
        title: Text(
          _isEditing
              ? context.tr('Modifier le compte')
              : context.tr('Nouveau compte'),
        ),
      ),
      body: SafeArea(
        child: ListView(
          dragStartBehavior: DragStartBehavior.down,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _buildHeader(currency),
            const SizedBox(height: 18),
            _buildForm(currency),
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _isSaving ? null : _saveAccount,
                icon: _isSaving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: Text(
                  _isEditing
                      ? context.tr('Mettre a jour')
                      : context.tr('Ajouter'),
                ),
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(String currency) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _panelDecoration(),
      child: Row(
        children: [
          Container(
            height: 52,
            width: 52,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withOpacity(0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(
              Icons.account_balance_wallet_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isEditing
                      ? context.tr('Ajuster le compte')
                      : context.tr('Ajouter un compte'),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  context
                      .tr(
                        _shared
                            ? 'La devise du compte partagé est {currency}.'
                            : 'Le solde sera affiche avec la devise {currency} dans toute l application.',
                      )
                      .replaceAll('{currency}', currency),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withOpacity(0.64),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildForm(String currency) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _panelDecoration(),
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            Material(
              color: Colors.transparent,
              child: AccountModePicker(
                value: _mode,
                includeShared: !_isEditing,
                onChanged: (mode) {
                  if (!_isSaving) setState(() => _mode = mode);
                },
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _nameCtrl,
              textCapitalization: _shared
                  ? TextCapitalization.sentences
                  : TextCapitalization.characters,
              maxLength: _shared ? 80 : null,
              maxLengthEnforcement: MaxLengthEnforcement.enforced,
              decoration: InputDecoration(
                counterText: _shared ? '' : null,
                labelText: context.tr('Nom du compte'),
                hintText: context.tr('Ex: BOURSORAMA'),
                prefixIcon: const Icon(Icons.account_balance),
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return context.tr('Entrez un nom de compte');
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _descCtrl,
              maxLength: _shared ? 240 : null,
              maxLengthEnforcement: MaxLengthEnforcement.enforced,
              decoration: InputDecoration(
                counterText: _shared ? '' : null,
                labelText: context.tr('Description'),
                hintText: context.tr('Ex: Compte courant principal'),
                prefixIcon: const Icon(Icons.notes_outlined),
                border: const OutlineInputBorder(),
              ),
            ),
            if (_shared) ...[
              const SizedBox(height: 10),
              Text(
                context.tr(
                  'Vous pourrez inviter des membres après la création.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (_managedByInvestments) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Theme.of(
                      context,
                    ).colorScheme.primary.withOpacity(0.16),
                  ),
                ),
                child: Text(
                  context.tr(
                    'Un compte auto gere ne peut pas etre modifie directement. Son solde evolue uniquement avec la valeur des actifs et les operations d investissement.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            if (!_managedByInvestments || _isEditing) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _balanceCtrl,
                enabled: !_managedByInvestments,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: InputDecoration(
                  labelText: _isEditing
                      ? context.tr('Solde actuel')
                      : context.tr('Solde initial'),
                  hintText: '0.00',
                  suffixText: currency,
                  prefixIcon: const Icon(Icons.payments_outlined),
                  border: const OutlineInputBorder(),
                ),
                validator: (value) {
                  if (_managedByInvestments) return null;
                  if (_shared) {
                    return _parseSharedOpeningBalance(value ?? '') == null
                        ? context.tr('Solde invalide')
                        : null;
                  }
                  if (value == null || value.trim().isEmpty) {
                    return context.tr('Entrez un solde');
                  }
                  final parsed = double.tryParse(
                    value.trim().replaceAll(',', '.'),
                  );
                  if (parsed == null) return context.tr('Solde invalide');
                  return null;
                },
              ),
            ],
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
