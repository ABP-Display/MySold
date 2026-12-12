import 'package:flutter/material.dart';

/// Reattach Flutter's editor as well as asking for the keyboard. Sending only
/// TextInput.show leaves a stale Web input connection after a mobile keyboard
/// was dismissed. This runs synchronously inside the user's tap gesture.
void requestAuthKeyboard(GlobalKey fieldKey) {
  final context = fieldKey.currentContext;
  if (context == null) return;
  EditableTextState? editor;
  void visit(Element element) {
    if (element is StatefulElement && element.state is EditableTextState) {
      editor = element.state as EditableTextState;
      return;
    }
    element.visitChildren(visit);
  }

  context.visitChildElements(visit);
  editor?.requestKeyboard();
}
