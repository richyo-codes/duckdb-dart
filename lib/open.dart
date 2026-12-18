export 'src/open_base.dart'
    if (dart.library.io) 'package:dart_duckdb2/src/ffi/load_library.dart'
    if (dart.library.js_interop) 'package:dart_duckdb2/src/web/load_library.dart';
