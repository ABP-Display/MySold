import 'dart:convert';

import 'package:mysold/data/document_store.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:crypto/crypto.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:flutter/material.dart';
import 'package:mysold/widgets/auth_layout.dart';
import 'package:mysold/widgets/pin_code_input.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/login_page.dart';
import 'package:mysold/main.dart';
import 'package:mysold/screens/settings/mfa_settings_page.dart';

class EnterPinPage extends StatefulWidget {
  const EnterPinPage({super.key});

  @override
  State<EnterPinPage> createState() => _EnterPinPageState();
}

class _EnterPinPageState extends State<EnterPinPage> {
  String _pin = '';
  final _pinController = TextEditingController();
  final _pinFocus = FocusNode();
  String? errorText;
  bool loading = false;
  bool loadingPinStatus = true;
  bool needsPinCreation = false;

  String hashPin(String pin) => sha256.convert(utf8.encode(pin)).toString();

  @override
  void initState() {
    super.initState();
    _loadPinStatus();
  }

  @override
  void dispose() {
    _pinController.dispose();
    _pinFocus.dispose();
    super.dispose();
  }

  Future<void> _loadPinStatus() async {
    final uid = LocalAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final snapshot = await DocumentStore.instance
        .collection('users')
        .doc(uid)
        .get();

    if (!mounted) return;
    setState(() {
      needsPinCreation = snapshot.data()?['pin'] == null;
      loadingPinStatus = false;
    });
  }

  Future<void> _checkPin() async {
    if (_pin.length != 6 || loading) return;

    final uid = LocalAuth.instance.currentUser?.uid;
    if (uid == null) return;

    setState(() {
      loading = true;
      errorText = null;
    });

    final snapshot = await DocumentStore.instance
        .collection('users')
        .doc(uid)
        .get();
    final storedHashedPin = snapshot.data()?['pin'];
    final enteredHashedPin = hashPin(_pin);

    if (storedHashedPin == null) {
      await DocumentStore.instance.collection('users').doc(uid).set({
        'pin': enteredHashedPin,
      }, SetOptions(merge: true));

      if (!mounted) return;
      setState(() => loading = false);
      await _continueToHome();
      return;
    }

    if (!mounted) return;
    setState(() => loading = false);

    if (enteredHashedPin == storedHashedPin) {
      await _continueToHome();
    } else {
      setState(() => errorText = context.tr('PIN incorrect'));
    }
  }

  Future<void> _logout() async {
    await LocalAuth.instance.signOut();
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const LoginPage()),
    );
  }

  Future<void> _continueToHome() async {
    final auth = LocalAuth.instance;
    AuthDraft.write('unlocked', {'uid': auth.currentUser!.uid});
    if (auth.pendingMfaReminder) {
      auth.pendingMfaReminder = false;
      final activate = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(ctx.tr('Protégez votre compte')),
          content: Text(
            ctx.tr(
              'Activez la double authentification (TOTP). Elle protège vos connexions et, avec votre téléphone et votre PIN, permet de récupérer votre compte si vous oubliez votre mot de passe. Sans elle, l’aide de l’administrateur sera nécessaire.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(ctx.tr('Plus tard')),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.shield_outlined),
              label: Text(ctx.tr('Activer le TOTP')),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (activate == true) {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const MfaSettingsPage()),
        );
      }
    }
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (viewport.maxHeight - 32).clamp(
                  0.0,
                  double.infinity,
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: colors.outline, width: 1.5),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AuthPinHeader(
                          title: context.tr(
                            needsPinCreation ? 'Creer votre PIN' : 'Code PIN',
                          ),
                          description: context.tr(
                            needsPinCreation
                                ? 'Choisissez un code a 6 chiffres pour securiser votre espace.'
                                : 'Entrez votre code a 6 chiffres pour deverrouiller vos donnees.',
                          ),
                        ),
                        const SizedBox(height: 32),
                        if (loadingPinStatus)
                          const Center(child: CircularProgressIndicator())
                        else ...[
                          PinCodeInput(
                            controller: _pinController,
                            focusNode: _pinFocus,
                            enabled: !loading,
                            onChanged: (value) {
                              setState(() {
                                _pin = value;
                                errorText = null;
                              });
                              if (value.length == 6) _checkPin();
                            },
                            onSubmitted: (_) => _checkPin(),
                          ),
                          if (errorText != null) ...[
                            const SizedBox(height: 10),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                errorText!,
                                textAlign: TextAlign.center,
                                style: TextStyle(color: colors.error),
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: _pin.length == 6 && !loading
                                ? _checkPin
                                : null,
                            child: Text(
                              context.tr(
                                loading
                                    ? 'Verification...'
                                    : needsPinCreation
                                    ? 'Creer mon PIN'
                                    : 'Deverrouiller',
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        TextButton.icon(
                          onPressed: loading ? null : _logout,
                          icon: const Icon(Icons.logout, size: 18),
                          label: Text(context.tr('Deconnexion')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
