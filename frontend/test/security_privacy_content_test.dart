import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/screens/settings/theme_settings.dart';
import 'package:mysold/widgets/settings/security_privacy_content.dart';

void main() {
  testWidgets(
    'Three sections stay readable and every action works on narrow and wide layouts',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final (width, scale, theme) in [
        (390.0, 1.0, AppThemes.light),
        (320.0, 2.0, AppThemes.ocean),
        (1280.0, 1.0, AppThemes.dark),
      ]) {
        tester.view.physicalSize = Size(width, 900);
        final taps = <String>[];
        VoidCallback action(String name) =>
            () => taps.add(name);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 900),
                textScaler: TextScaler.linear(scale),
              ),
              child: Scaffold(
                body: SecurityPrivacyContent(
                  email: 'long.email.address.for.mobile@example.test',
                  pinSummary: 'Toujours · Après 5 minutes',
                  mfaEnabled: true,
                  onPassword: action('Mot de passe'),
                  onPin: action('PIN et verrouillage'),
                  onMfa: action('Authentification à deux facteurs'),
                  onEmail: action('E-mail de connexion'),
                  onTerms: action('Conditions générales d’utilisation'),
                  onPrivacy: action('Politique de confidentialité'),
                  onCookies: action('Politique des cookies'),
                  onNotices: action('Mentions légales'),
                  onExport: action('Exporter mes données'),
                  onImport: action('Importer mes données'),
                  onDelete: action('Supprimer mon compte'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final section in [
          'Sécurisation du compte',
          'Documents légaux',
          'Mes données',
        ]) {
          await tester.scrollUntilVisible(find.text(section), 250);
          expect(find.text(section), findsOneWidget);
        }
        await tester.drag(find.byType(ListView), const Offset(0, 10000));
        await tester.pumpAndSettle();
        final names = [
          'Mot de passe',
          'PIN et verrouillage',
          'Authentification à deux facteurs',
          'E-mail de connexion',
          'Conditions générales d’utilisation',
          'Politique de confidentialité',
          'Politique des cookies',
          'Mentions légales',
          'Exporter mes données',
          'Importer mes données',
          'Supprimer mon compte',
        ];
        for (final name in names) {
          final title = find.text(name);
          await tester.scrollUntilVisible(title, 250);
          await tester.pumpAndSettle();
          await tester.tap(title);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '$width / $scale / $name',
          );
        }
        expect(taps, names);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
