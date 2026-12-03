import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/services/backup_csv.dart';

void main() {
  for (final eol in ['\n', '\r\n', '\r']) {
    test(
      'Preserves quoted values, Unicode and multiline text with ${eol.codeUnits}',
      () {
        final source =
            '\ufeff"rowType","fieldPath","valueType","value"$eol'
            '"field","description","string","  Cadeau, \"\"été\"\"\nligne 2  "$eol'
            '"field","phone","string","0012345678"';
        final rows = parseBackupCsv(source);
        expect(rows.length, 3);
        final index = {
          for (var i = 0; i < rows.first.length; i++) rows.first[i]: i,
        };
        expect(
          backupCsvCell(rows[1], index, 'value'),
          '  Cadeau, "été"\nligne 2  ',
        );
        expect(backupCsvCell(rows[2], index, 'value'), '0012345678');
      },
    );
  }
  test('Rejects an unterminated quoted field instead of a partial restore', () {
    expect(
      () => parseBackupCsv('"rowType","value"\n"field","unfinished'),
      throwsFormatException,
    );
  });
  test(
    'Malformed numerical and boolean values never silently become zero/false',
    () {
      for (final value in ['NaN', 'Infinity', '-Infinity', 'oops', '']) {
        expect(() => parseBackupScalar('double', value), throwsFormatException);
      }
      expect(() => parseBackupScalar('integer', '1.2'), throwsFormatException);
      expect(
        () => parseBackupScalar('boolean', 'maybe'),
        throwsFormatException,
      );
      expect(parseBackupScalar('boolean', 'TRUE'), true);
      expect(parseBackupScalar('double', '29,14'), 29.14);
      expect(parseBackupScalar('integer', '0'), 0);
    },
  );
  test(
    'Linked transfers are identified without treating their IDs as permissions',
    () {
      expect(
        isLinkedSharedTransferBackup('users/new/transactions/t', {
          'sharedTransferId': 'old',
        }),
        true,
      );
      expect(
        isLinkedSharedTransferBackup('users/new/transactions/t', {
          'toAccountId': 'shared:old',
        }),
        true,
      );
      expect(
        isLinkedSharedTransferBackup('users/new/transactions/t', {
          'type': 'transfer',
          'toAccountId': 'own',
        }),
        false,
      );
      expect(
        isLinkedSharedTransferBackup('users/new/accounts/a', {
          'sharedAccountId': 'old',
        }),
        false,
      );
    },
  );
  test(
    'Restoring an investment catalog preserves categories already used on the target',
    () {
      final catalog = mergeBackupInvestmentCategories(
        [
          {'id': 'other', 'name': 'Autres'},
          {'id': 'target', 'name': 'Métaux'},
          {'id': 'same', 'name': 'Old', 'color': 1},
        ],
        [
          {'id': 'other', 'name': 'Autres'},
          {'id': 'same', 'name': 'Nouveau', 'color': 2},
          {'id': 'source', 'name': 'ETF'},
        ],
      );
      expect(catalog.map((e) => e['id']), [
        'other',
        'target',
        'same',
        'source',
      ]);
      expect(catalog[2]['color'], 2);
      expect(
        () => mergeBackupInvestmentCategories([], [
          {'name': 'missing id'},
        ]),
        throwsFormatException,
      );
    },
  );
}
