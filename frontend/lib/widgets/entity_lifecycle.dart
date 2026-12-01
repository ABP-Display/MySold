import 'package:flutter/material.dart';
import 'package:mysold/data/api_client.dart';
import 'package:mysold/data/document_store.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/providers/user_data_provider.dart';
import 'package:mysold/services/security_gate.dart';
import 'package:provider/provider.dart';

enum EntityAction { archive, restore, delete }

Future<void> changeEntityLifecycle(
  BuildContext context, {
  required DocumentReference<Map<String, dynamic>> reference,
  required String name,
  required EntityAction action,
}) async {
  final label = switch (action) {
    EntityAction.archive => 'Archiver',
    EntityAction.restore => 'Désarchiver',
    EntityAction.delete => 'Supprimer',
  };
  final message = switch (action) {
    EntityAction.archive =>
      'Archiver « {name} » ? Son historique reste visible, mais il ne sera plus proposé pour les nouvelles opérations.',
    EntityAction.restore =>
      'Désarchiver « {name} » ? Il sera de nouveau disponible.',
    EntityAction.delete =>
      'Supprimer définitivement « {name} » ? Seuls les éléments inutilisés peuvent être supprimés.',
  };
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.tr(label)),
      content: Text(context.trParams(message, {'name': name})),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.tr('Annuler')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: action == EntityAction.delete
              ? TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                )
              : null,
          child: Text(context.tr(label)),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  if (action == EntityAction.delete) {
    final authorized = await SecurityGate.requestPin(
      context,
      title: context.tr('Suppression protegee'),
      message: context.tr(
        'Confirmez votre PIN avant de supprimer cet élément.',
      ),
    );
    if (!authorized || !context.mounted) return;
  }
  try {
    if (action == EntityAction.delete) {
      await reference.delete();
    } else {
      await reference.update({'archived': action == EntityAction.archive});
    }
    if (!context.mounted) return;
    context.read<UserDataProvider>()
      ..invalidateReferences()
      ..markFinancialDataChanged();
  } catch (error) {
    if (!context.mounted) return;
    if (error is ApiException && action == EntityAction.delete) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.tr('Suppression impossible')),
          content: Text(context.tr(error.message)),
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(error is ApiException ? error.message : 'Erreur'),
        ),
      ),
    );
  }
}
