import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/widgets/auth_step_actions.dart';

void main() {
  for (final width in [240.0, 520.0]) {
    testWidgets('Back and next keep the requested 1:4 ratio at $width', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: AuthStepActions(
                  label: 'Créer mon compte',
                  onNext: () {},
                  showBack: true,
                  onBack: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final back = tester.getRect(find.byType(OutlinedButton));
      final next = tester.getRect(find.byType(FilledButton));
      expect(next.width / back.width, closeTo(4, .001));
      expect(next.center.dy, closeTo(back.center.dy, .001));
      expect(find.byTooltip('Retour'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
