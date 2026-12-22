import 'dart:io';

import 'package:dart_duckdb2/dart_duckdb2.dart';

Future<void> main() async {
  final db = await duckdb.open(':memory:');
  try {
    final conn = await duckdb.connect(db);
    try {
      await conn.execute('SET autoinstall_known_extensions = false');
      await conn.execute('SET autoload_known_extensions = false');
      final extensions = await conn.query('''
        SELECT extension_name FROM duckdb_extensions()
        WHERE install_mode = 'STATICALLY_LINKED'
        ORDER BY extension_name
      ''');
      try {
        final names = extensions.fetchAll().map((row) => row.first).toList();
        if (!names.contains('core_functions') ||
            names.any(const {'json', 'icu', 'parquet'}.contains)) {
          throw StateError('Unexpected linked extensions: $names');
        }
        stdout.writeln('Linked extensions: ${names.join(', ')}');
      } finally {
        await extensions.dispose();
      }

      final result = await conn.query('SELECT sum(i) FROM range(1, 101) t(i)');
      try {
        final sum = result.fetchOne()!.single;
        if (sum != BigInt.from(5050)) {
          throw StateError('Unexpected sum: $sum');
        }
        stdout.writeln('Sum of 1 through 100: $sum');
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
