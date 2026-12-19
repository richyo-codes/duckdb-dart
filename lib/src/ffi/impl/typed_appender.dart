part of 'implementation.dart';

typedef _VectorWriter =
    void Function(duckdb_vector vector, int offset, int count);

void _appendBatch(
  Bindings bindings,
  duckdb_appender appender,
  List<Object> columns,
  int? rowCount,
  Map<int, Uint8List> nullMasks,
) {
  final width = bindings.duckdb_appender_column_count(appender);
  if (columns.length != width || width == 0) {
    throw ArgumentError('Expected $width columns, got ${columns.length}.');
  }
  var rows = rowCount;
  for (final source in columns) {
    if (source is ConstantColumn) continue;
    if (source is! TypedData || source is! List<num>) {
      throw ArgumentError('Expected numeric typed lists or ConstantColumn.');
    }
    final length = source.lengthInBytes ~/ source.elementSizeInBytes;
    rows ??= length;
    if (rows != length) throw ArgumentError('Column lengths must match.');
  }
  final total = rows;
  if (total == null || total < 0) {
    throw ArgumentError('Supply a nonnegative rowCount for constant columns.');
  }
  for (final entry in nullMasks.entries) {
    RangeError.checkValidIndex(entry.key, columns, 'nullMasks');
    if (entry.value.length != total) {
      throw ArgumentError('Null mask length must match the row count.');
    }
  }

  using((arena) {
    final capacity = bindings.duckdb_vector_size();
    final types = arena<duckdb_logical_type>(width);
    final writers = <_VectorWriter>[];
    // Check every type before handing the first chunk to DuckDB.
    for (var i = 0; i < width; i++) {
      final slot = types + i;
      slot.value = bindings.duckdb_appender_column_type(appender, i);
      if (slot.value == nullptr) throw _appenderError(bindings, appender);
      arena.onReleaseAll(() => bindings.duckdb_destroy_logical_type(slot));
      final type = DatabaseTypeNative.fromValue(
        bindings.duckdb_get_type_id(slot.value).value,
      );
      writers.add(_writer(bindings, arena, type, columns[i], i, capacity));
    }
    if (total == 0) return;
    final chunk = arena<duckdb_data_chunk>();
    chunk.value = bindings.duckdb_create_data_chunk(types, width);
    if (chunk.value == nullptr) {
      throw DuckDBException('Could not create appender chunk.');
    }
    arena.onReleaseAll(() => bindings.duckdb_destroy_data_chunk(chunk));

    for (var offset = 0; offset < total; offset += capacity) {
      final count = min(total - offset, capacity);
      if (offset != 0) bindings.duckdb_data_chunk_reset(chunk.value);
      for (var i = 0; i < width; i++) {
        final vector = bindings.duckdb_data_chunk_get_vector(chunk.value, i);
        writers[i](vector, offset, count);
        final mask = nullMasks[i];
        if (mask != null) {
          bindings.duckdb_vector_ensure_validity_writable(vector);
          final bits = bindings.duckdb_vector_get_validity(vector);
          for (var j = 0; j < count; j++) {
            if (mask[offset + j] != 0) bits[j >> 6] &= ~(1 << (j & 63));
          }
        }
      }
      bindings.duckdb_data_chunk_set_size(chunk.value, count);
      if (bindings.duckdb_append_data_chunk(appender, chunk.value) ==
          duckdb_state.DuckDBError) {
        throw _appenderError(bindings, appender);
      }
    }
  });
}

_VectorWriter _writer(
  Bindings bindings,
  Arena arena,
  DatabaseTypeNative type,
  Object source,
  int index,
  int capacity,
) {
  final constant = source is ConstantColumn;
  final value = source is ConstantColumn ? source.value : source;
  if (value == null) {
    return (vector, offset, count) {
      bindings.duckdb_vector_ensure_validity_writable(vector);
      final bits = bindings.duckdb_vector_get_validity(vector);
      for (var i = 0; i < count; i += 64) {
        bits[i >> 6] = 0;
      }
    };
  }

  if (type == DatabaseTypeNative.varchar) {
    if (value is! String) {
      throw ArgumentError('Expected a constant string for column $index.');
    }
    final bytes = utf8.encode(value);
    final text = arena<Uint8>(bytes.length + 1);
    text.asTypedList(bytes.length).setAll(0, bytes);
    return (vector, offset, count) {
      for (var i = 0; i < count; i++) {
        bindings.duckdb_vector_assign_string_element_len(
          vector,
          i,
          text.cast<Char>(),
          bytes.length,
        );
      }
    };
  }

  // Use the same storage mapping in both directions. Expand a constant only
  // once, at most one native vector, regardless of the total batch size.
  final storage = _storageFor(type);
  final TypedData data;
  if (constant) {
    data = storage.allocate(capacity);
    if (data is List<int> && value is int) {
      if (type == DatabaseTypeNative.uBigInt && value < 0) {
        throw ArgumentError('Negative UBIGINT constant in column $index.');
      }
      final ints = data as List<int>;
      ints.fillRange(0, capacity, value);
      if (ints.first != value) {
        throw ArgumentError('Constant out of range in column $index.');
      }
    } else if (data is List<double> && value is double) {
      (data as List<double>).fillRange(0, capacity, value);
    } else {
      throw ArgumentError('Invalid constant for column $index ($type).');
    }
  } else {
    data = source as TypedData;
    if (!storage.accepts(data)) {
      throw ArgumentError('Wrong typed list for column $index ($type).');
    }
  }
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final stride = data.elementSizeInBytes;
  return (vector, offset, count) {
    final length = count * stride;
    final target = bindings
        .duckdb_vector_get_data(vector)
        .cast<Uint8>()
        .asTypedList(length);
    target.setRange(0, length, bytes, constant ? 0 : offset * stride);
  };
}
