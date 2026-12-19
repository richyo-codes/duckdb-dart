import 'dart:typed_data';

import 'package:dart_duckdb2/src/api/column.dart';
import 'package:dart_duckdb2/src/api/database_type.dart';
import 'package:dart_duckdb2/src/api/typed_columns.dart';
import 'package:meta/meta.dart' show experimental;

/// An object representing a DuckDB result set
///
/// A DuckDB result set contains the data returned from the database after a
/// successful query.
///
/// A result set is organized into vertical table slices called columns.
abstract class ResultSet {
  /// The number of columns in the result set
  int get columnCount;

  /// The total number of rows in the result set
  int get rowCount;

  /// The names of the columns in the result set
  List<String> get columnNames;

  /// The duckdb data types of the columns in the result set
  List<int> get columnTypes;

  /// The native database result handle from duckdb.
  dynamic get handle;

  /// The object at the given [index] in the list.
  ///
  /// The [index] must be a valid index of this list,
  /// which means that `index` must be non-negative and
  /// less than [columnCount].
  Column operator [](int index);

  /// Fetch the next row of a query result set, returning a single sequence,
  /// or null when no more data is available.
  List<Object?>? fetchOne();

  /// Fetch all (remaining) rows of a query result, returning them
  /// as a sequence of sequences (e.g. a list of lists). Return an
  /// empty list when no more data is available.
  ///
  /// Parameters:
  ///   [batchSize] - Optional batch size for internal processing.
  ///                 Defaults to DuckDB's vector size.
  List<List<Object?>> fetchAll({int? batchSize});

  /// Copies all rows of selected numeric and timestamp columns in one pass.
  ///
  /// Experimental and native-only. Supports signed and unsigned integers up
  /// to 64 bits, FLOAT, DOUBLE and timestamps. Cast other types explicitly
  /// or omit them using [indices]. Unsupported types throw [UnsupportedError].
  /// Indices must be unique, nonempty and in range. Omitting [indices] selects
  /// every column. The copy is independent of the fetchOne cursor.
  @experimental
  TypedColumns copyTypedColumns({List<int>? indices}) {
    throw UnsupportedError('Typed columns require native DuckDB.');
  }

  /// Copies a materialized, two-column BIGINT/DOUBLE result into Dart-owned
  /// arrays in result order, without allocating a list for each row.
  ///
  /// The returned arrays are independent of this result's lifetime. NULL
  /// values are not supported and throw [StateError]; a mismatched projection
  /// throws [ArgumentError]. Use explicit SQL casts if needed. An empty
  /// result with the correct types returns two empty arrays.
  ///
  /// Experimental and native-only. On Web, use [fetchAll] instead.
  @experimental
  ({Int64List integers, Float64List doubles}) copyInt64DoubleColumns() {
    throw UnsupportedError('Typed numeric columns require native DuckDB.');
  }

  /// Streams all rows from the result set.
  ///
  /// This is an async generator that produces rows one at a time,
  /// allowing for memory-efficient processing of large result sets.
  /// The stream can be interrupted at any time by canceling the subscription
  /// or breaking from the await-for loop.
  ///
  /// Example:
  /// ```dart
  /// await for (final row in resultSet.fetchAllStream()) {
  ///   // Process row
  ///   if (someCondition) break; // Stop processing
  /// }
  /// ```
  ///
  /// Parameters:
  ///   [batchSize] - Optional batch size for internal processing.
  ///                 Defaults to DuckDB's vector size.
  Stream<List<Object?>> fetchAllStream({int? batchSize});

  /// Retrieves the database type for the column.
  DatabaseType columnDataType(int columnIndex);

  /// Closes this result and releases associated resources.
  Future<void> dispose();
}
