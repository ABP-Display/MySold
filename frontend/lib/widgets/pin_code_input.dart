import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/widgets/account_autofill_group.dart';
import 'package:mysold/widgets/auth_text_field.dart';

/// One native editor keeps paste, deletion and the mobile keyboard reliable.
/// The six cells only render the masked value; they never own separate focus.
class PinCodeInput extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final bool enabled;

  const PinCodeInput({
    super.key,
    required this.controller,
    required this.focusNode,
    this.errorText,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = true,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          context.tr('Code PIN'),
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 54,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ListenableBuilder(
                listenable: Listenable.merge([controller, focusNode]),
                builder: (context, _) {
                  final value = controller.value;
                  final position = value.selection.isValid
                      ? value.selection.extentOffset
                      : value.text.length;
                  final active = position.clamp(0, 5);
                  return ExcludeSemantics(
                    child: Row(
                      children: List.generate(11, (index) {
                        if (index.isOdd) return const SizedBox(width: 8);
                        final digit = index ~/ 2;
                        final selected = focusNode.hasFocus && digit == active;
                        final border = errorText != null
                            ? colors.error
                            : selected
                            ? colors.primary
                            : colors.outlineVariant;
                        return Expanded(
                          child: DecoratedBox(
                            key: ValueKey('pin-cell-$digit'),
                            decoration: BoxDecoration(
                              color: selected
                                  ? colors.primary.withValues(alpha: 0.08)
                                  : colors.surfaceContainerHighest.withValues(
                                      alpha: 0.35,
                                    ),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: border,
                                width: selected ? 2 : 1,
                              ),
                            ),
                            child: Center(
                              child: Text(
                                digit < value.text.length ? '\u2022' : '',
                                style: TextStyle(
                                  fontSize: 24,
                                  letterSpacing: 0,
                                  height: 1,
                                  color: colors.onSurface,
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  );
                },
              ),
              TextSelectionTheme(
                data: TextSelectionTheme.of(
                  context,
                ).copyWith(selectionColor: Colors.transparent),
                child: authTextFormField(
                  semanticLabel: context.tr('Code PIN'),
                  controller: controller,
                  focusNode: focusNode,
                  autofocus: autofocus,
                  enabled: enabled,
                  obscureText: true,
                  showCursor: false,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: AccountAutofillGroup.pinHints,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  // A normal-size native field avoids mobile browser zoom.
                  style: const TextStyle(
                    fontSize: 20,
                    letterSpacing: 0,
                    color: Colors.transparent,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                    isDense: true,
                  ),
                  onChanged: onChanged,
                  onFieldSubmitted: onSubmitted,
                ),
              ),
            ],
          ),
        ),
        if (errorText != null) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              errorText!,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ),
        ],
      ],
    );
  }
}
