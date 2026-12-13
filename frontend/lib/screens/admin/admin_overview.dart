import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'admin_activity.dart';

class AdminOverview extends StatelessWidget {
  const AdminOverview({
    super.key,
    required this.data,
    required this.bytes,
    required this.date,
    required this.onUsers,
    required this.onActivity,
  });
  final Map<String, dynamic> data;
  final String Function(dynamic) bytes, date;
  final VoidCallback onUsers, onActivity;

  Widget _panel(
    BuildContext context,
    String title,
    Widget child, {
    Widget? action,
  }) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                context.tr(title),
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (action != null) action,
            ],
          ),
          const SizedBox(height: 20),
          child,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final colors = Theme.of(context).colorScheme;
      final largeText = MediaQuery.textScalerOf(context).scale(14) > 22;
      final columns = box.maxWidth >= 900 && !largeText
          ? 4
          : box.maxWidth >= 320 && !largeText
          ? 2
          : 1;
      final metricWidth = (box.maxWidth - (columns - 1) * 16) / columns;
      final total = (data['totalUsers'] as num?)?.toInt() ?? 0;
      final protected = (data['mfaUsers'] as num?)?.toInt() ?? 0;
      final ratio = total == 0 ? 0.0 : (protected / total).clamp(0.0, 1.0);
      final daily = (data['daily'] as List? ?? []).cast<Map>();
      Widget metric(
        String title,
        String value,
        IconData icon,
        String caption,
      ) => SizedBox(
        width: metricWidth,
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: EdgeInsets.all(metricWidth < 220 ? 18 : 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: colors.primary, size: 24),
                const SizedBox(height: 20),
                Text(
                  value,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: metricWidth < 220 ? 26 : null,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  context.tr(title),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 36),
                  child: Text(
                    caption,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final chart = _panel(
        context,
        'Évolution de l’instance',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('30 derniers jours · UTC'),
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                _legend(context, 'Inscriptions', colors.tertiary),
                _legend(context, 'Connexions', colors.primary),
              ],
            ),
            const SizedBox(height: 28),
            if (daily.isEmpty)
              Text(context.tr('Aucune donnée disponible.'))
            else
              SizedBox(
                height: 240,
                child: Semantics(
                  label: context.tr('Inscriptions et connexions par jour'),
                  child: LineChart(
                    LineChartData(
                      minX: 0,
                      maxX: (daily.length - 1).clamp(1, 89).toDouble(),
                      minY: 0,
                      maxY:
                          daily.fold<double>(1, (max, row) {
                            final a = (row['registrations'] as num).toDouble(),
                                b = (row['logins'] as num).toDouble();
                            return [max, a, b].reduce((x, y) => x > y ? x : y);
                          }) *
                          1.25,
                      borderData: FlBorderData(show: false),
                      gridData: FlGridData(
                        drawVerticalLine: false,
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: colors.outlineVariant.withValues(alpha: .4),
                          strokeWidth: 1,
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 36,
                            getTitlesWidget: (v, meta) => Text(
                              v == v.roundToDouble() ? '${v.toInt()}' : '',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            interval: 7,
                            reservedSize: 32,
                            getTitlesWidget: (v, meta) {
                              final i = v.toInt();
                              if (i < 0 ||
                                  i >= daily.length ||
                                  v != i ||
                                  i % 7 != 0)
                                return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Text(
                                  DateFormat.Md(
                                    Localizations.localeOf(
                                      context,
                                    ).toLanguageTag(),
                                  ).format(
                                    DateTime.parse(daily[i]['date'] as String),
                                  ),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      lineTouchData: LineTouchData(
                        touchTooltipData: LineTouchTooltipData(
                          tooltipBgColor: colors.inverseSurface,
                          getTooltipItems: (spots) => spots
                              .map(
                                (s) => LineTooltipItem(
                                  '${context.tr(s.barIndex == 0 ? 'Inscriptions' : 'Connexions')} : ${s.y.toInt()}',
                                  TextStyle(color: colors.onInverseSurface),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                      lineBarsData: [
                        for (final pair in [
                          ('registrations', colors.tertiary),
                          ('logins', colors.primary),
                        ])
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < daily.length; i++)
                                FlSpot(
                                  i.toDouble(),
                                  (daily[i][pair.$1] as num).toDouble(),
                                ),
                            ],
                            color: pair.$2,
                            barWidth: 3,
                            isCurved: false,
                            dotData: const FlDotData(show: false),
                            belowBarData: BarAreaData(
                              show: true,
                              color: pair.$2.withValues(alpha: .06),
                            ),
                          ),
                      ],
                    ),
                    duration: Duration.zero,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Text(
              context.tr(
                'Les connexions sont comptabilisées depuis l’activation du journal.',
              ),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      );
      final security = _panel(
        context,
        'Protection des comptes',
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${(ratio * 100).round()} %',
              style: Theme.of(
                context,
              ).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(value: ratio, minHeight: 8),
            ),
            const SizedBox(height: 16),
            Text(
              context.trParams('{count} comptes protégés sur {total}', {
                'count': '$protected',
                'total': '$total',
              }),
            ),
            const SizedBox(height: 22),
            _line(
              context,
              'Inscriptions en cours',
              '${data['pendingUsers'] ?? 0}',
            ),
            _line(
              context,
              'Tentatives refusées sur 30 jours',
              '${data['failedLogins30d'] ?? 0}',
            ),
            _line(
              context,
              'Sessions actives',
              '${data['activeSessions'] ?? 0}',
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: onUsers,
              icon: const Icon(Icons.people_outline_rounded),
              label: Text(context.tr('Gérer les utilisateurs')),
            ),
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              metric(
                'Comptes créés',
                '$total',
                Icons.people_outline_rounded,
                context.tr('Tous les comptes de l’instance'),
              ),
              metric(
                'Utilisateurs actifs',
                '${data['activeUsers30d'] ?? 0}',
                Icons.person_outline,
                context.tr('Au cours des 30 derniers jours'),
              ),
              metric(
                'Connexions',
                '${data['logins30d'] ?? 0}',
                Icons.login_rounded,
                context.tr('Au cours des 30 derniers jours'),
              ),
              metric(
                'Données attribuées',
                bytes(data['userStorageBytes']),
                Icons.storage_rounded,
                context.tr('Stockage logique des utilisateurs'),
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (box.maxWidth >= 900 && !largeText)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: chart),
                const SizedBox(width: 20),
                Expanded(child: security),
              ],
            )
          else ...[
            chart,
            const SizedBox(height: 20),
            security,
          ],
          const SizedBox(height: 24),
          _panel(
            context,
            'Activité récente',
            AdminActivityList(
              events: (data['recentEvents'] as List? ?? [])
                  .map((e) => Map<String, dynamic>.from(e as Map))
                  .toList(),
              date: date,
            ),
            action: TextButton(
              onPressed: onActivity,
              child: Text(context.tr('Voir les journaux')),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            '${context.tr('Base PostgreSQL')} : ${bytes(data['databaseBytes'])}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Text(
            context.tr(
              'Stockage attribué : données personnelles et partages détenus, hors index, sauvegardes et espace libre.',
            ),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      );
    },
  );

  Widget _legend(BuildContext context, String label, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle, size: 9, color: color),
      const SizedBox(width: 8),
      Text(context.tr(label)),
    ],
  );
  Widget _line(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      children: [
        Text(context.tr(label)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    ),
  );
}
