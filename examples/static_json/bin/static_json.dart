import 'dart:io';

import 'package:dart_duckdb2/dart_duckdb2.dart';

Future<void> main() async {
  final db = await duckdb.open(':memory:');
  try {
    final conn = await duckdb.connect(db);
    try {
      await conn.execute('SET autoinstall_known_extensions = false');
      await conn.execute('SET autoload_known_extensions = false');
      final result = await conn.query('''
        SELECT install_mode, json_extract_string('{"city":"Toronto"}', 'city')
        FROM duckdb_extensions()
        WHERE extension_name = 'json' AND loaded
      ''');
      try {
        final row = result.fetchOne();
        if (row == null ||
            row[0] != 'STATICALLY_LINKED' ||
            row[1] != 'Toronto') {
          throw StateError('Expected statically linked JSON, got $row');
        }
        stdout.writeln('JSON (${row[0]}): ${row[1]}');
      } finally {
        await result.dispose();
      }
    } finally {
      await conn.dispose();
    }
  } finally {
    await db.dispose();
  }
}
