part of 'session.dart';

final class _Bulk with _Queries<String> {
  _Bulk(this._session, this.integers, this.doubles);

  @override
  final DuckDBV2 _session;
  final Int64List integers;
  final Float64List doubles;

  @override
  void _start(
    _Call call,
    String sql,
    Pointer<Pointer<v2.Handle_result>> result,
  ) {
    final arena = call.arena;
    final factory = _session._factory(call);
    final types = arena<Pointer<v2.Handle_logical_type>>(2);
    _createType(call, factory, _Type.BIGINT, types);
    _createType(call, factory, _Type.DOUBLE, types + 1);
    final collection = arena<Pointer<v2.Handle_column_data_collection>>();
    call.check(
      v2.column_data_collection_create(
        factory,
        types,
        2,
        collection,
        call.error,
      ),
    );
    // Register before parsing. Arena releases the result and parsed statement
    // first, so neither can outlive its borrowed collection.
    arena.onReleaseAll(() => v2.column_data_collection_destroy(collection));
    final statement = _session._parse(call, sql);
    final name = arena<v2.duckdb_v2_str>();
    const alias = 'dart_columns';
    name.ref
      ..ptr = alias.toNativeUtf8(allocator: arena).cast()
      ..len = alias.length;
    call.check(
      v2.statement_add_collection(
        statement,
        name,
        collection.value,
        nullptr,
        0,
        call.error,
      ),
    );
    if (integers.isNotEmpty) _fill(factory, types, collection.value);
    call.check(
      v2.statement_execute(
        _session._connection,
        statement,
        nullptr,
        nullptr,
        0,
        result,
        call.error,
      ),
    );
  }

  void _fill(
    Pointer<v2.Handle_factory> factory,
    Pointer<Pointer<v2.Handle_logical_type>> types,
    Pointer<v2.Handle_column_data_collection> collection,
  ) {
    using((arena) {
      final call = _Call(arena);
      final state =
          arena<Pointer<v2.Handle_column_data_collection_append_state>>();
      call.check(
        v2.column_data_collection_append_state_create(
          collection,
          state,
          call.error,
        ),
      );
      arena.onReleaseAll(
        () => v2.column_data_collection_append_state_destroy(state),
      );
      final chunk = arena<_Chunk>();
      call.check(v2.data_chunk_create(factory, types, 2, chunk, call.error));
      arena.onReleaseAll(() => v2.data_chunk_destroy(chunk));
      final capacity = arena<Uint64>();
      call.check(v2.data_chunk_get_capacity(chunk.value, capacity, call.error));
      if (capacity.value <= 0) {
        throw StateError('Invalid DuckDB chunk capacity');
      }
      final vector = arena<Pointer<v2.Handle_vector>>();
      final data = arena<Pointer<Void>>();
      for (var offset = 0; offset < integers.length; offset += capacity.value) {
        if (offset > 0) {
          call.check(v2.data_chunk_clear(chunk.value, call.error));
        }
        final count = (integers.length - offset).clamp(0, capacity.value);
        for (var col = 0; col < 2; col++) {
          call.check(
            v2.data_chunk_get_vector(chunk.value, col, vector, call.error),
          );
          call.check(
            v2.vector_get_data_mutable(vector.value, data, call.error),
          );
          if (col == 0) {
            data.value
                .cast<Int64>()
                .asTypedList(count)
                .setRange(0, count, integers, offset);
          } else {
            data.value
                .cast<Double>()
                .asTypedList(count)
                .setRange(0, count, doubles, offset);
          }
          call.check(v2.vector_set_size(vector.value, count, call.error));
        }
        call.check(
          v2.column_data_collection_append(
            collection,
            state.value,
            chunk.value,
            call.error,
          ),
        );
      }
    });
  }
}
