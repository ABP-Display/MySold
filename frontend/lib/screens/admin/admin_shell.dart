import 'package:flutter/material.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/widgets/auth_layout.dart';

class AdminShell extends StatelessWidget {
  const AdminShell({
    super.key,
    required this.section,
    required this.onSection,
    required this.onRefresh,
    required this.onLogout,
    required this.email,
    required this.content,
    this.busy = false,
    this.viewKey,
  });
  final int section;
  final ValueChanged<int> onSection;
  final VoidCallback onRefresh, onLogout;
  final String email;
  final bool busy;
  final Object? viewKey;
  final Widget Function(BuildContext, double) content;
  static const labels = [
    'Vue d’ensemble',
    'Comptes utilisateurs',
    'Sécurité',
    'Journaux utilisateurs',
  ];
  static const icons = [
    Icons.dashboard_outlined,
    Icons.people_outline_rounded,
    Icons.shield_outlined,
    Icons.history_rounded,
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final wide = size.maxWidth >= 1000;
      final extended = size.maxWidth >= 1200;
      return Scaffold(
        appBar: AppBar(
          toolbarHeight: 76,
          automaticallyImplyLeading: false,
          titleSpacing: 20,
          title: Row(
            children: [
              const AuthLogo(size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('Administration'),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (wide)
                      Text(
                        email,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            if (wide)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.verified_user_outlined, size: 18),
                      const SizedBox(width: 8),
                      Text(context.tr('Session protégée')),
                    ],
                  ),
                ),
              ),
            IconButton(
              tooltip: context.tr('Actualiser'),
              onPressed: busy ? null : onRefresh,
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: context.tr('Déconnexion'),
              onPressed: busy ? null : onLogout,
              icon: const Icon(Icons.logout_rounded),
            ),
            const SizedBox(width: 12),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(
              height: 1,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide) ...[
              NavigationRail(
                extended: extended,
                minExtendedWidth: 236,
                selectedIndex: section,
                onDestinationSelected: busy ? null : onSection,
                labelType: extended
                    ? NavigationRailLabelType.none
                    : NavigationRailLabelType.all,
                groupAlignment: -1,
                destinations: List.generate(
                  labels.length,
                  (i) => NavigationRailDestination(
                    icon: Icon(icons[i]),
                    selectedIcon: Icon(icons[i]),
                    label: Text(context.tr(labels[i])),
                  ),
                ),
              ),
              VerticalDivider(
                width: 1,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ],
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey(viewKey ?? section),
                padding: EdgeInsets.all(wide ? 32 : 20),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1240),
                    child: LayoutBuilder(
                      builder: (context, box) => content(context, box.maxWidth),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: section,
                onDestinationSelected: busy ? null : onSection,
                destinations: List.generate(
                  labels.length,
                  (i) => NavigationDestination(
                    icon: Icon(icons[i]),
                    label: context.tr(
                      [
                        'Vue d’ensemble',
                        'Utilisateurs',
                        'Sécurité',
                        'Journaux',
                      ][i],
                    ),
                  ),
                ),
              ),
      );
    },
  );
}
