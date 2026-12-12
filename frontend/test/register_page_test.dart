import 'package:mysold/widgets/auth_text_field.dart';
// Browser APIs: flutter test --platform chrome.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/register_page.dart';
import 'package:mysold/services/auth_service.dart';
import 'package:mysold/widgets/legal_acceptance_notice.dart';
import 'package:mysold/widgets/mfa_enrollment.dart';
import 'package:provider/provider.dart';

class _Auth extends AuthService {
  int preparations = 0, completions = 0;
  Map<String, dynamic> profile = {}, finalProfile = {};
  bool? skipped;
  int credentialUpdates = 0;
  @override
  Future<User> updatePendingCredentials(String email, String password) async {
    credentialUpdates++;
    user = User("pending-account", email, registrationPending: true);
    LocalAuth.instance.currentUser = user;
    return user!;
  }

  User? user;
  @override
  User? get currentUser => user;
  @override
  Future<User?> resumeRegistration(String email) async => user;
  @override
  Future<Map<String, dynamic>> registrationProfile() async => {
    'profile': profile,
  };
  @override
  Future<User?> signUp({
    required String email,
    required String password,
    required Map<String, dynamic> additionalData,
  }) async {
    preparations++;
    profile = additionalData;
    user = User('pending-account', email, registrationPending: true);
    LocalAuth.instance.currentUser = user;
    return user;
  }

  @override
  Future<void> completeRegistration({
    Map<String, dynamic>? profile,
    bool skipMfa = false,
    required bool legalAccepted,
  }) async {
    completions++;
    finalProfile = profile ?? {};
    skipped = skipMfa;
    expect(legalAccepted, true);
    // Keep this test on the last page, without mounting unrelated app services.
    throw const ApiException('test-finish', 'Test de la requête finale.');
  }
}

