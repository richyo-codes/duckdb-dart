@TestOn('vm')
library;

import 'dart:typed_data';
import 'package:dart_duckdb2/v2.dart';
import 'package:test/test.dart';

const series = 'SELECT i, i::DOUBLE * 0.5 FROM range(10001) t(i) ORDER BY i';

void main() {
  test('reuses typed buffers across full, short and empty prepared reads', () {
    final integers = Int64List(10003)..fillRange(0, 10003, -1);
    final doubles = Float64List(10004)..fillRange(0, 10004, -1);
    final ids = Int64List.sublistView(integers, 1, 10002);
    final readings = Float64List.sublistView(doubles, 2);
    DuckDBV2.run((db) {
      expect(db.copyInt64DoubleColumnsInto(series, ids, readings), 10001);
      expect(ids, List.generate(10001, (i) => i));
      expect(readings.last, -1);
      expect(integers.first, -1);
      expect(integers.last, -1);
      expect(doubles[1], -1);
      final prepared = db.prepare(
        'SELECT i, i::DOUBLE FROM range(10) t(i) WHERE i >= ?::BIGINT ORDER BY i',
      );
      expect(prepared.copyInt64DoubleColumnsInto([8], ids, readings), 2);
      expect(prepared.copyInt64DoubleColumnsInto([10], ids, readings), 0);
    });
    expect(ids.take(3), [8, 9, 2]);
    expect(readings.take(3), [8, 9, 1]);
  });

  test(
    'buffer errors release results and overlapping destinations are rejected',
    () {
      DuckDBV2.run((db) {
        final ids = Int64List(10001);
        final values = Float64List(10001);
        for (final size in [0, 2048, 10000]) {
          expect(
            () =>
                db.copyInt64DoubleColumnsInto(series, Int64List(size), values),
            throwsRangeError,
          );
          expect(
            () => db.copyInt64DoubleColumnsInto(series, ids, Float64List(size)),
            throwsRangeError,
          );
        }
        expect(
          () => db.copyInt64DoubleColumnsInto(
            series,
            ids,
            Float64List.view(ids.buffer, 8),
          ),
          throwsArgumentError,
        );
        expect(
          () => db.copyInt64DoubleColumnsInto('SELECT 1 LIMIT 0', ids, values),
          throwsArgumentError,
        );
        expect(
          () => db.copyInt64DoubleColumnsInto(
            'SELECT 1::BIGINT, NULL::DOUBLE',
            ids,
            values,
          ),
          throwsStateError,
        );
        expect(db.copyInt64DoubleColumnsInto(series, ids, values), 10001);
        expect(values.last, 5000);
        final shared = Uint8List(16).buffer;
        expect(
          db.copyInt64DoubleColumnsInto(
            'SELECT 1::BIGINT, 2::DOUBLE',
            Int64List.view(shared, 0, 1),
            Float64List.view(shared, 8, 1),
          ),
          1,
        );
        expect(Float64List.view(shared, 8).single, 2);
      });
    },
  );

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
