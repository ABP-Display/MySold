import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/widgets/auth_keyboard.dart';

void main() {
  testWidgets(
    'A second tap reopens a dismissed keyboard without clearing existing text',
    (tester) async {
      final controller = TextEditingController(text: 'Already entered');
      final key = GlobalKey<FormFieldState<String>>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextFormField(
              key: key,
              controller: controller,
              onTapAlwaysCalled: true,
              onTap: () => requestAuthKeyboard(key),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextFormField));
      await tester.pump();
      tester.testTextInput.hide();
      await tester.tap(find.byType(TextFormField));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);
      expect(controller.text, 'Already entered');
      await tester.enterText(find.byType(TextFormField), 'Edited');
      expect(controller.text, 'Edited');
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}
