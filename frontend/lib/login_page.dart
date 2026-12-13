import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:mysold/enterPinPage.dart';
import 'package:mysold/main.dart' show UserPreferencesLoader;
import 'package:mysold/services/auth_service.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/providers/user_data_provider.dart';
import 'package:mysold/register_page.dart';
import 'package:mysold/widgets/auth_layout.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:mysold/screens/settings/mfa_recovery_setup_page.dart';
import 'package:mysold/widgets/auth_keyboard.dart';
import 'package:mysold/widgets/auth_text_field.dart';
import 'package:mysold/widgets/credential_autofill.dart';
import 'package:mysold/services/public_documents.dart';
import 'package:mysold/screens/settings/password_recovery_page.dart';
import 'package:mysold/screens/settings/theme_settings.dart';
import 'package:mysold/screens/admin/admin_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final _mfaCode = TextEditingController();
  String? _challenge;
  bool _authenticated = false;
  bool loading = false;
  bool obscurePassword = true;
  String? _error;
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _emailKey = GlobalKey<FormFieldState<String>>();
  final _passwordKey = GlobalKey<FormFieldState<String>>();
  final _mfaKey = GlobalKey<FormFieldState<String>>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final draft = AuthDraft.read('login');
    emailController.text = draft['email'] as String? ?? '';
    passwordController.text = draft['password'] as String? ?? '';
    _mfaCode.text = draft['code'] as String? ?? '';
    _challenge = draft['challenge'] as String?;
    for (final controller in [emailController, passwordController, _mfaCode]) {
      controller.addListener(_saveDraft);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      CredentialAutofillScope.sync();
      _saveDraft();
    }
  }

  void _saveDraft() {
    if (_authenticated) return;
    AuthDraft.write('login', {
      'email': emailController.text,
      'password': passwordController.text,
      'code': _mfaCode.text,
      'challenge': _challenge,
    });
  }

  Future<void> _openPasswordResetDialog({String? challenge}) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PasswordRecoveryPage(challenge: challenge),
      ),
    );
    if (!mounted) return;
    if (changed == true) {
      passwordController.clear();
      _mfaCode.clear();
      setState(() {
        _challenge = null;
        _error = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Mot de passe modifié. Reconnectez-vous.')),
        ),
      );
    }
  }

  Future<void> _signIn() async {
    CredentialAutofillScope.sync();
    if (loading || !_form.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      loading = true;
      _error = null;
    });
    try {
      final user = _challenge != null
          ? await context.read<AuthService>().verifySecondFactor(
              challenge: _challenge!,
              code: _mfaCode.text.trim(),
            )
          : await context.read<AuthService>().signIn(
              email: emailController.text.trim(),
              password: passwordController.text,
            );
      if (!mounted) return;
      if (user == null) {
        setState(() => _error = context.tr('Erreur de connexion'));
        return;
      }
      if (user.mfaReconfigurationRequired) {
        _authenticated = true;
        AuthDraft.clearAll();
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const MfaRecoverySetupPage()),
        );
        return;
      }
      if (user.registrationPending) {
        final draft = AuthDraft.read('register');
        draft['password'] = passwordController.text;
        draft['uid'] = user.uid;
        draft['step'] = 3;
        AuthDraft.write('register', draft);
        AuthDraft.write('route', {'page': 'register'});
        Navigator.of(
          context,
        ).pushReplacement(MaterialPageRoute(builder: (_) => const Register()));
        return;
      }
      _authenticated = true;
      AuthDraft.clearAll();
      TextInput.finishAutofillContext();
      final references = context.read<UserDataProvider>();
      references.setUser(user.uid);
      await references.ensureReferences();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) =>
              UserPreferencesLoader(user: user, child: const EnterPinPage()),
        ),
      );
    } on AdminRequired {
      if (mounted) {
        _authenticated = true;
        _challenge = null;
        AuthDraft.clearAll();
        passwordController.clear();
        _mfaCode.clear();
        Navigator.of(
          context,
        ).pushReplacement(MaterialPageRoute(builder: (_) => const AdminPage()));
      }
    } on PasswordChangeRequired catch (change) {
      if (mounted) {
        setState(() {
          _challenge = null;
          _mfaCode.clear();
          passwordController.clear();
        });
        await _openPasswordResetDialog(challenge: change.challenge);
      }
    } on MfaRequired catch (factor) {
      if (mounted)
        setState(() {
          _challenge = factor.challenge;
          _mfaCode.clear();
        });
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _error = error.message;
          if (error.code == 'mfa-expired') {
            _challenge = null;
            _mfaCode.clear();
          }
        });
    } catch (_) {
      if (mounted)
        setState(
          () => _error = context.tr(
            'Connexion au serveur impossible. Veuillez réessayer.',
          ),
        );
    } finally {
      if (mounted &&
          context.read<AuthService>().currentUser == null &&
          !LocalAuth.instance.administrator)
        _saveDraft();
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AuthScaffold(
    theme: AppThemes.themeFor(AppThemes.defaultThemeName),
    headerIcon: Icons.lock_outline,
    formBuilder: (context, compact) => Padding(
      padding: EdgeInsets.all(compact ? 22 : 40),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.tr('HEUREUX DE VOUS RETROUVER'),
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontSize: 11,
              letterSpacing: 1.3,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            context.tr(
              _challenge == null
                  ? 'Votre espace personnel'
                  : 'Vérification en deux étapes',
            ),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 28,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.tr(
              _challenge == null
                  ? 'Retrouvez vos comptes, votre budget et vos projets.'
                  : 'Saisissez le code de votre application d’authentification ou un code de secours.',
            ),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 13,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 28),
          CredentialAutofillScope(
            child: AutofillGroup(
              onDisposeAction: AutofillContextAction.cancel,
              child: Form(
                key: _form,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_challenge != null) ...[
                      KeyedSubtree(
                        key: const ValueKey('mfa-code'),
                        child: authTextFormField(
                          key: _mfaKey,
                          controller: _mfaCode,
                          onTapAlwaysCalled: true,
                          onTap: () => requestAuthKeyboard(_mfaKey),
                          enabled: !loading,
                          autofocus: true,
                          keyboardType: TextInputType.text,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          autocorrect: false,
                          enableSuggestions: false,
                          inputFormatters: [
                            LengthLimitingTextInputFormatter(64),
                          ],
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _signIn(),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? context.tr('Champ obligatoire')
                              : null,
                          decoration: InputDecoration(
                            labelText: context.tr(
                              'Code A2F ou code de secours',
                            ),
                            prefixIcon: const Icon(
                              Icons.verified_user_outlined,
                            ),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: loading
                            ? null
                            : () => setState(() {
                                _challenge = null;
                                _mfaCode.clear();
                                _error = null;
                              }),
                        child: Text(context.tr('Revenir à la connexion')),
                      ),
                    ] else ...[
                      CredentialAutofillField(
                        controller: emailController,
                        name: 'username',
                        autocomplete: 'username',
                        obscure: false,
                        child: authTextFormField(
                          key: _emailKey,
                          controller: emailController,
                          focusNode: _emailFocus,
                          onTapAlwaysCalled: true,
                          onTap: () {
                            requestAuthKeyboard(_emailKey);
                          },
                          enabled: !loading,
                          keyboardType: TextInputType.emailAddress,
                          saveCredentials: true,
                          autofillHints: const [AutofillHints.username],
                          autocorrect: false,
                          textInputAction: TextInputAction.next,
                          validator: (value) =>
                              value == null ||
                                  !RegExp(
                                    r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                  ).hasMatch(value.trim())
                              ? context.tr('Adresse email invalide.')
                              : null,
                          decoration: InputDecoration(
                            labelText: context.tr('Adresse e-mail'),
                            prefixIcon: const Icon(
                              Icons.mail_outline,
                              size: 19,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      CredentialAutofillField(
                        controller: passwordController,
                        name: 'password',
                        autocomplete: 'current-password',
                        obscure: obscurePassword,
                        child: authTextFormField(
                          key: _passwordKey,
                          controller: passwordController,
                          focusNode: _passwordFocus,
                          onTapAlwaysCalled: true,
                          onTap: () {
                            requestAuthKeyboard(_passwordKey);
                          },
                          enabled: !loading,
                          obscureText: obscurePassword,
                          saveCredentials: true,
                          autofillHints: const [AutofillHints.password],
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _signIn(),
                          validator: (value) => value == null || value.isEmpty
                              ? context.tr('Ce champ est requis.')
                              : null,
                          decoration: InputDecoration(
                            labelText: context.tr('Mot de passe'),
                            prefixIcon: const Icon(
                              Icons.lock_outline,
                              size: 19,
                            ),
                            suffixIcon: IconButton(
                              tooltip: context.tr(
                                obscurePassword ? 'Afficher' : 'Masquer',
                              ),
                              onPressed: loading
                                  ? null
                                  : () => setState(
                                      () => obscurePassword = !obscurePassword,
                                    ),
                              icon: Icon(
                                obscurePassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: loading
                              ? null
                              : () => _openPasswordResetDialog(),
                          child: Text(context.tr('Mot de passe oublie ?')),
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 6),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            height: 1.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: loading ? null : _signIn,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (loading) ...[
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Theme.of(context).colorScheme.onPrimary,
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Flexible(
                            child: Text(
                              context.tr(
                                loading
                                    ? 'Connexion...'
                                    : _challenge == null
                                    ? 'Se connecter'
                                    : 'Vérifier le code',
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          if (!loading) ...[
                            const SizedBox(width: 10),
                            const Icon(Icons.arrow_forward, size: 18),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                context.tr('Pas encore de compte ?'),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
              TextButton(
                onPressed: loading
                    ? null
                    : () {
                        _saveDraft();
                        AuthDraft.write('route', {'page': 'register'});
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const Register()),
                        );
                      },
                child: Text(context.tr('Creer un compte')),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Divider(color: Theme.of(context).colorScheme.outlineVariant),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                onPressed: () => openPublicDocument('/presentation'),
                child: Text(context.tr('Découvrir MySold')),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    emailController.dispose();
    passwordController.dispose();
    _mfaCode.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }
}
