import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'auth_text_field_stub.dart'
    if (dart.library.js_interop) 'auth_text_field_web.dart'
    as platform;

@visibleForTesting
bool? debugNativeAuthInputs;

bool get usesNativeAuthInputs =>
    debugNativeAuthInputs ?? platform.useNativeAuthInputs;
void syncAuthTextFields() => platform.syncNativeAuthFields();

/// Visible browser inputs let keyboards, clipboard and selection work directly,
/// without Flutter's intermediate DOM editor.
Widget authTextFormField({
  Key? key,
  required TextEditingController controller,
  FocusNode? focusNode,
  bool enabled = true,
  bool autofocus = false,
  TextInputType? keyboardType,
  Iterable<String>? autofillHints,
  bool obscureText = false,
  bool saveCredentials = false,
  TextStyle? style,
  bool? showCursor,
  bool autocorrect = true,
  bool enableSuggestions = true,
  TextInputAction? textInputAction,
  List<TextInputFormatter>? inputFormatters,
  int? maxLength,
  FormFieldValidator<String>? validator,
  InputDecoration decoration = const InputDecoration(),
  VoidCallback? onTap,
  bool onTapAlwaysCalled = false,
  ValueChanged<String>? onFieldSubmitted,
  ValueChanged<String>? onChanged,
  String? name,
  String? semanticLabel,
  bool? nativeForTesting,
}) {
  if (nativeForTesting ?? usesNativeAuthInputs) {
    return platform.nativeAuthField(
      key: key,
      validator: validator,
      name: name,
      semanticLabel: semanticLabel,
      saveCredentials: saveCredentials,
      field: TextField(
        controller: controller,
        focusNode: focusNode,
        enabled: enabled,
        autofocus: autofocus,
        keyboardType: keyboardType,
        autofillHints: autofillHints,
        obscureText: obscureText,
        style: style,
        showCursor: showCursor,
        autocorrect: autocorrect,
        enableSuggestions: enableSuggestions,
        textInputAction: textInputAction,
        inputFormatters: inputFormatters,
        maxLength: maxLength,
        decoration: decoration,
        onSubmitted: onFieldSubmitted,
        onChanged: onChanged,
      ),
    );
  }
  final field = TextFormField(
    key: key,
    controller: controller,
    focusNode: focusNode,
    enabled: enabled,
    autofocus: autofocus,
    keyboardType: keyboardType,
    autofillHints:
        saveCredentials ||
            (autofillHints?.contains(AutofillHints.oneTimeCode) ?? false)
        ? autofillHints
        : null,
    obscureText: obscureText,
    style: style,
    showCursor: showCursor,
    autocorrect: autocorrect,
    enableSuggestions: enableSuggestions,
    textInputAction: textInputAction,
    inputFormatters: inputFormatters,
    maxLength: maxLength,
    validator: validator,
    decoration: decoration,
    onTap: onTap,
    onTapAlwaysCalled: onTapAlwaysCalled,
    onFieldSubmitted: onFieldSubmitted,
    onChanged: onChanged,
  );
  return semanticLabel == null
      ? field
      : Semantics(label: semanticLabel, child: field);
}

Widget authSelectableText(
  String text, {
  Key? key,
  TextStyle? style,
  TextAlign textAlign = TextAlign.start,
  bool? nativeForTesting,
}) => (nativeForTesting ?? usesNativeAuthInputs)
    ? platform.nativeSelectableText(
        text,
        key: key,
        style: style,
        textAlign: textAlign,
      )
    : SelectableText(text, key: key, style: style, textAlign: textAlign);
