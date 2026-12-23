import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:dart_duckdb2/api.dart';
import 'package:dart_duckdb2/src/v2/bindings.g.dart' as v2;
import 'package:ffi/ffi.dart';
import 'package:meta/meta.dart';

typedef _Pair = ({Int64List integers, Float64List doubles});
typedef _Chunk = Pointer<v2.Handle_data_chunk>;
typedef _Error = v2.DUCKDB_V2_ERROR;
typedef _Type = v2.DUCKDB_V2_LOGICAL_TYPE_ID;
typedef _Step = v2.DUCKDB_V2_RESULT_STEP_STATUS;

/// Experimental native error with DuckDB's v2 error code.
@experimental
final class DuckDBV2Exception extends DuckDBException {
  DuckDBV2Exception._(this.code, super.message);

  /// Experimental numeric code from the pinned v2 header.
  @experimental
  final int code;
}

String _text(v2.duckdb_v2_str view) => view.len == 0
    ? ''
    : utf8.decode(view.ptr.cast<Uint8>().asTypedList(view.len));

/// One zero-initialized error slot per operation. Copy borrowed text before
/// releasing its owner, including when a Dart decoder throws.
class _Call {
  _Call(this.arena) : error = arena<Pointer<v2.Handle_error_info>>();
  final Arena arena;
  final Pointer<Pointer<v2.Handle_error_info>> error;

  void check(_Error code) {
    if (code == _Error.NONE) return;
    var message = code.name;
    if (error.value != nullptr) {
      try {
        final view = arena<v2.duckdb_v2_str>();
        if (v2.error_info_get_text(error.value, view) == _Error.NONE) {
          message = _text(view.ref);
        }
      } finally {
        v2.error_info_destroy(error);
      }
    }
    throw DuckDBV2Exception._(code.value, message);
  }
}

/// Experimental native v2 session. Operations are synchronous. For expensive
/// queries, run the entire session on a worker isolate.
@experimental
final class DuckDBV2 {
  DuckDBV2._(this._connection);
  final Pointer<v2.Handle_connection> _connection;
  bool _closed = false;
  bool _busy = false;

  /// Experimental scoped database and connection. All native resources are
  /// released when [body] returns or its future completes.
  @experimental
  static T run<T>(
    T Function(DuckDBV2 session) body, {
    String path = ':memory:',
  }) {
    if (path.contains('\x00')) throw ArgumentError.value(path, 'path');
    return using((arena) {
      final call = _Call(arena);
      final env = arena<Pointer<v2.Handle_environment>>();
      call.check(v2.environment_create(env, call.error));
      arena.onReleaseAll(() => v2.environment_destroy(env));
      final instance = arena<Pointer<v2.Handle_instance>>();
      call.check(v2.instance_create(env.value, instance, call.error));
      arena.onReleaseAll(() => v2.instance_destroy(instance));
      final bytes = path.toNativeUtf8(allocator: arena);
      final file = arena<v2.duckdb_v2_str>();
      file.ref
        ..ptr = bytes.cast()
        ..len = bytes.length;
      call.check(
        v2.instance_attach(
          instance.value,
          nullptr,
          file,
          nullptr,
          true,
          call.error,
        ),
      );
      final conn = arena<Pointer<v2.Handle_connection>>();
      call.check(v2.connection_create(instance.value, conn, call.error));
      arena.onReleaseAll(() => v2.connection_destroy(conn));
      final session = DuckDBV2._(conn.value);
      arena.onReleaseAll(() => session._closed = true);
      return body(session);
    });
  }

  /// Experimental materialized rows for a single SQL statement.
  @experimental
  List<List<Object?>> query(String sql) {
    final rows = <List<Object?>>[];
    scan(sql, (chunk) {
      rows.addAll(chunk);
      return true;
    });
    return rows;
  }

  /// Experimental incremental read. Return false to stop after the current
  /// chunk. The callback receives Dart-owned data and must run synchronously.
  /// Stopping early releases the result. An INSERT with RETURNING can already
  /// have committed. Use an explicit transaction for rollback control.
  @experimental
  void scan(String sql, bool Function(List<List<Object?>> chunk) consume) {
    _scan(sql, _readChunk, consume);
  }

  /// Experimental typed read of exactly BIGINT, DOUBLE in that order.
  /// Each callback receives independent Dart arrays. Return false to stop.
  /// Throws [ArgumentError] for a different projection and [StateError] for
  /// NULL values in a consumed chunk. The transaction rules of [scan] apply.
  @experimental
  void scanInt64DoubleColumns(
    String sql,
    bool Function(Int64List integers, Float64List doubles) consume,
  ) {
    _scan<_Pair>(
      sql,
      _readPair,
      (pair) => consume(pair.integers, pair.doubles),
      validate: (types) {
        if (types.length != 2 ||
            types.first != _Type.BIGINT ||
            types.last != _Type.DOUBLE) {
          throw ArgumentError(
            'Expected exactly BIGINT, DOUBLE in result order.',
          );
        }
      },
    );
  }

