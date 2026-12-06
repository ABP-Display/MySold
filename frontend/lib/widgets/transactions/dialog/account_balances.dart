import 'package:flutter/material.dart';
import 'package:mysold/data/document_store.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/l10n/app_localizations.dart';
import 'package:mysold/screens/settings/currency_provider.dart';
import 'package:mysold/screens/settings/privacy_provider.dart';
import 'package:provider/provider.dart';

Future<Map<String, double>> loadAccountBalances() async {
  final uid = LocalAuth.instance.currentUser?.uid;
  if (uid == null) return {};
  final snapshot = await DocumentStore.instance
      .collection('users')
      .doc(uid)
      .collection('accounts')
      .get();
  return {
    for (final doc in snapshot.docs)
      if (doc.data()['balance'] is num)
        doc.id: (doc.data()['balance'] as num).toDouble(),
  };
}

String? accountBalanceLabel(
  BuildContext context,
  num? balance, {
  String? currency,
}) {
  if (balance == null) return null;
  return '${context.tr('Solde actuel')} : ${context.watch<PrivacyProvider>().money(balance.toDouble(), currency ?? context.watch<CurrencyProvider>().currency)}';
}
