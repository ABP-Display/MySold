import 'package:flutter/material.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/main.dart' show UserPreferencesLoader, AccountEntry;
import 'package:mysold/register_page.dart';
import 'package:mysold/login_page.dart';
import 'package:mysold/widgets/auth_layout.dart';
import 'package:mysold/widgets/mfa_enrollment.dart';

/// A restricted server session permits enrollment, never financial reads.
class MfaRecoverySetupPage extends StatefulWidget {
  const MfaRecoverySetupPage({super.key});
  @override
  State<MfaRecoverySetupPage> createState() => _MfaRecoverySetupPageState();
}

class _MfaRecoverySetupPageState extends State<MfaRecoverySetupPage> {
  String? _error;
  Future<void> _finish() async {
    await LocalAuth.instance.initialize();
    final user = LocalAuth.instance.currentUser;
    if (user == null || user.mfaReconfigurationRequired) {
      throw const ApiException(
        'mfa-reconfiguration-required',
        'Reconfigurez votre A2F avant d’accéder à vos données.',
      );
    }
    AuthDraft.clearFlow();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => user.registrationPending
            ? const Register()
            : UserPreferencesLoader(user: user, child: const AccountEntry()),
      ),
      (_) => false,
    );
  }

  Future<void> _logout() async {
    try {
      await LocalAuth.instance.signOut();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
    } catch (_) {
      if (mounted)
        setState(
          () => _error = context.tr(
            'Connexion au serveur impossible. Veuillez réessayer.',
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) => AuthScaffold(
    headerIcon: Icons.phonelink_lock_outlined,
    formBuilder: (context, compact) => Padding(
      padding: EdgeInsets.all(compact ? 22 : 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('Reconfigurez votre A2F'),
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          Text(
            context.tr(
              'Votre A2F a été réinitialisée par l’administrateur. Configurez votre nouvelle application avant de retrouver vos données.',
            ),
            style: const TextStyle(height: 1.5),
          ),
          const SizedBox(height: 24),
          MfaEnrollment(
            password: '',
            requiredEnrollment: true,
            sessionAuthorized: true,
            draftKey: 'mfa-recovery:${LocalAuth.instance.currentUser?.uid}',
            onEnabled: () {},
            onFinished: _finish,
          ),
          const SizedBox(height: 20),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          TextButton(
            onPressed: _logout,
            child: Text(context.tr('Déconnexion')),
          ),
        ],
      ),
    ),
  );
}
