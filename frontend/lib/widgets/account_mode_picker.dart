import 'package:flutter/material.dart';
import 'package:mysold/l10n/app_localizations.dart';

enum AccountMode { classic, investment, shared }

class AccountModePicker extends StatelessWidget {
  const AccountModePicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.includeShared = true,
  });

  final AccountMode value;
  final ValueChanged<AccountMode> onChanged;
  final bool includeShared;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        context.tr('Mode du compte'),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      const SizedBox(height: 4),
      for (final (mode, label, icon) in [
        (
          AccountMode.classic,
          'Classique',
          Icons.account_balance_wallet_outlined,
        ),
        (
          AccountMode.investment,
          'Auto-géré par les investissements',
          Icons.trending_up,
        ),
        if (includeShared)
          (AccountMode.shared, 'Partagé', Icons.group_outlined),
      ])
        SwitchListTile(
          key: ValueKey(mode),
          contentPadding: EdgeInsets.zero,
          secondary: Icon(icon),
          title: Text(context.tr(label)),
          value: value == mode,
          onChanged: (enabled) {
            if (enabled && value != mode) onChanged(mode);
          },
        ),
    ],
  );
}
