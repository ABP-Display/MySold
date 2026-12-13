import 'package:flutter/material.dart';
import 'package:mysold/models/password_policy.dart';
import 'package:mysold/widgets/auth_text_field.dart';
import 'package:flutter/services.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/widgets/auth_layout.dart';
import 'package:mysold/widgets/auth_step_actions.dart';
import 'package:mysold/screens/settings/theme_settings.dart';
import 'package:mysold/widgets/pin_code_input.dart';

class PasswordRecoveryPage extends StatefulWidget {
  const PasswordRecoveryPage({super.key, this.challenge});
  final String? challenge;

  @override
  State<PasswordRecoveryPage> createState() => _PasswordRecoveryPageState();
}

class _PasswordRecoveryPageState extends State<PasswordRecoveryPage> {
  final _form = GlobalKey<FormState>();
  final _scroll = ScrollController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  String _phoneHint = '';
  final _pin = TextEditingController();
  final _pinFocus = FocusNode();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  late String? _challenge = widget.challenge;
  late int _step = widget.challenge == null ? 0 : 4;
  bool _busy = false, _obscure = true;
  String? _error;

  Future<void> _submit() async {
    if (_busy) return;
    syncAuthTextFields();
    if (!_form.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ApiClient.instance.request(
        'auth/recovery/${['start', 'phone', 'pin', 'totp', 'complete'][_step]}',
        {
          if (_step == 0) 'email': _email.text.trim(),
          if (_step > 0) 'challenge': _challenge,
          if (_step == 1) 'phone': _phone.text,
          if (_step == 2) 'pin': _pin.text,
          if (_step == 3) 'code': _code.text,
          if (_step == 4) ...{
            'password': _password.text,
            'confirmation': _confirmation.text,
          },
        },
      );
      if (!mounted) return;
      if (_step == 4) {
        TextInput.finishAutofillContext(shouldSave: false);
        Navigator.pop(context, true);
      } else {
        setState(() {
          _challenge = result['challenge'] as String;
          if (_step == 0) _phoneHint = result['phoneHint'] as String;
          _step++;
        });
        if (_scroll.hasClients) _scroll.jumpTo(0);
        _pin.clear();
        _code.clear();
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = context.tr(error.message);
        if (error.code == 'recovery-expired') {
          _challenge = null;
          _step = 0;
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
      if (mounted) setState(() => _busy = false);
    }
  }

  static const _icons = [
    Icons.alternate_email_rounded,
    Icons.phone_outlined,
    Icons.pin_outlined,
    Icons.phonelink_lock_rounded,
    Icons.key_rounded,
  ];
  static const _titles = [
    'Retrouvez votre compte',
    'Vérifiez votre téléphone',
    'Votre code PIN MySold',
    'Vérifiez votre A2F',
    'Nouveau mot de passe',
  ];
  static const _descriptions = [
    'Saisissez l’e-mail utilisé pour vous connecter à MySold.',
    'Confirmez le numéro enregistré sur votre compte. Aucun SMS ne sera envoyé.',
    'Saisissez le code à 6 chiffres qui déverrouille votre application MySold.',
    'Saisissez le code de votre application d’authentification ou un code de secours.',
    'Choisissez un nouveau mot de passe et confirmez-le pour retrouver l’accès à votre compte.',
  ];
  static const _actions = [
    'Continuer',
    'Vérifier le téléphone',
    'Vérifier le PIN',
    'Vérifier l’A2F',
    'Enregistrer le mot de passe',
  ];

  Widget _notice(BuildContext context, String message, {String? value}) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            value == null ? Icons.info_outline_rounded : Icons.phone_outlined,
            size: 20,
            color: colors.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                if (value != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    value,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AuthScaffold(
    theme: AppThemes.themeFor(AppThemes.defaultThemeName),
    headerIcon: _icons[_step],
    scrollController: _scroll,
    formBuilder: (context, compact) => Padding(
      padding: EdgeInsets.all(compact ? 22 : 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('Récupération du compte'),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              letterSpacing: .5,
            ),
          ),
          if (widget.challenge == null) ...[
            const SizedBox(height: 12),
            ExcludeSemantics(
              child: Row(
                children: List.generate(
                  5,
                  (index) => Expanded(
                    child: Container(
                      height: 4,
                      margin: EdgeInsets.only(right: index == 4 ? 0 : 6),
                      decoration: BoxDecoration(
                        color: index <= _step
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              context.trParams('Étape {current} sur {total}', {
                'current': '${_step + 1}',
                'total': '${_titles.length}',
              }),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 24),
          Semantics(
            header: true,
            child: Text(
              context.tr(_titles[_step]),
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -.5,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            context.tr(_descriptions[_step]),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 24),
          if (_step == 0) ...[
            _notice(
              context,
              context.tr(
                'La récupération nécessite votre numéro de téléphone, votre PIN et votre authentificateur. Sinon, contactez l’administrateur de cette instance.',
              ),
            ),
            const SizedBox(height: 24),
          ],
          AutofillGroup(
            onDisposeAction: AutofillContextAction.cancel,
            child: Form(
              key: _form,
              child: Column(
                children: [
                  if (_step == 0)
                    authTextFormField(
                      key: const ValueKey('recovery-email'),
                      controller: _email,
                      enabled: !_busy,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      autocorrect: false,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: context.tr('Adresse e-mail'),
                        prefixIcon: const Icon(Icons.alternate_email_rounded),
                      ),
                      validator: (v) =>
                          RegExp(
                            r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                          ).hasMatch(v?.trim() ?? '')
                          ? null
                          : context.tr('Adresse email invalide.'),
                    ),
                  if (_step == 1) ...[
                    _notice(
                      context,
                      context.tr('Numéro associé au compte'),
                      value: _phoneHint,
                    ),
                    const SizedBox(height: 16),
                    authTextFormField(
                      key: const ValueKey('recovery-phone'),
                      controller: _phone,
                      enabled: !_busy,
                      keyboardType: TextInputType.phone,
                      autofillHints: const [AutofillHints.telephoneNumber],
                      autocorrect: false,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: context.tr('Téléphone'),
                        prefixIcon: const Icon(Icons.phone_outlined),
                      ),
                      validator: (v) =>
                          (v ?? '').replaceAll(RegExp(r'[^0-9]'), '').length >=
                              6
                          ? null
                          : context.tr('Numéro de téléphone invalide.'),
                    ),
                  ],
                  if (_step == 2) ...[
                    FormField<String>(
                      key: const ValueKey('recovery-code-2'),
                      validator: (_) =>
                          RegExp(r'^[0-9]{6}$').hasMatch(_pin.text)
                          ? null
                          : context.tr('Saisissez un code à 6 chiffres.'),
                      builder: (state) => PinCodeInput(
                        controller: _pin,
                        focusNode: _pinFocus,
                        autofocus: false,
                        enabled: !_busy,
                        errorText: state.errorText,
                        onChanged: state.didChange,
                        onSubmitted: (_) => _submit(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      context.tr(
                        'Votre PIN personnel, pas le code de l’authentificateur.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (_step == 3)
                    authTextFormField(
                      key: const ValueKey('recovery-code-3'),
                      controller: _code,
                      enabled: !_busy,
                      keyboardType: TextInputType.text,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      autocorrect: false,
                      enableSuggestions: false,
                      inputFormatters: [LengthLimitingTextInputFormatter(64)],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: context.tr('Code A2F ou code de secours'),
                        prefixIcon: Icon(_icons[_step]),
                        helperText: context.tr(
                          'Chaque code de secours ne peut être utilisé qu’une seule fois.',
                        ),
                        helperMaxLines: 3,
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? context.tr('Champ obligatoire')
                          : null,
                    ),
                  if (_step == 4) ...[
                    authTextFormField(
                      key: const ValueKey('new-password'),
                      controller: _password,
                      enabled: !_busy,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.newPassword],
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: context.tr('Nouveau mot de passe'),
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          tooltip: context.tr(
                            _obscure ? 'Afficher' : 'Masquer',
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                        ),
                      ),
                      validator: (v) => v != null && PasswordPolicy(v).valid
                          ? null
                          : context.tr(
                              '12 caractères minimum, majuscule, minuscule, chiffre et symbole.',
                            ),
                    ),
                    const SizedBox(height: 16),
                    authTextFormField(
                      key: const ValueKey('confirm-password'),
                      controller: _confirmation,
                      enabled: !_busy,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.newPassword],
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: context.tr('Confirmer le mot de passe'),
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                      ),
                      validator: (v) => v == _password.text
                          ? null
                          : context.tr(
                              'Les mots de passe ne correspondent pas.',
                            ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 24),
          AuthStepActions(
            label: context.tr(_actions[_step]),
            onNext: _busy ? null : _submit,
            busy: _busy,
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: _busy ? null : () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: Text(context.tr('Retour à la connexion')),
          ),
        ],
      ),
    ),
  );

  @override
  void dispose() {
    _scroll.dispose();
    _pinFocus.dispose();
    for (final controller in [
      _email,
      _phone,
      _pin,
      _code,
      _password,
      _confirmation,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }
}
