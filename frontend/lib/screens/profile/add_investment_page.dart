import 'package:mysold/widgets/app_design.dart';
import 'package:mysold/widgets/app_select_field.dart';
import 'package:mysold/data/document_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:provider/provider.dart';

import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/models/investment_type.dart';
import 'package:mysold/providers/user_data_provider.dart';

class AddInvestmentPage extends StatefulWidget {
  final String userId;
  final String? investmentId;
  final Map<String, dynamic>? existingData;

  const AddInvestmentPage({
    super.key,
    required this.userId,
    this.investmentId,
    this.existingData,
  });

  @override
  State<AddInvestmentPage> createState() => _AddInvestmentPageState();
}

class _AddInvestmentPageState extends State<AddInvestmentPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _balanceCtrl = TextEditingController();

  String? _holdingAccountId;
  String? _initialHoldingAccountId;
  String _investmentType = 'other';
  double _initialBalance = 0;
  bool _isSaving = false;

  bool get _isEditing => widget.investmentId != null;

  double _roundMoney(double value) {
    return double.parse(value.toStringAsFixed(2));
  }

  double _parseMoney(String value) {
    return _roundMoney(double.tryParse(value.trim().replaceAll(',', '.')) ?? 0);
  }

  CollectionReference<Map<String, dynamic>> get _accountsRef {
    return DocumentStore.instance
        .collection('users')
        .doc(widget.userId)
        .collection('accounts');
  }

  @override
  void initState() {
    super.initState();

    final data = widget.existingData;
    if (data != null) {
      _nameCtrl.text = data['name'] ?? '';
      _descCtrl.text = data['description'] ?? '';
      _holdingAccountId = data['holdingAccountId'];
      _initialHoldingAccountId = _holdingAccountId;
      _investmentType = (data['investmentType'] ?? 'other').toString();
      _initialBalance = ((data['balance'] ?? 0) as num).toDouble();
      _balanceCtrl.text = _initialBalance.toStringAsFixed(2);
    }
  }

  Future<void> _saveInvestment() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    final balance = _parseMoney(_balanceCtrl.text);

    final data = <String, dynamic>{
      'name': _nameCtrl.text.trim().toUpperCase(),
      'description': _descCtrl.text.trim(),
      'investmentType': _investmentType,
      'holdingAccountId': _holdingAccountId,
      'balance': balance,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    final ref = DocumentStore.instance
        .collection('users')
        .doc(widget.userId)
        .collection('investments');

    try {
      final batch = DocumentStore.instance.batch();
      if (_isEditing) {
        final investmentRef = ref.doc(widget.investmentId);
        batch.update(investmentRef, data);

        if (_initialHoldingAccountId == _holdingAccountId) {
          final diff = _roundMoney(balance - _initialBalance);
          if (diff != 0 && _holdingAccountId != null) {
            batch.update(_accountsRef.doc(_holdingAccountId), {
              'balance': FieldValue.increment(diff),
            });
          }
        } else {
          if (_initialHoldingAccountId != null && _initialBalance != 0) {
            batch.update(_accountsRef.doc(_initialHoldingAccountId), {
              'balance': FieldValue.increment(-_initialBalance),
            });
          }
          if (_holdingAccountId != null && balance != 0) {
            batch.update(_accountsRef.doc(_holdingAccountId), {
              'balance': FieldValue.increment(balance),
            });
          }
        }
      } else {
        data['createdAt'] = FieldValue.serverTimestamp();
        final investmentRef = ref.doc();
        batch.set(investmentRef, data);
        if (_holdingAccountId != null && balance != 0) {
          batch.update(_accountsRef.doc(_holdingAccountId), {
            'balance': FieldValue.increment(balance),
          });
        }
      }
      await batch.commit();

      if (!mounted) return;
      context.read<UserDataProvider>().invalidateReferences();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Investissement enregistre'))),
      );
      Navigator.pop(context, true);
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
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appPageBar(
        context,
        title: Text(
          _isEditing
              ? context.tr('Modifier l investissement')
              : context.tr('Nouvel investissement'),
        ),
      ),
      body: SafeArea(
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _accountsRef.snapshots(),
          builder: (context, snapshot) {
            final accounts = (snapshot.data?.docs ?? [])
                .where((doc) => doc.data()['archived'] != true)
                .toList();
            final accountIds = accounts.map((account) => account.id).toSet();
            if (_holdingAccountId != null &&
                !accountIds.contains(_holdingAccountId)) {
              _holdingAccountId = null;
            }

            final managedAccounts = accounts.where((account) {
              return account.data()['managedByInvestments'] == true;
            }).toList();
            final supportAccounts = managedAccounts.isEmpty
                ? accounts
                : accounts.where((account) {
                    return account.data()['managedByInvestments'] == true ||
                        account.id == _holdingAccountId;
                  }).toList();
            if (_holdingAccountId == null && accounts.isNotEmpty) {
              _holdingAccountId = managedAccounts.isNotEmpty
                  ? managedAccounts.first.id
                  : accounts.first.id;
            }

            return ListView(
              dragStartBehavior: DragStartBehavior.down,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _buildHeader(),
                const SizedBox(height: 18),
                _buildForm(supportAccounts),
                const SizedBox(height: 24),
                SizedBox(
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _saveInvestment,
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
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _panelDecoration(),
      child: Row(
        children: [
          Container(
            height: 56,
            width: 56,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.trending_up_outlined,
              color: Theme.of(context).colorScheme.primary,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isEditing
                      ? context.tr('Ajuster l actif')
                      : context.tr('Creer un actif'),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  context.tr(
                    'Le montant evolue avec les operations d investissement.',
                  ),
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

  Widget _buildForm(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> accounts,
  ) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _panelDecoration(),
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            TextFormField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: context.tr('Nom de l investissement'),
                hintText: context.tr('Ex: OR, ETF WORLD, BTC'),
                prefixIcon: const Icon(Icons.show_chart_outlined),
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return context.tr('Entrez un nom d investissement');
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _descCtrl,
              decoration: InputDecoration(
                labelText: context.tr('Description'),
                hintText: context.tr('Ex: Or physique ou ETF capitalisant'),
                prefixIcon: const Icon(Icons.notes_outlined),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            AppSelectField<String>(
              value: investmentTypeOption(
                _investmentType,
                options: context.watch<UserDataProvider>().investmentCategories,
              ).value,
              options: context
                  .watch<UserDataProvider>()
                  .investmentCategories
                  .map((option) {
                    return AppSelectOption(
                      value: option.value,
                      label: investmentCategoryLabel(context, option),
                      icon: option.icon,
                      color: option.color,
                    );
                  })
                  .toList(),
              onChanged: (value) {
                if (value == null) return;
                setState(() => _investmentType = value);
              },
              label: context.tr('Type d actif'),
              icon: Icons.category_outlined,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _balanceCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: context.tr('Valeur actuelle de l actif'),
                hintText: '0.00',
                prefixIcon: const Icon(Icons.payments_outlined),
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return context.tr('Entrez une valeur');
                }
                final parsed = double.tryParse(
                  value.trim().replaceAll(',', '.'),
                );
                if (parsed == null || parsed < 0) {
                  return context.tr('Valeur invalide');
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            AppSelectField<String>(
              value: _holdingAccountId,
              options: accounts.map((account) {
                final data = account.data();
                final isManaged = data['managedByInvestments'] == true;
                final name = data['name'] ?? context.tr('Sans nom');
                final label = isManaged
                    ? '$name - ${context.tr('Auto')}'
                    : name.toString();
                return AppSelectOption(value: account.id, label: label);
              }).toList(),
              onChanged: (value) => setState(() => _holdingAccountId = value),
              label: context.tr('Compte de detention'),
              icon: Icons.account_balance_wallet_outlined,
              validator: (value) {
                if (value == null) return context.tr('Choisir un compte');
                return null;
              },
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

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _balanceCtrl.dispose();
    super.dispose();
  }
}
