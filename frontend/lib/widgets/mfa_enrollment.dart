import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mysold/services/text_clipboard.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:mysold/widgets/auth_keyboard.dart';
import 'package:mysold/widgets/auth_text_field.dart';
import 'package:mysold/widgets/auth_step_actions.dart';
import 'package:mysold/widgets/credential_autofill.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/widgets/totp_qr_code.dart';

typedef MfaRequest =
    Future<Map<String, dynamic>> Function(
      String path, [
      Map<String, dynamic>? body,
    ]);

/// Optional registration step. Only the server's successful verification enables
/// MFA; showing or skipping a pending QR code never enables it.
class MfaEnrollment extends StatefulWidget {
  final String password;
  final Future<void> Function() onFinished;
  final VoidCallback onEnabled;
  final MfaRequest? request;
  final bool requiredEnrollment;
  final bool sessionAuthorized;
  final String? draftKey;
  final String finishLabel;
  final VoidCallback? onBack;
  final bool restartSetup;
  final VoidCallback? onReset;

  const MfaEnrollment({
    super.key,
    required this.password,
    required this.onFinished,
    required this.onEnabled,
    this.request,
    this.requiredEnrollment = false,
    this.sessionAuthorized = false,
    this.draftKey,
    this.finishLabel = 'Accéder à mon espace',
    this.onBack,
    this.restartSetup = false,
    this.onReset,
  });

  @override
  State<MfaEnrollment> createState() => _MfaEnrollmentState();
}

