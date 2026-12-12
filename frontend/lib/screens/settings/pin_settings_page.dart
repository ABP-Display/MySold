import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mysold/data/document_store.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/data/pin_lock_policy.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/services/security_gate.dart';
import 'package:mysold/widgets/account_autofill_group.dart';
import 'package:mysold/widgets/app_design.dart';
import 'package:mysold/widgets/auth_text_field.dart';
import 'package:mysold/widgets/credential_autofill.dart';

class PinSettingsPage extends StatefulWidget {
  const PinSettingsPage({super.key});
  @override
  State<PinSettingsPage> createState() => _PinSettingsPageState();
}

class _PinSettingsPageState extends State<PinSettingsPage> {
  final _form = GlobalKey<FormState>();
  final _pin = TextEditingController(), _confirmation = TextEditingController();
  String _frequency = 'never';
  int _delay = 0;
  bool _loading = true, _saving = false, _loaded = false;
  String? _error;
  DocumentReference<Map<String, dynamic>> get _ref => DocumentStore.instance
      .doc('users/${LocalAuth.instance.currentUser!.uid}');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pin.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = (await _ref.get()).data() ?? {};
      final policy = PinLockPolicy(
        data['reconnectionFrequency'],
        data['lockDelayMinutes'],
      );
      if (mounted)
        setState(() {
          _frequency = policy.frequency;
          _delay = policy.minutes;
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
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final allowed = await SecurityGate.requestPin(
        context,
        title: context.tr('Confirmation PIN'),
        message: context.tr(
          'Confirmez votre PIN avant de modifier la securite.',
        ),
      );
      if (!allowed || !mounted) return;
      await _ref.set({
        'reconnectionFrequency': _frequency,
        'lockDelayMinutes': _frequency == 'always' ? _delay : 0,
        if (_pin.text.isNotEmpty)
          'pin': sha256.convert(utf8.encode(_pin.text)).toString(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, const SetOptions(merge: true));
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted)
        setState(
          () => _error = context.tr(
            'Connexion au serveur impossible. Veuillez réessayer.',
          ),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: appPageBar(context, title: Text(context.tr('PIN et verrouillage'))),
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
                      'Choisissez quand verrouiller l’application et modifiez votre PIN.',
                    ),
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 24),
                  AccountAutofillGroup(
                    username: LocalAuth.instance.currentUser?.email ?? '',
                    child: Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DropdownButtonFormField<String>(
                            initialValue: _frequency,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: context.tr('Demande du PIN'),
                              prefixIcon: const Icon(Icons.lock_clock_outlined),
                            ),
                            items: [
                              for (final item in {
                                'always': 'Toujours',
                                'never': 'Jamais',
                              }.entries)
                                DropdownMenuItem(
                                  value: item.key,
                                  child: Text(context.tr(item.value)),
                                ),
                            ],
                            onChanged: _saving
                                ? null
                                : (value) =>
                                      setState(() => _frequency = value!),
                          ),
                          const SizedBox(height: 16),
                          if (_frequency == 'always') ...[
                            DropdownButtonFormField<int>(
                              initialValue: _delay,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: context.tr('Délai de verrouillage'),
                                prefixIcon: const Icon(Icons.timer_outlined),
                              ),
                              items: [
                                for (final item in PinLockPolicy.delays.entries)
                                  DropdownMenuItem(
                                    value: item.key,
                                    child: Text(context.tr(item.value)),
                                  ),
                              ],
                              onChanged: _saving
                                  ? null
                                  : (value) => setState(() => _delay = value!),
                            ),
                            const SizedBox(height: 24),
                          ] else ...[
                            Text(
                              context.tr(
                                'Pour votre sécurité, activez le verrouillage automatique. Le PIN restera demandé à chaque reconnexion.',
                              ),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 24),
                          ],
                          Text(
                            context.tr('Modifier le PIN'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            context.tr(
                              'Laissez ces champs vides pour conserver votre PIN actuel.',
                            ),
                            style: TextStyle(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 16),
                          authTextFormField(
                            controller: _pin,
                            enabled: !_saving,
                            obscureText: true,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            autofillHints: AccountAutofillGroup.pinHints,
                            autocorrect: false,
                            enableSuggestions: false,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: InputDecoration(
                              labelText: context.tr('Nouveau PIN'),
                              prefixIcon: const Icon(Icons.pin_outlined),
                              counterText: '',
                            ),
                            validator: (value) =>
                                value!.isEmpty ||
                                    RegExp(r'^\d{6}$').hasMatch(value)
                                ? null
                                : context.tr('Le PIN doit faire 6 chiffres.'),
                          ),
                          const SizedBox(height: 16),
                          authTextFormField(
                            controller: _confirmation,
                            enabled: !_saving,
                            obscureText: true,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            autofillHints: AccountAutofillGroup.pinHints,
                            autocorrect: false,
                            enableSuggestions: false,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: InputDecoration(
                              labelText: context.tr('Confirmer le PIN'),
                              prefixIcon: const Icon(
                                Icons.verified_user_outlined,
                              ),
                              counterText: '',
                            ),
                            validator: (value) => value == _pin.text
                                ? null
                                : context.tr(
                                    'Les deux codes PIN doivent être identiques.',
                                  ),
                          ),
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
                            onPressed: _saving ? null : _save,
                            icon: _saving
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
