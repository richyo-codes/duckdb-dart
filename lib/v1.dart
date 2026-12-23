/// Compatibility API for native DuckDB and the existing web backend.
library;

export 'api.dart' hide Column;
export 'src/duckdb_base.dart'
    if (dart.library.io) 'src/ffi/duckdb_ffi.dart'
    if (dart.library.js_interop) 'src/web/duckdb_web.dart';
export 'src/ffi/impl/database_type_native.dart'
    if (dart.library.js_interop) 'src/web/impl/database_type_web.dart'
    show DatabaseTypeFactory, DatabaseTypeNative;
