import 'package:flutter/material.dart';
import 'package:mysold/l10n/app_localizations.dart';

/// A compact back action and a primary action share the available width 1:4.
class AuthStepActions extends StatelessWidget {
  const AuthStepActions({
    super.key,
    required this.label,
    required this.onNext,
    this.showBack = false,
    this.onBack,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onNext, onBack;
  final bool showBack, busy;

  @override
  Widget build(BuildContext context) {
    final next = FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
      onPressed: onNext,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(child: Text(label, textAlign: TextAlign.center)),
          const SizedBox(width: 8),
          if (busy)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Theme.of(context).colorScheme.onPrimary,
              ),
            )
          else
            const Icon(Icons.arrow_forward_rounded, size: 18),
        ],
      ),
    );
    if (!showBack) return next;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 1,
            child: Tooltip(
              message: context.tr('Retour'),
              excludeFromSemantics: true,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 56),
                  padding: EdgeInsets.zero,
                ),
                onPressed: onBack,
                child: Icon(
                  Icons.arrow_back_rounded,
                  size: 22,
                  semanticLabel: context.tr('Retour'),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(flex: 4, child: next),
        ],
      ),
    );
  }
}
