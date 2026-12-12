import 'package:flutter/material.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/data/document_store.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/models/password_policy.dart';
import 'package:mysold/widgets/account_autofill_group.dart';
import 'package:mysold/widgets/app_design.dart';
import 'package:mysold/widgets/auth_text_field.dart';
import 'package:mysold/widgets/credential_autofill.dart';

enum AccountCredential { password, email }

class AccountCredentialsPage extends StatefulWidget {
  const AccountCredentialsPage({super.key, required this.credential});
  final AccountCredential credential;
  @override
  State<AccountCredentialsPage> createState() => _AccountCredentialsPageState();
}

class _AccountCredentialsPageState extends State<AccountCredentialsPage> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController(),
      _newPassword = TextEditingController(),
      _confirmation = TextEditingController(),
      _email = TextEditingController(),
      _code = TextEditingController();
  bool _loading = true,
      _loaded = false,
      _busy = false,
      _mfa = false,
      _hideCurrent = true,
      _hideNew = true,
      _hideConfirmation = true;
  String? _error;
  bool get _changingPassword => widget.credential == AccountCredential.password;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_password, _newPassword, _confirmation, _email, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ApiClient.instance.request('auth/mfa');
      if (mounted)
        setState(() {
          _mfa = result['enabled'] == true;
          _loaded = true;
        });
    } catch (_) {
      if (mounted)
        setState(
          () => _error = context.tr(
            'Connexion au serveur impossible. Veuillez réessayer.',
          ),
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    CredentialAutofillScope.sync();
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiClient.instance
          .request('auth/account/${_changingPassword ? 'password' : 'email'}', {
            'password': _password.text,
            if (_changingPassword)
              'newPassword': _newPassword.text
            else
              'email': _email.text.trim(),
            if (_mfa) 'code': _code.text.trim(),
          });
      DocumentStore.instance.clear();
      // The update is committed; a transient session refresh must not invite a second submission.
      if (!_changingPassword) {
        final user = LocalAuth.instance.currentUser;
        if (user != null)
          LocalAuth.instance.currentUser = User(
            user.uid,
            _email.text.trim().toLowerCase(),
          );
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = context.tr(error.message));
    } catch (_) {
      if (mounted)
        setState(
          () => _error = context.tr(
            'Connexion au serveur impossible. Veuillez réessayer.',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _passwordField(
    TextEditingController controller,
    String label,
    bool hidden,
    VoidCallback toggle, {
    bool newPassword = false,
    FormFieldValidator<String>? validator,
  }) => authTextFormField(
    controller: controller,
    enabled: !_busy,
    obscureText: hidden,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: [
      newPassword ? AutofillHints.newPassword : AutofillHints.password,
    ],
    name: controller == _confirmation
        ? 'confirm-password'
        : newPassword
        ? 'new-password'
        : 'current-password',
    decoration: InputDecoration(
      labelText: context.tr(label),
      prefixIcon: const Icon(Icons.lock_outline),
      suffixIcon: IconButton(
        tooltip: context.tr(hidden ? 'Afficher' : 'Masquer'),
        onPressed: _busy ? null : toggle,
        icon: Icon(
          hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        ),
      ),
    ),
    validator:
        validator ??
        (value) => value == null || value.isEmpty
            ? context.tr('Champ obligatoire')
            : null,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: appPageBar(
      context,
      title: Text(
        context.tr(
          _changingPassword
              ? 'Modifier le mot de passe'
              : 'Modifier l’e-mail de connexion',
        ),
      ),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : !_loaded
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: _load,
                    child: Text(context.tr('Réessayer')),
                  ),
                ],
              ),
            ),
          )
        : Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    context.tr(
                      'Confirmez votre identité pour modifier vos identifiants. Les autres sessions seront déconnectées.',
                    ),
                    style: Theme.of(
                      context,
                    ).textTheme.bodyLarge?.copyWith(height: 1.5),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    LocalAuth.instance.currentUser?.email ?? '',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 24),
                  AccountAutofillGroup(
                    username: LocalAuth.instance.currentUser?.email ?? '',
                    child: Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _passwordField(
                            _password,
                            'Mot de passe actuel',
                            _hideCurrent,
                            () => setState(() => _hideCurrent = !_hideCurrent),
                          ),
                          const SizedBox(height: 20),
                          if (_changingPassword) ...[
                            _passwordField(
                              _newPassword,
                              'Nouveau mot de passe',
                              _hideNew,
                              () => setState(() => _hideNew = !_hideNew),
                              newPassword: true,
                              validator: (value) =>
                                  PasswordPolicy(value ?? '').valid
                                  ? null
                                  : context.tr(
                                      'Choisissez un mot de passe respectant les critères indiqués.',
                                    ),
                            ),
                            const SizedBox(height: 14),
                            ValueListenableBuilder(
                              valueListenable: _newPassword,
                              builder: (context, value, _) {
                                final policy = PasswordPolicy(value.text);
                                return Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    children: [
                                      for (final criterion in [
                                        (
                                          'De 12 à 256 caractères',
                                          policy.length,
                                        ),
                                        (
                                          'Une lettre majuscule',
                                          policy.uppercase,
                                        ),
                                        (
                                          'Une lettre minuscule',
                                          policy.lowercase,
                                        ),
                                        ('Un chiffre', policy.digit),
                                        ('Un symbole', policy.symbol),
                                      ])
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 4,
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                criterion.$2
                                                    ? Icons.check_circle
                                                    : Icons
                                                          .radio_button_unchecked,
                                                size: 18,
                                                color: criterion.$2
                                                    ? Theme.of(
                                                        context,
                                                      ).colorScheme.primary
                                                    : Theme.of(context)
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  context.tr(criterion.$1),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 20),
                            _passwordField(
                              _confirmation,
                              'Confirmer le mot de passe',
                              _hideConfirmation,
                              () => setState(
                                () => _hideConfirmation = !_hideConfirmation,
                              ),
                              newPassword: true,
                              validator: (value) =>
                                  value != null &&
                                      value.isNotEmpty &&
                                      value == _newPassword.text
                                  ? null
                                  : context.tr(
                                      'Les mots de passe ne correspondent pas.',
                                    ),
                            ),
                          ] else
                            authTextFormField(
                              controller: _email,
                              enabled: !_busy,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.email],
                              autocorrect: false,
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'Nouvelle adresse e-mail',
                                ),
                                prefixIcon: const Icon(Icons.alternate_email),
                              ),
                              validator: (value) =>
                                  RegExp(
                                        r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                      ).hasMatch(value?.trim() ?? '') &&
                                      value!.trim().length <= 254
                                  ? null
                                  : context.tr('Adresse email invalide.'),
                            ),
                          if (_mfa) ...[
                            const SizedBox(height: 20),
                            authTextFormField(
                              controller: _code,
                              enabled: !_busy,
                              autocorrect: false,
                              enableSuggestions: false,
                              autofillHints: const [AutofillHints.oneTimeCode],
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'Code A2F ou code de secours',
                                ),
                                prefixIcon: const Icon(Icons.shield_outlined),
                              ),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                  ? context.tr('Champ obligatoire')
                                  : null,
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 16),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 24),
                          FilledButton.icon(
                            onPressed: _busy ? null : _save,
                            icon: _busy
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.check),
                            label: Text(context.tr('Enregistrer')),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
  );
}
