import 'package:flutter/material.dart';
import 'package:mysold/l10n/app_localizations.dart';

const adminEventLabels = <String, String>{
  'mfa_reset': 'A2F réinitialisée par l’administrateur',
  'registration_started': 'Inscription commencée',
  'registration_completed': 'Inscription terminée',
  'login_succeeded': 'Connexion réussie',
  'login_failed': 'Connexion refusée',
  'mfa_failed': 'Vérification A2F refusée',
  'logout': 'Déconnexion',
  'password_changed': 'Mot de passe modifié',
  'email_changed': 'Adresse de connexion modifiée',
  'mfa_enabled': 'A2F activée',
  'mfa_disabled': 'A2F désactivée',
  'recovery_codes_renewed': 'Codes de secours renouvelés',
  'password_recovered': 'Mot de passe récupéré',
  'temporary_password_issued': 'Mot de passe temporaire créé',
};

class AdminActivityList extends StatelessWidget {
  const AdminActivityList({
    super.key,
    required this.events,
    required this.date,
  });
  final List<Map<String, dynamic>> events;
  final String Function(dynamic) date;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (events.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            Icon(
              Icons.history_rounded,
              size: 32,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(context.tr('Aucun événement pour ces filtres.')),
          ],
        ),
      );
    }
    return Column(
      children: [
        for (var index = 0; index < events.length; index++) ...[
          if (index > 0) const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: events[index]['event'].toString().endsWith('failed')
                        ? colors.errorContainer
                        : colors.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    events[index]['event'].toString().endsWith('failed')
                        ? Icons.warning_amber_rounded
                        : Icons.shield_outlined,
                    size: 20,
                    color: events[index]['event'].toString().endsWith('failed')
                        ? colors.onErrorContainer
                        : colors.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr(
                          adminEventLabels[events[index]['event']] ??
                              'Activité',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        events[index]['email']?.toString() ?? '',
                        softWrap: true,
                      ),
                      if (events[index]['actor'] != null) ...[
                        const SizedBox(height: 5),
                        Text(
                          context.trParams('Administrateur : {email}', {
                            'email': events[index]['actor'].toString(),
                          }),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        date(events[index]['createdAt']),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class AdminPagination extends StatelessWidget {
  const AdminPagination({
    super.key,
    required this.page,
    required this.total,
    required this.size,
    required this.onPage,
    this.onSize,
    this.busy = false,
  });
  final int page, total, size;
  final ValueChanged<int> onPage;
  final ValueChanged<int>? onSize;
  final bool busy;
  @override
  Widget build(BuildContext context) {
    final pages = ((total + size - 1) ~/ size).clamp(1, 1000000);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 12,
        children: [
          Text(
            context.trParams('{start}–{end} sur {total}', {
              'start': '${total == 0 ? 0 : (page - 1) * size + 1}',
              'end': '${(page * size).clamp(0, total)}',
              'total': '$total',
            }),
          ),
          if (onSize != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: Text(context.tr('Par page'))),
                const SizedBox(width: 12),
                DropdownButton<int>(
                  value: size,
                  onChanged: busy ? null : (v) => onSize!(v!),
                  items: [10, 25, 50]
                      .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                      .toList(),
                ),
              ],
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: context.tr('Page précédente'),
                onPressed: busy || page <= 1 ? null : () => onPage(page - 1),
                icon: const Icon(Icons.chevron_left),
              ),
              Flexible(
                child: Text(
                  context.trParams('Page {page} / {pages}', {
                    'page': '$page',
                    'pages': '$pages',
                  }),
                ),
              ),
              IconButton(
                tooltip: context.tr('Page suivante'),
                onPressed: busy || page >= pages
                    ? null
                    : () => onPage(page + 1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
