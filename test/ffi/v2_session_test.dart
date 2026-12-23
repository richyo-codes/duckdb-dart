@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:dart_duckdb2/dart_duckdb2.dart' as legacy;
import 'package:dart_duckdb2/experimental.dart';
import 'package:test/test.dart';

void main() {
  test('the compatible and v2 backends can coexist in one process', () async {
    final db = await legacy.duckdb.open(':memory:');
    addTearDown(db.dispose);
    final conn = await legacy.duckdb.connect(db);
    addTearDown(conn.dispose);
    await conn.execute('CREATE TABLE t AS SELECT 1 AS i');
    DuckDBV2.run((session) {
      session.query('CREATE TABLE t AS SELECT 2 AS i');
      expect(session.query('SELECT i FROM t').single.single, 2);
    });
    final result = await conn.query('SELECT i FROM t');
    addTearDown(result.dispose);
    expect(result.fetchOne(), [1]);
  });

  test('early exit respects autocommit and explicit transaction rollback', () {
    DuckDBV2.run((db) {
      db.query('CREATE TABLE t(i BIGINT)');
      db.scan(
        'INSERT INTO t SELECT * FROM range(10000) RETURNING i',
        (chunk) => false,
      );
      expect(db.query('SELECT count(*) FROM t').single.single, 10000);
      db.query('BEGIN');
      db.scan('INSERT INTO t VALUES (42) RETURNING i', (_) => false);
      db.query('ROLLBACK');
      expect(db.query('SELECT count(*) FROM t').single.single, 10000);
    });
  });

  test('copies nullable scalars and borrowed bytes before cleanup', () {
    final rows = DuckDBV2.run(
      (db) => db.query("""
      SELECT 42, -7::BIGINT, TRUE, 1.25::DOUBLE, NULL, NULL::VARCHAR,
             'Montréal 🦆', '', from_hex('00ff80'), from_hex('')
    """),
    );
    expect(rows.single, [
      42,
      -7,
      true,
      1.25,
      null,
      null,
      'Montréal 🦆',
      '',
      Uint8List.fromList([0, 255, 128]),
      Uint8List(0),
    ]);
  });

  test('preserves nanoseconds since midnight and UTC epoch', () {
    DuckDBV2.run((db) {
      expect(
        db.query("""
        SELECT '12:00:00.123456789'::TIME_NS,
               '2026-01-01 00:00:00.123456789+00'::TIMESTAMPTZ_NS
      """).single,
        [43200123456789, 1767225600123456789],
      );
    });
  });

  test('steps until completion and yields no chunk for an empty query', () {
    DuckDBV2.run((db) {
      var count = 0;
      var chunks = 0;
      db.scan('SELECT i FROM range(10000) t(i) ORDER BY i', (rows) {
        chunks++;
        for (final row in rows) {
          expect(row.single, count++);
        }
        return true;
      });
      expect(chunks, greaterThan(1));
      expect(count, 10000);
      expect(db.query('SELECT 42 WHERE false'), isEmpty);
    });
  });

  test('stopping, reentrancy and callback failures release the result', () {
    DuckDBV2.run((db) {
      var calls = 0;
      db.scan('SELECT * FROM range(100000)', (rows) {
        calls++;
        expect(() => db.query('SELECT 1'), throwsStateError);
        return false;
      });
      expect(calls, 1);
      expect(
        () => db.scan('SELECT 1', (_) => throw StateError('stop')),
        throwsStateError,
      );
      expect(db.query('SELECT 42').single.single, 42);
    });
  });

  test('errors retain their code and leave the session reusable', () {
    DuckDBV2.run((db) {
      expect(
        () => db.query('SELECT FROM'),
        throwsA(
          isA<DuckDBV2Exception>()
              .having((e) => e.code, 'code', 5001)
              .having((e) => e.message, 'message', isNotEmpty),
        ),
      );
      expect(
        () => db.query("SELECT 'x'::INTEGER"),
        throwsA(isA<legacy.DuckDBException>()),
      );
      expect(() => db.query("SELECT 1::VARIANT"), throwsUnsupportedError);
      for (final sql in [
        '',
        'SELECT 1\x00',
        'CREATE TABLE x(i INT); SELECT 2',
      ]) {
        expect(() => db.query(sql), throwsArgumentError);
      }
      expect(
        db
            .query("SELECT count(*) FROM duckdb_tables() WHERE table_name='x'")
            .single
            .single,
        0,
      );
    });
  });

  test('scopes survive awaits and reject escaped sessions', () async {
    final escaped = await DuckDBV2.run((db) async {
      await Future<void>.delayed(Duration.zero);
      expect(db.query('SELECT 42').single.single, 42);
      return db;
    });
    expect(() => escaped.query('SELECT 42'), throwsStateError);
  });

  test('file data survives a thrown callback and reopening', () async {
    final dir = await Directory.systemTemp.createTemp('duckdb_v2_');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/résumé.db';
    expect(
      () => DuckDBV2.run<void>((db) {
        db.query('CREATE TABLE t AS SELECT 42 AS answer');
        throw StateError('close');
      }, path: path),
      throwsStateError,
    );
    expect(
      DuckDBV2.run(
        (db) => db.query('SELECT answer FROM t'),
        path: path,
      ).single.single,
      42,
    );
  });
}
