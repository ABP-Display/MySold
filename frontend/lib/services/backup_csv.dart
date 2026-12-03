import 'package:csv/csv.dart';
import 'package:csv/csv_settings_autodetection.dart';

/// Read the hierarchy export, not the flat CSV used for transaction reports.
List<List<String>> parseBackupCsv(String source) {
  final clean = source.startsWith('\ufeff') ? source.substring(1) : source;
  final rows = const CsvToListConverter(
    shouldParseNumbers: false,
    allowInvalid: false,
    csvSettingsDetector: FirstOccurrenceSettingsDetector(
      eols: ['\r\n', '\n', '\r'],
    ),
  ).convert<String>(clean);
  return rows
      .where((row) => row.any((cell) => cell.trim().isNotEmpty))
      .toList();
}

String backupCsvCell(List<String> row, Map<String, int> index, String column) {
  final position = index[column];
  if (position == null || position >= row.length) return '';
  // Whitespace inside a quoted user value is data, not CSV formatting.
  return column == 'value' ? row[position] : row[position].trim();
}

Object parseBackupScalar(String type, String value) {
  final text = value.trim();
  if (type == 'boolean' &&
      (text.toLowerCase() == 'true' || text.toLowerCase() == 'false'))
    return text.toLowerCase() == 'true';
  if (type == 'integer') {
    final result = int.tryParse(text);
    if (result != null) return result;
  }
  if (type == 'double' || type == 'number') {
    final result = double.tryParse(text.replaceAll(',', '.'));
    if (result != null && result.isFinite) return result;
  }
  throw FormatException('Valeur CSV invalide pour le type $type.');
}

bool isLinkedSharedTransferBackup(String path, Map<String, dynamic> data) =>
    path.contains('/transactions/') &&
    (data.containsKey('sharedTransferId') ||
        data.containsKey('sharedAccountId') ||
        [
          data['fromAccountId'],
          data['toAccountId'],
        ].any((id) => id is String && id.startsWith('shared:')));

List<Map<String, dynamic>> mergeBackupInvestmentCategories(
  List existing,
  List incoming,
) {
  final byId = <String, Map<String, dynamic>>{};
  for (final item in [...existing, ...incoming]) {
    if (item is! Map ||
        item['id'] is! String ||
        (item['id'] as String).isEmpty) {
      throw const FormatException(
        'Catégorie d’investissement invalide dans le CSV.',
      );
    }
    byId[item['id'] as String] = Map<String, dynamic>.from(item);
  }
  return byId.values.toList();
}
