import 'package:mysold/data/api_client.dart';
import 'package:mysold/data/document_store.dart';
import 'package:mysold/models/shared_operation_account.dart';
import 'package:mysold/models/transaction_model.dart';

typedef SharedMonth = ({
  List<SharedOperationAccount> accounts,
  List<TransactionModel> entries,
});

class SharedAccountSummary {
  const SharedAccountSummary({
    required this.id,
    required this.name,
    required this.currencyCode,
    required this.balanceCents,
    required this.role,
    required this.archived,
    this.hasHistory = false,
  });

  factory SharedAccountSummary.fromJson(Map<String, dynamic> data) =>
      SharedAccountSummary(
        id: data['id'] as String,
        name: data['name'] as String,
        currencyCode: data['currencyCode'] as String,
        balanceCents: data['balanceCents'] as int,
        role: data['role'] as String,
        archived: data['archived'] == true,
        hasHistory: data['hasHistory'] == true,
      );

  final String id, name, currencyCode, role;
  final int balanceCents;
  final bool archived, hasHistory;
}

class SharedAccountsService {
  static Future<Map<String, dynamic>> request(
    String action, [
    Map<String, dynamic> fields = const {},
  ]) => ApiClient.instance.request('shared/accounts', {
    'action': action,
    ...fields,
  });

  static Future<List<SharedAccountSummary>> list() async {
    final result = await request('list');
    return (result['accounts'] as List)
        .cast<Map<String, dynamic>>()
        .map(SharedAccountSummary.fromJson)
        .toList();
  }

  static Future<SharedAccountSummary> create({
    required String name,
    required String currencyCode,
    required String description,
    required int openingBalanceCents,
  }) async {
    final result = await request('create', {
      'name': name,
      'currencyCode': currencyCode,
      'description': description,
      'openingBalanceCents': openingBalanceCents,
    });
    return SharedAccountSummary(
      id: result['id'] as String,
      name: name,
      currencyCode: currencyCode,
      balanceCents: openingBalanceCents,
      role: 'owner',
      archived: false,
    );
  }

  static Future<void> join(String token) async {
    await request('claim', {'token': token});
  }

  static Future<List<SharedOperationAccount>> operationAccounts() async {
    final result = await request('list');
    return (result['accounts'] as List)
        .cast<Map<String, dynamic>>()
        .map(SharedOperationAccount.fromJson)
        .toList();
  }

  static Future<SharedMonth> month(DateTime month) async {
    final result = await request('month', {
      'year': month.year,
      'month': month.month,
    });
    final byId = {
      for (final data
          in (result['accounts'] as List).cast<Map<String, dynamic>>())
        data['id']: SharedOperationAccount.fromJson(data),
    };
    final entries = <TransactionModel>[];
    for (final data
        in (result['entries'] as List).cast<Map<String, dynamic>>()) {
      final account = byId[data['accountId']];
      if (account == null) continue;
      if (data['ownTransfer'] == true) continue;
      final linked = data['linkedTransfer'] == true;
      final type = linked ? 'transfer' : data['kind'] as String;
      final external = 'shared-member:${data['actorId']}';
      entries.add(
        TransactionModel(
          id: data['id'] as String,
          amount: (data['amountCents'] as int) / 100,
          date: DateTime.parse(data['date'] as String),
          description: data['description'] as String,
          type: type,
          categoryId:
              data['categoryId'] as String? ??
              SharedOperationAccount.categoryKey(type),
          fromAccountId: linked && data['kind'] == 'income'
              ? external
              : account.selectionKey,
          toAccountId: linked
              ? (data['kind'] == 'income' ? account.selectionKey : external)
              : null,
          sharedTransferId: linked ? data['id'] as String : null,
          sharedAccountId: linked ? account.id : null,
          sharedAccountName: linked ? account.name : null,
          sharedAccount: account,
          sharedActorName: data['actorName'] as String?,
          sharedDescription: data['sharedDescription'] as String?,
        ),
      );
    }
    return (accounts: byId.values.toList(), entries: entries);
  }

  static Future<void> saveEntry(
    SharedOperationAccount account,
    TransactionModel transaction, {
    required String requestId,
  }) async {
    final date = transaction.date;
    String two(int value) => value.toString().padLeft(2, '0');
    await request('save-entry', {
      'accountId': account.id,
      if (transaction.id != null)
        'entryId': transaction.id
      else
        'requestId': requestId,
      'kind': transaction.type,
      'amountCents': (transaction.amount * 100).round(),
      'sharedDescription': transaction.description,
      'categoryId': transaction.categoryId,
      'date':
          '${date.year.toString().padLeft(4, '0')}-${two(date.month)}-${two(date.day)}',
    });
  }

  static Future<void> deleteEntry(
    SharedOperationAccount account,
    String id,
  ) async {
    await request('delete-entry', {'accountId': account.id, 'entryId': id});
  }

  static Future<void> transfer({
    required String action,
    required String accountId,
    required String id,
    String? personalAccountId,
    bool toShared = true,
    double? amount,
    DateTime? date,
  }) async {
    String two(int value) => value.toString().padLeft(2, '0');
    await ApiClient.instance.request('shared/transfers', {
      'action': action,
      'accountId': accountId,
      if (action == 'create') 'requestId': id else 'entryId': id,
      if (action != 'delete') ...{
        'personalAccountId': personalAccountId,
        'direction': toShared ? 'to-shared' : 'to-personal',
        'amountCents': (amount! * 100).round(),
        'date': '${date!.year}-${two(date.month)}-${two(date.day)}',
        'utcOffsetMinutes': date.timeZoneOffset.inMinutes,
        'description': 'Transfert',
      },
    });
    DocumentStore.instance.clear();
  }
}
