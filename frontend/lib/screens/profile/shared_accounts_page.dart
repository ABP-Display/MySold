import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/screens/settings/privacy_provider.dart';
import 'package:mysold/services/shared_accounts_service.dart';
import 'package:mysold/widgets/app_design.dart';
import 'package:mysold/widgets/account_detail_section.dart';
import 'package:mysold/widgets/annual_entity_row.dart';
import 'package:mysold/widgets/graphiques/annual_flow_chart.dart';
import 'package:provider/provider.dart';

List<Map<String, dynamic>> _rows(dynamic value) =>
    (value as List).cast<Map<String, dynamic>>();

String sharedAccountRole(BuildContext context, String? role) =>
    context.tr(switch (role) {
      'owner' => 'Propriétaire',
      'editor' => 'Éditeur',
      _ => 'Lecteur',
    });

String _amount(BuildContext context, Map<String, dynamic> account, int cents) =>
    context.watch<PrivacyProvider>().hideAmounts
    ? '••••'
    : NumberFormat.simpleCurrency(
        name: account['currencyCode'] as String,
        locale: Localizations.localeOf(context).toString(),
        decimalDigits: 2,
      ).format(cents / 100);

void _notify(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

String _error(BuildContext context, Object error) =>
    context.tr(error is ApiException ? error.message : 'Erreur');

Future<String?> askSharedInvitationCode(BuildContext context) =>
    showDialog<String>(
      context: context,
      builder: (context) => const _SharedTextDialog(
        'Rejoindre un compte',
        'Code d’invitation',
        43,
      ),
    );

Future<bool> _confirm(BuildContext context, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(context.tr(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('Annuler')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('Confirmer')),
          ),
        ],
      ),
    ) ??
    false;

List<PopupMenuEntry<String>> sharedAccountLifecycleItems(
  BuildContext context, {
  required bool owner,
  required bool archived,
  required bool hasHistory,
}) => [
  if (owner) entityMenuItem(context, archived ? 'restore' : 'archive'),
  if (owner && !hasHistory) entityMenuItem(context, 'delete'),
  if (!owner) entityMenuItem(context, 'leave'),
];

Future<bool> changeSharedAccountLifecycle(
  BuildContext context,
  String id,
  String action,
) async {
  if (!await _confirm(context, switch (action) {
        'delete' => 'Supprimer définitivement ce compte partagé ?',
        'leave' => 'Quitter ce compte partagé ?',
        'archive' => 'Archiver ce compte partagé ?',
        _ => 'Désarchiver ce compte partagé ?',
      }) ||
      !context.mounted)
    return false;
  try {
    await SharedAccountsService.request(action, {'accountId': id});
    return true;
  } catch (error) {
    if (context.mounted) _notify(context, _error(context, error));
    return false;
  }
}

class SharedAccountPage extends StatefulWidget {
  const SharedAccountPage({super.key, required this.id, required this.name});
  final String id, name;

  @override
  State<SharedAccountPage> createState() => _SharedAccountPageState();
}

class _SharedAccountPageState extends State<SharedAccountPage> {
  int _year = DateTime.now().year;
  String? _selectedActor;
  late String _title = widget.name;
  late Future<Map<String, dynamic>> _detail = _readDetail();
  final _months = <(String, int), Future<List<Map<String, dynamic>>>>{};
  bool _busy = false;

  Future<Map<String, dynamic>> _call(
    String action, [
    Map<String, dynamic> data = const {},
  ]) =>
      SharedAccountsService.request(action, {'accountId': widget.id, ...data});

  Future<Map<String, dynamic>> _readDetail() =>
      _call('detail', {'year': _year, 'includeEntries': false});

  void _reload() => setState(() {
    _months.clear();
    _detail = _readDetail();
  });

  void _changeYear(int year) => setState(() {
    _year = year;
    _months.clear();
    _detail = _readDetail();
  });