  /// Experimental materialized equivalent of [scanInt64DoubleColumns].
  @experimental
  ({Int64List integers, Float64List doubles}) copyInt64DoubleColumns(
    String sql,
  ) {
    final chunks = <_Pair>[];
    var count = 0;
    scanInt64DoubleColumns(sql, (integers, doubles) {
      chunks.add((integers: integers, doubles: doubles));
      count += integers.length;
      return true;
    });
    if (chunks.length == 1) return chunks.single;
    final integers = Int64List(count);
    final doubles = Float64List(count);
    var offset = 0;
    for (final pair in chunks) {
      final end = offset + pair.integers.length;
      integers.setRange(offset, end, pair.integers);
      doubles.setRange(offset, end, pair.doubles);
      offset = end;
    }
    return (integers: integers, doubles: doubles);
  }

  void _scan<T>(
    String sql,
    T Function(_Chunk, List<_Type>) decode,
    bool Function(T) consume, {
    void Function(List<_Type>)? validate,
  }) {
    if (_closed || _busy) throw StateError('Session is closed or busy.');
    if (sql.contains('\x00')) throw ArgumentError.value(sql, 'sql');
    _busy = true;
    try {
      using((arena) {
        final call = _Call(arena);
        final iterator = arena<Pointer<v2.Handle_statement_iterator>>();
        call.check(
          v2.parse_sql(
            _connection,
            sql.toNativeUtf8(allocator: arena).cast(),
            true,
            iterator,
            call.error,
          ),
        );
        arena.onReleaseAll(() => v2.statement_iterator_destroy(iterator));
        final statement = arena<Pointer<v2.Handle_sql_statement>>();
        call.check(
          v2.statement_iterator_next(iterator.value, statement, call.error),
        );
        if (statement.value == nullptr) {
          throw ArgumentError('Expected one statement.');
        }
        arena.onReleaseAll(() => v2.sql_statement_destroy(statement));
        final extra = arena<Pointer<v2.Handle_sql_statement>>();
        call.check(
          v2.statement_iterator_next(iterator.value, extra, call.error),
        );
        if (extra.value != nullptr) {
          v2.sql_statement_destroy(extra);
          throw ArgumentError('Expected one statement.');
        }
        final result = arena<Pointer<v2.Handle_result>>();
        call.check(
          v2.statement_execute(
            _connection,
            statement.value,
            nullptr,
            nullptr,
            0,
            result,
            call.error,
          ),
        );
        arena.onReleaseAll(() => v2.result_destroy(result));
        final chunk = arena<Pointer<v2.Handle_data_chunk>>();
        final status = arena<UnsignedInt>();
        List<_Type>? types;
        while (true) {
          call.check(v2.result_step(result.value, chunk, status, call.error));
          switch (_Step.fromValue(status.value)) {
            case _Step.WAITING:
              call.check(v2.result_wait(result.value, call.error));
            case _Step.FINISHED:
              if (types == null) validate?.call(_types(call, result.value));
              return;
            case _Step.CANCELLED:
              throw DuckDBCancelledException('Query cancelled');
            case _Step.CHUNK:
              late final T rows;
              try {
                if (types == null) {
                  types = _types(call, result.value);
                  validate?.call(types);
                }
                rows = decode(chunk.value, types);
              } finally {
                v2.data_chunk_destroy(chunk);
              }
              if (!consume(rows)) return;
            default:
              throw StateError('Unexpected step status: ${status.value}');
          }
        }
      });
    } finally {
      _busy = false;
    }
  }
}

List<_Type> _types(_Call call, Pointer<v2.Handle_result> result) {
  final arena = call.arena;
  final schema = arena<Pointer<v2.Handle_schema>>();
  call.check(v2.result_get_schema(result, schema, call.error));
  try {
    final count = arena<Uint64>();
    call.check(v2.schema_get_count(schema.value, count, call.error));
    final name = arena<v2.duckdb_v2_str>();
    final type = arena<Pointer<v2.Handle_logical_type>>();
    final id = arena<UnsignedInt>();
    return List.generate(count.value, (i) {
      call.check(v2.schema_get_field(schema.value, i, name, type, call.error));
      call.check(v2.logical_type_get_id(type.value, id, call.error));
      return _Type.fromValue(id.value);
    });
  } finally {
    v2.schema_destroy(schema);
  }
}

