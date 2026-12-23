// dart build cli --target benchmark/api_versions.dart
// ./build/cli/linux_x64/bundle/bin/api_versions
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_duckdb2/dart_duckdb2.dart';
import 'package:dart_duckdb2/experimental.dart';

const warmups = 2;
const samples = 9;
typedef Rows = List<List<Object?>>;

Future<void> compare<T>(
  String label,
  Future<T> Function() compat,
  T Function() experimental,
  void Function(T) check, {
  int iterations = 1,
}) async {
  final times = [<double>[], <double>[]];
  for (var run = 0; run < warmups + samples; run++) {
    for (final useV2 in [run.isOdd, run.isEven]) {
      final timer = Stopwatch();
      for (var i = 0; i < iterations; i++) {
        timer.start();
        final value = useV2 ? experimental() : await compat();
        timer.stop();
        check(value);
      }
      if (run >= warmups) {
        times[useV2 ? 1 : 0].add(
          timer.elapsedTicks * 1000 / timer.frequency / iterations,
        );
      }
    }
  }
  final [a, b] = times.map((values) => (values..sort())[samples ~/ 2]).toList();
  stdout.writeln(
    '$label | ${a.toStringAsFixed(4)} | ${b.toStringAsFixed(4)} | ${(b / a).toStringAsFixed(2)}',
  );
}

Future<void> benchmark(Connection connection, DuckDBV2 session) async {
  await connection.execute('SET threads=1');
  session.query('SET threads=1');
  stdout.writeln('DuckDB ${duckdb.version}, Dart ${Platform.version}');
  stdout.writeln(
    'Median of $samples samples after $warmups warmups, one DuckDB thread',
  );
  stdout.writeln('Workload | compatibility ms | experimental ms | v2/v1 time');

  Future<T> read<T>(String sql, T Function(ResultSet result) extract) async {
    final result = await connection.query(sql);
    try {
      return extract(result);
    } finally {
      await result.dispose();
    }
  }

  for (final (sql, expected, iterations) in [
    ('SELECT 42', 42, 500),
    ('SELECT sum(i)::BIGINT FROM range(1000000) t(i)', 499999500000, 20),
  ]) {
    await compare<Rows>(
      sql,
      () => read(sql, (r) => r.fetchAll()),
      () => session.query(sql),
      (rows) {
        if (rows.single.single != expected) throw StateError('Wrong scalar');
      },
      iterations: iterations,
    );
  }

  for (final count in [10000, 100000, 1000000]) {
    final sql = 'SELECT i, i::DOUBLE * 0.5::DOUBLE FROM range($count) t(i)';
    void checkRow(List<Object?> row, int i) {
      if (row[0] != i || row[1] != i * 0.5) throw StateError('Wrong row $i');
    }

    await compare<List<Object?>>(
      'First row of $count',
      () => read(sql, (r) => r.fetchOne()!),
      () {
        late List<Object?> first;
        session.scan(sql, (chunk) {
          first = chunk.first;
          return false;
        });
        return first;
      },
      (row) => checkRow(row, 0),
    );

    await compare<Rows>(
      'All $count rows',
      () => read(sql, (r) => r.fetchAll()),
      () => session.query(sql),
      (rows) {
        if (rows.length != count) throw StateError('Wrong row count');
        for (var i = 0; i < count; i++) {
          checkRow(rows[i], i);
        }
      },
    );

    await compare<({Int64List integers, Float64List doubles})>(
      'Typed $count',
      () => read(sql, (r) => r.copyInt64DoubleColumns()),
      () => session.copyInt64DoubleColumns(sql),
      (columns) {
        if (columns.integers.length != count ||
            columns.doubles.length != count) {
          throw StateError('Wrong column length');
        }
        for (var i = 0; i < count; i++) {
          if (columns.integers[i] != i || columns.doubles[i] != i * 0.5) {
            throw StateError('Wrong typed values at $i');
          }
        }
      },
    );
  }
}

Future<void> main() async {
  final database = await duckdb.open(':memory:');
  try {
    final connection = await duckdb.connect(database);
    try {
      await DuckDBV2.run((session) => benchmark(connection, session));
    } finally {
      await connection.dispose();
    }
  } finally {
    await database.dispose();
  }
}
