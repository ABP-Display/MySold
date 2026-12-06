class SharedOperationAccount {
  const SharedOperationAccount({
    required this.id,
    required this.name,
    required this.currencyCode,
    required this.role,
    required this.archived,
    this.balanceCents,
  });

  factory SharedOperationAccount.fromJson(Map<String, dynamic> data) =>
      SharedOperationAccount(
        id: data['id'] as String,
        name: data['name'] as String,
        currencyCode: data['currencyCode'] as String,
        role: data['role'] as String,
        archived: data['archived'] == true,
        balanceCents: data['balanceCents'] as int?,
      );

  final String id, name, currencyCode, role;
  final bool archived;
  final int? balanceCents;

  bool get canWrite => !archived && (role == 'owner' || role == 'editor');
  String get selectionKey => 'shared:$id';
  static String categoryKey(String type) => 'shared:$type';
}
