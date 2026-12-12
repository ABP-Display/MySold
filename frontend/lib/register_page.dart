import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/data/pin_lock_policy.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/login_page.dart';
import 'package:mysold/main.dart';
import 'package:mysold/models/password_policy.dart';
import 'package:mysold/providers/user_data_provider.dart';
import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/screens/settings/language_provider.dart';
import 'package:mysold/screens/settings/theme_settings.dart';
import 'package:mysold/services/auth_service.dart';
import 'package:mysold/widgets/auth_keyboard.dart';
import 'package:mysold/widgets/auth_text_field.dart';
import 'package:mysold/widgets/auth_layout.dart';
import 'package:mysold/widgets/auth_step_actions.dart';
import 'package:mysold/widgets/account_autofill_group.dart';
import 'package:mysold/widgets/credential_autofill.dart';
import 'package:mysold/widgets/legal_acceptance_notice.dart';
import 'package:mysold/widgets/mfa_enrollment.dart';

class Register extends StatefulWidget {
  final MfaRequest? mfaRequest;
  const Register({super.key, this.mfaRequest});
  @override
  State<Register> createState() => _RegisterFlowState();
}

class _RegisterFlowState extends State<Register> with WidgetsBindingObserver {
  final _forms = List.generate(5, (_) => GlobalKey<FormState>());
  final _scrollController = ScrollController();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _pin = TextEditingController();
  final _fieldKeys =
      <TextEditingController, GlobalKey<FormFieldState<String>>>{};
  final _visitedSteps = <int>{0};
  bool _restartMfa = false;
  int _step = 0;
  bool _busy = false, _completed = false, _restoring = false;
  bool _hidePassword = true, _hideConfirmation = true, _hidePin = true;
  bool _mfaEnabled = false, _mfaReviewed = false;
  bool _legalAccepted = false;
  String? _createdUid, _error;
  String _currency = CurrencyProvider.defaultCurrencyCode;
  String _language = LanguageProvider.defaultLanguageCode;
  String _theme = AppThemes.defaultThemeName;
  String _reconnection = 'always';
  int _lockDelay = 5;
  ColorScheme get _colors => AppThemes.themeFor(_theme).colorScheme;
  String _t(String key) => AppLocalizations(Locale(_language)).t(key);
  Map<String, TextEditingController> get _controllers => {
    'firstName': _firstName,
    'lastName': _lastName,
    'email': _email,
    'phone': _phone,
    'password': _password,
    'confirmation': _confirmation,
    'pin': _pin,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final draft = AuthDraft.read('register');
    final user = LocalAuth.instance.currentUser;
    if (user == null || draft['uid'] == null || draft['uid'] == user.uid) {
      for (final entry in _controllers.entries) {
        entry.value.text = draft[entry.key] as String? ?? '';
      }
      final oldStep = (draft['step'] as int? ?? 0).clamp(0, 4);
      _step = draft['schema'] == 2 ? oldStep : [1, 2, 0, 3, 4][oldStep];
      if (draft.isEmpty) _step = 0;
      _currency = CurrencyProvider.optionForCode(
        draft['currency'] as String?,
      ).code;
      _language = LanguageProvider.normalizeLanguageCode(
        draft['language'] as String?,
      );
      _theme = AppThemes.normalizeThemeName(draft['theme']);
      _reconnection = draft['reconnection'] == 'never' ? 'never' : 'always';
      _lockDelay = PinLockPolicy(
        _reconnection,
        draft['lockDelay'] ?? 5,
      ).minutes;
      _createdUid = draft['uid'] as String?;
      _mfaReviewed = draft['mfaReviewed'] == true;
      _restartMfa = draft['restartMfa'] == true;
      _legalAccepted = draft['legalAccepted'] == true;
    }
    if (user?.registrationPending == true) {
      _createdUid = user!.uid;
      _email.text = user.email;
      if (_step < 2 || _step == 4 && !_mfaReviewed) _step = 3;
      _restoreProfile();
    } else if (_createdUid != null) {
      AuthDraft.write('login', {
        'email': _email.text,
        'password': _password.text,
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goToLogin();
      });
    } else if (_step >= 3) {
      _step = 2;
    }
    final mfa = AuthDraft.read('mfa');
    _mfaEnabled = mfa['uid'] == _createdUid && mfa['enabled'] == true;
    _visitedSteps.addAll(List.generate(_step + 1, (i) => i));
    for (final controller in _controllers.values) {
      controller.addListener(_saveDraft);
    }
    _scrollController.addListener(_saveDraft);
    AuthDraft.write('route', {'page': 'register'});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController.jumpTo(
          ((draft['scroll'] as num?)?.toDouble() ?? 0).clamp(
            0,
            _scrollController.position.maxScrollExtent,
          ),
        );
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      CredentialAutofillScope.sync();
      _saveDraft();
    }
  }

  Future<void> _restoreProfile() async {
    _restoring = true;
    try {
      final result = await context.read<AuthService>().registrationProfile();
      if (!mounted) return;
      final profile = Map<String, dynamic>.from(result['profile'] as Map);
      setState(() {
        for (final name in ['firstName', 'lastName', 'phone']) {
          if (_controllers[name]!.text.isEmpty)
            _controllers[name]!.text = profile[name] as String? ?? '';
        }
        final draft = AuthDraft.read('register');
        if (!draft.containsKey('theme'))
          _theme = AppThemes.normalizeThemeName(profile['theme']);
        if (!draft.containsKey('language'))
          _language = LanguageProvider.normalizeLanguageCode(
            profile['languageCode'] as String?,
          );
        if (!draft.containsKey('currency'))
          _currency = CurrencyProvider.optionForCode(
            profile['currencyCode'] as String?,
          ).code;
      });
    } catch (_) {
      // The tab draft remains available when the server cannot be reached.
    } finally {
      _restoring = false;
      if (mounted) _saveDraft();
    }
  }

  void _saveDraft() {
    if (_restoring || _completed) return;
    AuthDraft.write('register', {
      'schema': 2,
      for (final entry in _controllers.entries) entry.key: entry.value.text,
      'step': _step,
      'uid': _createdUid,
      'currency': _currency,
      'language': _language,
      'theme': _theme,
      'reconnection': _reconnection,
      'lockDelay': _lockDelay,
      'mfaReviewed': _mfaReviewed,
      'restartMfa': _restartMfa,
      'legalAccepted': _legalAccepted,
      'scroll': _scrollController.hasClients ? _scrollController.offset : 0,
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final controller in _controllers.values) {
      controller.removeListener(_saveDraft);
      controller.dispose();
    }
    _scrollController.removeListener(_saveDraft);
    _scrollController.dispose();
    super.dispose();
  }

  void _goToLogin() {
    _saveDraft();
    AuthDraft.write('route', {'page': 'login'});
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const LoginPage()));
  }

  void _changeStep(int step) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _step = step;
      _visitedSteps.add(step);
      _error = null;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _saveDraft();
  }

  Map<String, dynamic> _profile({bool withPin = false}) => {
    'firstName': _firstName.text.trim(),
    'lastName': _lastName.text.trim(),
    'phone': _phone.text.trim(),
    'theme': AppThemes.normalizeThemeName(_theme),
    'currency': CurrencyProvider.optionForCode(_currency).symbol,
    'currencyCode': _currency,
    'language': LanguageProvider.optionForCode(_language).name,
    'languageCode': _language,
    if (withPin) ...{
      'pin': sha256.convert(utf8.encode(_pin.text)).toString(),
      'reconnectionFrequency': _reconnection,
      'lockDelayMinutes': _reconnection == 'always' ? _lockDelay : 0,
    },
  };

  Future<void> _continue() async {
    CredentialAutofillScope.sync();
    if (_step == 4 && !_legalAccepted) {
      setState(
        () => _error = _t(
          'Acceptez les CGU, la politique de confidentialité et la politique relative aux cookies.',
        ),
      );
      return;
    }
    if (_busy || !_forms[_step].currentState!.validate()) return;
    if (_step < 2) {
      _changeStep(_step + 1);
      return;
    }
    if (_step == 2) {
      await _prepareMfa();
      return;
    }
    if (_step == 4) await _finishRegistration();
  }

  Future<void> _prepareMfa() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = context.read<AuthService>();
      var user =
          _createdUid != null && auth.currentUser?.registrationPending == true
          ? auth.currentUser
          : await auth.resumeRegistration(_email.text);
      if (user == null) {
        user = await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          additionalData: _profile(),
        );
      } else if (_restartMfa) {
        user = await auth.updatePendingCredentials(
          _email.text.trim(),
          _password.text,
        );
      }
      if (!mounted) return;
      if (user == null) {
        setState(
          () => _error = _t(
            'Impossible de créer ce compte. Vérifiez vos informations et réessayez.',
          ),
        );
        return;
      }
      _createdUid = user.uid;
      _mfaReviewed = false;
      TextInput.finishAutofillContext();
      _changeStep(3);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is ApiException
              ? _t(error.message)
              : _t('Connexion au serveur impossible. Veuillez réessayer.'),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishRegistration() async {
    if (!_mfaReviewed) {
      _changeStep(3);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = context.read<AuthService>();
      final user = auth.currentUser;
      if (user == null) {
        _goToLogin();
        return;
      }
      await auth.completeRegistration(
        profile: _profile(withPin: true),
        skipMfa: !_mfaEnabled,
        legalAccepted: _legalAccepted,
      );
      if (!mounted) return;
      _completed = true;
      AuthDraft.clearAll();
      AuthDraft.write('unlocked', {'uid': user.uid});
      final references = context.read<UserDataProvider>();
      references.setUser(user.uid);
      await references.ensureReferences();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) =>
              UserPreferencesLoader(user: user, child: const HomeScreen()),
        ),
        (_) => false,
      );
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is ApiException
              ? _t(error.message)
              : _t('Connexion au serveur impossible. Veuillez réessayer.'),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppThemes.themeFor(_theme).scaffoldBackgroundColor,
    child: Localizations.override(
      context: context,
      locale: Locale(_language),
      delegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      child: AuthScaffold(
        theme: AppThemes.themeFor(_theme),
        headerIcon: [
          Icons.tune,
          Icons.person_outline,
          Icons.lock_outline,
          Icons.verified_user_outlined,
          Icons.pin_outlined,
        ][_step],
        scrollController: _scrollController,
        formBuilder: (context, compact) =>
            _formPanel(context, compact: compact),
      ),
    ),
  );

  Widget _formPanel(BuildContext context, {required bool compact}) {
    const titles = [
      'À votre image',
      'Faisons connaissance',
      'Protégez votre espace',
      'Double authentification',
      'PIN et sécurité',
    ];
    const descriptions = [
      'Choisissez votre thème, votre langue et votre devise. Les changements s’appliquent immédiatement.',
      'Quelques informations pour créer votre profil.',
      'Choisissez un mot de passe pour protéger votre compte.',
      'Un code supplémentaire à chaque connexion.',
      'Choisissez votre PIN et vos préférences de verrouillage avant de créer votre compte.',
    ];
    return Padding(
      padding: EdgeInsets.all(compact ? 22 : 40),
      child: CredentialAutofillScope(
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _progress(),
              const SizedBox(height: 28),
              Text(
                _t(titles[_step]),
                style: TextStyle(
                  color: _colors.onSurface,
                  fontSize: 27,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.8,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _t(descriptions[_step]),
                style: TextStyle(
                  color: _colors.onSurfaceVariant,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 26),
              for (var index = 0; index < 5; index++)
                if (_visitedSteps.contains(index))
                  Offstage(
                    offstage: _step != index,
                    child: TickerMode(
                      enabled: _step == index,
                      child: index == 3
                          ? MfaEnrollment(
                              draftKey: _createdUid,
                              request: widget.mfaRequest,
                              password: _password.text,
                              finishLabel: 'Continuer',
                              restartSetup: _restartMfa,
                              onReset: () {
                                setState(() {
                                  _mfaEnabled = false;
                                  _mfaReviewed = false;
                                  _restartMfa = false;
                                });
                                _saveDraft();
                              },
                              onBack: !_mfaEnabled
                                  ? () {
                                      AuthDraft.clear("mfa");
                                      _restartMfa = true;
                                      _visitedSteps.remove(3);
                                      _changeStep(2);
                                    }
                                  : null,
                              onEnabled: () {
                                _mfaEnabled = true;
                                _saveDraft();
                              },
                              onFinished: () async {
                                _mfaReviewed = true;
                                _changeStep(4);
                              },
                            )
                          : Form(
                              key: _forms[index],
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              child: AbsorbPointer(
                                absorbing: _busy,
                                child: switch (index) {
                                  0 => _preferences(context),
                                  1 => _profileFields(),
                                  2 => _securityFields(),
                                  _ => _pinFields(),
                                },
                              ),
                            ),
                    ),
                  ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(color: _colors.error, height: 1.5),
                  ),
                ),
              ],
              if (_step != 3) ...[
                const SizedBox(height: 24),
                if (_step == 4) ...[
                  LegalAcceptanceNotice(
                    enabled: !_busy,
                    value: _legalAccepted,
                    onChanged: (value) {
                      setState(() {
                        _legalAccepted = value;
                        _error = null;
                      });
                      _saveDraft();
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                AuthStepActions(
                  label: _t(
                    _busy
                        ? 'Création en cours…'
                        : _step == 4
                        ? 'Créer mon compte'
                        : 'Continuer',
                  ),
                  busy: _busy,
                  onNext: _busy || (_step == 4 && !_legalAccepted)
                      ? null
                      : _continue,
                  showBack: _step > 0,
                  onBack: _busy ? null : () => _changeStep(_step - 1),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    _t('Déjà un compte ?'),
                    style: TextStyle(
                      color: _colors.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _goToLogin,
                    child: Text(_t('Se connecter')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progress() => Semantics(
    label: _t('Étape {current} sur {total}')
        .replaceAll('{current}', (_step + 1).toString())
        .replaceAll('{total}', '5'),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(5, (index) {
        final active = index <= _step;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: index == 4 ? 0 : 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: active ? _colors.primary : _colors.outlineVariant,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  (index + 1).toString() +
                      '. ' +
                      _t(
                        [
                          'Préférences',
                          'Profil',
                          'Mot de passe',
                          '2FA',
                          'PIN',
                        ][index],
                      ),
                  style: TextStyle(
                    fontSize: 11,
                    color: active ? _colors.primary : _colors.onSurfaceVariant,
                    fontWeight: index == _step
                        ? FontWeight.w700
                        : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    ),
  );

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? _t('Ce champ est requis.') : null;

  Widget _field(
    TextEditingController controller,
    String label,
    IconData icon, {
    TextInputType? keyboard,
    Iterable<String>? autofill,
    String? Function(String?)? validator,
    bool obscure = false,
    VoidCallback? toggle,
    String? helper,
    List<TextInputFormatter>? formatters,
    int? maxLength,
  }) {
    Widget field = authTextFormField(
      enabled: !_busy,
      name: controller == _confirmation
          ? "confirm-password"
          : controller == _password
          ? "new-password"
          : null,
      key: _fieldKeys.putIfAbsent(
        controller,
        () => GlobalKey<FormFieldState<String>>(),
      ),
      controller: controller,
      onTapAlwaysCalled: true,
      onTap: () => requestAuthKeyboard(_fieldKeys[controller]!),
      keyboardType: keyboard,
      autofillHints: autofill,
      saveCredentials:
          autofill?.any(
            (hint) =>
                hint == AutofillHints.username ||
                hint == AutofillHints.newPassword,
          ) ??
          false,
      obscureText: obscure,
      autocorrect: toggle == null && keyboard == TextInputType.name,
      enableSuggestions: toggle == null,
      textInputAction: TextInputAction.next,
      inputFormatters: formatters,
      maxLength: maxLength,
      validator: validator ?? _required,
      decoration: InputDecoration(
        labelText: _t(label),
        prefixIcon: Icon(icon, size: 19),
        helperText: helper == null ? null : _t(helper),
        helperMaxLines: 3,
        counterText: '',
        suffixIcon: toggle == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: _t(obscure ? 'Afficher' : 'Masquer'),
                    onPressed: toggle,
                    icon: Icon(
                      obscure
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20,
                    ),
                  ),
                ],
              ),
      ),
    );
    final hint = autofill?.firstOrNull;
    if (hint == AutofillHints.username || hint == AutofillHints.newPassword) {
      field = CredentialAutofillField(
        controller: controller,
        name: hint == AutofillHints.username
            ? 'username'
            : controller == _confirmation
            ? 'confirm-password'
            : 'new-password',
        autocomplete: hint == AutofillHints.username
            ? 'username'
            : 'new-password',
        obscure: obscure,
        child: field,
      );
    }
    return Padding(padding: const EdgeInsets.only(bottom: 16), child: field);
  }

  Widget _profileFields() => Column(
    children: [
      _field(
        _lastName,
        'Nom',
        Icons.person_outline,
        keyboard: TextInputType.name,
        autofill: const [AutofillHints.familyName],
      ),
      _field(
        _firstName,
        'Prénom',
        Icons.person_outline,
        keyboard: TextInputType.name,
        autofill: const [AutofillHints.givenName],
      ),
      _field(
        _email,
        'Adresse e-mail',
        Icons.mail_outline,
        keyboard: TextInputType.emailAddress,
        autofill: const [AutofillHints.username],
        validator: (value) =>
            value == null ||
                !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim()) ||
                value.trim().length > 254
            ? _t('Adresse email invalide.')
            : null,
      ),
      _field(
        _phone,
        'Téléphone',
        Icons.phone_outlined,
        keyboard: TextInputType.phone,
        autofill: const [AutofillHints.telephoneNumber],
      ),
    ],
  );

  Widget _securityFields() => Column(
    children: [
      AutofillIdentifier(controller: _email),
      _field(
        _password,
        'Mot de passe',
        Icons.lock_outline,
        autofill: const [AutofillHints.newPassword],
        obscure: _hidePassword,
        toggle: () => setState(() => _hidePassword = !_hidePassword),
        validator: (value) => PasswordPolicy(value ?? '').valid
            ? null
            : _t(
                'Choisissez un mot de passe respectant les critères indiqués.',
              ),
      ),
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: _password,
        builder: (context, value, _) {
          final policy = PasswordPolicy(value.text);
          final criteria = [
            ('De 12 à 256 caractères', policy.length),
            ('Une lettre majuscule', policy.uppercase),
            ('Une lettre minuscule', policy.lowercase),
            ('Un chiffre', policy.digit),
            ('Un symbole', policy.symbol),
          ];
          final fulfilled = criteria.where((item) => item.$2).length;
          return Container(
            margin: const EdgeInsets.only(bottom: 20),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _colors.surfaceContainerHighest,
              border: Border.all(color: _colors.outlineVariant),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _t('Critères du mot de passe'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      fulfilled.toString() + '/5',
                      style: TextStyle(color: _colors.primary),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: fulfilled / 5,
                  minHeight: 4,
                  borderRadius: BorderRadius.circular(4),
                ),
                const SizedBox(height: 10),
                for (final item in criteria)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Semantics(
                      checked: item.$2,
                      child: Row(
                        children: [
                          Icon(
                            item.$2
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            size: 17,
                            color: item.$2
                                ? _colors.primary
                                : _colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              _t(item.$1),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
      _field(
        _confirmation,
        'Confirmer le mot de passe',
        Icons.lock_outline,
        autofill: const [AutofillHints.newPassword],
        obscure: _hideConfirmation,
        toggle: () => setState(() => _hideConfirmation = !_hideConfirmation),
        validator: (value) =>
            value != _password.text || value == null || value.isEmpty
            ? _t('Les mots de passe ne correspondent pas.')
            : null,
      ),
    ],
  );

  Widget _pinFields() => Column(
    children: [
      _field(
        _pin,
        'PIN (6 chiffres)',
        Icons.dialpad_outlined,
        keyboard: TextInputType.number,
        autofill: AccountAutofillGroup.pinHints,
        obscure: _hidePin,
        toggle: () => setState(() => _hidePin = !_hidePin),
        formatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: 6,
        helper: 'Ce code verrouille votre interface MySold.',
        validator: (value) =>
            value == null || !RegExp(r'^\d{6}$').hasMatch(value)
            ? _t('Le code PIN doit contenir 6 chiffres.')
            : null,
      ),
      DropdownButtonFormField<String>(
        key: const ValueKey('signup-pin-policy'),
        initialValue: _reconnection,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: _t('Demander le PIN au retour dans l’application'),
          prefixIcon: const Icon(Icons.shield_outlined, size: 19),
        ),
        items: ['never', 'always']
            .map(
              (value) => DropdownMenuItem(
                value: value,
                child: Text(_t(value == 'always' ? 'Toujours' : 'Jamais')),
              ),
            )
            .toList(),
        onChanged: (value) {
          setState(() => _reconnection = value ?? _reconnection);
          _saveDraft();
        },
      ),
      const SizedBox(height: 12),
      if (_reconnection == 'never')
        Text(
          _t(
            'Pour votre sécurité, il est préférable d’activer la demande du PIN. Avec « Jamais », il sera demandé uniquement lors de la reconnexion à votre compte.',
          ),
          style: TextStyle(color: _colors.error, height: 1.5),
        )
      else
        DropdownButtonFormField<int>(
          key: const ValueKey('signup-pin-delay'),
          initialValue: _lockDelay,
          isExpanded: true,
          decoration: InputDecoration(labelText: _t('Délai de verrouillage')),
          items: PinLockPolicy.delays.entries
              .map(
                (entry) => DropdownMenuItem(
                  value: entry.key,
                  child: Text(_t(entry.value)),
                ),
              )
              .toList(),
          onChanged: (value) {
            setState(() => _lockDelay = value ?? 0);
            _saveDraft();
          },
        ),
    ],
  );

  Widget _preferences(BuildContext context) => Column(
    children: [
      DropdownButtonFormField<String>(
        key: const ValueKey('signup-theme'),
        initialValue: _theme,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: _t('Thème'),
          prefixIcon: const Icon(Icons.palette_outlined, size: 19),
        ),
        items: AppThemes.themes.keys
            .map(
              (name) => DropdownMenuItem(
                value: name,
                child: Text(_t(AppThemes.labelFor(name))),
              ),
            )
            .toList(),
        onChanged: (value) {
          setState(() => _theme = value ?? _theme);
          _saveDraft();
        },
      ),
      const SizedBox(height: 18),
      DropdownButtonFormField<String>(
        key: const ValueKey('signup-language'),
        initialValue: _language,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: _t('Langue'),
          prefixIcon: const Icon(Icons.translate, size: 19),
        ),
        items: LanguageProvider.languages
            .map(
              (option) => DropdownMenuItem(
                value: option.code,
                child: Text(option.name),
              ),
            )
            .toList(),
        onChanged: (value) {
          setState(() => _language = value ?? _language);
          _saveDraft();
        },
      ),
      const SizedBox(height: 18),
      DropdownButtonFormField<String>(
        key: const ValueKey('signup-currency'),
        initialValue: _currency,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: _t('Devise'),
          prefixIcon: const Icon(Icons.payments_outlined, size: 19),
        ),
        items: CurrencyProvider.currencies
            .map(
              (option) => DropdownMenuItem(
                value: option.code,
                child: Text(
                  option.localizedLabel(context),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
            .toList(),
        onChanged: (value) {
          setState(() => _currency = value ?? _currency);
          _saveDraft();
        },
      ),
    ],
  );
}