  Future<void> _change(
    String action, {
    Map<String, dynamic> data = const {},
    String? confirmation,
    bool close = false,
  }) async {
    if (_busy ||
        (confirmation != null && !await _confirm(context, confirmation)))
      return;
    if (!mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await _call(action, data);
      if (!mounted) return;
      if (close) {
        Navigator.pop(context);
      } else {
        if (action == 'update-info') _title = data['name'] as String;
        _reload();
      }
    } catch (error) {
      if (mounted) _notify(context, _error(context, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editInfo(Map<String, dynamic> account) async {
    final fields = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _SharedInfoDialog(
        name: account['name'] as String,
        description: account['description'] as String? ?? '',
      ),
    );
    if (mounted && fields != null) await _change('update-info', data: fields);
  }

  Future<void> _invite() async {
    final role = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.tr('Inviter un membre')),
        children: [
          for (final value in ['editor', 'reader'])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, value),
              child: Text(sharedAccountRole(context, value)),
            ),
        ],
      ),
    );
    if (!mounted || role == null || _busy) return;
    setState(() => _busy = true);
    try {
      final result = await _call('invite', {'role': role});
      if (!mounted) return;
      final token = result['token'] as String;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.tr('Code d’invitation')),
          content: SelectableText(token),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: token));
                if (!context.mounted) return;
                _notify(context, context.tr('Code copié'));
                Navigator.pop(context);
              },
              child: Text(context.tr('Copier')),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) _notify(context, _error(context, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: appPageBar(
      context,
      title: Text(_title),
      translateTitle: false,
      actions: [
        IconButton(
          tooltip: context.tr('Actualiser'),
          onPressed: _busy ? null : _reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _detail,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return Center(child: Text(_error(context, snapshot.error!)));
        if (!snapshot.hasData || snapshot.data!['year'] != _year)
          return const Center(child: CircularProgressIndicator());
        final data = snapshot.data!;
        final account = data['account'] as Map<String, dynamic>;
        final description = account['description'] as String? ?? '';
        final openingBalance = account['openingBalanceCents'] as int? ?? 0;
        final role = account['role'] as String;
        final owner = role == 'owner';
        final archived = account['archived'] == true;
        final members = _rows(data['members']);
        final pending = _rows(data['pending']);
        final totals = _rows(data['totals']);
        final actors = <String, String>{
          for (final m in members) m['actorId'] as String: m['email'] as String,
        };
        for (final row in totals) {
          final id = row['actorId'] as String;
          actors[id] =
              row['actorName'] as String? ?? actors[id] ?? _actor(context, row);
        }
        return SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 850),
              child: ListView(
                key: PageStorageKey('shared-account-${widget.id}'),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  AccountDetailSection(
                    child: _overview(
                      context,
                      account,
                      role,
                      archived,
                      description,
                      openingBalance,
                    ),
                  ),
                  AccountDetailSection(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _section(
                          context,
                          'Membres et gestion',
                          Icons.group_outlined,
                          action: owner && !archived
                              ? IconButton(
                                  tooltip: context.tr('Inviter un membre'),
                                  onPressed: _busy ? null : _invite,
                                  icon: const Icon(
                                    Icons.person_add_alt_outlined,
                                  ),
                                )
                              : null,
                        ),
                        if (owner)
                          for (final person in members)
                            _memberRow(context, person)
                        else
                          Text(sharedAccountRole(context, role)),
                        if (pending.isNotEmpty) ...[
                          _section(
                            context,
                            'Demandes d’accès',
                            Icons.pending_actions_outlined,
                          ),
                          for (final person in pending)
                            _pendingRow(context, person),
                        ],
                      ],
                    ),
                  ),
                  AccountDetailSection(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _section(
                          context,
                          'Analyse annuelle',
                          Icons.query_stats,
                          action: _yearControls(context),
                        ),
                        _flow(context, account, totals),
                      ],
                    ),
                  ),
                  AccountDetailSection(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _section(
                          context,
                          'Analyse par membre',
                          Icons.people_outline,
                          action: _yearControls(context),
                        ),
                        for (final actor in actors.entries) ...[
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            selected: _selectedActor == actor.key,
                            leading: const Icon(Icons.person_outline),
                            title: Text(actor.value),
                            trailing: Icon(
                              _selectedActor == actor.key
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                            ),
                            onTap: () => setState(
                              () => _selectedActor = _selectedActor == actor.key
                                  ? null
                                  : actor.key,
                            ),
                          ),
                          if (_selectedActor == actor.key)
                            _flow(
                              context,
                              account,
                              totals
                                  .where((row) => row['actorId'] == actor.key)
                                  .toList(),
                              actor: actor.key,
                            ),
                        ],
                        if (actors.isEmpty) _emptyTransactions(context),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _overview(
    BuildContext context,
    Map<String, dynamic> account,
    String role,
    bool archived,
    String description,
    int openingBalance,
  ) {
    final theme = Theme.of(context);
    final status = [
      context.tr('Partagé'),
      sharedAccountRole(context, role),
      if (archived) context.tr('Archivé'),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.info_outline,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.tr('Informations'),
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (role == 'owner' && !archived)
              IconButton(
                tooltip: context.tr('Modifier'),
                icon: const Icon(Icons.edit_outlined),
                onPressed: _busy ? null : () => _editInfo(account),
              ),
            _accountMenu(
              context,
              account,
              owner: role == 'owner',
              archived: archived,
            ),
          ],
        ),
        const Divider(height: 16),
        Row(
          children: [
            Icon(
              Icons.group_outlined,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(status, style: theme.textTheme.bodyMedium)),
          ],
        ),
        const SizedBox(height: 14),
        Text(context.tr('Solde actuel'), style: theme.textTheme.bodyMedium),
        Text(
          _amount(context, account, account['balanceCents'] as int),
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (account.containsKey('openingBalanceCents')) ...[
          const SizedBox(height: 6),
          Text(
            '${context.tr('Solde initial')} : ${_amount(context, account, openingBalance)}',
            style: theme.textTheme.bodyMedium,
          ),
        ],
        if (description.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(context.tr('Description'), style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(description),
        ],
      ],
    );
  }

  Widget _accountMenu(
    BuildContext context,
    Map<String, dynamic> account, {
    required bool owner,
    required bool archived,
  }) => PopupMenuButton<String>(
    enabled: !_busy,
    onSelected: (action) async {
      if (_busy) return;
      setState(() => _busy = true);
      try {
        if (!await changeSharedAccountLifecycle(context, widget.id, action) ||
            !mounted)
          return;
        if (action == 'leave' || action == 'delete') {
          Navigator.pop(context);
        } else {
          _reload();
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    },
    itemBuilder: (context) => sharedAccountLifecycleItems(
      context,
      owner: owner,
      archived: archived,
      hasHistory: account['hasHistory'] == true,
    ),
  );

  Widget _section(
    BuildContext context,
    String label,
    IconData icon, {
    Widget? action,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                context.tr(label),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        if (action != null) action,
      ],
    ),
  );

  Widget _emptyTransactions(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(context.tr('Aucune transaction')),
  );

  Widget _yearControls(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: context.tr('Année précédente'),
        onPressed: _year <= 1900 ? null : () => _changeYear(_year - 1),
        icon: const Icon(Icons.chevron_left),
      ),
      Text('$_year', style: Theme.of(context).textTheme.titleSmall),
      IconButton(
        tooltip: context.tr('Année suivante'),
        onPressed: _year >= DateTime.now().year
            ? null
            : () => _changeYear(_year + 1),
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );

  String _actor(BuildContext context, Map<String, dynamic> row) {
    final name = row['actorName'] as String?;
    if (name != null && name.isNotEmpty) return name;
    return context.tr('Membre non identifié');
  }

  Widget _flow(
    BuildContext context,
    Map<String, dynamic> account,
    List<Map<String, dynamic>> rows, {
    String? actor,
  }) {
    if (rows.isEmpty) return _emptyTransactions(context);
    if (context.watch<PrivacyProvider>().hideAmounts) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: Icon(Icons.visibility_off_outlined)),
      );
    }
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final currency = NumberFormat.simpleCurrency(
      name: account['currencyCode'] as String,
      locale: locale,
    ).currencySymbol;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 20,
          runSpacing: 4,
          children: [
            for (final (label, field) in [
              ('Revenus', 'incomeCents'),
              ('Dépenses', 'expenseCents'),
            ])
              Text(
                '${context.tr(label)} · ${_amount(context, account, rows.fold<int>(0, (v, row) => v + (row[field] as int)))}',
                style: theme.textTheme.titleSmall,
              ),
          ],
        ),
        const SizedBox(height: 12),
        AnnualFlowChart(
          key: ValueKey((actor, _year)),
          year: _year,
          detailFooter: actor == null
              ? null
              : (ctx, index) {
                  final monthly = rows.single['monthly'];
                  if (monthly['incomeCents'][index] == 0 &&
                      monthly['expenseCents'][index] == 0) {
                    return _emptyTransactions(ctx);
                  }
                  final month = index + 1;
                  return FutureBuilder<List<Map<String, dynamic>>>(
                    key: ValueKey((_year, month, actor)),
                    future: _months.putIfAbsent(
                      (actor, month),
                      () => _call('account-month', {
                        'year': _year,
                        'month': month,
                        'actorId': actor,
                      }).then((data) => _rows(data['entries'])),
                    ),
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return TextButton.icon(
                          onPressed: () =>
                              setState(() => _months.remove((actor, month))),
                          icon: const Icon(Icons.refresh),
                          label: Text(context.tr('Réessayer')),
                        );
                      }
                      if (!snapshot.hasData)
                        return const LinearProgressIndicator();
                      final entries = snapshot.data!.where(
                        (e) => e['actorId'] == actor,
                      );
                      if (entries.isEmpty) return _emptyTransactions(context);
                      return Column(
                        children: [
                          for (final e in entries)
                            _entryRow(context, account, e),
                        ],
                      );
                    },
                  );
                },
          currency: currency,
          locale: locale,
          series: [
            for (final (label, field, color) in [
              (
                'Revenus',
                'incomeCents',
                theme.brightness == Brightness.dark
                    ? Colors.greenAccent.shade100
                    : Colors.green.shade800,
              ),
              ('Dépenses', 'expenseCents', theme.colorScheme.error),
            ])
              AnnualFlowSeries(
                label: context.tr(label),
                color: color,
                values: List.generate(
                  12,
                  (i) =>
                      rows.fold<int>(
                        0,
                        (sum, row) => sum + (row['monthly'][field][i] as int),
                      ) /
                      100,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _entryRow(
    BuildContext context,
    Map<String, dynamic> account,
    Map<String, dynamic> entry,
  ) {
    final income = entry['kind'] == 'income';
    final hidden = context.watch<PrivacyProvider>().hideAmounts;
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(income ? Icons.call_received : Icons.call_made),
      title: Text(
        (entry['sharedDescription'] as String?)?.isNotEmpty == true
            ? entry['sharedDescription'] as String
            : context.tr(income ? 'Revenu' : 'Dépense'),
      ),
      subtitle: Text(
        '${DateFormat.yMd(Localizations.localeOf(context).toString()).format(DateTime.parse(entry['date'] as String))} · ${context.tr(entry['linkedTransfer'] == true
            ? 'Transfert'
            : income
            ? 'Revenu'
            : 'Dépense')}',
      ),
      trailing: Text(
        _amount(
          context,
          account,
          (entry['amountCents'] as int) * (income ? 1 : -1),
        ),
        style: theme.textTheme.titleSmall?.copyWith(
          color: hidden
              ? null
              : income
              ? (theme.brightness == Brightness.dark
                    ? Colors.greenAccent.shade100
                    : Colors.green.shade800)
              : theme.colorScheme.error,
        ),
      ),
    );
  }

  Widget _memberRow(BuildContext context, Map<String, dynamic> person) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.person_outline),
        title: Text(person['email'] as String),
        subtitle: Text(sharedAccountRole(context, person['role'] as String?)),
        trailing: person['role'] == 'owner'
            ? null
            : PopupMenuButton<String>(
                enabled: !_busy,
                onSelected: (action) {
                  final changeRole = action == 'editor' || action == 'reader';
                  _change(
                    changeRole ? 'set-role' : action,
                    data: {
                      'memberId': person['id'],
                      if (changeRole) 'role': action,
                    },
                    confirmation: changeRole
                        ? null
                        : action == 'revoke'
                        ? 'Retirer cet accès ?'
                        : 'Transférer la propriété à ce membre ?',
                  );
                },
                itemBuilder: (_) => [
                  for (final value in ['editor', 'reader'])
                    if (person['role'] != value)
                      PopupMenuItem(
                        value: value,
                        child: Text(
                          context.tr(
                            value == 'editor'
                                ? 'Rendre éditeur'
                                : 'Rendre lecteur',
                          ),
                        ),
                      ),
                  PopupMenuItem(
                    value: 'revoke',
                    child: Text(context.tr('Retirer l’accès')),
                  ),
                  PopupMenuItem(
                    value: 'transfer-owner',
                    child: Text(context.tr('Transférer la propriété')),
                  ),
                ],
              ),
      );

  Widget _pendingRow(BuildContext context, Map<String, dynamic> person) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(person['email'] as String),
        subtitle: Text(sharedAccountRole(context, person['role'] as String?)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: context.tr('Refuser'),
              onPressed: _busy
                  ? null
                  : () =>
                        _change('reject', data: {'invitationId': person['id']}),
              icon: const Icon(Icons.close),
            ),
            IconButton(
              tooltip: context.tr('Approuver'),
              onPressed: _busy
                  ? null
                  : () => _change(
                      'approve',
                      data: {'invitationId': person['id']},
                    ),
              icon: const Icon(Icons.check),
            ),
          ],
        ),
      );
}

