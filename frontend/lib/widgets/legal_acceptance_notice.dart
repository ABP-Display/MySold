import 'package:flutter/material.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/screens/settings/legal_document_page.dart';

class LegalAcceptanceNotice extends StatelessWidget {
  const LegalAcceptanceNotice({
    super.key,
    this.enabled = true,
    required this.value,
    required this.onChanged,
  });
  final bool enabled;
  final bool value;
  final ValueChanged<bool> onChanged;

  Widget _documentLink(
    BuildContext context,
    String label,
    LegalDocument document,
  ) => TextButton(
    style: TextButton.styleFrom(
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(decoration: TextDecoration.underline),
    ),
    onPressed: enabled ? () => document.open(context) : null,
    child: Text(context.tr(label)),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: value
          ? colors.primary.withValues(alpha: .08)
          : colors.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: value ? colors.primary : colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const ValueKey('registration-policy-toggle'),
            onTap: enabled ? () => onChanged(!value) : null,
            excludeFromSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: MergeSemantics(
                child: Row(
                  children: [
                    Checkbox(
                      key: const ValueKey('accept-registration-policies'),
                      value: value,
                      onChanged: enabled
                          ? (checked) => onChanged(checked ?? false)
                          : null,
                      semanticLabel: context.tr(
                        'J’accepte les CGU, la politique de confidentialité et la politique relative aux cookies.',
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: ExcludeSemantics(
                        child: Text(
                          context.tr(
                            'J’accepte les CGU et les politiques ci-dessous.',
                          ),
                          style: Theme.of(
                            context,
                          ).textTheme.bodyMedium?.copyWith(height: 1.45),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _documentLink(context, 'CGU', LegalDocument.terms),
                _documentLink(
                  context,
                  'Confidentialité',
                  LegalDocument.privacy,
                ),
                _documentLink(context, 'Cookies', LegalDocument.cookies),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
