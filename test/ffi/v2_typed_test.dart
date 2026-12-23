@TestOn('vm')
library;

import 'dart:typed_data';
import 'package:dart_duckdb2/v2.dart';
import 'package:test/test.dart';

const series = 'SELECT i, i::DOUBLE * 0.5 FROM range(10001) t(i) ORDER BY i';

void main() {
  test('numeric row decoding preserves filtered order and nullable values', () {
    final rows = DuckDBV2.run(
      (db) => db.query('''
      SELECT nullif(i, 64)::INTEGER, nullif(i, 65), nullif(i, 2050)::DOUBLE, 2::BIGINT
      FROM range(4101) t(i) WHERE i % 3 <> 0 ORDER BY i DESC
    '''),
    );
    var index = 0;
    for (var i = 4100; i >= 0; i--) {
      if (i % 3 == 0) continue;
      expect(rows[index++], [
        if (i == 64) null else i,
        if (i == 65) null else i,
        if (i == 2050) null else i.toDouble(),
        2,
      ]);
    }
    expect(index, rows.length);
  });

  test('typed columns preserve order and survive session disposal', () {
    final pair = DuckDBV2.run((db) => db.copyInt64DoubleColumns(series));
    expect(pair.integers, List.generate(10001, (i) => i));
    expect(pair.doubles, List.generate(10001, (i) => i * 0.5));
  });

  test('typed scan owns each chunk, supports early exit and recovers', () {
    final chunks = <Int64List>[];
    DuckDBV2.run((db) {
      db.scanInt64DoubleColumns(series, (ids, values) {
        expect(values.first, ids.first * 0.5);
        chunks.add(ids);
        return chunks.length < 2;
      });
      expect(chunks, hasLength(2));
      expect(chunks.last.last, lessThan(10000));
      expect(
        () => db.scanInt64DoubleColumns(
          series,
          (_, _) => throw StateError('stop'),
        ),
        throwsStateError,
      );
      expect(db.query('SELECT 42').single.single, 42);
    });
    expect(chunks.first.first, 0);
    expect(chunks.last.first, chunks.first.length);
  });

  test('projection, empty input, constants and boundary values', () {
    DuckDBV2.run((db) {
      for (final sql in [
        'SELECT 1',
        'SELECT 1.0::DOUBLE, 1::BIGINT LIMIT 0',
        'SELECT 1::BIGINT, 2::DOUBLE, 3',
      ]) {
        expect(() => db.copyInt64DoubleColumns(sql), throwsArgumentError);
      }
      final empty = db.copyInt64DoubleColumns(
        'SELECT 1::BIGINT, 1::DOUBLE LIMIT 0',
      );
      expect(empty.integers, isEmpty);
      expect(empty.doubles, isEmpty);
      final pair = db.copyInt64DoubleColumns(
        "SELECT 9223372036854775807::BIGINT, 'Infinity'::DOUBLE FROM range(2051)",
      );
      expect(pair.integers, everyElement(9223372036854775807));
      expect(pair.doubles, everyElement(double.infinity));
    });
  });

  test('NULL masks on word and chunk boundaries reject either column', () {
    DuckDBV2.run((db) {
      for (final index in [0, 63, 64, 2047, 2048, 4098]) {
        for (final expr in [
          'nullif(i,$index), i::DOUBLE',
          'i, nullif(i,$index)::DOUBLE',
        ]) {
          expect(
            () =>
                db.copyInt64DoubleColumns('SELECT $expr FROM range(4099) t(i)'),
            throwsStateError,
          );
        }
      }
      expect(db.copyInt64DoubleColumns(series).integers.last, 10000);
    });
  });
}
