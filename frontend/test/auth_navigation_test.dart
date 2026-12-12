import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/login_page.dart';
import 'package:mysold/register_page.dart';
import 'package:mysold/screens/settings/theme_settings.dart';
import 'package:mysold/widgets/auth_text_field.dart';

void main() {
  setUp(() {
    debugNativeAuthInputs = false;
    AuthDraft.clearAll();
    LocalAuth.instance.currentUser = null;
  });
  tearDown(() {
    debugNativeAuthInputs = null;
    AuthDraft.clearAll();
    LocalAuth.instance.currentUser = null;
  });
  for (final name in ['Sombre', 'Ocean']) {
    testWidgets(
      'Login to $name registration never exposes an empty route frame',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        AuthDraft.write('register', {
          'schema': 2,
          'step': 0,
          'theme': name,
          'language': 'fr',
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppThemes.light,
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const LoginPage(),
          ),
        );
        await tester.pumpAndSettle();
        final create = find.text(
          const AppLocalizations(Locale('en')).t('Creer un compte'),
        );
        await tester.ensureVisible(create);
        await tester.tap(create);
        final background = AppThemes.themeFor(name).scaffoldBackgroundColor;
        for (var frame = 0; frame < 5; frame++) {
          await tester.pump(Duration(milliseconds: frame == 0 ? 0 : 16));
          final surfaces = find.byWidgetPredicate(
            (widget) =>
                widget is ColoredBox && widget.color == background ||
                widget is Material && widget.color == background,
          );
          final viewport = const Rect.fromLTWH(1, 1, 388, 842);
          final painted = surfaces.evaluate().any((element) {
            final rect = tester.getRect(
              find.byElementPredicate((candidate) => candidate == element),
            );
            return rect.contains(viewport.topLeft) &&
                rect.contains(viewport.bottomRight);
          });
          expect(
            painted,
            true,
            reason:
                'Frame $frame must be covered by the registration theme while translations load.',
          );
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        expect(find.byType(Register), findsOneWidget);
        expect(find.byKey(const ValueKey('signup-theme')), findsOneWidget);
      },
    );
  }
  for (final name in ['Sombre', 'Clair', 'Ocean']) {
    testWidgets(
      'Return from $name registration immediately paints the default dark login',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        AuthDraft.write('register', {
          'schema': 2,
          'step': 0,
          'theme': name,
          'language': 'fr',
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppThemes.light,
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const Register(),
          ),
        );
        await tester.pumpAndSettle();
        final signIn = find.text(
          const AppLocalizations(Locale('fr')).t('Se connecter'),
        );
        await tester.ensureVisible(signIn);
        await tester.tap(signIn);
        for (var frame = 0; frame < 5; frame++) {
          await tester.pump(Duration(milliseconds: frame == 0 ? 0 : 16));
          final surfaces = find.byWidgetPredicate(
            (widget) =>
                widget is ColoredBox &&
                    widget.color == AppThemes.dark.scaffoldBackgroundColor ||
                widget is Material &&
                    widget.color == AppThemes.dark.scaffoldBackgroundColor,
          );
          final painted = surfaces.evaluate().any((element) {
            final rect = tester.getRect(
              find.byElementPredicate((candidate) => candidate == element),
            );
            return rect.contains(const Offset(1, 1)) &&
                rect.contains(const Offset(389, 843));
          });
          expect(
            painted,
            true,
            reason:
                'Return frame $frame must not expose the cached light account theme.',
          );
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        expect(find.byType(LoginPage), findsOneWidget);
        expect(
          Theme.of(
            tester.element(find.byType(TextFormField).first),
          ).colorScheme,
          AppThemes.dark.colorScheme,
        );
        expect(AuthDraft.read('register')['theme'], name);
      },
    );
  }
}
