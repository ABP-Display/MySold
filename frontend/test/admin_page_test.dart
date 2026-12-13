import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/screens/admin/admin_page.dart';
import 'package:mysold/screens/settings/theme_settings.dart';
import 'package:mysold/widgets/auth_text_field.dart';
import 'package:mysold/widgets/mfa_enrollment.dart';

class _Server {
  bool signedIn = true, mustChange = false;
  bool mfaEnabled = true, recoveryRequired = false;
  int overviewCalls = 0, passwordChanges = 0, resets = 0;
  final calls = <String>[];
  final row = <String, dynamic>{
    'id': 'user-1',
    'email': 'alice@example.test',
    'createdAt': '2026-12-01T10:00:00Z',
    'lastLoginAt': '2026-12-12T10:00:00Z',
    'registrationComplete': true,
    'mfaEnabled': true,
    'sessions': 2,
    'sharedAccounts': 1,
    'documents': 50,
    'accounts': 3,
    'transactions': 42,
    'investments': 2,
    'storageBytes': 4096,
    'temporaryPassword': false,
  };
  Future<Map<String, dynamic>> request(
    String path, [
    Map<String, dynamic>? data,
  ]) async {
    calls.add(path);
    final uri = Uri.parse(path);
    final admin = {
      'email': 'admin@example.test',
      'mustChangePassword': mustChange,
      'mfaEnabled': mfaEnabled,
      'mfaVerified': mfaEnabled,
      'recoveryRequired': recoveryRequired,
    };
    switch (uri.path) {
      case 'admin/session':
        return {'enabled': true, 'admin': signedIn ? admin : null};
      case 'admin/login':
        signedIn = true;
        return {'admin': admin};
      case 'admin/password':
        expect(data!['currentPassword'], 'Initial-Admin-123!');
        expect(data['password'], data['confirmation']);
        passwordChanges++;
        mustChange = false;
        return {
          'admin': {...admin, 'mustChangePassword': false},
        };
      case 'admin/overview':
        overviewCalls++;
        return {
          'totalUsers': 1,
          'completedUsers': 1,
          'pendingUsers': 0,
          'mfaUsers': 1,
          'activeSessions': 2,
          'userStorageBytes': 4096,
          'databaseBytes': 9000000,
          'activity': [
            {
              'id': 1,
              'email': 'alice@example.test',
              'createdAt': '2026-12-12T10:00:00Z',
            },
          ],
        };
      case 'admin/mfa':
        return {
          'enabled': mfaEnabled,
          if (recoveryRequired)
            'recovery_codes': [
              'ABCDE-12345-FABCD-67890',
              'FEDCB-98765-ABCDE-43210',
            ],
        };
      case 'admin/mfa/setup':
        return {
          'secret': 'JBSWY3DPEHPK3PXP',
          'uri':
              'otpauth://totp/MySold:admin?secret=JBSWY3DPEHPK3PXP&issuer=MySold',
        };
      case 'admin/mfa/enable':
        expect(data!['code'], '123456');
        mfaEnabled = true;
        recoveryRequired = true;
        return {
          'admin': {
            ...admin,
            'mfaEnabled': true,
            'mfaVerified': true,
            'recoveryRequired': true,
          },
        };
      case 'admin/mfa/confirm':
        expect(data!['saved'], true);
        recoveryRequired = false;
        return {
          'admin': {...admin, 'recoveryRequired': false},
        };
      case 'admin/users':
        return {
          'total': 1,
          'page': 1,
          'pageSize': int.parse(uri.queryParameters['pageSize'] ?? '10'),
          'users': [row],
        };
      case 'admin/activity':
        return {
          'total': 1,
          'page': 1,
          'pageSize': 25,
          'events': [
            {
              'id': 1,
              'event': 'login_succeeded',
              'userId': 'user-1',
              'email': 'alice@example.test',
              'createdAt': '2026-12-12T10:00:00Z',
            },
          ],
        };
      case 'admin/users/user-1/temporary-password':
        if (data!['password'] != 'Admin-Confirm-123!')
          throw const ApiException(
            'admin-invalid-password',
            'Mot de passe administrateur incorrect.',
          );
        resets++;
        return {
          'email': row['email'],
          'temporaryPassword': 'One-time-Secret-123!',
          'expiresAt': '2026-12-13T10:00:00Z',
        };
    }
    throw StateError('Unexpected endpoint $path');
  }
}

