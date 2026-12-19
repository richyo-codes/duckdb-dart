import 'dart:io';
import 'dart:typed_data';

import 'package:dart_duckdb2/dart_duckdb2.dart';

// Experimental, native only. Copy an ordered time series into chart-ready arrays.
Future<({Int64List integers, Float64List doubles})> readTemperatures(
  Connection connection,
) async {
  final result = await connection.query('''
    SELECT time_ms::BIGINT, temperature_c::DOUBLE
    FROM (VALUES
      (1704067320000, 20.8),
      (1704067200000, 20.5),
      (1704067260000, 20.7)
    ) AS readings(time_ms, temperature_c)
    ORDER BY time_ms
  ''');
  try {
    return result.copyInt64DoubleColumns();
  } finally {
    await result.dispose();
  }
}

// Experimental, native only. Skip a text label and preserve missing readings.
Future<TypedColumns> readActivity(Connection connection) async {
  final result = await connection.query('''
    SELECT time_ms::BIGINT, label, speed::DOUBLE, heart_rate::SMALLINT
    FROM (VALUES
      (1704067200000, 'start', 0.0, 68),
      (1704067201000, 'running', 2.5, NULL)
    ) AS readings(time_ms, label, speed, heart_rate)
    ORDER BY time_ms
  ''');
  try {
    return result.copyTypedColumns(indices: [0, 2, 3]);
  } finally {
    await result.dispose();
  }
}

Future<void> main() async {
  final database = await duckdb.open(':memory:');
  try {
    final connection = await duckdb.connect(database);
    try {
      final columns = await readTemperatures(connection);
      // Dart owns both arrays, so they remain valid after result disposal.
      final timestamps = columns.integers;
      final temperatures = columns.doubles;
      for (var i = 0; i < timestamps.length; i++) {
        final time = DateTime.fromMillisecondsSinceEpoch(
          timestamps[i],
          isUtc: true,
        );
        stdout.writeln('${time.toIso8601String()}  ${temperatures[i]} °C');
      }
      final activity = await readActivity(connection);
      for (var i = 0; i < activity.rowCount; i++) {
        final bpm = activity.isNull(2, i)
            ? 'missing'
            : '${activity.int16(2)[i]} bpm';
        stdout.writeln(
          '${activity.int64(0)[i]}  ${activity.float64(1)[i]} m/s  $bpm',
        );
      }
    } finally {
      await connection.dispose();
    }
  } finally {
    await database.dispose();
  }
}
