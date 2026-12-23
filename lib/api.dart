/// Experimental backend-independent DuckDB contracts and Dart value types.
///
/// Accept a [DuckDBEngine] or [Connection] from the application. Import
/// dart_duckdb2.dart at the point where the application chooses its engine.
@experimental
library;

import 'package:meta/meta.dart' show experimental;

export 'src/api/appender.dart';
export 'src/api/cancellation_token.dart';
export 'src/api/column.dart';
export 'src/api/connection.dart';
export 'src/api/database.dart';
export 'src/api/database_type.dart';
export 'src/api/duckdb.dart' show DuckDBEngine;
export 'src/api/exception.dart';
export 'src/api/open.dart';
export 'src/api/prepared_statement.dart';
export 'src/api/result_set.dart';
export 'src/api/typed_columns.dart';
export 'src/types/date.dart';
export 'src/types/decimal.dart';
export 'src/types/interval.dart';
export 'src/types/json_value.dart';
export 'src/types/protocol.dart';
