import 'dart:typed_data';

import 'package:meta/meta.dart';

/// Experimental value repeated for every row in an [Appender.appendTypedColumns] batch.
@experimental
final class ConstantColumn {
  const ConstantColumn(this.value);

  /// An int, double, String or null matching the destination column.
  final Object? value;
}

/// Writes rows to a DuckDB table.
abstract class Appender {
  /// The native appender handle from DuckDB.
  ///
  /// This returns a pointer to the opaque DuckDB structure as defined in the FFI.
  dynamic get handle;

  /// Closes the appender and releases associated resources.
  void dispose();

  /// Appends a value for the current row of the specified type.
  ///
  /// Appends are done in a row-wise format. For each column in a row,
  /// an `append` call should be made. After appending all columns,
  /// `endRow` should be called to complete the row.
  ///
  /// @param value: The value to append.
  /// @throws DuckDBException if a value of this type was not expected
  /// in the appender's current state.
  void append(Object? value);

  /// Appends a batch in table column order. Experimental and native-only.
  ///
  /// Pass equal-length typed lists matching the destination widths, e.g.
  /// Int64List for BIGINT or raw timestamp ticks, Float64List for DOUBLE.
  /// Signed and unsigned integers through 64 bits, FLOAT and DOUBLE are
  /// supported. [ConstantColumn] repeats a matching number, VARCHAR string,
  /// or SQL NULL. Supply [rowCount] when every column is constant.
  ///
  /// Optional [nullMasks] map column indices to one byte per row. A nonzero
  /// byte writes SQL NULL instead of the input value. Inputs are copied
  /// synchronously and may be reused after the call.
  ///
  /// Call [flush] before switching between row and batch writes and before
  /// [dispose] to observe constraint failures. Wrap the batch in an explicit
  /// transaction if all rows must succeed or fail together.
  @experimental
  void appendTypedColumns(
    List<Object> columns, {
    int? rowCount,
    Map<int, Uint8List> nullMasks = const {},
  }) {
    throw UnsupportedError('Typed ingestion requires native DuckDB.');
  }

  /// Marks the end of the current row.
  ///
  /// After all columns for a row have been appended, `endRow` must be
  /// called to signal that the row is complete and ready to be added
  /// to the database.
  ///
  /// @throws DuckDBException if the row could not be completed
  /// in its current state.
  void endRow();

  /// Flushes pending rows to the database.
  ///
  /// To enhance performance, the appender writes rows to the database in
  /// batches. Use `flush` to immediately write any pending rows.
  ///
  /// @throws DuckDBException if the pending rows failed to be written
  /// to the database.
  void flush();
}
