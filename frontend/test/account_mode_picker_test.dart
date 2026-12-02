import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/widgets/account_mode_picker.dart';

void main() {
  testWidgets('Only one mode can be active, including on a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var mode = AccountMode.classic;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AccountModePicker(
              value: mode,
              onChanged: (value) => setState(() => mode = value),
            ),
          ),
        ),
      ),
    );

    for (final choice in [
      AccountMode.classic,
      AccountMode.investment,
      AccountMode.shared,
      AccountMode.classic,
    ]) {
      final tile = find.byKey(ValueKey(choice));
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      expect(
        tester
            .widgetList<SwitchListTile>(find.byType(SwitchListTile))
            .where((tile) => tile.value)
            .length,
        1,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('An existing personal account cannot switch to shared', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AccountModePicker(
            value: AccountMode.investment,
            includeShared: false,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    expect(find.byType(SwitchListTile), findsNWidgets(2));
    expect(find.byKey(const ValueKey(AccountMode.shared)), findsNothing);
  });
}
