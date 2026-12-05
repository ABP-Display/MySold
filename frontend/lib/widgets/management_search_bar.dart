import 'package:flutter/material.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/models/category_filter.dart';

class ManagementSearchBar extends StatelessWidget {
  const ManagementSearchBar({
    super.key,
    required this.controller,
    required this.searchLabel,
    required this.order,
    required this.onSearch,
    required this.onOrder,
    this.trailing,
  });

  final TextEditingController controller;
  final String searchLabel;
  final CategoryOrder order;
  final ValueChanged<String> onSearch;
  final ValueChanged<CategoryOrder> onOrder;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: controller,
          onChanged: onSearch,
          decoration: InputDecoration(
            labelText: context.tr(searchLabel),
            prefixIcon: const Icon(Icons.search),
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: context.tr('Effacer'),
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      controller.clear();
                      onSearch('');
                    },
                  ),
          ),
        ),
      ),
      const SizedBox(width: 8),
      PopupMenuButton<CategoryOrder>(
        tooltip: context.tr('Trier par'),
        icon: const Icon(Icons.sort),
        style: IconButton.styleFrom(
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onSelected: onOrder,
        itemBuilder: (context) => [
          for (final entry in categoryOrderLabels.entries)
            CheckedPopupMenuItem(
              value: entry.key,
              checked: entry.key == order,
              child: Text(context.tr(entry.value)),
            ),
        ],
      ),
      if (trailing != null) ...[const SizedBox(width: 8), trailing!],
    ],
  );
}