class _MfaEnrollmentState extends State<MfaEnrollment>
    with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _passwordKey = GlobalKey();
  final _codeKey = GlobalKey<FormFieldState<String>>();
  bool _busy = true;
  bool _enabling = false;
  bool _finishing = false;
  bool _enabled = false;
  bool _activationUncertain = false;
  bool _saved = false;
  bool _keyCopied = false;
  bool _resetUncertain = false;
  String? _secret;
  String? _uri;
  String? _error;
  List<String>? _recoveryCodes;

  MfaRequest get _request => widget.request ?? ApiClient.instance.request;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final draft = AuthDraft.read('mfa');
    if (widget.draftKey != null && draft['uid'] == widget.draftKey) {
      _secret = draft['secret'] as String?;
      _uri = draft['uri'] as String?;
      _code.text = draft['code'] as String? ?? '';
      _password.text = draft['password'] as String? ?? '';
      _enabled = draft['enabled'] == true;
      _activationUncertain = draft['uncertain'] == true;
      _saved = draft['saved'] == true;
      _resetUncertain = draft['resetUncertain'] == true;
      _recoveryCodes = (draft['recovery'] as List?)?.cast<String>();
      _busy = false;
    }
    _code.addListener(_saveDraft);
    _password.addListener(_saveDraft);
    if (_uri == null && !_enabled) _setup(restart: widget.restartSetup);
  }

  void _saveDraft() {
    if (widget.draftKey == null) return;
    AuthDraft.write('mfa', {
      'uid': widget.draftKey,
      'secret': _secret,
      'uri': _uri,
      'code': _code.text,
      if (widget.password.isEmpty && !widget.sessionAuthorized && !_enabled)
        'password': _password.text,
      'enabled': _enabled,
      'uncertain': _activationUncertain,
      'saved': _saved,
      'recovery': _recoveryCodes,
      'resetUncertain': _resetUncertain,
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      CredentialAutofillScope.sync();
      _saveDraft();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  String _message(Object error) => error is ApiException
      ? error.message
      : context.tr('Connexion au serveur impossible. Veuillez réessayer.');

  String get _setupPassword =>
      widget.password.isNotEmpty ? widget.password : _password.text;

  Future<void> _setup({bool restart = false}) async {
    setState(() {
      _busy = true;
      _error = null;
      _secret = null;
      _uri = null;
      _keyCopied = false;
      _code.clear();
    });
    try {
      if (widget.requiredEnrollment || widget.draftKey != null) {
        final status = await _request('auth/mfa');
        if (!mounted) return;
        if (status['enabled'] == true) {
          _acceptEnabled(
            status['recovery_codes'] is List
                ? List<String>.from(status['recovery_codes'] as List)
                : null,
          );
          return;
        }
      }
      if (_setupPassword.isEmpty && !widget.sessionAuthorized) return;
      final data = await _request('auth/mfa/setup', {
        'password': _setupPassword,
        'restart': restart,
      });
      if (!mounted) return;
      setState(() {
        _secret = data['secret'] as String;
        _uri = data['uri'] as String;
        _code.clear();
      });
      _saveDraft();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _acceptEnabled(List<String>? codes) {
    setState(() {
      _enabled = true;
      _activationUncertain = false;
      _secret = null;
      _uri = null;
      _code.clear();
      _password.clear();
      _recoveryCodes = codes;
    });
    widget.onEnabled();
    _saveDraft();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Future<void> _enable() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _enabling = true;
      _activationUncertain = true;
      _error = null;
    });
    _saveDraft();
    try {
      final data = await _request('auth/mfa/enable', {
        'password': _setupPassword,
        'code': _code.text.trim(),
      });
      if (!mounted) return;
      _acceptEnabled(List<String>.from(data['recovery_codes'] as List));
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.code == 'invalid-mfa') {
        _activationUncertain = false;
      }
      if (error is ApiException && error.code == 'mfa-setup-expired') {
        _activationUncertain = false;
        _secret = null;
        _uri = null;
      }
      // An interrupted response can follow a committed activation. Check the
      // actual server state before offering to skip an already enabled factor.
      if (error is! ApiException || error.code != 'invalid-mfa') {
        try {
          final status = await _request('auth/mfa');
          if (!mounted) return;
          if (status['enabled'] == true) {
            _acceptEnabled(
              status['recovery_codes'] is List
                  ? List<String>.from(status['recovery_codes'] as List)
                  : null,
            );
            return;
          }
          _activationUncertain = false;
        } catch (_) {
          // Retain the verification screen until the server can be reached.
        }
      }
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted)
        setState(() {
          _busy = false;
          _enabling = false;
        });
      _saveDraft();
    }
  }

  Future<void> _checkActivation() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await _request('auth/mfa');
      if (!mounted) return;
      if (status['enabled'] == true) {
        _acceptEnabled(
          status['recovery_codes'] is List
              ? List<String>.from(status['recovery_codes'] as List)
              : null,
        );
      } else {
        setState(() => _activationUncertain = false);
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
      _saveDraft();
    }
  }

  Future<void> _finish() async {
    if (_enabling || _finishing || _activationUncertain || _resetUncertain)
      return;
    setState(() {
      _finishing = true;
      _error = null;
    });
    try {
      await widget.onFinished();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }

  Future<void> _copy(String value, String confirmation) async {
    try {
      await copyAppText(value);
      if (!mounted) return;
      setState(() {
        _error = null;
        if (value == _secret) _keyCopied = true;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr(confirmation))));
    } catch (_) {
      if (mounted)
        setState(
          () => _error = context.tr(
            'La copie a échoué. Sélectionnez le texte pour le copier manuellement.',
          ),
        );
    }
  }

  Future<void> _confirmRestart() async {
    if (_busy || _finishing || widget.onReset == null) return;
    final needsPassword = widget.password.isEmpty && !widget.sessionAuthorized;
    final form = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('Revenir à la configuration A2F ?')),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.tr(
                    'Vous devrez reconfigurer l’A2F. La clé actuelle et vos codes de secours seront invalidés. De nouveaux codes seront générés après la réactivation.',
                  ),
                ),
                if (needsPassword) ...[
                  const SizedBox(height: 16),
                  authTextFormField(
                    controller: _password,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    validator: (value) => value == null || value.isEmpty
                        ? context.tr('Ce champ est requis.')
                        : null,
                    decoration: InputDecoration(
                      labelText: context.tr('Mot de passe'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('Annuler')),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate())
                Navigator.pop(dialogContext, true);
            },
            child: Text(context.tr('Reconfigurer l’A2F')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final wasUncertain = _resetUncertain;
    setState(() {
      _busy = true;
      _resetUncertain = true;
      _error = null;
    });
    _saveDraft();
    try {
      final result = await _request('auth/registration/mfa/restart', {
        'password': _setupPassword,
      });
      if (!mounted) return;
      setState(() {
        _enabled = false;
        _resetUncertain = false;
        _activationUncertain = false;
        _saved = false;
        _keyCopied = false;
        _secret = result['secret'] as String;
        _uri = result['uri'] as String;
        _recoveryCodes = null;
        _code.clear();
      });
      widget.onReset!();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error);
        if (!wasUncertain &&
            error is ApiException &&
            [
              'invalid-credentials',
              'registration-complete',
            ].contains(error.code)) {
          _resetUncertain = false;
        }
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _saveDraft();
      }
    }
  }

  Widget _navigationActions() {
    final disabled = _enabling || _finishing || _activationUncertain;
    final actions = <Widget>[
      if (widget.onBack != null)
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: disabled ? null : widget.onBack,
          icon: const Icon(Icons.arrow_back_rounded, size: 18),
          label: Text(context.tr('Retour')),
        ),
      if (!widget.requiredEnrollment)
        TextButton.icon(
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: disabled ? null : _finish,
          icon: const Icon(Icons.arrow_forward_rounded, size: 18),
          iconAlignment: IconAlignment.end,
          label: Text(context.tr('Passer')),
        ),
    ];
    if (actions.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < 300 &&
            MediaQuery.textScalerOf(context).scale(14) > 18;
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                actions[i],
              ],
            ],
          );
        }
        return Row(
          children: [
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: actions[i]),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_busy || _finishing) const LinearProgressIndicator(),
      if (_resetUncertain) ...[
        Text(
          context.tr(
            'La réinitialisation n’a pas pu être confirmée. Réessayez avant de poursuivre.',
          ),
          style: const TextStyle(height: 1.5),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : _confirmRestart,
          icon: const Icon(Icons.refresh),
          label: Text(context.tr('Réessayer')),
        ),
      ] else if (_enabled) ...[
        Icon(
          Icons.verified_user_outlined,
          size: 40,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Text(
            context.tr('La double authentification est activée.'),
            style: const TextStyle(fontWeight: FontWeight.w600, height: 1.5),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          context.tr(
            _recoveryCodes == null
                ? 'La confirmation du serveur a été interrompue. Votre 2FA est bien active ; renouvelez vos codes de secours dans les paramètres.'
                : 'Conservez ces codes dans un endroit sûr. Ils ne seront affichés qu’une fois. Chaque code permet une seule connexion si vous perdez votre authentificateur.',
          ),
          style: const TextStyle(height: 1.6),
        ),
        if (_recoveryCodes != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              border: Border.all(color: Theme.of(context).colorScheme.outline),
              borderRadius: BorderRadius.circular(12),
            ),
            child: authSelectableText(
              _recoveryCodes!.join('\n'),
              key: const ValueKey('mfa-recovery-codes'),
              textAlign: TextAlign.center,
              style: const TextStyle(height: 1.8),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _copy(_recoveryCodes!.join('\n'), 'Codes copiés'),
            icon: const Icon(Icons.copy_outlined),
            label: Text(context.tr('Copier les codes')),
          ),
          Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
              value: _saved,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: _finishing
                  ? null
                  : (value) {
                      setState(() => _saved = value ?? false);
                      _saveDraft();
                    },
              title: Text(context.tr('J’ai sauvegardé mes codes')),
            ),
          ),
        ],
        const SizedBox(height: 16),
        AuthStepActions(
          label: context.tr(widget.finishLabel),
          showBack: widget.onReset != null,
          onBack: _busy || _finishing ? null : _confirmRestart,
          busy: _finishing,
          onNext: _busy || _finishing || (_recoveryCodes != null && !_saved)
              ? null
              : _finish,
        ),
      ] else ...[
        Text(
          context.tr(
            'Scannez le QR code ou copiez la clé dans votre application d’authentification.',
          ),
          style: TextStyle(
            height: 1.5,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        if (_uri != null) ...[
          const SizedBox(height: 20),
          Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 232),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: TotpQrCode(key: const ValueKey('mfa-qr'), uri: _uri!),
            ),
          ),
          const SizedBox(height: 16),
          InputDecorator(
            key: const ValueKey('mfa-secret-field'),
            decoration: InputDecoration(
              labelText: context.tr('Clé de configuration'),
              contentPadding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
              suffixIcon: IconButton(
                key: const ValueKey('copy-mfa-secret'),
                tooltip: context.tr('Copier la clé'),
                onPressed: _busy || _finishing
                    ? null
                    : () => _copy(_secret!, 'Clé copiée'),
                icon: Icon(
                  _keyCopied ? Icons.check_rounded : Icons.copy_outlined,
                  size: 20,
                ),
                color: _keyCopied
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ),
            child: authSelectableText(
              _secret!,
              key: const ValueKey('mfa-secret'),
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Form(
            key: _form,
            child: KeyedSubtree(
              key: const ValueKey('enrollment-mfa-code'),
              child: authTextFormField(
                key: _codeKey,
                controller: _code,
                onTapAlwaysCalled: true,
                onTap: () => requestAuthKeyboard(_codeKey),
                enabled: !_busy && !_finishing && !_activationUncertain,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                autofillHints: const [AutofillHints.oneTimeCode],
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _enable(),
                validator: (value) =>
                    RegExp(r'^[0-9]{6}$').hasMatch(value ?? '')
                    ? null
                    : context.tr('Saisissez un code à 6 chiffres.'),
                decoration: InputDecoration(
                  labelText: context.tr('Code à 6 chiffres'),
                  helperText: context.tr('Configuration valable 10 minutes.'),
                  helperMaxLines: 2,
                  prefixIcon: const Icon(Icons.password_outlined),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            onPressed: _busy || _finishing
                ? null
                : _activationUncertain
                ? _checkActivation
                : _enable,
            icon: _enabling
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  )
                : const Icon(Icons.verified_user_outlined, size: 20),
            label: Text(
              context.tr(
                _activationUncertain
                    ? 'Vérifier l’activation'
                    : 'Activer la 2FA',
              ),
            ),
          ),
        ],
        if (widget.password.isEmpty &&
            !widget.sessionAuthorized &&
            !_enabled) ...[
          const SizedBox(height: 12),
          authTextFormField(
            key: _passwordKey,
            controller: _password,
            onTapAlwaysCalled: true,
            onTap: () => requestAuthKeyboard(_passwordKey),
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(labelText: context.tr('Mot de passe')),
          ),
        ],
        if (_uri == null)
          TextButton(
            onPressed: _busy || _finishing || _activationUncertain
                ? null
                : () => _setup(restart: widget.restartSetup),
            child: Text(context.tr('Réessayer')),
          ),
        const SizedBox(height: 12),
        _navigationActions(),
        if (!widget.requiredEnrollment)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              context.tr(
                'Sans A2F, votre compte est moins protégé. Vous pourrez l’activer dans les paramètres.',
              ),
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                height: 1.5,
                fontSize: 12,
              ),
              textAlign: TextAlign.center,
            ),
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
              height: 1.5,
            ),
          ),
        ),
      ],
    ],
  );
}
