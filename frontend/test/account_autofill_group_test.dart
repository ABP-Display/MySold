import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/widgets/auth_text_field.dart';
import 'package:mysold/widgets/account_autofill_group.dart';

void main() {
  setUp(() => debugNativeAuthInputs = false);
  tearDown(() => debugNativeAuthInputs = null);
  testWidgets(
    'Verification groups expose no username and cancel credential saving',
    (tester) async {
      final controller = TextEditingController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AccountAutofillGroup(
              username: 'alice@example.test',
              child: authTextFormField(
                controller: controller,
                obscureText: true,
                autofillHints: const [AutofillHints.password],
              ),
            ),
          ),
        ),
      );
      expect(find.byType(AutofillIdentifier), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
      await tester.showKeyboard(find.byType(TextField));
      final message = tester.testTextInput.log.lastWhere(
        (entry) => entry.method == 'TextInput.setClient',
      );
      final config = (message.arguments as List)[1] as Map;
      expect(
        config['autofill'] == null ||
            (config['autofill'] as Map)['enabled'] == false,
        true,
      );
      await tester.pumpWidget(const SizedBox());
      expect(
        tester.testTextInput.log
            .lastWhere(
              (entry) => entry.method == 'TextInput.finishAutofillContext',
            )
            .arguments,
        false,
      );
      controller.dispose();
    },
  );
  testWidgets('Explicit login credentials keep their autofill hints', (
    tester,
  ) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: authTextFormField(
            controller: controller,
            saveCredentials: true,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
          ),
        ),
      ),
    );
    expect(tester.widget<TextField>(find.byType(TextField)).autofillHints, [
      AutofillHints.password,
    ]);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}
