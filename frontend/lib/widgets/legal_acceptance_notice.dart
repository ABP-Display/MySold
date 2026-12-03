import 'package:flutter/material.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/screens/settings/legal_document_page.dart';

class LegalAcceptanceNotice extends StatelessWidget {
  const LegalAcceptanceNotice({super.key, this.enabled = true});
  final bool enabled;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        context.tr('En créant votre compte, vous acceptez les'),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      TextButton(
        onPressed: enabled ? () => LegalDocument.terms.open(context) : null,
        child: Text(context.tr('CGU')),
      ),
      Text(context.tr('et la'), style: Theme.of(context).textTheme.bodySmall),
      TextButton(
        onPressed: enabled ? () => LegalDocument.privacy.open(context) : null,
        child: Text(context.tr('Politique de confidentialité')),
      ),
    ],
  );
}