void main() {
  setUp(() => debugNativeAuthInputs = false);
  tearDown(() => debugNativeAuthInputs = null);
  Future<void> open(
    WidgetTester tester,
    _Server server, {
    Size size = const Size(1440, 900),
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemes.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: AdminPage(request: server.request),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final config in [
    (const Size(320, 640), 2.0),
    (const Size(1440, 900), 1.0),
  ]) {
    testWidgets(
      'Metadata and user details fit ${config.$1} at scale ${config.$2}',
      (tester) async {
        final server = _Server();
        await open(tester, server, size: config.$1, scale: config.$2);
        expect(tester.takeException(), isNull);
        expect(find.text('Comptes créés'), findsOneWidget);
        await tester.tap(
          find
              .descendant(
                of: find.byType(NavigationRail).evaluate().isNotEmpty
                    ? find.byType(NavigationRail)
                    : find.byType(NavigationBar),
                matching: find.byIcon(Icons.people_outline_rounded),
              )
              .first,
        );
        await tester.pumpAndSettle();
        if (find.text('Voir le compte').evaluate().isNotEmpty) {
          await tester.ensureVisible(find.text('Voir le compte'));
          await tester.tap(find.text('Voir le compte'));
        } else {
          await tester.ensureVisible(find.text('alice@example.test').first);
          await tester.tap(find.text('alice@example.test').first);
        }
        await tester.pumpAndSettle();
        expect(find.text('Comptes bancaires'), findsOneWidget);
        expect(find.text('Transactions'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Initial admin must change password before any account request', (
    tester,
  ) async {
    final server = _Server()
      ..mustChange = true
      ..mfaEnabled = false;
    await open(tester, server);
    await tester.enterText(
      find.byKey(const ValueKey('Mot de passe actuel')),
      'Initial-Admin-123!',
    );
    expect(find.text('Sécurisez votre accès administrateur'), findsOneWidget);
    expect(server.overviewCalls, 0);
    await tester.enterText(
      find.byKey(const ValueKey('Nouveau mot de passe')),
      'Changed-Admin-123!',
    );
    await tester.enterText(
      find.byKey(const ValueKey('Confirmer le mot de passe')),
      'Different',
    );
    await tester.tap(find.text('Enregistrer et continuer'));
    await tester.pumpAndSettle();
    expect(server.passwordChanges, 0);
    await tester.enterText(
      find.byKey(const ValueKey('Confirmer le mot de passe')),
      'Changed-Admin-123!',
    );
    await tester.tap(find.text('Enregistrer et continuer'));
    await tester.pumpAndSettle();
    expect(server.passwordChanges, 1);
    expect(server.overviewCalls, 0);
    expect(find.text('Protégez votre administration'), findsOneWidget);
    final code = find.descendant(
      of: find.byType(MfaEnrollment),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(code, '123456');
    await tester.ensureVisible(find.text('Activer la 2FA'));
    await tester.tap(find.text('Activer la 2FA'));
    await tester.pumpAndSettle();
    expect(server.overviewCalls, 0);
    await tester.ensureVisible(find.text('J’ai sauvegardé mes codes'));
    await tester.tap(find.text('J’ai sauvegardé mes codes'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ouvrir l’administration'));
    await tester.tap(find.text('Ouvrir l’administration'));
    await tester.pumpAndSettle();
    expect(find.text('Vue d’ensemble'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Reset confirms administrator identity and only reveals the new temporary secret in its dialog',
    (tester) async {
      final server = _Server();
      await open(tester, server);
      await tester.tap(
        find.byType(NavigationRail).evaluate().isNotEmpty
            ? find
                  .descendant(
                    of: find.byType(NavigationRail),
                    matching: find.byIcon(Icons.people_outline_rounded),
                  )
                  .first
            : find
                  .descendant(
                    of: find.byType(NavigationBar),
                    matching: find.byIcon(Icons.people_outline_rounded),
                  )
                  .first,
      );
      await tester.pumpAndSettle();
      if (find.text('Voir le compte').evaluate().isNotEmpty) {
        await tester.ensureVisible(find.text('Voir le compte'));
        await tester.tap(find.text('Voir le compte'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Réinitialiser le mot de passe'));
        await tester.pumpAndSettle();
      } else {
        final reset = find.byTooltip('Réinitialiser le mot de passe');
        await tester.ensureVisible(reset);
        await tester.tap(reset);
        await tester.pumpAndSettle();
      }
      final field = find.byKey(const ValueKey('admin-reset-confirmation'));
      await tester.enterText(field, 'Wrong-password');
      await tester.tap(find.text('Générer le mot de passe'));
      await tester.pumpAndSettle();
      expect(server.resets, 0);
      expect(
        find.text('Mot de passe administrateur incorrect.'),
        findsOneWidget,
      );
      await tester.enterText(field, 'Admin-Confirm-123!');
      await tester.tap(find.text('Générer le mot de passe'));
      await tester.pumpAndSettle();
      expect(server.resets, 1);
      expect(find.text('One-time-Secret-123!'), findsOneWidget);
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
      expect(find.text('One-time-Secret-123!'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
