import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/widgets/app_select_field.dart';

void main() {
  for (final width in [320.0, 1200.0]) {
    testWidgets('Adding a choice keeps the draft open at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final form = GlobalKey<FormState>();
      String? selected;
      var created = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => StatefulBuilder(
                    builder: (context, update) => AlertDialog(
                      scrollable: true,
                      title: const Text('Draft'),
                      content: Form(
                        key: form,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const TextField(key: ValueKey('amount')),
                            AppSelectField<String>(
                              label: 'Account',
                              icon: Icons.account_balance_wallet,
                              value: selected,
                              options: [
                                if (created)
                                  const AppSelectOption(
                                    value: 'new',
                                    label: 'New account',
                                  ),
                              ],
                              validator: (value) =>
                                  value == null ? 'Required' : null,
                              onChanged: (value) =>
                                  update(() => selected = value),
                              addLabel: 'Add account',
                              onAdd: () async {
                                final saved = await Navigator.push<bool>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (page) => Scaffold(
                                      body: TextButton(
                                        onPressed: () =>
                                            Navigator.pop(page, true),
                                        child: const Text('Save account'),
                                      ),
                                    ),
                                  ),
                                );
                                if (saved == true && context.mounted) {
                                  update(() => created = true);
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                child: const Text('Open draft'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open draft'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('amount')), '25.50');
      expect(form.currentState!.validate(), false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sélectionner'));
      await tester.pumpAndSettle();
      expect(find.text('Aucun résultat'), findsOneWidget);
      await tester.tap(find.text('Add account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save account'));
      await tester.pumpAndSettle();
      expect(find.text('Draft'), findsOneWidget);
      expect(find.text('25.50'), findsOneWidget);
      expect(selected, isNull);
      await tester.tap(find.text('Sélectionner'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New account'));
      await tester.pumpAndSettle();
      expect(selected, 'new');
      expect(form.currentState!.validate(), true);
      expect(tester.takeException(), isNull);
    });
  }
}
