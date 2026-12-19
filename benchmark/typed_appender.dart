// Compare two synthetic activity schemas including the cost of their primary keys.
// Run with dart build cli --target=benchmark/typed_appender.dart.
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_duckdb2/dart_duckdb2.dart';

const _start = 1700000000000;
const _samples = 5;
typedef _Row = ({int ms, int index, double value});
typedef _Batch = ({Int64List ms, Int64List index, Float64List value});

enum _Method { row, packAndAppend, typed }

_Batch _pack(List<_Row> rows, bool metric) {
  final ms = Int64List(rows.length);
  final index = Int64List(metric ? 0 : rows.length);
  final value = Float64List(rows.length);
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    ms[i] = row.ms;
    if (!metric) index[i] = row.index;
    value[i] = row.value;
  }
  return (ms: ms, index: index, value: value);
}

void _appendRows(Appender out, List<_Row> rows, bool metric) {
  for (final row in rows) {
    out.append(42);
    if (metric) out.append('speed');
    out.append(row.ms);
    if (metric) {
      out.append(7);
      out.append(1);
    } else {
      out.append(row.index);
    }
    out.append(row.value);
    if (metric) out.append('fit');
    out.endRow();
  }
}

void _appendBatch(Appender out, _Batch batch, bool metric) {
  out.appendTypedColumns([
    const ConstantColumn(42),
    if (metric) const ConstantColumn('speed'),
    batch.ms,
    if (metric) ...[
      const ConstantColumn(7),
      const ConstantColumn(1),
    ] else
      batch.index,
    batch.value,
    if (metric) const ConstantColumn('fit'),
  ]);
}

Future<double> _measure(
  Connection connection,
  bool metric,
  _Method method,
  List<_Row> rows,
  _Batch batch,
) async {
  await connection.execute(
    metric
        ? '''
    CREATE TABLE samples(activity BIGINT, metric VARCHAR, ts BIGINT,
      device BIGINT, uid BIGINT, reading DOUBLE NOT NULL, source_kind VARCHAR,
      PRIMARY KEY(activity, metric, ts, device, uid))
  '''
        : '''
    CREATE TABLE samples(activity BIGINT, ts BIGINT, sample_index BIGINT,
      reading DOUBLE NOT NULL, PRIMARY KEY(activity, ts, sample_index))
  ''',
  );
  final timer = Stopwatch()..start();
  await connection.execute('BEGIN TRANSACTION');
  try {
    final out = await connection.append('samples', null);
    try {
      switch (method) {
        case _Method.row:
          _appendRows(out, rows, metric);
        case _Method.packAndAppend:
          _appendBatch(out, _pack(rows, metric), metric);
        case _Method.typed:
          _appendBatch(out, batch, metric);
      }
      out.flush();
    } finally {
      out.dispose();
    }
    await connection.execute('COMMIT');
    timer.stop();
  } catch (_) {
    await connection.execute('ROLLBACK');
    rethrow;
  }
  final extra = metric
      ? "metric='speed' AND device=7 AND uid=1 AND source_kind='fit'"
      : 'sample_index = ts - $_start';
  final check = await connection.query('''
    SELECT count(*), count(*) FILTER (WHERE activity=42
      AND ts >= $_start AND ts < $_start + ${rows.length}
      AND reading = 60 + (ts - $_start) % 100 AND $extra)
    FROM samples
  ''');
  try {
    if (!check.fetchOne()!.every((count) => count == rows.length)) {
      throw StateError('Incorrect sample data for $method.');
    }
  } finally {
    await check.dispose();
  }
  await connection.execute('DROP TABLE samples');
  return timer.elapsedTicks * 1000 / timer.frequency;
}

Future<void> main() async {
  final database = await duckdb.open(':memory:', settings: {'threads': '1'});
  try {
    final connection = await duckdb.connect(database);
    try {
      stdout.writeln('DuckDB ${duckdb.version}, Dart ${Platform.version}');
      stdout.writeln('Median ms | rows | pack + append | typed');
      for (final metric in [false, true]) {
        for (final count in [12000, 100000, 1000000]) {
          final rows = List<_Row>.generate(
            count,
            (i) => (ms: _start + i, index: i, value: 60.0 + i % 100),
            growable: false,
          );
          final batch = _pack(rows, metric);
          final times = {
            for (final method in _Method.values) method: <double>[],
          };
          for (var run = 0; run <= _samples; run++) {
            for (var i = 0; i < _Method.values.length; i++) {
              final method = _Method.values[(run + i) % _Method.values.length];
              final ms = await _measure(
                connection,
                metric,
                method,
                rows,
                batch,
              );
              if (run > 0) times[method]!.add(ms);
            }
          }
          final medians = times.values.map(
            (list) => (list..sort())[_samples ~/ 2].toStringAsFixed(2),
          );
          stdout.writeln(
            '${metric ? "metric" : "heart rate"} $count | ${medians.join(" | ")}',
          );
        }
      }
    } finally {
      await connection.dispose();
    }
  } finally {
    await database.dispose();
  }
}
