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
  Future<TypedColumns> copy(String sql, {List<int>? indices}) async {
    final result = await connection.query(sql);
    try {
      return result.copyTypedColumns(indices: indices);
    } finally {
      await result.dispose();
    }
  }

  test(
    'preserves numeric widths, unsigned bits and floating point values',
    () async {
      final data = await copy('''
      SELECT (-128)::TINYINT, (-32768)::SMALLINT, (-2147483648)::INTEGER,
             (-9223372036854775808)::BIGINT, 255::UTINYINT, 65535::USMALLINT,
             4294967295::UINTEGER, 18446744073709551615::UBIGINT,
             1.25::FLOAT, '-Infinity'::DOUBLE, 'NaN'::DOUBLE
    ''');
      expect(data.rowCount, 1);
      expect(data.columnCount, 11);
      expect(data.int8(0).single, -128);
      expect(data.int16(1).single, -32768);
      expect(data.int32(2).single, -2147483648);
      expect(data.int64(3).single, -9223372036854775808);
      expect(data.uint8(4).single, 255);
      expect(data.uint16(5).single, 65535);
      expect(data.uint32(6).single, 4294967295);
      expect(
        BigInt.from(data.uint64(7).single).toUnsigned(64),
        (BigInt.one << 64) - BigInt.one,
      );
      expect(data.float32(8).single, 1.25);
      expect(data.float64(9).single, double.negativeInfinity);
      expect(data.float64(10).single.isNaN, isTrue);
      expect(data[10], same(data.float64(10)));
      for (var i = 0; i < data.columnCount; i++) {
        expect(data.hasNulls(i), isFalse);
        expect(data.isNull(i, 0), isFalse);
      }
    },
  );

  test('timestamps preserve source units and negative epochs', () async {
    final data = await copy('''
      SELECT '1969-12-31 23:59:59'::TIMESTAMP_S,
             '1970-01-01 00:00:01.234'::TIMESTAMP_MS,
             '1970-01-01 00:00:01.234567'::TIMESTAMP,
             '1970-01-01 00:00:01.234567891'::TIMESTAMP_NS,
             '1970-01-01 01:00:01+01'::TIMESTAMPTZ
    ''');
    expect(List.generate(5, (i) => data.int64(i).single), [
      -1,
      1234,
      1234567,
      1234567891,
      1000000,
    ]);
    expect(data.columnDataType(3), DatabaseTypeNative.timestampNS);
    expect(data.columnDataType(4), DatabaseTypeNative.timestampTz);
  });

  test(
    'nulls stay distinct from zero across mask and chunk boundaries',
    () async {
      const missing = {0, 63, 64, 65, 2047, 2048, 4095, 4160};
      final data = await copy('''
      SELECT i, CASE WHEN i NOT IN (${missing.join(',')}) THEN i::DOUBLE END,
             NULL::INTEGER, CASE WHEN i % 3 = 0 THEN 0::TINYINT END
      FROM range(4161) t(i) ORDER BY i
    ''');
      expect(data.hasNulls(0), isFalse);
      expect(data.hasNulls(1), isTrue);
      expect(data.hasNulls(2), isTrue);
      expect(data.hasNulls(3), isTrue);
      for (var i = 0; i < 4161; i++) {
        expect(data.int64(0)[i], i);
        expect(data.isNull(1, i), missing.contains(i));
        expect(data.float64(1)[i], missing.contains(i) ? 0 : i);
        expect(data.isNull(2, i), isTrue);
        expect(data.int32(2)[i], 0);
        expect(data.isNull(3, i), i % 3 != 0);
        expect(data.int8(3)[i], 0);
      }
    },
  );

  test(
    'selection skips unsupported columns and preserves order and cursor',
    () async {
      final result = await connection.query(
        "SELECT i AS x, 'skip', i::FLOAT AS x FROM range(3) t(i) ORDER BY i",
      );
      try {
        expect(result.fetchOne()!.first, 0);
        final indices = [2, 0];
        final data = result.copyTypedColumns(indices: indices);
        indices.clear();
        expect(data.sourceIndex(0), 2);
        expect(data.sourceIndex(1), 0);
        expect(data.float32(0), [0, 1, 2]);
        expect(data.int64(1), [0, 1, 2]);
        data.int64(1)[1] = 99;
        expect(result.fetchOne()!.first, 1);
        expect(result.copyTypedColumns(indices: [0]).int64(0), [0, 1, 2]);
        expect(() => data.int32(1), throwsArgumentError);
        expect(() => data.isNull(0, 3), throwsRangeError);
        expect(() => data.isNull(-1, 0), throwsRangeError);
        expect(() => data[2], throwsRangeError);
        expect(() => result.copyTypedColumns(), throwsUnsupportedError);
        for (final invalid in <List<int>>[
          [],
          [1, 1],
          [-1],
          [3],
        ]) {
          expect(
            () => result.copyTypedColumns(indices: invalid),
            throwsArgumentError,
          );
        }
      } finally {
        await result.dispose();
      }
      expect(() => result.copyTypedColumns(), throwsStateError);
    },
  );

  test('empty and wide results retain their schema', () async {
    final fields = List.generate(32, (i) => '(i + $i)::INTEGER').join(',');
    final empty = await copy('SELECT $fields FROM range(0) t(i)');
    expect(empty.rowCount, 0);
    expect(empty.columnCount, 32);
    expect(empty.int32(31), isEmpty);
    expect(() => empty.isNull(31, 0), throwsRangeError);
    final data = await copy('SELECT $fields FROM range(2050) t(i) ORDER BY i');
    for (var c = 0; c < 32; c++) {
      expect(data.int32(c), List.generate(2050, (r) => r + c));
    }
  });

  test(
    'rejects unsupported types without reading their native bytes',
    () async {
      for (final field in [
        "'s'",
        '1::DECIMAL(10,2)',
        '1::HUGEINT',
        'NULL',
        '1::VARIANT',
      ]) {
        await expectLater(copy('SELECT $field'), throwsUnsupportedError);
      }
      final selected = await copy(
        'SELECT 1::VARIANT, 42::INTEGER',
        indices: [1],
      );
      expect(selected.int32(0).single, 42);
    },
  );
}
