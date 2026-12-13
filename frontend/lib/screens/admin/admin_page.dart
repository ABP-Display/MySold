import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/models/password_policy.dart';
import 'package:mysold/services/text_clipboard.dart';
import 'package:mysold/widgets/auth_layout.dart';
import 'package:mysold/widgets/auth_text_field.dart';
import 'package:mysold/widgets/mfa_enrollment.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:mysold/login_page.dart';
import 'admin_shell.dart';
import 'admin_activity.dart';
import 'admin_overview.dart';

typedef AdminRequest =
    Future<Map<String, dynamic>> Function(
      String path, [
      Map<String, dynamic>? body,
    ]);

class AdminPage extends StatefulWidget {
  const AdminPage({super.key, this.request});
  final AdminRequest? request;
  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _current = TextEditingController();
  final _confirmation = TextEditingController();
  final _search = TextEditingController();
  final _eventSearch = TextEditingController();
  Map<String, dynamic>? _selectedUser;
  List<Map<String, dynamic>> _events = [];
  int _pageSize = 10, _eventPage = 1, _eventTotal = 0;
  String _userStatus = 'all', _eventSource = 'users', _eventType = '';
  Map<String, dynamic>? _admin, _overview;
  List<Map<String, dynamic>> _users = [];
  int _page = 1, _total = 0;
  int _section = 0;
  bool _configuringMfa = false;
  Map<String, dynamic>? _pendingMfa;
  bool _loading = true, _busy = false, _changingPassword = false;
  bool _obscure = true;
  String? _error;
  AdminRequest get _request => widget.request ?? ApiClient.instance.request;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    await _run(() async {
      final session = await _request('admin/session');
      if (!mounted) return;
      _admin = session['admin'] as Map<String, dynamic>?;
      _configuringMfa = _admin?['mfaSetupPending'] == true;
      if (_ready) await _loadData();
    });
    if (mounted) setState(() => _loading = false);
  }

  bool get _needsMfa =>
      _admin != null &&
      (_admin!['mfaEnabled'] != true ||
          _admin!['recoveryRequired'] == true ||
          _admin!['mfaSetupPending'] == true ||
          _configuringMfa);
  bool get _ready =>
      _admin != null &&
      _admin!['mustChangePassword'] != true &&
      _admin!['mfaVerified'] == true &&
      !_needsMfa;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code == 'admin-unauthorized') {
        _admin = null;
        _overview = null;
        _users = [];
        _events = [];
        _selectedUser = null;
        _current.clear();
        _password.clear();
        _confirmation.clear();
      }
      _error = context.tr(error.message);
    } catch (_) {
      if (mounted)
        _error = context.tr(
          'Connexion au serveur impossible. Veuillez réessayer.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadData({int page = 1}) async {
    if (_section == 0) {
      final result = await _request('admin/overview');
      if (mounted) setState(() => _overview = result);
      return;
    }
    if (_section == 3 || _selectedUser != null) {
      await _loadEvents(page: _eventPage);
      return;
    }
    if (_section != 1) return;
    final result = await _request(
      'admin/users?page=$page&pageSize=$_pageSize&status=$_userStatus&search=${Uri.encodeComponent(_search.text.trim())}',
    );
    if (!mounted) return;
    setState(() {
      _users = (result['users'] as List)
          .map((x) => Map<String, dynamic>.from(x as Map))
          .toList();
      _total = result['total'] as int;
      _page = result['page'] as int;
      _pageSize = result['pageSize'] as int;
    });
  }

  Future<void> _loadEvents({int page = 1}) async {
    final query = Uri(
      queryParameters: {
        'page': '$page',
        'pageSize': '25',
        'source': _selectedUser != null ? 'users' : _eventSource,
        if (_selectedUser != null) 'userId': _selectedUser!['id'] as String,
        if (_selectedUser == null) 'search': _eventSearch.text.trim(),
        if (_selectedUser == null && _eventType.isNotEmpty) 'event': _eventType,
      },
    ).query;
    final result = await _request('admin/activity?$query');
    if (!mounted) return;
    setState(() {
      _events = (result['events'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      _eventPage = result['page'] as int;
      _eventTotal = result['total'] as int;
    });
  }

  void _selectSection(int value) {
    if (_busy) return;
    setState(() {
      _section = value;
      _selectedUser = null;
      _events = [];
      _eventPage = 1;
    });
    _run(() => _loadData(page: _page));
  }

  Future<void> _submit() async {
    syncAuthTextFields();
    if (_busy || !_form.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await _run(() async {
      if (_admin == null) return;
      final result = await _request('admin/password', {
        'currentPassword': _current.text,
        'password': _password.text,
        'confirmation': _confirmation.text,
      });
      if (!mounted) return;
      _admin = Map<String, dynamic>.from(result['admin'] as Map);
      _current.clear();
      _password.clear();
      _confirmation.clear();
      _changingPassword = false;
      TextInput.finishAutofillContext(shouldSave: false);
      if (_ready) await _loadData();
    });
  }

  String _date(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    return parsed == null
        ? context.tr('Aucune connexion enregistrée')
        : DateFormat.yMd(
            Localizations.localeOf(context).toLanguageTag(),
          ).add_Hm().format(parsed.toLocal());
  }

  String _bytes(dynamic value) {
    final bytes = (value as num?)?.toDouble() ?? 0;
    if (bytes < 1024) return '${bytes.toInt()} ${context.tr('octets')}';
    if (bytes < 1024 * 1024)
      return '${(bytes / 1024).toStringAsFixed(1)} ${context.tr('Kio')}';
    if (bytes < 1024 * 1024 * 1024)
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} ${context.tr('Mio')}';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} ${context.tr('Gio')}';
  }

  Widget _errorBox() => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        _error!,
        style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
      ),
    ),
  );

  InputDecoration _decoration(String label, IconData icon) =>
      InputDecoration(labelText: context.tr(label), prefixIcon: Icon(icon));

  Widget _passwordField(
    TextEditingController controller,
    String label, {
    bool login = false,
    bool confirm = false,
  }) => authTextFormField(
    key: ValueKey(label),
    controller: controller,
    enabled: !_busy,
    obscureText: _obscure,
    autocorrect: false,
    enableSuggestions: false,
    saveCredentials: login,
    autofillHints: login ? const [AutofillHints.password] : null,
    textInputAction: confirm || login
        ? TextInputAction.done
        : TextInputAction.next,
    onFieldSubmitted: confirm || login ? (_) => _submit() : null,
    decoration: _decoration(label, Icons.lock_outline_rounded).copyWith(
      suffixIcon: IconButton(
        tooltip: context.tr(_obscure ? 'Afficher' : 'Masquer'),
        onPressed: () => setState(() => _obscure = !_obscure),
        icon: Icon(
          _obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
      ),
    ),
    validator: (value) {
      if (value == null || value.isEmpty)
        return context.tr('Champ obligatoire');
      if (confirm && value != _password.text)
        return context.tr('Les mots de passe ne correspondent pas.');
      if (controller == _password && !login && !PasswordPolicy(value).valid) {
        return context.tr(
          '12 caractères minimum, majuscule, minuscule, chiffre et symbole.',
        );
      }
      return null;
    },
  );

  Widget _access() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 500),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const AuthLogo(size: 56),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      context.tr('Administration'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Semantics(
                container: true,
                headingLevel: 1,
                child: Text(
                  context.tr('Sécurisez votre accès administrateur'),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                context.tr(
                  'Remplacez le mot de passe initial avant d’accéder aux comptes.',
                ),
                style: TextStyle(
                  height: 1.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              if (_error != null) _errorBox(),
              Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _passwordField(_current, 'Mot de passe actuel'),
                    const SizedBox(height: 18),
                    _passwordField(_password, 'Nouveau mot de passe'),
                    const SizedBox(height: 12),
                    Text(
                      context.tr(
                        '12 caractères minimum, majuscule, minuscule, chiffre et symbole.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 18),
                    _passwordField(
                      _confirmation,
                      'Confirmer le mot de passe',
                      confirm: true,
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      child: _busy
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Theme.of(context).colorScheme.onPrimary,
                              ),
                            )
                          : Text(context.tr('Enregistrer et continuer')),
                    ),
                    if (_changingPassword &&
                        _admin!['mustChangePassword'] != true)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _changingPassword = false;
                                _password.clear();
                                _current.clear();
                                _confirmation.clear();
                                _error = null;
                              }),
                        child: Text(context.tr('Annuler')),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  Future<void> _logout() => _run(() async {
    await _request('admin/logout', {});
    AuthDraft.clearAll();
    if (widget.request == null) LocalAuth.instance.clearSession();
    if (!mounted) return;
    _admin = null;
    _overview = null;
    _users = [];
    _events = [];
    _selectedUser = null;
    _configuringMfa = false;
    _pendingMfa = null;
    _changingPassword = false;
    _password.clear();
    _current.clear();
    _confirmation.clear();
  });

  Future<Map<String, dynamic>> _mfaRequest(
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (path == 'auth/mfa') {
      final status = await _request('admin/mfa');
      if (status['secret'] != null) {
        _pendingMfa = status;
        return {...status, 'enabled': false};
      }
      _pendingMfa = null;
      if (_configuringMfa && status['recovery_codes'] == null) {
        throw const ApiException(
          'mfa-setup-expired',
          'Configuration A2F expirée. Recommencez la configuration.',
        );
      }
      return status;
    }
    if (path == 'auth/mfa/setup') {
      if (_pendingMfa != null) return _pendingMfa!;
      return _request('admin/mfa/setup', {});
    }
    if (path == 'auth/mfa/enable') {
      final result = await _request('admin/mfa/enable', {
        'code': body?['code'],
      });
      _admin = Map<String, dynamic>.from(result['admin'] as Map);
      _pendingMfa = null;
      if (widget.request == null) await LocalAuth.instance.initialize();
      return _request('admin/mfa');
    }
    throw StateError('Unexpected MFA operation');
  }

  Widget _mfaAccess() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                container: true,
                headingLevel: 1,
                child: Text(
                  context.tr('Protégez votre administration'),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                context.tr(
                  'L’A2F est obligatoire pour accéder à l’administration. Conservez vos codes de secours en lieu sûr.',
                ),
                style: TextStyle(
                  height: 1.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              MfaEnrollment(
                key: const ValueKey('admin-mfa-enrollment'),
                password: '',
                requiredEnrollment: true,
                sessionAuthorized: true,
                request: _mfaRequest,
                finishLabel: 'Ouvrir l’administration',
                onEnabled: () {},
                onBack: _configuringMfa && _admin!['mfaEnabled'] == true
                    ? () async {
                        await _run(() async {
                          await _request('admin/mfa/cancel', {});
                          final session = await _request('admin/session');
                          if (!mounted) return;
                          _admin = Map<String, dynamic>.from(
                            session['admin'] as Map,
                          );
                          _configuringMfa = false;
                          _pendingMfa = null;
                          await _loadData();
                        });
                      }
                    : null,
                onFinished: () async {
                  final result = await _request('admin/mfa/confirm', {
                    'saved': true,
                  });
                  if (!mounted) return;
                  _admin = Map<String, dynamic>.from(result['admin'] as Map);
                  _configuringMfa = false;
                  _pendingMfa = null;
                  if (widget.request == null)
                    await LocalAuth.instance.initialize();
                  if (mounted) await _run(_loadData);
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _reconfigureMfa() async {
    final password = TextEditingController();
    final code = TextEditingController();
    final form = GlobalKey<FormState>();
    bool busy = false;
    String? error;
    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !busy,
          child: AlertDialog(
            scrollable: true,
            title: Text(context.tr('Reconfigurer l’A2F')),
            content: SizedBox(
              width: 440,
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      context.tr(
                        'La protection actuelle reste active jusqu’à la validation du nouvel authentificateur. De nouveaux codes de secours seront générés.',
                      ),
                    ),
                    const SizedBox(height: 20),
                    authTextFormField(
                      controller: password,
                      enabled: !busy,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: _decoration(
                        'Mot de passe administrateur',
                        Icons.lock_outline,
                      ),
                      validator: (v) => v == null || v.isEmpty
                          ? context.tr('Champ obligatoire')
                          : null,
                    ),
                    const SizedBox(height: 16),
                    authTextFormField(
                      controller: code,
                      enabled: !busy,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: _decoration(
                        'Code A2F ou code de secours',
                        Icons.verified_user_outlined,
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? context.tr('Champ obligatoire')
                          : null,
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: Text(context.tr('Annuler')),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        syncAuthTextFields();
                        if (!form.currentState!.validate()) return;
                        update(() {
                          busy = true;
                          error = null;
                        });
                        try {
                          final setup = await _request('admin/mfa/setup', {
                            'password': password.text,
                            'code': code.text.trim(),
                          });
                          if (context.mounted) Navigator.pop(context, setup);
                        } on ApiException catch (e) {
                          if (context.mounted)
                            update(() {
                              busy = false;
                              error = context.tr(e.message);
                            });
                        } catch (_) {
                          if (context.mounted)
                            update(() {
                              busy = false;
                              error = context.tr(
                                'Connexion au serveur impossible. Veuillez réessayer.',
                              );
                            });
                        }
                      },
                child: Text(context.tr('Continuer')),
              ),
            ],
          ),
        ),
      ),
    );
    final result = await Navigator.of(context).push(route);
    await route.completed;
    password.dispose();
    code.dispose();
    if (mounted && result != null)
      setState(() {
        _pendingMfa = result;
        _configuringMfa = true;
        _error = null;
      });
  }

  Widget _securityContent() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        container: true,
        headingLevel: 1,
        child: Text(
          context.tr('Sécurité de l’administration'),
          style: Theme.of(
            context,
          ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        _admin!['email'] as String,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: 24),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.key_rounded, size: 28),
              const SizedBox(height: 16),
              Text(
                context.tr('Mot de passe'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              Text(
                context.tr(
                  'Un mot de passe unique protège l’accès à votre instance.',
                ),
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _changingPassword = true;
                          _error = null;
                        }),
                  child: Text(context.tr('Modifier le mot de passe')),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.verified_user_outlined, size: 28),
              const SizedBox(height: 16),
              Text(
                context.tr('Authentification à deux facteurs'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              Text(context.tr('Activée')),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: _busy ? null : _reconfigureMfa,
                  child: Text(context.tr('Reconfigurer l’A2F')),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _status(Map<String, dynamic> user) => Text(
    context.tr(
      user['mfaReconfigurationRequired'] == true
          ? 'Reconfiguration A2F requise'
          : user['temporaryPassword'] == true
          ? 'Mot de passe temporaire'
          : user['registrationComplete'] == true
          ? 'Compte actif'
          : 'Inscription en cours',
    ),
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: user['temporaryPassword'] == true
          ? Theme.of(context).colorScheme.error
          : Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  Widget _detailLine(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 20,
      runSpacing: 4,
      children: [
        Text(
          context.tr(label),
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );

  Future<void> _details(Map<String, dynamic> user) async {
    setState(() {
      _selectedUser = user;
      _events = [];
      _eventPage = 1;
    });
    await _run(_loadEvents);
  }

  Widget _userDetails() {
    final user = _selectedUser!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy
                ? null
                : () {
                    setState(() => _selectedUser = null);
                    _run(() => _loadData(page: _page));
                  },
            icon: const Icon(Icons.arrow_back_rounded),
            label: Text(context.tr('Retour aux utilisateurs')),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          user['email'] as String,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        _status(user),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.tr('Informations du compte'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 14),
                _detailLine('Création du compte', _date(user['createdAt'])),
                _detailLine('Dernière connexion', _date(user['lastLoginAt'])),
                _detailLine('Stockage attribué', _bytes(user['storageBytes'])),
                _detailLine(
                  'Authentification à deux facteurs',
                  context.tr(
                    user['mfaEnabled'] == true ? 'Activée' : 'Désactivée',
                  ),
                ),
                _detailLine('Sessions actives', '${user['sessions']}'),
                _detailLine('Documents', '${user['documents']}'),
                _detailLine('Comptes bancaires', '${user['accounts']}'),
                _detailLine('Transactions', '${user['transactions']}'),
                _detailLine('Investissements', '${user['investments']}'),
                _detailLine('Comptes partagés', '${user['sharedAccounts']}'),
                const SizedBox(height: 18),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _reset(user),
                    icon: const Icon(Icons.lock_reset_rounded),
                    label: Text(context.tr('Réinitialiser le mot de passe')),
                  ),
                ),
                if (user['mfaEnabled'] == true) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _reset(user, resetMfa: true),
                      icon: const Icon(Icons.phonelink_erase_rounded),
                      label: Text(context.tr('Réinitialiser l’A2F')),
                    ),
                  ),
                ],
                if (user['mfaReconfigurationRequired'] == true) ...[
                  const SizedBox(height: 12),
                  Text(
                    context.tr('Reconfiguration A2F requise'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        _activityContent(personal: true),
      ],
    );
  }

  Future<void> _reset(
    Map<String, dynamic> user, {
    bool resetMfa = false,
  }) async {
    final password = TextEditingController();
    final code = TextEditingController(), email = TextEditingController();
    final form = GlobalKey<FormState>();
    bool busy = false;
    String? error;
    final resetRoute = DialogRoute<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !busy,
          child: AlertDialog(
            scrollable: true,
            title: Text(
              context.tr(
                resetMfa
                    ? 'Réinitialiser l’A2F'
                    : 'Réinitialiser le mot de passe',
              ),
            ),
            content: SizedBox(
              width: 460,
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      user['email'] as String,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      context.tr(
                        resetMfa
                            ? 'Après vérification de l’identité du titulaire, cette action invalide son ancienne A2F, ses codes de secours et ses sessions. Il devra reconfigurer l’A2F avant de retrouver ses données.'
                            : 'Un mot de passe valable 24 h sera généré. Les sessions seront fermées et le titulaire devra le remplacer à sa connexion. L’A2F reste active.',
                      ),
                      style: const TextStyle(height: 1.5),
                    ),
                    const SizedBox(height: 24),
                    authTextFormField(
                      key: const ValueKey('admin-reset-confirmation'),
                      controller: password,
                      enabled: !busy,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: _decoration(
                        'Mot de passe administrateur',
                        Icons.admin_panel_settings_outlined,
                      ),
                      validator: (v) => v == null || v.isEmpty
                          ? context.tr('Champ obligatoire')
                          : null,
                    ),
                    if (resetMfa) ...[
                      const SizedBox(height: 16),
                      authTextFormField(
                        key: const ValueKey('admin-mfa-reset-code'),
                        controller: code,
                        enabled: !busy,
                        decoration: _decoration(
                          'Code A2F ou code de secours',
                          Icons.verified_user_outlined,
                        ),
                        validator: (v) => v == null || v.trim().isEmpty
                            ? context.tr('Champ obligatoire')
                            : null,
                      ),
                      const SizedBox(height: 16),
                      authTextFormField(
                        key: const ValueKey('admin-mfa-reset-email'),
                        controller: email,
                        enabled: !busy,
                        autocorrect: false,
                        decoration: _decoration(
                          'Confirmer l’e-mail du compte concerné',
                          Icons.person_outline,
                        ),
                        validator: (v) =>
                            v?.trim().toLowerCase() == user['email']
                            ? null
                            : context.tr(
                                'Saisissez l’adresse e-mail du compte concerné.',
                              ),
                      ),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: Text(context.tr('Annuler')),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        syncAuthTextFields();
                        if (!form.currentState!.validate()) return;
                        update(() {
                          busy = true;
                          error = null;
                        });
                        try {
                          final value = await _request(
                            'admin/users/${user['id']}/${resetMfa ? 'reset-mfa' : 'temporary-password'}',
                            {
                              'password': password.text,
                              if (resetMfa) ...{
                                'code': code.text.trim(),
                                'emailConfirmation': email.text
                                    .trim()
                                    .toLowerCase(),
                              },
                            },
                          );
                          if (context.mounted) Navigator.pop(context, value);
                        } on ApiException catch (e) {
                          if (context.mounted)
                            update(() {
                              error = context.tr(e.message);
                              busy = false;
                            });
                        } catch (_) {
                          if (context.mounted)
                            update(() {
                              error = context.tr(
                                'Connexion au serveur impossible. Veuillez réessayer.',
                              );
                              busy = false;
                            });
                        }
                      },
                child: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        context.tr(
                          resetMfa
                              ? 'Réinitialiser l’A2F'
                              : 'Générer le mot de passe',
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
    final result = await Navigator.of(context).push(resetRoute);
    await resetRoute.completed;
    password.dispose();
    code.dispose();
    email.dispose();
    if (!mounted || result == null) return;
    if (resetMfa) {
      setState(() {
        _selectedUser = {
          ...user,
          'mfaEnabled': false,
          'mfaReconfigurationRequired': true,
          'sessions': 0,
        };
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'L’A2F a été réinitialisée. Une nouvelle configuration sera imposée à la connexion.',
            ),
          ),
        ),
      );
      await _run(() => _loadData(page: _page));
      return;
    }
    if (_selectedUser?['id'] == user['id']) {
      setState(
        () =>
            _selectedUser = {...user, 'temporaryPassword': true, 'sessions': 0},
      );
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(context.tr('Mot de passe temporaire créé')),
        content: SizedBox(
          width: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(result['email'] as String),
              const SizedBox(height: 16),
              Text(
                context.tr(
                  'Affiché une seule fois. Communiquez-le au titulaire par un canal privé.',
                ),
                style: const TextStyle(height: 1.5),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: authSelectableText(
                        result['temporaryPassword'] as String,
                      ),
                    ),
                    IconButton(
                      tooltip: context.tr('Copier'),
                      icon: const Icon(Icons.copy_rounded),
                      onPressed: () async {
                        try {
                          await copyAppText(
                            result['temporaryPassword'] as String,
                          );
                          if (context.mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(context.tr('Copié'))),
                            );
                        } catch (_) {
                          if (context.mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  context.tr(
                                    'Copie impossible. Sélectionnez le texte pour le copier.',
                                  ),
                                ),
                              ),
                            );
                        }
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                context.trParams('Expire le {date}', {
                  'date': _date(result['expiresAt']),
                }),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Fermer')),
          ),
        ],
      ),
    );
    if (mounted) await _run(() => _loadData(page: _page));
  }

  Widget _usersList(bool wide) {
    if (_users.isEmpty)
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(child: Text(context.tr('Aucun compte trouvé.'))),
      );
    if (!wide)
      return Column(
        children: _users
            .map(
              (user) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        user['email'] as String,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      _status(user),
                      const SizedBox(height: 14),
                      _detailLine(
                        'Dernière connexion',
                        _date(user['lastLoginAt']),
                      ),
                      _detailLine(
                        'Stockage attribué',
                        _bytes(user['storageBytes']),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: _busy ? null : () => _details(user),
                        child: Text(context.tr('Voir le compte')),
                      ),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
      );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        dataRowMinHeight: 76,
        dataRowMaxHeight: 88,
        columns: [
          'Compte',
          'Création du compte',
          'Dernière connexion',
          'Stockage attribué',
          'A2F',
          'Actions',
        ].map((label) => DataColumn(label: Text(context.tr(label)))).toList(),
        rows: _users
            .map(
              (user) => DataRow(
                onSelectChanged: _busy ? null : (_) => _details(user),
                cells: [
                  DataCell(
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(user['email'] as String),
                        const SizedBox(height: 5),
                        _status(user),
                      ],
                    ),
                  ),
                  DataCell(Text(_date(user['createdAt']))),
                  DataCell(Text(_date(user['lastLoginAt']))),
                  DataCell(Text(_bytes(user['storageBytes']))),
                  DataCell(
                    Icon(
                      user['mfaEnabled'] == true
                          ? Icons.verified_user_outlined
                          : Icons.shield_outlined,
                      semanticLabel: context.tr(
                        user['mfaEnabled'] == true ? 'Activée' : 'Désactivée',
                      ),
                    ),
                  ),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: context.tr('Voir le compte'),
                          onPressed: _busy ? null : () => _details(user),
                          icon: const Icon(Icons.open_in_new_rounded),
                        ),
                        IconButton(
                          tooltip: context.tr('Réinitialiser le mot de passe'),
                          onPressed: _busy ? null : () => _reset(user),
                          icon: const Icon(Icons.lock_reset_rounded),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _heading(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        headingLevel: 1,
        child: Text(
          context.tr(title),
          style: Theme.of(
            context,
          ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      const SizedBox(height: 10),
      Text(
        context.tr(subtitle),
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          height: 1.5,
        ),
      ),
      const SizedBox(height: 28),
    ],
  );

  Widget _usersContent(double width) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(
        'Comptes utilisateurs',
        'Consultez les comptes, leurs protections et leur activité.',
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              authTextFormField(
                key: const ValueKey('admin-search'),
                controller: _search,
                enabled: !_busy,
                autocorrect: false,
                textInputAction: TextInputAction.search,
                onFieldSubmitted: (_) => _run(_loadData),
                decoration:
                    _decoration(
                      'Rechercher par e-mail',
                      Icons.search_rounded,
                    ).copyWith(
                      suffixIcon: IconButton(
                        tooltip: context.tr('Rechercher'),
                        onPressed: _busy ? null : () => _run(_loadData),
                        icon: const Icon(Icons.arrow_forward_rounded),
                      ),
                    ),
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<String>(
                initialValue: _userStatus,
                isExpanded: true,
                decoration: _decoration(
                  'État des comptes',
                  Icons.filter_list_rounded,
                ),
                items:
                    const {
                          'all': 'Tous les comptes',
                          'complete': 'Comptes actifs',
                          'pending': 'Inscriptions en cours',
                          'unprotected': 'Sans A2F',
                        }.entries
                        .map(
                          (e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(context.tr(e.value)),
                          ),
                        )
                        .toList(),
                onChanged: _busy
                    ? null
                    : (v) {
                        setState(() => _userStatus = v!);
                        _run(_loadData);
                      },
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 20),
      Card(clipBehavior: Clip.antiAlias, child: _usersList(width >= 800)),
      AdminPagination(
        page: _page,
        total: _total,
        size: _pageSize,
        busy: _busy,
        onPage: (p) => _run(() => _loadData(page: p)),
        onSize: (n) {
          setState(() => _pageSize = n);
          _run(_loadData);
        },
      ),
    ],
  );

  Widget _activityContent({bool personal = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(
        personal ? 'Activité du compte' : 'Journaux utilisateurs',
        'Événements de connexion et de sécurité, sans contenu financier ni secrets.',
      ),
      if (!personal) ...[
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final e in const {
              'users': 'Utilisateurs',
              'administration': 'Administration',
            }.entries)
              ChoiceChip(
                label: Text(context.tr(e.value)),
                selected: _eventSource == e.key,
                onSelected: _busy
                    ? null
                    : (_) {
                        setState(() {
                          _eventSource = e.key;
                          _eventType = '';
                        });
                        _run(_loadEvents);
                      },
              ),
          ],
        ),
        const SizedBox(height: 20),
        authTextFormField(
          key: const ValueKey('admin-event-search'),
          controller: _eventSearch,
          enabled: !_busy,
          onFieldSubmitted: (_) => _run(_loadEvents),
          textInputAction: TextInputAction.search,
          decoration: _decoration('Rechercher par e-mail', Icons.search)
              .copyWith(
                suffixIcon: IconButton(
                  tooltip: context.tr('Rechercher'),
                  icon: const Icon(Icons.arrow_forward),
                  onPressed: _busy ? null : () => _run(_loadEvents),
                ),
              ),
        ),
        const SizedBox(height: 16),
        if (_eventSource == 'users')
          DropdownButtonFormField<String>(
            key: ValueKey(_eventSource),
            initialValue: _eventType,
            isExpanded: true,
            decoration: _decoration('Type d’événement', Icons.tune_rounded),
            items: [
              DropdownMenuItem(
                value: '',
                child: Text(context.tr('Tous les événements')),
              ),
              ...adminEventLabels.entries.map(
                (e) => DropdownMenuItem(
                  value: e.key,
                  child: Text(context.tr(e.value)),
                ),
              ),
            ],
            onChanged: _busy
                ? null
                : (v) {
                    setState(() => _eventType = v!);
                    _run(_loadEvents);
                  },
          ),
        const SizedBox(height: 20),
      ],
      Card(
        child: AdminActivityList(events: _events, date: _date),
      ),
      AdminPagination(
        page: _eventPage,
        total: _eventTotal,
        size: 25,
        busy: _busy,
        onPage: (p) => _run(() => _loadEvents(page: p)),
      ),
      Text(
        context.tr(
          'Les journaux utilisateurs commencent à l’activation de cette version.',
        ),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );

  Widget _dashboard(double width) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_error != null) _errorBox(),
      if (_busy) ...[
        const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: 20),
      ],
      if (_section == 0) ...[
        _heading(
          'Vue d’ensemble',
          'Les indicateurs de votre instance, sans accès au contenu financier des utilisateurs.',
        ),
        if (_overview != null)
          AdminOverview(
            data: _overview!,
            bytes: _bytes,
            date: _date,
            onUsers: () => _selectSection(1),
            onActivity: () => _selectSection(3),
          ),
      ],
      if (_section == 1)
        _selectedUser == null ? _usersContent(width) : _userDetails(),
      if (_section == 2) _securityContent(),
      if (_section == 3) _activityContent(),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (_loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_admin == null) return const LoginPage();
    if (_ready && !_changingPassword)
      return AdminShell(
        section: _section,
        viewKey: (
          _section,
          _selectedUser?['id'],
          _page,
          _pageSize,
          _userStatus,
          _eventPage,
        ),
        email: _admin!['email'] as String,
        busy: _busy,
        onSection: _selectSection,
        onRefresh: () => _run(() => _loadData(page: _page)),
        onLogout: _logout,
        content: (context, width) => _dashboard(width),
      );
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (viewport.maxHeight - 40).clamp(0, double.infinity),
              ),
              child: Center(
                child:
                    _admin!['mustChangePassword'] == true || _changingPassword
                    ? _access()
                    : _mfaAccess(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    for (final controller in [
      _password,
      _current,
      _confirmation,
      _search,
      _eventSearch,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }
}
