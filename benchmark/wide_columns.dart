// Run the built CLI once per width and method to isolate peak RSS and GC.
// Example: DART_VM_OPTIONS=--verbose-gc ./wide_columns 6 typed
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_duckdb2/dart_duckdb2.dart';

const rows = 1000000;
const samples = 5;

List<Float64List> convertRows(ResultSet result, Int64List ids) {
  final source = result.fetchAll();
  final values = List.generate(
    result.columnCount - 1,
    (_) => Float64List(rows),
  );
  for (var r = 0; r < rows; r++) {
    final row = source[r];
    ids[r] = row.first! as int;
    for (var c = 0; c < values.length; c++) {
      values[c][r] = row[c + 1]! as double;
    }
  }
  return values;
}

Future<double> measure(
  Connection connection,
  String sql,
  int width,
  bool typed,
) async {
  final result = await connection.query(sql);
  final Int64List ids;
  final List<Float64List> values;
  final timer = Stopwatch()..start();
  try {
    if (typed) {
      final columns = result.copyTypedColumns();
      ids = columns.int64(0);
      values = List.generate(width - 1, (i) => columns.float64(i + 1));
    } else {
      ids = Int64List(rows);
      values = convertRows(result, ids);
    }
    timer.stop();
  } finally {
    await result.dispose();
  }
  for (var r = 0; r < rows; r++) {
    if (ids[r] != r) throw StateError('Bad id at $r');
    for (var c = 0; c < values.length; c++) {
      if (values[c][r] != r * 0.25 + c) throw StateError('Bad value at $r, $c');
    }
  }
  return timer.elapsedTicks * 1000 / timer.frequency;
}

Future<void> main(List<String> args) async {
  if (args.length != 2 || !['rows', 'typed'].contains(args.last)) {
    throw ArgumentError('Usage: wide_columns <column count> rows|typed');
  }
  final width = int.parse(args.first);
  if (width < 2) throw ArgumentError('Expected at least two columns.');
  final fields = [
    'i',
    for (var c = 0; c < width - 1; c++) 'i * 0.25::DOUBLE + $c',
  ];
  final sql = 'SELECT ${fields.join(', ')} FROM range($rows) t(i)';
  final db = await duckdb.open(':memory:', settings: {'threads': '1'});
  try {
    final connection = await duckdb.connect(db);
    try {
      final times = <double>[];
      for (var run = 0; run <= samples; run++) {
        final ms = await measure(connection, sql, width, args.last == 'typed');
        if (run > 0) times.add(ms);
      }
      times.sort();
      stdout.writeln(
        '$width ${args.last} ${times[samples ~/ 2].toStringAsFixed(2)} ms '
        '${(ProcessInfo.maxRss / 1048576).toStringAsFixed(1)} MiB peak RSS',
      );
    } finally {
      await connection.dispose();
    }
  } finally {
    await db.dispose();
  }
}
