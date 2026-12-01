import 'package:flutter/material.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/providers/user_data_provider.dart';
import 'package:mysold/services/budget_service.dart';
import 'package:provider/provider.dart';

Future<void> confirmTransactionDeletion(
  BuildContext context, {
  required String confirmation,
  required Future<void> Function(BudgetService) delete,
  required VoidCallback onChanged,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.tr('Supprimer')),
      content: Text(context.tr(confirmation)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.tr('Annuler')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          child: Text(context.tr('Supprimer')),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final userId = LocalAuth.instance.currentUser?.uid;
  if (userId == null) return;
  try {
    await delete(BudgetService(userId: userId));
  } catch (error) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Suppression impossible')),
        content: Text(
          context.tr(error is ApiException ? error.message : 'Erreur'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Fermer')),
          ),
        ],
      ),
    );
    return;
  }
  if (!context.mounted) return;
  context.read<UserDataProvider>().markFinancialDataChanged();
  onChanged();
}
