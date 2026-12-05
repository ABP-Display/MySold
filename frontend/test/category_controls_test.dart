import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/models/category_filter.dart';
import 'package:mysold/screens/settings/theme_settings.dart';
import 'package:mysold/widgets/management_search_bar.dart';

void main() {
  for (final theme in AppThemes.themes.entries) {
    for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (1200.0, 1.0)]) {
      testWidgets('${theme.key}: management controls fit $width/$scale', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        var selected = CategoryOrder.nameAscending;
        var query = '';
        var opened = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme.value,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: StatefulBuilder(
                  builder: (context, update) => ManagementSearchBar(
                    controller: controller,
                    searchLabel: 'Rechercher une catégorie',
                    order: selected,
                    onSearch: (value) => update(() => query = value),
                    onOrder: (value) => update(() => selected = value),
                    trailing: IconButton.outlined(
                      tooltip: 'Catégories',
                      onPressed: () => opened = true,
                      icon: const Icon(Icons.category_outlined),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final search = find.byType(TextField);
        final sort = find.byTooltip('Trier par');
        final categories = find.byTooltip('Catégories');
        final searchRect = tester.getRect(search);
        final sortRect = tester.getRect(sort);
        final categoryRect = tester.getRect(categories);
        expect(searchRect.right, lessThan(sortRect.left));
        expect(sortRect.right, lessThan(categoryRect.left));
        expect(sortRect.center.dy, closeTo(categoryRect.center.dy, 1));
        expect(searchRect.width, greaterThan(sortRect.width * 2));
        await tester.enterText(search, 'gaz');
        await tester.pump();
        expect(query, 'gaz');
        await tester.tap(find.byTooltip('Effacer'));
        await tester.pump();
        expect(query, isEmpty);
        await tester.tap(sort);
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(
            CheckedPopupMenuItem<CategoryOrder>,
            'Montant décroissant',
          ),
        );
        await tester.pumpAndSettle();
        expect(selected, CategoryOrder.amountDescending);
        expect(find.byTooltip('Filtrer par montant'), findsNothing);
        await tester.tap(categories);
        expect(opened, true);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
