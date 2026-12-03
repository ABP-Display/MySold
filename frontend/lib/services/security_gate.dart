import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:mysold/data/document_store.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/widgets/account_autofill_group.dart';
import 'package:mysold/widgets/pin_code_input.dart';

class SecurityGate {
  static Future<bool> requestPin(
    BuildContext context, {
    String title = 'Confirmation PIN',
    String message = 'Entrez votre code PIN pour confirmer cette action.',
  }) async {
    final uid = LocalAuth.instance.currentUser?.uid;
    if (uid == null) return false;

    final doc = await DocumentStore.instance.collection('users').doc(uid).get();
    final storedPin = doc.data()?['pin']?.toString();
    if (storedPin == null || storedPin.isEmpty) return true;
    if (!context.mounted) return false;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PinConfirmationDialog(
        storedPin: storedPin,
        title: title,
        message: message,
      ),
    );
    return result == true;
  }
}

class _PinConfirmationDialog extends StatefulWidget {
  final String storedPin;
  final String title;
  final String message;

  const _PinConfirmationDialog({
    required this.storedPin,
    required this.title,
    required this.message,
  });

  @override
  State<_PinConfirmationDialog> createState() => _PinConfirmationDialogState();
}

class _PinConfirmationDialogState extends State<_PinConfirmationDialog> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final pin = _controller.text;
    if (!RegExp(r'^[0-9]{6}$').hasMatch(pin)) {
      setState(() => _errorText = context.tr('Le PIN doit faire 6 chiffres.'));
      return;
    }
    if (sha256.convert(utf8.encode(pin)).toString() != widget.storedPin) {
      setState(() => _errorText = context.tr('PIN incorrect'));
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: pin.length,
      );
      _focus.requestFocus();
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(context.tr(widget.title)),
    content: SizedBox(
      width: 320,
      child: AccountAutofillGroup(
        username: LocalAuth.instance.currentUser?.email ?? '',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.tr(widget.message)),
            const SizedBox(height: 22),
            PinCodeInput(
              controller: _controller,
              focusNode: _focus,
              errorText: _errorText,
              onChanged: (_) {
                if (_errorText != null) setState(() => _errorText = null);
              },
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: Text(context.tr('Annuler')),
      ),
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: _controller,
        builder: (context, value, _) => FilledButton.icon(
          onPressed: value.text.length == 6 ? _submit : null,
          icon: const Icon(Icons.lock_open_rounded, size: 18),
          label: Text(context.tr('Confirmer')),
        ),
      ),
    ],
  );
}
