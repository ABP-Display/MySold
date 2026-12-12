import 'package:mysold/widgets/auth_text_field.dart';
// Browser-only API imports: flutter test --platform chrome.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/widgets/auth_layout.dart';
import 'package:mysold/widgets/mfa_enrollment.dart';
import 'package:mysold/widgets/totp_qr_code.dart';

const secret = 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP';
const uri =
    'otpauth://totp/MySold:alice@example.test?secret=$secret&issuer=MySold';
final recoveryCodes = List.generate(10, (i) => 'ABCDE-12345-ABCDE-1234$i');

void main() {
  setUp(() => debugNativeAuthInputs = false);
  tearDown(() => debugNativeAuthInputs = null);
  setUp(AuthDraft.clearAll);
  Future<void> open(
    WidgetTester tester, {
    required MfaRequest request,
    Size size = const Size(360, 640),
    double scale = 1,
    VoidCallback? onEnabled,
    Future<void> Function()? onFinished,
    String? draftKey,
    bool requiredEnrollment = false,
    String password = 'MySold-Test-123!',
    VoidCallback? onReset,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: AuthScaffold(
          formBuilder: (context, compact) => Padding(
            padding: const EdgeInsets.all(22),
            child: MfaEnrollment(
              draftKey: draftKey,
              requiredEnrollment: requiredEnrollment,
              password: password,
              onBack: requiredEnrollment ? null : () {},
              onReset: onReset,
              request: request,
              onEnabled: onEnabled ?? () {},
              onFinished: onFinished ?? () async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final finder = find.text(label);
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Mandatory enrollment restores the key and typed code, and its icon copies the key',
    (tester) async {
      var setups = 0;
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData')
            copied = (call.arguments as Map)['text'] as String;
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      Future<Map<String, dynamic>> request(
        String path, [
        Map<String, dynamic>? body,
      ]) async {
        if (path == 'auth/mfa') return {'enabled': false};
        setups++;
        return {'secret': secret, 'uri': uri};
      }

      await open(
        tester,
        request: request,
        draftKey: 'pending-account',
        requiredEnrollment: true,
      );
      await tester.enterText(
        find.byKey(const ValueKey('enrollment-mfa-code')),
        '123',
      );
      await tester.pumpWidget(const SizedBox());
      await open(
        tester,
        request: request,
        draftKey: 'pending-account',
        requiredEnrollment: true,
      );
      expect(setups, 1);
      expect(find.text(secret), findsOneWidget);
      expect(find.text('123'), findsOneWidget);
      expect(find.text('Passer'), findsNothing);
      await tester.ensureVisible(find.byTooltip('Copier la clé'));
      await tester.tap(find.byTooltip('Copier la clé'));
      await tester.pumpAndSettle();
      expect(copied, secret);
      expect(find.text('Clé copiée'), findsOneWidget);
      expect(find.byKey(const ValueKey('mfa-secret-field')), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    },
  );

  testWidgets(
    'Backgrounding preserves the fallback password, key and partial code without another setup',
    (tester) async {
      var setups = 0;
      Future<Map<String, dynamic>> request(
        String path, [
        Map<String, dynamic>? body,
      ]) async {
        if (path == 'auth/mfa') return {'enabled': false};
        setups++;
        return {'secret': secret, 'uri': uri};
      }

      await open(
        tester,
        request: request,
        draftKey: 'fallback-account',
        requiredEnrollment: true,
        password: '',
      );
      await tester.enterText(
        find.byType(TextFormField),
        'Example-password-123!',
      );
      await tap(tester, 'Réessayer');
      await tester.enterText(
        find.byKey(const ValueKey('enrollment-mfa-code')),
        '123',
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(AuthDraft.read('mfa')['code'], '123');
      expect(AuthDraft.read('mfa')['password'], 'Example-password-123!');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
      await open(
        tester,
        request: request,
        draftKey: 'fallback-account',
        requiredEnrollment: true,
        password: '',
      );
      expect(setups, 1);
      expect(find.text(secret), findsOneWidget);
      expect(find.text('123'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Mot de passe'),
            )
            .controller!
            .text,
        'Example-password-123!',
      );
    },
  );

  for (final (size, scale) in [
    (const Size(320, 400), 2.0),
    (const Size(360, 640), 1.0),
    (const Size(768, 700), 1.0),
    (const Size(1440, 900), 1.0),
  ]) {
    testWidgets('QR, manual key and recovery codes fit $size at $scale', (
      tester,
    ) async {
      var enabled = 0;
      var finished = 0;
      var verified = 0;
      await open(
        tester,
        size: size,
        scale: scale,
        onEnabled: () => enabled++,
        onFinished: () async {
          finished++;
        },
        request: (path, [body]) async {
          if (path.endsWith('/setup')) return {'secret': secret, 'uri': uri};
          expect(body!['password'], 'MySold-Test-123!');
          expect(body['code'], '123456');
          verified++;
          return {'ok': true, 'recovery_codes': recoveryCodes};
        },
      );
      expect(find.byType(TotpQrCode), findsOneWidget);
      expect(find.text(secret), findsOneWidget);
      expect(enabled, 0);
      expect(tester.takeException(), isNull);
      await tester.enterText(
        find.byKey(const ValueKey('enrollment-mfa-code')),
        '123456',
      );
      await tap(tester, 'Activer la 2FA');
      expect(verified, 1);
      expect(enabled, 1);
      expect(finished, 0);
      expect(
        find.text('La double authentification est activée.'),
        findsOneWidget,
      );
      expect(find.text(secret), findsNothing);
      expect(find.text('Passer'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Accéder à mon espace'),
            )
            .onPressed,
        isNull,
      );
      await tap(tester, 'J’ai sauvegardé mes codes');
      await tap(tester, 'Accéder à mon espace');
      expect(finished, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Returning from recovery codes warns, can be cancelled and reconfigures MFA',
    (tester) async {
      var resets = 0, resetNotifications = 0, activations = 0;
      const newSecret = 'KRUGS4ZANFZSAYJAORSXG5A';
      final newCodes = recoveryCodes.map((code) => 'NEW-$code').toList();
      await open(
        tester,
        onReset: () => resetNotifications++,
        request: (path, [body]) async {
          if (path.endsWith('/setup')) return {'secret': secret, 'uri': uri};
          if (path == 'auth/registration/mfa/restart') {
            resets++;
            expect(body!['password'], 'MySold-Test-123!');
            return {
              'secret': newSecret,
              'uri': uri.replaceAll(secret, newSecret),
            };
          }
          activations++;
          return {
            'ok': true,
            'recovery_codes': activations == 1 ? recoveryCodes : newCodes,
          };
        },
      );
      await tester.enterText(
        find.byKey(const ValueKey('enrollment-mfa-code')),
        '123456',
      );
      await tap(tester, 'Activer la 2FA');
      Future<void> back() async {
        final finder = find.byTooltip('Retour');
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await back();
      expect(
        find.textContaining('codes de secours seront invalidés'),
        findsOneWidget,
      );
      await tap(tester, 'Annuler');
      expect(resets, 0);
      expect(find.byKey(const ValueKey('mfa-recovery-codes')), findsOneWidget);
      await back();
      await tap(tester, 'Reconfigurer l’A2F');
      expect(resets, 1);
      expect(resetNotifications, 1);
      expect(find.text(newSecret), findsOneWidget);
      expect(find.byKey(const ValueKey('mfa-recovery-codes')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('enrollment-mfa-code')),
        '654321',
      );
      await tap(tester, 'Activer la 2FA');
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const ValueKey('mfa-recovery-codes')),
            )
            .data,
        newCodes.join('\n'),
      );
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        false,
      );
    },
  );

  testWidgets(
    'A lost reset response blocks completion and can be retried after reload',
    (tester) async {
      var resets = 0, finished = 0;
      Future<Map<String, dynamic>> request(
        String path, [
        Map<String, dynamic>? body,
      ]) async {
        if (path == 'auth/mfa') return {'enabled': false};
        if (path.endsWith('/setup')) return {'secret': secret, 'uri': uri};
        if (path == 'auth/registration/mfa/restart') {
          resets++;
          if (resets == 1) throw Exception('response lost');
          return {'secret': secret, 'uri': uri};
        }
        return {'ok': true, 'recovery_codes': recoveryCodes};
      }

      Future<void> mount() => open(
        tester,
        request: request,
        draftKey: 'pending-reset',
        onReset: () {},
        onFinished: () async {
          finished++;
        },
      );
      await mount();
      await tester.enterText(
        find.byKey(const ValueKey('enrollment-mfa-code')),
        '123456',
      );
      await tap(tester, 'Activer la 2FA');
      await tester.ensureVisible(find.byTooltip('Retour'));
      await tester.tap(find.byTooltip('Retour'));
      await tester.pumpAndSettle();
      await tap(tester, 'Reconfigurer l’A2F');
      expect(AuthDraft.read('mfa')['resetUncertain'], true);
      expect(find.byKey(const ValueKey('mfa-recovery-codes')), findsNothing);
      expect(finished, 0);
      await tester.pumpWidget(const SizedBox());
      await mount();
      expect(find.text('Accéder à mon espace'), findsNothing);
      await tap(tester, 'Réessayer');
      await tap(tester, 'Reconfigurer l’A2F');
      expect(resets, 2);
      expect(AuthDraft.read('mfa')['resetUncertain'], false);
      expect(find.byKey(const ValueKey('mfa-qr')), findsOneWidget);
      expect(finished, 0);
    },
  );

  testWidgets('An incorrect or incomplete code never enables MFA', (
    tester,
  ) async {
    var attempts = 0;
    var enabled = false;
    var finished = false;
    await open(
      tester,
      onEnabled: () => enabled = true,
      onFinished: () async {
        finished = true;
      },
      request: (path, [body]) async {
        if (path.endsWith('/setup')) return {'secret': secret, 'uri': uri};
        attempts++;
        throw const ApiException('invalid-mfa', 'Code incorrect.');
      },
    );
    await tap(tester, 'Activer la 2FA');
    expect(attempts, 0);
    await tester.enterText(
      find.byKey(const ValueKey('enrollment-mfa-code')),
      '999999',
    );
    await tap(tester, 'Activer la 2FA');
    expect(attempts, 1);
    expect(enabled, false);
    expect(find.text('Code incorrect.'), findsOneWidget);
    await tap(tester, 'Passer');
    expect(finished, true);
  });

  testWidgets('Setup failure can be skipped without enabling MFA', (
    tester,
  ) async {
    var finished = false;
    await open(
      tester,
      onFinished: () async {
        finished = true;
      },
      request: (_, [body]) async => throw Exception('offline'),
    );
    expect(find.text('Réessayer'), findsOneWidget);
    await tap(tester, 'Passer');
    expect(finished, true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Skipping is available while the optional QR is loading', (
    tester,
  ) async {
    final pending = Completer<Map<String, dynamic>>();
    var finished = false;
    // No pumpAndSettle while the loading indicator animates.
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AuthScaffold(
          formBuilder: (_, compact) => MfaEnrollment(
            password: 'password',
            onEnabled: () {},
            onFinished: () async {
              finished = true;
            },
            request: (_, [body]) => pending.future,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Passer'));
    await tester.tap(find.text('Passer'));
    await tester.pump();
    expect(finished, true);
    await tester.pumpWidget(const SizedBox());
    pending.complete({'secret': secret, 'uri': uri});
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('A lost activation response is reconciled before leaving', (
    tester,
  ) async {
    var enabled = false;
    var canReachServer = false;
    await open(
      tester,
      onEnabled: () => enabled = true,
      request: (path, [body]) async {
        if (path.endsWith('/setup')) return {'secret': secret, 'uri': uri};
        if (path == 'auth/mfa' && canReachServer) return {'enabled': true};
        throw Exception('response lost');
      },
    );
    await tester.enterText(
      find.byKey(const ValueKey('enrollment-mfa-code')),
      '123456',
    );
    await tap(tester, 'Activer la 2FA');
    expect(enabled, false);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Passer'))
          .onPressed,
      isNull,
    );
    canReachServer = true;
    await tap(tester, 'Vérifier l’activation');
    expect(enabled, true);
    expect(
      find.text('La double authentification est activée.'),
      findsOneWidget,
    );
    expect(find.text('Passer'), findsNothing);
  });
}
