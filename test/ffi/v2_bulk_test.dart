@TestOn('vm')
library;

import 'dart:typed_data';
import 'package:dart_duckdb2/v2.dart';
import 'package:test/test.dart';

void main() {
  const insert = 'INSERT INTO t SELECT * FROM dart_columns';
  test(
    'typed bulk input spans chunks, handles subviews and leaves no table',
    () {
      DuckDBV2.run((db) {
        db.query('CREATE TABLE t(i BIGINT, v DOUBLE)');
        final ids = Int64List.fromList(List.generate(10004, (i) => i - 5000));
        final values = Float64List.fromList(
          List.generate(10004, (i) => i * 0.5),
        );
        final result = db.queryWithInt64DoubleColumns(
          insert,
          Int64List.sublistView(ids, 2, 10003),
          Float64List.sublistView(values, 2, 10003),
        );
        expect(result.single.single, 10001);
        final pair = db.copyInt64DoubleColumns('SELECT * FROM t ORDER BY i');
        expect(pair.integers, ids.sublist(2, 10003));
        expect(pair.doubles, values.sublist(2, 10003));
        expect(
          () => db.query('SELECT * FROM dart_columns'),
          throwsA(isA<DuckDBV2Exception>()),
        );
      });
    },
  );
  test(
    'empty, mismatched and failing batches preserve transaction semantics',
    () {
      DuckDBV2.run((db) {
        db.query('CREATE TABLE t(i BIGINT PRIMARY KEY, v DOUBLE)');
        expect(
          db
              .queryWithInt64DoubleColumns(insert, Int64List(0), Float64List(0))
              .single
              .single,
          0,
        );
        expect(
          () => db.queryWithInt64DoubleColumns(
            insert,
            Int64List(2),
            Float64List(1),
          ),
          throwsArgumentError,
        );
        expect(
          () => db.queryWithInt64DoubleColumns(
            insert,
            Int64List(2),
            Float64List(2),
          ),
          throwsA(isA<DuckDBV2Exception>()),
        );
        db.query('BEGIN');
        db.queryWithInt64DoubleColumns(insert, Int64List(1), Float64List(1));
        expect(db.query('SELECT count(*) FROM t').single.single, 1);
        db.query('ROLLBACK');
        expect(db.query('SELECT count(*) FROM t').single.single, 0);
      });
    },
  );
}
