import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/widgets/auth_layout.dart';

class PasswordRecoveryPage extends StatefulWidget {
  const PasswordRecoveryPage({super.key, this.challenge});
  final String? challenge;

  @override
  State<PasswordRecoveryPage> createState() => _PasswordRecoveryPageState();
}

class _PasswordRecoveryPageState extends State<PasswordRecoveryPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  String _phoneHint = '';
  final _pin = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  late String? _challenge = widget.challenge;
  late int _step = widget.challenge == null ? 0 : 4;
  bool _busy = false, _obscure = true;
  String? _error;

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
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
        TextInput.finishAutofillContext();
        Navigator.pop(context, true);
      } else {
        setState(() {
          _challenge = result['challenge'] as String;
          if (_step == 0) _phoneHint = result['phoneHint'] as String;
          _step++;
        });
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

  @override
  Widget build(BuildContext context) => AuthScaffold(
    formBuilder: (context, compact) => Padding(
      padding: EdgeInsets.all(compact ? 22 : 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              tooltip: context.tr('Retour'),
              onPressed: _busy ? null : () => Navigator.pop(context),
              icon: const Icon(Icons.arrow_back),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            context.tr(
              _step == 4 ? 'Nouveau mot de passe' : 'Mot de passe oublié',
            ),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 16),
          if (_step < 4) ...[
            Text(
              context.tr(
                'La récupération nécessite votre numéro de téléphone, votre PIN et votre authentificateur. Sinon, contactez l’administrateur de cette instance.',
              ),
            ),
            const SizedBox(height: 20),
          ],
          AutofillGroup(
            child: Form(
              key: _form,
              child: Column(
                children: [
                  if (_step == 0)
                    TextFormField(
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
                      ),
                      validator: (v) =>
                          RegExp(
                            r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                          ).hasMatch(v?.trim() ?? '')
                          ? null
                          : context.tr('Adresse email invalide.'),
                    ),
                  if (_step == 1) ...[
                    Text(
                      context.trParams(
                        'Saisissez le numéro associé au compte : {phone}',
                        {'phone': _phoneHint},
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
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
                      ),
                      validator: (v) =>
                          (v ?? '').replaceAll(RegExp(r'[^0-9]'), '').length >=
                              6
                          ? null
                          : context.tr('Numéro de téléphone invalide.'),
                    ),
                  ],
                  if (_step == 2 || _step == 3)
                    TextFormField(
                      key: ValueKey('recovery-code-$_step'),
                      controller: _step == 2 ? _pin : _code,
                      enabled: !_busy,
                      obscureText: _step == 2,
                      keyboardType: TextInputType.number,
                      autofillHints: _step == 3
                          ? const [AutofillHints.oneTimeCode]
                          : null,
                      autocorrect: false,
                      enableSuggestions: false,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: context.tr(
                          _step == 2 ? 'Code PIN' : 'Code à 6 chiffres',
                        ),
                      ),
                      validator: (v) => RegExp(r'^[0-9]{6}$').hasMatch(v ?? '')
                          ? null
                          : context.tr('Saisissez un code à 6 chiffres.'),
                    ),
                  if (_step == 4) ...[
                    TextFormField(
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
                      validator: (v) =>
                          v != null && v.length >= 8 && v.length <= 256
                          ? null
                          : context.tr(
                              'Le mot de passe doit contenir de 8 à 256 caractères.',
                            ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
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
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(context.tr(_step == 4 ? 'Enregistrer' : 'Continuer')),
          ),
        ],
      ),
    ),
  );

  @override
  void dispose() {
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
