@TestOn('vm')
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:dart_duckdb2/v2.dart';
import 'package:test/test.dart';

void main() {
  test('worker owns a session across awaits and returns typed data', () async {
    final ids = Int64List.fromList([1, 2, 3]);
    final result = await DuckDBV2.runAsync((db) async {
      db.query('CREATE TABLE t(i BIGINT, v DOUBLE)');
      db.queryWithInt64DoubleColumns(
        'INSERT INTO t SELECT * FROM dart_columns',
        ids,
        Float64List.fromList([2, 4, 6]),
      );
      final stmt = db.prepare(
        'SELECT * FROM t WHERE i >= ?::BIGINT ORDER BY i',
      );
      await Future<void>.delayed(Duration.zero);
      final data = stmt.copyInt64DoubleColumns([2]);
      return (Isolate.current.debugName, data);
    });
    expect(result.$1, 'DuckDBV2');
    expect(result.$2.integers, [2, 3]);
    expect(result.$2.doubles, [4, 6]);
  });
  test('native errors cross the isolate and release file handles', () async {
    final dir = Directory.systemTemp.createTempSync('duckdb-worker');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/data.db';
    await expectLater(
      DuckDBV2.runAsync((db) {
        db.query('CREATE TABLE t AS SELECT 42 AS n');
        db.prepare('SELECT * FROM t');
        return db.query('SELECT * FROM missing');
      }, path: path),
      throwsA(
        isA<DuckDBV2Exception>().having((e) => e.code, 'code', isNonZero),
      ),
    );
    final value = await DuckDBV2.runAsync(
      (db) => db.query('SELECT n FROM t').single.single,
      path: path,
    );
    expect(value, 42);
  });
  test('native handles cannot escape the worker isolate', () async {
    await expectLater(
      DuckDBV2.runAsync((db) => db),
      throwsA(anyOf(isA<ArgumentError>(), isA<RemoteError>())),
    );
  });
}
