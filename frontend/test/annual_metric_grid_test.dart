import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/widgets/app_design.dart';

void main() {
  for (final (width, scale, columns) in [
    (320.0, 1.0, 2),
    (390.0, 1.0, 2),
    (390.0, 2.0, 1),
    (650.0, 2.0, 2),
    (1440.0, 1.0, 4),
  ]) {
    testWidgets('Annual tiles share dimensions at $width / $scale', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const tiles = [
        AppMetricCard(
          label: 'Revenus annuels',
          value: '800 €',
          icon: Icons.south,
          color: Colors.green,
        ),
        AppMetricCard(
          label: 'Dépenses annuelles',
          value: '1 234 567,89 €',
          icon: Icons.north,
          color: Colors.red,
        ),
        AppMetricCard(
          label: 'Investissements annuels et cotisations de placement',
          value: '0,00 €',
          icon: Icons.trending_up,
          color: Colors.blue,
        ),
        AppMetricCard(
          label: 'Reste disponible',
          value: '-1 987 654 321,23 €',
          icon: Icons.payments,
          color: Colors.green,
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              boldText: scale > 1,
            ),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: AppMetricGrid(equalHeight: true, children: tiles),
            ),
          ),
        ),
      );
      final cards = find.byType(AppPanel);
      expect(cards, findsNWidgets(4));
      final bounds = List.generate(
        4,
        (index) => tester.getRect(cards.at(index)),
      );
      expect(bounds.map((rect) => rect.size).toSet(), hasLength(1));
      expect(
        bounds.where((rect) => rect.top == bounds.first.top),
        hasLength(columns),
      );
      for (var index = 0; index < tiles.length; index++) {
        final value = tester.getRect(find.text(tiles[index].value));
        expect(value.bottom <= bounds[index].bottom, isTrue);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
