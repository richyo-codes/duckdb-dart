import 'dart:io';
import 'dart:typed_data';

import 'package:dart_duckdb2/dart_duckdb2.dart';

typedef Columns = ({Int64List integers, Float64List doubles});

const startMs = 1704067200000;
const warmups = 2;
const samples = 10;

Columns viaRows(ResultSet result) {
  final rows = result.fetchAll();
  final times = Int64List(rows.length);
  final values = Float64List(rows.length);
  for (var i = 0; i < rows.length; i++) {
    times[i] = rows[i][0]! as int;
    values[i] = rows[i][1]! as double;
  }
  return (integers: times, doubles: values);
}

Future<double> measure(Connection connection, int count, bool typed) async {
  // Give each path a fresh materialized result with identical ordering.
  final result = await connection.query('''
    SELECT $startMs + i * 60000 AS time_ms,
           20.0::DOUBLE + (i % 40) * 0.125::DOUBLE AS temperature_c
    FROM range($count) t(i) ORDER BY i
  ''');
  final timer = Stopwatch();
  final Columns columns;
  try {
    timer.start();
    columns = typed ? result.copyInt64DoubleColumns() : viaRows(result);
    timer.stop();
  } finally {
    await result.dispose();
  }

  // Check both paths against the same series, outside the timed region.
  if (columns.integers.length != count || columns.doubles.length != count) {
    throw StateError('Expected $count readings');
  }
  for (var i = 0; i < count; i++) {
    if (columns.integers[i] != startMs + i * 60000 ||
        columns.doubles[i] != 20.0 + (i % 40) * 0.125) {
      throw StateError('Incorrect reading at row $i (typed=$typed)');
    }
  }
  return timer.elapsedTicks * 1000 / timer.frequency;
}

double median(List<double> times) {
  times.sort();
  return (times[(times.length - 1) ~/ 2] + times[times.length ~/ 2]) / 2;
}

Future<void> main() async {
  final database = await duckdb.open(':memory:');
  try {
    final connection = await duckdb.connect(database);
    try {
      stdout.writeln('DuckDB ${duckdb.version}, Dart ${Platform.version}');
      stdout.writeln('Median of $samples runs after $warmups warmups per path');
      stdout.writeln(
        'Rows | fetchAll + convert (ms) | typed copy (ms) | speedup',
      );
      for (final count in [10000, 100000, 1000000]) {
        final rows = <double>[];
        final typed = <double>[];
        for (var run = 0; run < warmups + samples; run++) {
          // Alternate first position to balance order effects.
          for (final useTyped in [run.isOdd, run.isEven]) {
            final ms = await measure(connection, count, useTyped);
            if (run >= warmups) (useTyped ? typed : rows).add(ms);
          }
        }
        final baseline = median(rows);
        final copy = median(typed);
        stdout.writeln(
          '$count | ${baseline.toStringAsFixed(3)} | '
          '${copy.toStringAsFixed(3)} | ${(baseline / copy).toStringAsFixed(1)}x',
        );
      }
    } finally {
      await connection.dispose();
    }
  } finally {
    await database.dispose();
  }
}
