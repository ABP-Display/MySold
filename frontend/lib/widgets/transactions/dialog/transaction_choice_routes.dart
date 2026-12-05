import 'package:flutter/material.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/screens/profile/add_account_page.dart';
import 'package:mysold/screens/profile/add_category_page.dart';
import 'package:mysold/screens/profile/add_investment_page.dart';
import 'package:mysold/services/shared_accounts_service.dart';

enum TransactionChoice { account, category, investment }

Future<String?> addTransactionChoice(
  BuildContext context,
  TransactionChoice choice, {
  String categoryType = 'expense',
}) async {
  final uid = LocalAuth.instance.currentUser?.uid;
  if (uid == null) return null;
  FocusScope.of(context).unfocus();
  final result = await Navigator.of(context).push<Object>(
    MaterialPageRoute(
      builder: (_) => switch (choice) {
        TransactionChoice.account => AddAccountPage(userId: uid),
        TransactionChoice.category => AddCategoryPage(
          userId: uid,
          initialType: categoryType,
        ),
        TransactionChoice.investment => AddInvestmentPage(userId: uid),
      },
    ),
  );
  return switch (result) {
    String id => id,
    SharedAccountSummary account => 'shared:${account.id}',
    _ => null,
  };
}
