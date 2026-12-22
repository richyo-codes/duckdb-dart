# Typed columns and bulk ingestion

[Back to dart_duckdb2](../README.md)

These experimental APIs work on native platforms. The snippets use the
`conn` connection from the [quick start](../README.md#quick-start).

## Typed column extraction (experimental, native only)

For a time-series chart, select exactly two columns in order, a `BIGINT`
timestamp and a `DOUBLE` measurement. Both must be free of SQL `NULL` values.
The copy preserves row order and produces Dart-owned `Int64List` and
`Float64List` arrays that remain usable after the result is disposed.

> In our [Linux x64 AOT benchmark](#extraction-performance), extracting one
> million time-series readings was **27.9× faster** with
> `copyInt64DoubleColumns()` (9.0 ms) than with `fetchAll()` followed by
> conversion to the same arrays (251.1 ms). Both timings exclude SQL execution.

```dart
final result = await conn.query('''
  SELECT time_ms::BIGINT, temperature_c::DOUBLE
  FROM readings
  WHERE time_ms IS NOT NULL AND temperature_c IS NOT NULL
  ORDER BY time_ms
''');
try {
  final columns = result.copyInt64DoubleColumns();
  print(columns.integers); // Timestamps in milliseconds
  print(columns.doubles);  // Temperatures in °C
} finally {
  await result.dispose();
}
```

Run the [self-contained example](../example/example.dart) from the repository
root with `dart run example/example.dart`. On Web, use `fetchAll()`.

### Multiple columns and missing readings

Use `copyTypedColumns()` for any number of supported columns. Pass `indices`
to skip other types or change the order. This example skips a text label and
keeps rows where the heart-rate sensor missed a reading.

```dart
final result = await conn.query('''
  SELECT time_ms::BIGINT, label, speed::DOUBLE, heart_rate::SMALLINT
  FROM readings ORDER BY time_ms
''');
final TypedColumns data;
try {
  data = result.copyTypedColumns(indices: [0, 2, 3]);
} finally {
  await result.dispose();
}

final time = data.int64(0);
final speed = data.float64(1);
final heartRate = data.int16(2); // Source column 3
for (var i = 0; i < data.rowCount; i++) {
  final bpm = data.isNull(2, i) ? null : heartRate[i];
  print('${time[i]}  ${speed[i]} m/s  $bpm');
}
```

Each array uses zero for missing values. Check `hasNulls(column)` or
`isNull(column, row)` to distinguish SQL NULL from a real zero. The null
bitmap is allocated only for columns containing NULLs. The copy reads the
entire materialized result without advancing the row cursor.

| DuckDB type | Dart accessor |
| --- | --- |
| TINYINT, SMALLINT, INTEGER, BIGINT | `int8`, `int16`, `int32`, `int64` |
| UTINYINT, USMALLINT, UINTEGER, UBIGINT | `uint8`, `uint16`, `uint32`, `uint64` |
| FLOAT, DOUBLE | `float32`, `float64` |
| TIMESTAMP_S, TIMESTAMP_MS, TIMESTAMP_NS | `int64` in seconds, milliseconds or nanoseconds |
| TIMESTAMP, TIMESTAMPTZ | `int64` in microseconds |

Accessors require matching storage. Check `columnDataType(column)` for
timestamp precision. UBIGINT preserves all 64 bits. Use
`BigInt.from(value).toUnsigned(64)` for unsigned magnitudes above the signed
Dart integer range. Cast unsupported types, including untyped NULL, in SQL.

### Extraction performance

The typed path copies chunks directly into Dart arrays and skips the
intermediate list for each row.

| Readings | `fetchAll()` + conversion | Typed copy | Speedup |
| ---: | ---: | ---: | ---: |
| 10,000 | 1.925 ms | 0.031 ms | 63.1× |
| 100,000 | 22.790 ms | 0.808 ms | 28.2× |
| 1,000,000 | 251.121 ms | 9.017 ms | 27.9× |

These are local Linux x64 AOT measurements with Dart
3.15.0-253.0.dev and DuckDB 2.0.1. Each time is the median of 10 runs after
two warmups per method. Speedups use unrounded medians. Results vary by
device and workload.

The [benchmark](../benchmark/typed_columns.dart) alternates which method runs
first and starts timing after each query has materialized its result.
It stops before disposal and then checks every timestamp and measurement.
SQL execution and chart rendering are outside these timings.

To reproduce on Linux x64, run these commands from the repository root.

```sh
dart build cli --target benchmark/typed_columns.dart
./build/cli/linux_x64/bundle/bin/typed_columns
```

### Wider results at one million rows

The [wide benchmark](../benchmark/wide_columns.dart) extracts one BIGINT and
the remaining columns as DOUBLE, with no NULLs. At six columns the typed
copy was **28.1× faster** and used **66% less peak process memory**.

| Columns | Rows + conversion | Typed copy | Speedup | Peak MiB, rows → typed | GC events, rows → typed |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | 280.29 ms | 8.47 ms | 33.1× | 308 → 106 | 167 → 4 |
| 6 | 840.33 ms | 29.87 ms | 28.1× | 457 → 156 | 426 → 11 |
| 12 | 1,861.83 ms | 59.95 ms | 31.1× | 830 → 346 | 796 → 17 |
| 32 | 4,662.01 ms | 176.45 ms | 26.4× | 1,920 → 838 | 2,027 → 28 |

These local Linux x64 AOT runs used DuckDB 2.0.1 with one DuckDB thread.
Each method and width ran in a fresh process with one warmup and five timed
samples. Times are median extraction times and exclude SQL, disposal and
verification. Both paths check every value. Peak RSS covers the full process,
including DuckDB. GC counts come from separate runs with verbose logging
and include main-isolate Scavenge and MarkSweep events across all six runs.
These results measure a different workload from the two-column chart above.

```sh
dart build cli --target benchmark/wide_columns.dart
exe=./build/cli/linux_x64/bundle/bin/wide_columns
for width in 2 6 12 32; do
  for mode in rows typed; do
    "$exe" "$width" "$mode"
    DART_VM_OPTIONS=--verbose-gc "$exe" "$width" "$mode" 2>&1 |
      grep -Ec '^\[ main +, +(Scavenge|MarkSweep)\('
  done
done
```

## Bulk ingestion (experimental, native only)

Use `Appender.appendTypedColumns()` to write a batch in table column order.
A `ConstantColumn` repeats metadata such as an activity ID, so the caller
only needs arrays for the values that vary. This example inserts two
readings. The second heart rate is missing.

```dart
// Requires dart:typed_data and package:dart_duckdb2/dart_duckdb2.dart.
await conn.execute('''
  CREATE TABLE readings (
    activity_id BIGINT, time_ms BIGINT, bpm SMALLINT, source_kind VARCHAR
  )
''');
final appender = await conn.append('readings', null);
try {
  appender.appendTypedColumns([
    const ConstantColumn(42),
    Int64List.fromList([1704067200000, 1704067201000]),
    Int16List.fromList([68, 0]),
    const ConstantColumn('csv'),
  ], nullMasks: {2: Uint8List.fromList([0, 1])});
  appender.flush();
} finally {
  appender.dispose();
}
```

- Match the destination type exactly. Numeric lists and timestamp units
  follow the [typed extraction table](#multiple-columns-and-missing-readings).
  All lists must have the same length. Supply `rowCount` for a batch of
  constants only. A string constant targets VARCHAR. Use the row appender
  for varying text.
- A null mask uses one byte per row, with a nonzero byte indicating SQL NULL.
  Use `ConstantColumn(null)` for a column of missing values.
- Inputs can be reused when the call returns. Flush before switching between
  row and batch writes. Flush explicitly to catch constraint errors, and
  always dispose the appender. DuckDB may flush chunks before the batch ends.
  For all-or-nothing imports, use an explicit transaction as shown in the
  [runnable example](../example/example.dart).

### Ingestion performance

The [synthetic activity benchmark](../benchmark/typed_appender.dart) compares
row-by-row appends, packing Dart rows into typed lists during the write, and
writing lists that are already packed. Both schemas have composite primary
keys. Heart rate uses four numeric fields. The seven-column metric table
includes two constant strings.

| Schema | Samples | Row appender | Pack + batch | Prepacked batch |
| --- | ---: | ---: | ---: | ---: |
| Heart rate | 12,000 | 6.05 ms | 4.32 ms | 4.27 ms |
| Heart rate | 100,000 | 41.20 ms | 33.31 ms | 31.57 ms |
| Heart rate | 1,000,000 | 436.36 ms | 357.11 ms | 353.47 ms |
| Metric | 12,000 | 10.49 ms | 6.10 ms | 6.05 ms |
| Metric | 100,000 | 77.57 ms | 52.15 ms | 47.27 ms |
| Metric | 1,000,000 | 813.80 ms | 532.35 ms | 519.72 ms |

Local Linux x64 AOT measurements with Dart 3.15.0-253.0.dev and DuckDB
2.0.1 in memory, using one DuckDB thread. Each cell is the median of five
runs after one warmup, rotating method order. Timing includes starting the
transaction, opening the appender, writing, flushing, disposal and commit.
Table creation and verification happen outside the timer. These measurements
exclude file parsing, disk persistence and application UI work.

```sh
dart build cli --target benchmark/typed_appender.dart
./build/cli/linux_x64/bundle/bin/typed_appender
```