void main() {
  setUp(() => debugNativeAuthInputs = false);
  tearDown(() => debugNativeAuthInputs = null);
  setUp(() {
    AuthDraft.clearAll();
    LocalAuth.instance.currentUser = null;
  });
  tearDown(() {
    AuthDraft.clearAll();
    LocalAuth.instance.currentUser = null;
  });
  Future<void> open(
    WidgetTester tester,
    _Auth auth, {
    Size size = const Size(360, 700),
    double scale = 1,
    MfaRequest? request,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      Provider<AuthService>.value(
        value: auth,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Register(
            mfaRequest:
                request ??
                (path, [body]) async {
                  if (path == 'auth/mfa') return {'enabled': false};
                  if (path.endsWith('/setup'))
                    return {
                      'secret': 'JBSWY3DPEHPK3PXP',
                      'uri':
                          'otpauth://totp/MySold:test?secret=JBSWY3DPEHPK3PXP',
                    };
                  return {
                    'ok': true,
                    'recovery_codes': ['TEST-ONLY-RECOVERY'],
                  };
                },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final finder = label == 'Retour' && find.text(label).evaluate().isEmpty
        ? find.byTooltip(label)
        : find.text(label);
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> profile(WidgetTester tester) async {
    final fields = find.byType(TextFormField);
    for (final entry in [
      'Martin',
      'Alice',
      'alice@example.test',
      '0612345678',
    ].indexed) {
      await tester.enterText(fields.at(entry.$1), entry.$2);
    }
    await tap(tester, 'Continuer');
  }

  Future<void> password(WidgetTester tester) async {
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'MySold-Test-123!',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'MySold-Test-123!',
    );
    await tap(tester, 'Continuer');
  }

  void noLegalOrFinal() {
    expect(find.byType(LegalAcceptanceNotice), findsNothing);
    expect(find.text('CGU'), findsNothing);
    expect(find.text('Politique de confidentialité'), findsNothing);
    expect(find.text('Créer mon compte'), findsNothing);
  }

  for (final size in [
    const Size(320, 640),
    const Size(768, 700),
    const Size(1440, 900),
  ]) {
    testWidgets('Five requested steps at $size finalize only after the PIN', (
      tester,
    ) async {
      final auth = _Auth();
      await open(tester, auth, size: size);
      expect(find.text('À votre image'), findsOneWidget);
      noLegalOrFinal();
      expect(find.byType(TextFormField), findsNothing);
      await tap(tester, 'Continuer');
      expect(find.text('Faisons connaissance'), findsOneWidget);
      noLegalOrFinal();
      await profile(tester);
      expect(find.text('Protégez votre espace'), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(2));
      noLegalOrFinal();
      await password(tester);
      expect(auth.preparations, 1);
      expect(auth.completions, 0);
      expect(auth.profile.containsKey('pin'), isFalse);
      expect(find.text('Double authentification'), findsOneWidget);
      noLegalOrFinal();
      expect(find.byKey(const ValueKey('mfa-qr')), findsOneWidget);
      expect(
        find.textContaining('Sans A2F, votre compte est moins protégé'),
        findsOneWidget,
      );
      await tap(tester, 'Passer');
      expect(find.text('PIN et sécurité'), findsOneWidget);
      expect(find.byType(TextFormField), findsOneWidget);
      expect(find.byType(LegalAcceptanceNotice), findsOneWidget);
      expect(find.text('CGU'), findsOneWidget);
      expect(find.text('Confidentialité'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('accept-registration-policies')),
      );
      if (!tester
          .widget<Checkbox>(
            find.byKey(const ValueKey('accept-registration-policies')),
          )
          .value!) {
        await tester.tap(
          find.byKey(const ValueKey('accept-registration-policies')),
        );
        await tester.pumpAndSettle();
      }
      await tap(tester, 'Créer mon compte');
      expect(auth.completions, 0);
      await tester.enterText(find.byType(TextFormField), '123456');
      await tester.ensureVisible(
        find.byKey(const ValueKey('accept-registration-policies')),
      );
      if (!tester
          .widget<Checkbox>(
            find.byKey(const ValueKey('accept-registration-policies')),
          )
          .value!) {
        await tester.tap(
          find.byKey(const ValueKey('accept-registration-policies')),
        );
        await tester.pumpAndSettle();
      }
      await tap(tester, 'Créer mon compte');
      expect(auth.completions, 1);
      expect(auth.skipped, isTrue);
      expect(auth.finalProfile['pin'], matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Policies must be checked to create the account and acceptance survives reload',
    (tester) async {
      final auth = _Auth();
      await open(tester, auth);
      await tap(tester, 'Continuer');
      await profile(tester);
      await password(tester);
      await tap(tester, 'Passer');
      await tester.enterText(find.byType(TextFormField), '123456');
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byKey(const ValueKey('signup-pin-policy')),
            )
            .initialValue,
        'always',
      );
      expect(
        tester
            .widget<DropdownButtonFormField<int>>(
              find.byKey(const ValueKey('signup-pin-delay')),
            )
            .initialValue,
        5,
      );
      FilledButton create() => tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Créer mon compte'),
      );
      final checkbox = find.byKey(
        const ValueKey('accept-registration-policies'),
      );
      expect(create().onPressed, isNull);
      expect(auth.completions, 0);
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
      expect(create().onPressed, isNotNull);
      expect(AuthDraft.read('register')['legalAccepted'], true);
      await tester.pumpWidget(const SizedBox());
      await open(tester, auth);
      expect(tester.widget<Checkbox>(checkbox).value, true);
      expect(create().onPressed, isNotNull);
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
      expect(create().onPressed, isNull);
      expect(auth.completions, 0);
    },
  );

  testWidgets('Theme and language change immediately on the first step', (
    tester,
  ) async {
    await open(tester, _Auth());
    await tester.tap(find.byKey(const ValueKey('signup-theme')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clair').last);
    await tester.pumpAndSettle();
    expect(
      Theme.of(
        tester.element(find.byKey(const ValueKey('signup-theme'))),
      ).brightness,
      Brightness.light,
    );
    await tester.tap(find.byKey(const ValueKey('signup-language')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    expect(find.text('Continuer'), findsNothing);
    expect(find.text('Continue'), findsOneWidget);
    expect(
      Localizations.localeOf(
        tester.element(find.byKey(const ValueKey('signup-theme'))),
      ).languageCode,
      'en',
    );
    expect(AuthDraft.read('register')['theme'], 'Clair');
    expect(AuthDraft.read('register')['language'], 'en');
  });

  testWidgets(
    'Password fields keep visibility controls and twelve-character criteria',
    (tester) async {
      await open(tester, _Auth());
      await tap(tester, 'Continuer');
      await profile(tester);
      expect(find.byTooltip('Coller'), findsNothing);
      expect(find.byIcon(Icons.content_paste_outlined), findsNothing);
      await tester.enterText(find.byType(TextFormField).first, 'Valid-test1!');
      await tester.pump();
      expect(find.byIcon(Icons.check_circle), findsNWidgets(5));
      expect(find.text('5/5'), findsOneWidget);
      expect(find.text('De 12 à 256 caractères'), findsOneWidget);
    },
  );

  testWidgets(
    'MFA return keeps the account and renews the token on the next visit',
    (tester) async {
      final auth = _Auth();
      var setups = 0;
      await open(
        tester,
        auth,
        request: (path, [body]) async {
          if (path == 'auth/mfa') return {'enabled': false};
          setups++;
          if (setups == 2) expect(body!['restart'], true);
          return {
            'secret': setups == 1 ? 'FIRST-TOKEN' : 'SECOND-TOKEN',
            'uri': 'otpauth://totp/MySold:test?secret=JBSWY3DPEHPK3PXP',
          };
        },
      );
      await tap(tester, 'Continuer');
      await profile(tester);
      await password(tester);
      expect(find.text('Recommencer la configuration'), findsNothing);
      expect(find.text('FIRST-TOKEN'), findsOneWidget);
      await tap(tester, 'Retour');
      expect(find.text('Protégez votre espace'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(0), 'Valid-test1!');
      await tester.enterText(find.byType(TextFormField).at(1), 'Valid-test1!');
      await tap(tester, 'Continuer');
      expect(auth.preparations, 1);
      expect(auth.credentialUpdates, 1);
      expect(setups, 2);
      expect(find.text('SECOND-TOKEN'), findsOneWidget);
      expect(find.text('FIRST-TOKEN'), findsNothing);
    },
  );

  testWidgets('MFA activation leads to PIN without creating the account', (
    tester,
  ) async {
    final auth = _Auth();
    await open(tester, auth);
    await tap(tester, 'Continuer');
    await profile(tester);
    await password(tester);
    await tester.enterText(
      find.byKey(const ValueKey('enrollment-mfa-code')),
      '123456',
    );
    await tap(tester, 'Activer la 2FA');
    await tap(tester, 'J’ai sauvegardé mes codes');
    await tap(tester, 'Continuer');
    expect(find.text('PIN et sécurité'), findsOneWidget);
    expect(auth.completions, 0);
    await tester.enterText(find.byType(TextFormField), '123456');
    await tester.ensureVisible(
      find.byKey(const ValueKey('accept-registration-policies')),
    );
    if (!tester
        .widget<Checkbox>(
          find.byKey(const ValueKey('accept-registration-policies')),
        )
        .value!) {
      await tester.tap(
        find.byKey(const ValueKey('accept-registration-policies')),
      );
      await tester.pumpAndSettle();
    }
    await tap(tester, 'Créer mon compte');
    expect(auth.skipped, isFalse);
  });

  testWidgets(
    'Final step, PIN and lock delay survive app switching and remounting',
    (tester) async {
      final auth = _Auth();
      await open(tester, auth);
      await tap(tester, 'Continuer');
      await profile(tester);
      await password(tester);
      await tap(tester, 'Passer');
      await tester.enterText(find.byType(TextFormField), '123456');
      await tester.ensureVisible(
        find.byKey(const ValueKey('signup-pin-policy')),
      );
      await tester.tap(find.byKey(const ValueKey('signup-pin-policy')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Toujours').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('signup-pin-delay')),
      );
      await tester.tap(find.byKey(const ValueKey('signup-pin-delay')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apres 15 minutes').last);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
      await open(tester, auth);
      expect(find.text('PIN et sécurité'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        '123456',
      );
      expect(
        tester
            .widget<DropdownButtonFormField<int>>(
              find.byKey(const ValueKey('signup-pin-delay')),
            )
            .initialValue,
        15,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('signup-pin-policy')),
      );
      await tester.tap(find.byKey(const ValueKey('signup-pin-policy')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jamais').last);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await open(tester, auth);
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byKey(const ValueKey('signup-pin-policy')),
            )
            .initialValue,
        'never',
      );
      expect(find.byKey(const ValueKey('signup-pin-delay')), findsNothing);
      await tap(tester, 'Retour');
      noLegalOrFinal();
      expect(find.text('Double authentification'), findsOneWidget);
    },
  );

  testWidgets('Large text and a short viewport keep forms scrollable', (
    tester,
  ) async {
    await open(tester, _Auth(), size: const Size(320, 400), scale: 2);
    expect(tester.takeException(), isNull);
    await tap(tester, 'Continuer');
    await tap(tester, 'Continuer');
    expect(find.text('Ce champ est requis.'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'All five steps fit a short mobile viewport with double text size',
    (tester) async {
      final auth = _Auth();
      await open(tester, auth, size: const Size(320, 400), scale: 2);
      await tap(tester, 'Continuer');
      await profile(tester);
      await password(tester);
      await tap(tester, 'Passer');
      await tester.enterText(find.byType(TextFormField), '123456');
      await tester.ensureVisible(
        find.byKey(const ValueKey('accept-registration-policies')),
      );
      if (!tester
          .widget<Checkbox>(
            find.byKey(const ValueKey('accept-registration-policies')),
          )
          .value!) {
        await tester.tap(
          find.byKey(const ValueKey('accept-registration-policies')),
        );
        await tester.pumpAndSettle();
      }
      await tap(tester, 'Créer mon compte');
      expect(auth.completions, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
