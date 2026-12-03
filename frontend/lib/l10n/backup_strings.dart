const backupStrings = <String, List<String>>{
  'Le CSV contient les données personnelles, mais pas les comptes partagés ni leurs membres. Les mots de passe et secrets TOTP sont exclus.': [
    'The CSV contains personal data, but not shared accounts or their members. Passwords and TOTP secrets are excluded.',
    'El CSV contiene datos personales, pero no cuentas compartidas ni sus miembros. No incluye contraseñas ni secretos TOTP.',
    'Die CSV enthält persönliche Daten, aber keine geteilten Konten oder deren Mitglieder. Passwörter und TOTP-Schlüssel sind ausgeschlossen.',
    'Il CSV contiene dati personali, ma non conti condivisi o membri. Password e segreti TOTP sono esclusi.',
    'CSVには個人データが含まれますが、共有口座とメンバーは含まれません。パスワードとTOTPの秘密鍵も除外されます。',
  ],
  'CSV des données personnelles, hors comptes partagés': [
    'Personal data CSV, excluding shared accounts',
    'CSV de datos personales, sin cuentas compartidas',
    'Persönliche Daten als CSV, ohne geteilte Konten',
    'CSV dei dati personali, esclusi i conti condivisi',
    '個人データのCSV（共有口座を除く）',
  ],
  'Transferts partagés non restaurables': [
    'Linked transfers cannot be restored',
    'No se pueden restaurar las transferencias vinculadas',
    'Verknüpfte Umbuchungen können nicht wiederhergestellt werden',
    'Trasferimenti collegati non ripristinabili',
    '共有口座に関連する振替は復元できません',
  ],
  '{count} transferts liés à des comptes partagés ne peuvent pas être réimportés. Aucun accès partagé ni mouvement partagé ne sera recréé. Continuer en les ignorant ?': [
    '{count} transfers linked to shared accounts cannot be reimported. No shared access or shared movement will be recreated. Continue without them?',
    'No se pueden reimportar {count} transferencias vinculadas a cuentas compartidas. No se recrearán accesos ni movimientos compartidos. ¿Continuar sin ellas?',
    '{count} Umbuchungen zu geteilten Konten können nicht erneut importiert werden. Geteilte Zugriffe und Bewegungen werden nicht neu erstellt. Ohne sie fortfahren?',
    '{count} trasferimenti collegati a conti condivisi non possono essere reimportati. Nessun accesso o movimento condiviso verrà ricreato. Continuare senza di essi?',
    '共有口座に関連する{count}件の振替は再インポートできません。共有アクセスや共有取引は再作成されません。これらを除外して続行しますか？',
  ],
  'Continuer sans ces transferts': [
    'Continue without these transfers',
    'Continuar sin estas transferencias',
    'Ohne diese Umbuchungen fortfahren',
    'Continua senza questi trasferimenti',
    'これらの振替を除外して続行',
  ],
  'Ce fichier n’est pas une sauvegarde CSV MySold. Utilisez l’export des données personnelles.': [
    'This file is not a MySold CSV backup. Use the personal data export.',
    'Este archivo no es una copia CSV de MySold. Usa la exportación de datos personales.',
    'Diese Datei ist keine MySold-CSV-Sicherung. Verwende den Export persönlicher Daten.',
    'Questo file non è un backup CSV di MySold. Usa l’esportazione dei dati personali.',
    'このファイルはMySoldのCSVバックアップではありません。個人データのエクスポートを使用してください。',
  ],
};