class _SharedInfoDialog extends StatefulWidget {
  const _SharedInfoDialog({required this.name, required this.description});
  final String name, description;

  @override
  State<_SharedInfoDialog> createState() => _SharedInfoDialogState();
}

class _SharedInfoDialogState extends State<_SharedInfoDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);
  late final _description = TextEditingController(text: widget.description);

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(context.tr('Modifier le compte')),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _name,
            maxLength: 80,
            maxLengthEnforcement: MaxLengthEnforcement.enforced,
            decoration: InputDecoration(
              labelText: context.tr('Nom du compte'),
              counterText: '',
            ),
            validator: (value) => (value ?? '').trim().isEmpty
                ? context.tr('Entrez un nom de compte')
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _description,
            maxLength: 240,
            maxLengthEnforcement: MaxLengthEnforcement.enforced,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: context.tr('Description'),
              counterText: '',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Annuler')),
      ),
      FilledButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          Navigator.pop(context, {
            'name': _name.text.trim(),
            'description': _description.text.trim(),
          });
        },
        child: Text(context.tr('Enregistrer')),
      ),
    ],
  );
}

class _SharedTextDialog extends StatefulWidget {
  const _SharedTextDialog(this.title, this.label, this.maxLength);
  final String title, label;
  final int maxLength;

  @override
  State<_SharedTextDialog> createState() => _SharedTextDialogState();
}

class _SharedTextDialogState extends State<_SharedTextDialog> {
  final _controller = TextEditingController();

  void _submit() {
    final value = _controller.text.trim();
    if (value.isNotEmpty) Navigator.pop(context, value);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr(widget.title)),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: widget.maxLength,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      decoration: InputDecoration(
        labelText: context.tr(widget.label),
        counterText: '',
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Annuler')),
      ),
      FilledButton(onPressed: _submit, child: Text(context.tr('Confirmer'))),
    ],
  );
}