// Flatten constants, dictionaries and sequences before treating data as
// contiguous. Consume each borrowed view before touching the next vector.
void _view(
  _Call call,
  Pointer<v2.Handle_vector> vector,
  Pointer<v2.duckdb_v2_vector_view> view,
  int count,
) {
  call.check(v2.vector_flatten(vector, call.error));
  call.check(v2.vector_get_view(vector, view, call.error));
  if (view.ref.count != count ||
      view.ref.sel != nullptr ||
      (count > 0 && view.ref.data == nullptr)) {
    throw StateError('Invalid flat vector view');
  }
}

_Pair _readPair(_Chunk chunk, List<_Type> types) => using((arena) {
  final call = _Call(arena);
  final size = arena<Uint64>();
  call.check(v2.data_chunk_get_size(chunk, size, call.error));
  final count = size.value;
  final vector = arena<Pointer<v2.Handle_vector>>();
  final view = arena<v2.duckdb_v2_vector_view>();
  Pointer<Void> column(int index) {
    call.check(v2.data_chunk_get_vector(chunk, index, vector, call.error));
    _view(call, vector.value, view, count);
    final mask = view.ref.validity;
    if (mask != nullptr) {
      for (var i = 0; i < count; i += 64) {
        final bits = (count - i).clamp(0, 64);
        final required = -1 >>> (64 - bits);
        if (mask[i >> 6] & required != required) {
          throw StateError('NULL in column $index');
        }
      }
    }
    return view.ref.data;
  }

  final integers = Int64List.fromList(
    column(0).cast<Int64>().asTypedList(count),
  );
  final doubles = Float64List.fromList(
    column(1).cast<Double>().asTypedList(count),
  );
  return (integers: integers, doubles: doubles);
});

List<List<Object?>> _readChunk(
  Pointer<v2.Handle_data_chunk> chunk,
  List<_Type> types,
) => using((arena) {
  final call = _Call(arena);
  final size = arena<Uint64>();
  call.check(v2.data_chunk_get_size(chunk, size, call.error));
  final rows = List.generate(
    size.value,
    (_) => List<Object?>.filled(types.length, null),
  );
  final vector = arena<Pointer<v2.Handle_vector>>();
  final cell = arena<Pointer<v2.Handle_value>>();
  final flag = arena<Bool>();
  final view = arena<v2.duckdb_v2_vector_view>();
  final integer = arena<Int64>();

  final bytes = arena<v2.duckdb_v2_str>();
  for (var col = 0; col < types.length; col++) {
    call.check(v2.data_chunk_get_vector(chunk, col, vector, call.error));
    final type = types[col];
    if (type == _Type.INTEGER || type == _Type.BIGINT || type == _Type.DOUBLE) {
      _view(call, vector.value, view, rows.length);
      final mask = view.ref.validity;
      final data = view.ref.data;
      // Inference otherwise widens these arrays to non-indexable TypedData.
      // ignore: omit_local_variable_types
      final List<num> values = switch (type) {
        _Type.INTEGER => data.cast<Int32>().asTypedList(rows.length),
        _Type.BIGINT => data.cast<Int64>().asTypedList(rows.length),
        _ => data.cast<Double>().asTypedList(rows.length),
      };
      for (var row = 0; row < rows.length; row++) {
        if (mask == nullptr || mask[row >> 6] & (1 << (row & 63)) != 0) {
          rows[row][col] = values[row];
        }
      }
      continue;
    }
    for (var row = 0; row < rows.length; row++) {
      call.check(v2.vector_get_value(vector.value, row, cell, call.error));
      try {
        final value = cell.value;
        call.check(v2.value_is_null(value, flag, call.error));
        if (flag.value) continue;
        switch (types[col]) {
          case _Type.TIME_NS:
            call.check(v2.value_get_time_ns(value, integer, call.error));
            rows[row][col] = integer.value;
          case _Type.TIMESTAMP_TZ_NS:
            call.check(
              v2.value_get_timestamp_tz_ns(value, integer, call.error),
            );
            rows[row][col] = integer.value;
          case _Type.BOOLEAN:
            call.check(v2.value_get_bool(value, flag, call.error));
            rows[row][col] = flag.value;
          case _Type.VARCHAR:
            call.check(v2.value_get_varchar(value, bytes, call.error));
            rows[row][col] = _text(bytes.ref);
          case _Type.BLOB:
            call.check(v2.value_get_blob(value, bytes, call.error));
            rows[row][col] = bytes.ref.len == 0
                ? Uint8List(0)
                : Uint8List.fromList(
                    bytes.ref.ptr.cast<Uint8>().asTypedList(bytes.ref.len),
                  );
          default:
            throw UnsupportedError(
              'Cast ${types[col].name} to a supported v2 type.',
            );
        }
      } finally {
        v2.value_destroy(cell);
      }
    }
  }
  return rows;
});
