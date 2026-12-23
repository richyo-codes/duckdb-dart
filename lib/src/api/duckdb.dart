import 'package:dart_duckdb2/src/api/connection.dart';
import 'package:dart_duckdb2/src/api/database.dart';
import 'package:meta/meta.dart' show experimental;

/// Experimental engine interface shared by native and web implementations.
@experimental
abstract interface class DuckDBEngine {
  Future<Database> open(String filename, {Map<String, String>? settings});

  Future<Connection> connect(
    Database database, {
    String? id,
  });

  Future<Connection> connectWithTransferred(
    TransferableDatabase transferableDb, {
    String? id,
  });

  String get version;
}

abstract class DuckDB implements DuckDBEngine {
  Object? get bindings;
}
