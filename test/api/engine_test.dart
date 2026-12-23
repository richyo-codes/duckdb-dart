@TestOn('vm')
library;

import 'package:dart_duckdb2/api.dart';
import 'package:dart_duckdb2/dart_duckdb2.dart' as native;
import 'package:test/test.dart';

void main() {
  test('the default engine implements the shared contracts', () async {
    final DuckDBEngine engine = native.duckdb;
    final db = await engine.open(':memory:');
    addTearDown(db.dispose);
    final conn = await engine.connect(db);
    addTearDown(conn.dispose);
    final statement = await conn.prepare('SELECT ?::INTEGER');
    addTearDown(statement.dispose);
    statement.bind(42, 1);
    final result = await statement.execute();
    addTearDown(result.dispose);
    final type = result.columnDataType(0);
    expect(type, native.DatabaseTypeNative.integer);
    final column = result[0];
    expect(column[0], 42);
  });
}
