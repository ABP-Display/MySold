import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/enterPinPage.dart';
import 'package:mysold/screens/settings/theme_settings.dart';
import 'package:mysold/widgets/auth_layout.dart';

void main() {
  testWidgets('PIN unlock follows every account theme and theme changes', (
    tester,
  ) async {
    LocalAuth.instance.currentUser = null;
    for (final theme in AppThemes.themes.values) {
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: const EnterPinPage()),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final pinContext = tester.element(find.byType(Scaffold));
      expect(Theme.of(pinContext).brightness, theme.brightness);
      expect(Theme.of(pinContext).colorScheme, theme.colorScheme);
      final card = tester
          .widgetList<Container>(find.byType(Container))
          .firstWhere(
            (widget) =>
                widget.decoration is BoxDecoration &&
                widget.padding == const EdgeInsets.all(24),
          );
      expect(
        (card.decoration! as BoxDecoration).color,
        theme.colorScheme.surface,
      );
      final headerContext = tester.element(find.byType(AuthPinHeader));
      expect(
        Theme.of(headerContext).colorScheme.primary,
        theme.colorScheme.primary,
      );
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
  });
}
