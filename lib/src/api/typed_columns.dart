import 'dart:typed_data';

import 'package:dart_duckdb2/src/api/database_type.dart';
import 'package:meta/meta.dart';

/// Experimental, Dart-owned snapshot of selected native result columns.
///
/// Column positions refer to the requested order, starting at zero. The
/// mutable arrays survive result disposal. A SQL NULL has a zero placeholder
/// in the array. Use [isNull] to distinguish it from a real zero. Mutating an
/// array does not change the captured nulls or the original result.
///
/// Accessors require an exact storage type and throw [ArgumentError] on a
/// mismatch. No numeric conversion or timestamp rescaling is performed.
@experimental
abstract class TypedColumns {
  int get rowCount;
  int get columnCount;

  /// Original result index for a copied column.
  int sourceIndex(int column);

  /// SQL type, including the original timestamp precision.
  DatabaseType columnDataType(int column);

  bool hasNulls(int column);
  bool isNull(int column, int row);

  /// The same Dart-owned array returned by the matching typed accessor.
  TypedData operator [](int column);

  T _get<T extends TypedData>(int column) {
    final data = this[column];
    if (data is T) return data;
    throw ArgumentError(
      'Column $column has type ${columnDataType(column)}, expected $T storage.',
    );
  }

  Int8List int8(int column) => _get<Int8List>(column);
  Int16List int16(int column) => _get<Int16List>(column);
  Int32List int32(int column) => _get<Int32List>(column);

  /// BIGINT or raw timestamp ticks since 1970-01-01. TIMESTAMP_S, TIMESTAMP_MS
  /// and TIMESTAMP_NS use seconds, milliseconds and nanoseconds respectively.
  /// TIMESTAMP and TIMESTAMPTZ use microseconds. Infinity sentinels are raw.
  Int64List int64(int column) => _get<Int64List>(column);
  Uint8List uint8(int column) => _get<Uint8List>(column);
  Uint16List uint16(int column) => _get<Uint16List>(column);
  Uint32List uint32(int column) => _get<Uint32List>(column);

  /// UBIGINT bits. Dart native int reads the upper half as negative.
  /// Use BigInt.from(value).toUnsigned(64) to recover the unsigned magnitude.
  Uint64List uint64(int column) => _get<Uint64List>(column);
  Float32List float32(int column) => _get<Float32List>(column);
  Float64List float64(int column) => _get<Float64List>(column);
}
