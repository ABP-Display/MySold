import 'package:flutter/material.dart';

bool get useNativeAuthInputs => false;
void syncNativeAuthFields() {}
Widget nativeAuthField({
  Key? key,
  required TextField field,
  FormFieldValidator<String>? validator,
  String? name,
  String? semanticLabel,
  bool saveCredentials = false,
}) => FormField<String>(key: key, validator: validator, builder: (_) => field);
Widget nativeSelectableText(
  String text, {
  Key? key,
  TextStyle? style,
  TextAlign textAlign = TextAlign.start,
}) => SelectableText(text, key: key, style: style, textAlign: textAlign);
