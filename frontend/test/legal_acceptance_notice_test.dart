import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/widgets/legal_acceptance_notice.dart';

void main() {
  testWidgets(
    'The label and checkbox toggle acceptance once, while disabled controls stay unchanged',
    (tester) async {
      var accepted = false;
      var enabled = true;
      var changes = 0;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: StatefulBuilder(
                builder: (context, setState) {
                  update = setState;
                  return LegalAcceptanceNotice(
                    value: accepted,
                    enabled: enabled,
                    onChanged: (value) {
                      changes++;
                      setState(() => accepted = value);
                    },
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('J’accepte les CGU et les politiques ci-dessous.'),
      );
      await tester.pumpAndSettle();
      expect(accepted, true);
      expect(changes, 1);
      await tester.tap(
        find.byKey(const ValueKey('accept-registration-policies')),
      );
      await tester.pumpAndSettle();
      expect(accepted, false);
      expect(changes, 2);
      update(() => enabled = false);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('J’accepte les CGU et les politiques ci-dessous.'),
      );
      await tester.pumpAndSettle();
      expect(changes, 2);
      expect(find.text('CGU'), findsOneWidget);
      expect(find.text('Confidentialité'), findsOneWidget);
      expect(find.text('Cookies'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
