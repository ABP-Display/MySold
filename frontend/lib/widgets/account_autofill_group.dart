import 'package:flutter/material.dart';
import 'credential_autofill.dart';
import 'auth_text_field.dart';

/// Verification fields cancel autofill and never add an account identifier.
/// The account context stays in Dart rather than becoming a login form.
class AccountAutofillGroup extends StatelessWidget {
  final String username;
  final Widget child;
  const AccountAutofillGroup({
    super.key,
    required this.username,
    required this.child,
  });
  static const List<String>? pinHints = null;
  @override
  Widget build(BuildContext context) => CredentialAutofillScope(
    child: AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: child,
    ),
  );
}

/// A one-pixel, transparent identifier is kept in the semantics form as well as
/// Flutter's autofill scope. Offstage would remove it from the accessibility DOM
/// and recreate the password-only form when assistive technology is enabled.
class AutofillIdentifier extends StatefulWidget {
  final TextEditingController controller;
  const AutofillIdentifier({super.key, required this.controller});

  @override
  State<AutofillIdentifier> createState() => _AutofillIdentifierState();
}

class _AutofillIdentifierState extends State<AutofillIdentifier> {
  final _focus = FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => usesNativeAuthInputs
      ? const SizedBox.shrink()
      : SizedBox(
          height: 1,
          child: Opacity(
            opacity: 0,
            alwaysIncludeSemantics: true,
            child: CredentialAutofillField(
              controller: widget.controller,
              name: 'username',
              autocomplete: 'username',
              child: TextField(
                controller: widget.controller,
                focusNode: _focus,
                canRequestFocus: false,
                readOnly: true,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.username],
                autocorrect: false,
                enableSuggestions: false,
                style: const TextStyle(fontSize: 1, height: 1),
                decoration: const InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: 'Identifiant du compte',
                ),
              ),
            ),
          ),
        );
}
