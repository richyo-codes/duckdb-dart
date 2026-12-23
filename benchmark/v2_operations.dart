// dart build cli --target benchmark/v2_operations.dart
// ./build/cli/linux_x64/bundle/bin/v2_operations
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_duckdb2/v2.dart';

void measure(
  String label,
  int Function() operation,
  int expected, {
  int iterations = 1,
  void Function()? reset,
}) {
  final samples = <double>[];
  for (var run = 0; run < 11; run++) {
    final timer = Stopwatch();
    for (var i = 0; i < iterations; i++) {
      timer.start();
      final value = operation();
      timer.stop();
      if (value != expected) {
        throw StateError('Unexpected $label result $value');
      }
      reset?.call();
    }
    if (run >= 2) {
      samples.add(timer.elapsedTicks * 1000 / timer.frequency / iterations);
    }
  }
  samples.sort();
  stdout.writeln('$label | ${samples[4].toStringAsFixed(4)} ms');
}

Future<void> main() => DuckDBV2.runAsync<void>((db) {
  db.query('SET threads=1');
  stdout.writeln(
    'One v2 worker, one DuckDB thread, median of 9 after 2 warmups',
  );
  final prepared = db.prepare('SELECT ?::BIGINT + 1', requireCacheable: true);
  measure(
    'Direct scalar',
    () => db.query('SELECT 41::BIGINT + 1').single.single! as int,
    42,
    iterations: 500,
  );
  measure(
    'Prepared scalar',
    () => prepared.query([41]).single.single! as int,
    42,
    iterations: 500,
  );

  const count = 1000000;
  const sql = 'SELECT i, i::DOUBLE * 0.5::DOUBLE FROM range($count) t(i)';
  measure(
    'Materialize typed columns',
    () => db.copyInt64DoubleColumns(sql).integers.length,
    count,
  );
  final ids = Int64List(count);
  final readings = Float64List(count);
  measure(
    'Reuse typed buffers',
    () => db.copyInt64DoubleColumnsInto(sql, ids, readings),
    count,
  );
  for (var i = 0; i < count; i++) {
    if (ids[i] != i || readings[i] != i * 0.5) throw StateError('Wrong row $i');
  }
  measure('Consume typed chunks', () {
    var total = 0;
    db.scanInt64DoubleColumns(sql, (ids, values) {
      if (ids.first != total || values.last != (total + ids.length - 1) * 0.5) {
        throw StateError('Unexpected chunk');
      }
      total += ids.length;
      return true;
    });
    return total;
  }, count);
  final input = db.copyInt64DoubleColumns(sql);
  db.query('CREATE TABLE t(i BIGINT, v DOUBLE)');
  measure(
    'Insert typed columns',
    () =>
        db
                .queryWithInt64DoubleColumns(
                  'INSERT INTO t SELECT * FROM dart_columns',
                  input.integers,
                  input.doubles,
                )
                .single
                .single!
            as int,
    count,
    reset: () {
      final row = db
          .query('SELECT count(*), sum(i)::BIGINT, sum(v) FROM t')
          .single;
      if (row[0] != count ||
          row[1] != 499999500000 ||
          row[2] != 249999750000.0) {
        throw StateError('Unexpected inserted rows');
      }
      db.query('TRUNCATE t');
    },
  );
});
