import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/widgets/app_selection_button.dart';
import 'package:mysold/widgets/app_design.dart';

String annualEntityAmount(
  BuildContext context,
  num value,
  String currency, {
  required bool hidden,
}) => hidden
    ? '•••• $currency'
    : NumberFormat.currency(
        locale: Localizations.localeOf(context).toString(),
        symbol: currency,
        decimalDigits: 2,
      ).format(value);

class AnnualEntityRow extends StatelessWidget {
  final String name, subtitle, amount;
  final IconData icon;
  final Color color;
  final num? percent;
  final String? rateLabel, rateHint;
  final bool hidden, category, expense;
  final VoidCallback onTap;
  final Widget? menu;
  const AnnualEntityRow({
    super.key,
    required this.name,
    required this.subtitle,
    required this.amount,
    required this.icon,
    required this.color,
    required this.percent,
    required this.hidden,
    required this.onTap,
    this.category = false,
    this.expense = false,
    this.menu,
    this.rateLabel,
    this.rateHint,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final compact = AppDesign.compact(context);
    final value = percent;
    final rate = hidden
        ? '••••'
        : rateLabel != null
        ? context.tr(rateLabel!)
        : value == null
        ? '—'
        : '${value > 0 ? '+' : ''}${NumberFormat.decimalPercentPattern(locale: Localizations.localeOf(context).toString(), decimalDigits: 1).format(value / 100)}';
    final rateColor = hidden || value == null || value == 0
        ? colors.onSurfaceVariant
        : (value > 0) != (category && expense)
        ? Colors.green
        : Colors.redAccent;
    return AppSelectionButton(
      selected: false,
      onPressed: onTap,
      backgroundColor: colors.surface,
      borderRadius: BorderRadius.circular(8),
      padding: EdgeInsets.fromLTRB(12, compact ? 6 : 12, 4, compact ? 6 : 12),
      child: Row(
        children: [
          Container(
            width: compact ? 32 : 40,
            height: compact ? 32 : 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: compact ? 18 : 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width < 400 ? 116 : 190,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  amount,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Tooltip(
                  message: context.tr(
                    rateHint ??
                        (value == null
                            ? 'Non calculable'
                            : category
                            ? 'Année précédente, même période'
                            : 'Au 1er janvier'),
                  ),
                  child: Text(
                    rate,
                    style: TextStyle(color: rateColor, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          if (menu != null)
            menu!
          else
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Icon(Icons.chevron_right, size: 20),
            ),
        ],
      ),
    );
  }
}

class EntityActionsMenu extends StatelessWidget {
  final VoidCallback? onEdit, onDelete, onArchive, onRestore;
  const EntityActionsMenu({
    super.key,
    this.onEdit,
    this.onDelete,
    this.onArchive,
    this.onRestore,
  });
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    onSelected: (value) => switch (value) {
      'edit' => onEdit?.call(),
      'archive' => onArchive?.call(),
      'restore' => onRestore?.call(),
      _ => onDelete?.call(),
    },
    itemBuilder: (context) => [
      if (onEdit != null) entityMenuItem(context, 'edit'),
      if (onArchive != null || onRestore != null)
        entityMenuItem(context, onRestore != null ? 'restore' : 'archive'),
      if (onDelete != null) entityMenuItem(context, 'delete'),
    ],
  );
}

PopupMenuItem<String> entityMenuItem(BuildContext context, String action) {
  final theme = Theme.of(context);
  final archive = theme.brightness == Brightness.dark
      ? Colors.greenAccent
      : Colors.green.shade800;
  final (label, icon, color) = switch (action) {
    'edit' => ('Modifier', Icons.edit_outlined, null),
    'open' => ('Informations', Icons.info_outline, null),
    'archive' => ('Archiver', Icons.inventory_2_outlined, archive),
    'restore' => ('Désarchiver', Icons.unarchive_outlined, archive),
    'delete' => ('Supprimer', Icons.delete_outline, theme.colorScheme.error),
    'leave' => ('Quitter le compte', Icons.logout, theme.colorScheme.error),
    _ => throw ArgumentError.value(action, 'action'),
  };
  return PopupMenuItem(
    value: action,
    child: Row(
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 8),
        Flexible(child: Text(context.tr(label))),
      ],
    ),
  );
}
