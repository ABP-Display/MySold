import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/screens/settings/display_preferences.dart';
import 'package:mysold/widgets/display_scale.dart';
import 'package:mysold/widgets/app_select_field.dart';
import 'package:mysold/widgets/app_design.dart';
import 'package:mysold/widgets/settings/settings_overview.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'Five positions persist independently and invalid values are bounded',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = DisplayPreferences();
      await settings.load();
      expect(settings.interfaceLevel, 2);
      expect(settings.fontLevel, 2);
      await Future.wait([
        settings.setLevel(0, font: true),
        settings.setLevel(4, font: false),
        settings.setLevel(3, font: true),
      ]);
      final restored = DisplayPreferences();
      await restored.load();
      expect(restored.interfaceLevel, 4);
      expect(restored.fontLevel, 3);
      await restored.setLevel(100, font: true);
      expect(restored.fontLevel, 4);
      settings.dispose();
      restored.dispose();
    },
  );

  testWidgets(
    'Small screens reflow metrics and keep controls reachable at every size',
    (tester) async {
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var selections = 0;
      for (final ui in DisplayPreferences.interfaceFactors) {
        for (final font in DisplayPreferences.fontFactors) {
          await tester.pumpWidget(
            MaterialApp(
              builder: (_, child) => DisplayScale(
                interfaceFactor: ui,
                fontFactor: font,
                child: child!,
              ),
              home: Scaffold(
                body: ListView(
                  key: ValueKey('$ui-$font'),
                  padding: const EdgeInsets.all(16),
                  children: [
                    AppMetricGrid(
                      equalHeight: true,
                      children: [
                        for (final label in [
                          'Revenus annuels',
                          'Dépenses annuelles',
                          'Investissements annuels',
                          'Reste disponible',
                        ])
                          AppMetricCard(
                            label: label,
                            value: '1 234 567,89 €',
                            icon: Icons.wallet,
                            color: Colors.green,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    AppSelectField<String>(
                      label: 'Compte',
                      value: 'a',
                      icon: Icons.wallet,
                      options: [
                        AppSelectOption(
                          value: 'a',
                          label: 'COMPTE COURANT',
                          subtitleBuilder: (_) =>
                              const Text('Solde actuel : 1 234,56 €'),
                        ),
                      ],
                      onChanged: (_) => selections++,
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final heights = tester
              .widgetList<SizedBox>(find.byType(SizedBox))
              .where((box) => box.child is AppMetricCard)
              .map((box) => box.height)
              .toSet();
          expect(heights.length, 1);
          await tester.scrollUntilVisible(
            find.byType(AppSelectField<String>),
            160,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.byType(AppSelectField<String>));
          await tester.pumpAndSettle();
          expect(find.text('Solde actuel : 1 234,56 €'), findsNWidgets(2));
          await tester.tap(find.text('COMPTE COURANT').last);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }
      expect(selections, 25);
    },
  );

  testWidgets(
    'Font and interface factors are independent and insets stay correct',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final ui in DisplayPreferences.interfaceFactors) {
        for (final font in DisplayPreferences.fontFactors) {
          late MediaQueryData observed;
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(viewInsets: const EdgeInsets.only(bottom: 260)),
                child: DisplayScale(
                  interfaceFactor: ui,
                  fontFactor: font,
                  child: child!,
                ),
              ),
              home: Builder(
                builder: (context) {
                  observed = MediaQuery.of(context);
                  return const Scaffold(
                    body: AdvancedPreferencesContent(
                      hideAmounts: false,
                      shakeEnabled: false,
                      requestingMotion: false,
                      onHideAmounts: null,
                      onShake: null,
                    ),
                  );
                },
              ),
            ),
          );
          await tester.pump();
          expect(observed.size.width * ui, closeTo(390, .001));
          expect(observed.viewInsets.bottom * ui, closeTo(260, .001));
          expect(observed.textScaler.scale(16) * ui, closeTo(16 * font, .001));
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
