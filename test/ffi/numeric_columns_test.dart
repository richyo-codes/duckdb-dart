import 'package:dart_duckdb2/dart_duckdb2.dart';
import 'package:test/test.dart';

void main() {
  late Database database;
  late Connection connection;

  setUp(() async {
    database = await duckdb.open(':memory:');
    connection = await duckdb.connect(database);
  });
  tearDown(() async {
    await connection.dispose();
    await database.dispose();
  });

  test(
    'copies ordered numeric columns across chunks without borrowing memory',
    () async {
      final result = await connection.query(
        'SELECT 1800000000000 + i, i * 0.25::DOUBLE '
        'FROM range(4353) t(i) ORDER BY i DESC',
      );
      final columns = result.copyInt64DoubleColumns();
      await result.dispose();
      expect(columns.integers, List.generate(4353, (i) => 1800000004352 - i));
      expect(columns.doubles, List.generate(4353, (i) => (4352 - i) * 0.25));
      expect(result.copyInt64DoubleColumns, throwsStateError);
    },
  );

  test('returns empty typed arrays for an empty result', () async {
    final result = await connection.query(
      'SELECT 1::BIGINT, 2::DOUBLE WHERE false',
    );
    try {
      final columns = result.copyInt64DoubleColumns();
      expect(columns.integers, isEmpty);
      expect(columns.doubles, isEmpty);
    } finally {
      await result.dispose();
    }
  });

  test('rejects mismatched projections and NULLs in any chunk', () async {
    for (final (sql, error) in [
      ('SELECT 1::INTEGER, 2::DOUBLE', throwsArgumentError),
      ('SELECT 1::BIGINT', throwsArgumentError),
      ('SELECT NULL::BIGINT, 2::DOUBLE', throwsStateError),
      (
        'SELECT i, CASE WHEN i <> 4160 THEN i::DOUBLE END FROM range(4353) t(i) ORDER BY i',
        throwsStateError,
      ),
    ]) {
      final result = await connection.query(sql);
      try {
        expect(result.copyInt64DoubleColumns, error);
      } finally {
        await result.dispose();
      }
    }
  });
}
