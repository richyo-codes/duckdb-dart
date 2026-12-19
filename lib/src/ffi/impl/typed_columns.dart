part of 'implementation.dart';

class _TypedColumns extends TypedColumns {
  @override
  final int rowCount;
  final List<int> _indices;
  final List<DatabaseTypeNative> _types;
  final List<TypedData> _data;
  final List<Uint64List?> _nulls;

  _TypedColumns(this.rowCount, this._indices, this._types)
    : _data = [for (final type in _types) _allocate(type, rowCount)],
      _nulls = List.filled(_types.length, null);

  static TypedData _allocate(DatabaseTypeNative type, int rows) =>
      switch (type) {
        DatabaseTypeNative.tinyInt => Int8List(rows),
        DatabaseTypeNative.smallInt => Int16List(rows),
        DatabaseTypeNative.integer => Int32List(rows),
        DatabaseTypeNative.bigInt ||
        DatabaseTypeNative.timestamp ||
        DatabaseTypeNative.timestampS ||
        DatabaseTypeNative.timestampMS ||
        DatabaseTypeNative.timestampNS ||
        DatabaseTypeNative.timestampTz => Int64List(rows),
        DatabaseTypeNative.uTinyInt => Uint8List(rows),
        DatabaseTypeNative.uSmallInt => Uint16List(rows),
        DatabaseTypeNative.uInteger => Uint32List(rows),
        DatabaseTypeNative.uBigInt => Uint64List(rows),
        DatabaseTypeNative.float => Float32List(rows),
        DatabaseTypeNative.double => Float64List(rows),
        _ => throw UnsupportedError(
          'Cannot copy $type. Select a numeric column or cast it in SQL.',
        ),
      };

  @override
  int get columnCount => _data.length;
  @override
  TypedData operator [](int column) => _data[column];
  @override
  int sourceIndex(int column) => _indices[column];
  @override
  DatabaseTypeNative columnDataType(int column) => _types[column];
  @override
  bool hasNulls(int column) => _nulls[column] != null;
  @override
  bool isNull(int column, int row) {
    RangeError.checkValidIndex(row, this, 'row', rowCount);
    final bits = _nulls[column];
    return bits != null && (bits[row >> 6] & (1 << (row & 63))) != 0;
  }

  void copyVector(
    int column,
    int offset,
    int count,
    Pointer<Void> data,
    Pointer<Uint64> validity,
    bool rejectNulls,
  ) {
    final array = _data[column];
    final width = array.elementSizeInBytes;
    final bytes = array.buffer.asUint8List();
    // The native view must never escape the lifetime of this chunk.
    bytes.setRange(
      offset * width,
      (offset + count) * width,
      data.cast<Uint8>().asTypedList(count * width),
    );
    if (validity == nullptr) return;

    // DuckDB's validity starts at bit zero in each chunk. A short chunk may
    // leave the next chunk at a non-word-aligned destination offset.
    for (var start = 0; start < count; start += 64) {
      final size = min(64, count - start);
      final required = size == 64 ? -1 : (1 << size) - 1;
      final missing = ~validity[start >> 6] & required;
      if (missing == 0) continue;
      if (rejectNulls) throw StateError('Numeric result contains NULL.');
      final bits = _nulls[column] ??= Uint64List((rowCount + 63) >> 6);
      for (var bit = 0; bit < size; bit++) {
        if ((missing & (1 << bit)) == 0) continue;
        final row = offset + start + bit;
        bits[row >> 6] |= 1 << (row & 63);
        // Invalid slots contain unspecified native bytes.
        bytes.fillRange(row * width, (row + 1) * width, 0);
      }
    }
  }
}
