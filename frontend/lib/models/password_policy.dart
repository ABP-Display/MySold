class PasswordPolicy {
  final String value;
  const PasswordPolicy(this.value);
  bool get length => value.length >= 12 && value.length <= 256;
  bool get uppercase => RegExp(r'[A-Z]').hasMatch(value);
  bool get lowercase => RegExp(r'[a-z]').hasMatch(value);
  bool get digit => RegExp(r'[0-9]').hasMatch(value);
  bool get symbol => RegExp(r'[^a-zA-Z0-9\s]').hasMatch(value);
  bool get valid => length && uppercase && lowercase && digit && symbol;
}
