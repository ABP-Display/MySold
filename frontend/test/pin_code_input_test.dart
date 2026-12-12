import 'package:mysold/widgets/auth_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/widgets/account_autofill_group.dart';
import 'package:mysold/widgets/pin_code_input.dart';

void main() {
  setUp(() => debugNativeAuthInputs = false);
  tearDown(() => debugNativeAuthInputs = null);
  testWidgets('One masked numeric editor drives all six cells', (tester) async {
    final controller = TextEditingController();
    final focus = FocusNode();
    String? submitted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AccountAutofillGroup(
            username: 'demo@example.test',
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: PinCodeInput(
                controller: controller,
                focusNode: focus,
                onSubmitted: (value) => submitted = value,
              ),
            ),
          ),
        ),
      ),
    );
    final editor = find.descendant(
      of: find.byType(PinCodeInput),
      matching: find.byType(TextField),
    );
    final field = tester.widget<TextField>(editor);
    expect(field.obscureText, true);
    expect(field.keyboardType, TextInputType.number);
    expect(field.autofillHints, isNull);
    expect(field.style!.fontSize, greaterThanOrEqualTo(16));
    for (var digit = 0; digit < 6; digit++) {
      expect(find.byKey(ValueKey('pin-cell-$digit')), findsOneWidget);
    }
    await tester.enterText(editor, 'a12 34b56789');
    await tester.pump();
    expect(controller.text, '123456');
    expect(find.text('\u2022'), findsNWidgets(6));
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == '123456',
      ),
      findsNothing,
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(submitted, '123456');
    await tester.enterText(editor, '12');
    await tester.pump();
    expect(find.text('\u2022'), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox());
    // The parent owns these, including when a confirmation is cancelled.
    expect(() => controller.text = '654321', returnsNormally);
    controller.dispose();
    focus.dispose();
  });

  testWidgets('Narrow dialog, large text and keyboard keep six cells visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = TextEditingController();
    final focus = FocusNode();
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              viewInsets: EdgeInsets.only(bottom: 260),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: AlertDialog(
                scrollable: true,
                title: const Text('Confirmation PIN'),
                content: SizedBox(
                  width: 320,
                  child: PinCodeInput(
                    controller: controller,
                    focusNode: focus,
                    errorText: 'PIN incorrect',
                  ),
                ),
                actions: [
                  TextButton(onPressed: () {}, child: const Text('Annuler')),
                  FilledButton(
                    onPressed: () {},
                    child: const Text('Confirmer'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 6; i++) {
        final rect = tester.getRect(find.byKey(ValueKey('pin-cell-$i')));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(320));
      }
      expect(find.text('PIN incorrect'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    focus.dispose();
  });
}
