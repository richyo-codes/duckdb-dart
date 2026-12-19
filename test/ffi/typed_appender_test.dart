@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:dart_duckdb2/dart_duckdb2.dart';
import 'package:test/test.dart';

void main() {
  late Database database;
  late Connection conn;

  setUp(() async {
    database = await duckdb.open(':memory:');
    conn = await duckdb.connect(database);
  });
  tearDown(() async {
    await conn.dispose();
    await database.dispose();
  });

  Future<Appender> create(String fields) async {
    await conn.execute('CREATE TABLE samples ($fields)');
    final appender = await conn.append('samples', null);
    addTearDown(appender.dispose);
    return appender;
  }

  Future<List<List<Object?>>> rows(String sql) async {
    final result = await conn.query(sql);
    try {
      return result.fetchAll();
    } finally {
      await result.dispose();
    }
  }

  test(
    'recording batch copies views, constant metadata and nullable values across chunks',
    () async {
      final appender = await create(
        'activity BIGINT, metric VARCHAR, ts BIGINT, device BIGINT, uid BIGINT, reading DOUBLE, source_kind VARCHAR',
      );
      const n = 4161;
      const metric = 'heart rate 🦆 interval';
      final times = Int64List(n + 2);
      final values = Float64List(n);
      final mask = Uint8List(n);
      const missing = {0, 63, 64, 2047, 2049, 4096, 4160};
      for (var i = 0; i < n; i++) {
        times[i + 1] = 1700000000000 + i;
        values[i] = i / 2;
        if (missing.contains(i)) mask[i] = 1;
      }
      appender.appendTypedColumns(
        [
          const ConstantColumn(42),
          const ConstantColumn(metric),
          Int64List.sublistView(times, 1, n + 1),
          const ConstantColumn(11),
          const ConstantColumn(12),
          values,
          const ConstantColumn(null),
        ],
        nullMasks: {5: mask},
      );
      times.fillRange(0, times.length, 0);
      values.fillRange(0, n, -1);
      mask.fillRange(0, n, 0);
      appender.flush();
      final data = await rows('SELECT * FROM samples ORDER BY ts');
      expect(data, hasLength(n));
      for (var i = 0; i < n; i++) {
        expect(data[i], [
          42,
          metric,
          1700000000000 + i,
          11,
          12,
          if (missing.contains(i)) null else i / 2,
          null,
        ]);
      }
    },
  );

  test(
    'integer widths, unsigned bits, floats and timestamp units round trip',
    () async {
      final appender = await create(
        'a TINYINT,b SMALLINT,c INTEGER,d BIGINT, e UTINYINT,f USMALLINT,g UINTEGER,h UBIGINT, i FLOAT,j DOUBLE,k TIMESTAMP_S,l TIMESTAMP_MS,m TIMESTAMP,n TIMESTAMP_NS,o TIMESTAMPTZ',
      );
      final columns = <TypedData>[
        Int8List.fromList([-128, 127]),
        Int16List.fromList([-32768, 32767]),
        Int32List.fromList([-2147483648, 2147483647]),
        Int64List.fromList([1 << 63, (1 << 63) - 1]),
        Uint8List.fromList([0, 255]),
        Uint16List.fromList([0, 65535]),
        Uint32List.fromList([0, 4294967295]),
        Uint64List.fromList([0, -1]),
        Float32List.fromList([-0.25, 1.5]),
        Float64List.fromList([double.infinity, -1.0]),
        for (var i = 0; i < 5; i++) Int64List.fromList([-1, 1234567891]),
      ];
      appender.appendTypedColumns(columns);
      appender.flush();
      final result = await conn.query('SELECT * FROM samples ORDER BY a');
      try {
        final copied = result.copyTypedColumns();
        for (var i = 0; i < columns.length; i++) {
          expect(copied[i], columns[i], reason: 'column $i');
        }
      } finally {
        await result.dispose();
      }
    },
  );

  test('all constants, empty input, repeated batches and row mode', () async {
    final appender = await create('a INTEGER, b DOUBLE, c VARCHAR');
    const constants = [
      ConstantColumn(3),
      ConstantColumn(4.5),
      ConstantColumn('x'),
    ];
    appender.appendTypedColumns([
      Int32List(0),
      Float64List(0),
      const ConstantColumn(''),
    ]);
    appender.appendTypedColumns(constants, rowCount: 2);
    appender.appendTypedColumns(constants, rowCount: 1);
    expect(() => appender.append(1), throwsStateError);
    expect(appender.endRow, throwsStateError);
    appender.flush();
    appender.append(5);
    expect(
      () => appender.appendTypedColumns(constants, rowCount: 1),
      throwsStateError,
    );
    appender.append(6.5);
    appender.append('y');
    appender.endRow();
    appender.flush();
    appender.appendTypedColumns(constants, rowCount: 1);
    appender.flush();
    expect(
      await rows('SELECT *,count(*) FROM samples GROUP BY ALL ORDER BY a'),
      [
        [3, 4.5, 'x', 4],
        [5, 6.5, 'y', 1],
      ],
    );
    appender.dispose();
    expect(
      () => appender.appendTypedColumns(constants, rowCount: 1),
      throwsStateError,
    );
    expect(appender.flush, throwsStateError);
  });

  test('validates before writing and leaves appender usable', () async {
    final appender = await create('a BIGINT,b TINYINT');
    final valid = [Int64List(2200), Int8List(2200)];
    for (final input in <List<Object>>[
      [],
      [Int64List(1)],
      [Int64List(2200), Int8List(2199)],
      [Int64List(2200), Uint8List(2200)],
      [Int32List(2200), Int8List(2200)],
      [Int64List(2200), const ConstantColumn(128)],
      [Int64List(2200), const ConstantColumn('bad')],
      [Int64List(2200), const ConstantColumn(1.0)],
      [const ConstantColumn(1), const ConstantColumn(2)],
      [
        [1],
        Int8List(1),
      ],
    ]) {
      expect(() => appender.appendTypedColumns(input), throwsArgumentError);
    }
    expect(
      () => appender.appendTypedColumns(valid, rowCount: 1),
      throwsArgumentError,
    );
    expect(
      () => appender.appendTypedColumns(valid, nullMasks: {2: Uint8List(2200)}),
      throwsRangeError,
    );
    expect(
      () => appender.appendTypedColumns(valid, nullMasks: {1: Uint8List(1)}),
      throwsArgumentError,
    );
    appender.appendTypedColumns([
      Int64List.fromList([42]),
      const ConstantColumn(-128),
    ]);
    appender.flush();
    expect(await rows('SELECT * FROM samples'), [
      [42, -128],
    ]);
  });

  test(
    'constraint errors surface before commit and allow transaction rollback',
    () async {
      final appender = await create('a BIGINT PRIMARY KEY');
      await conn.execute('BEGIN TRANSACTION');
      try {
        appender.appendTypedColumns([
          Int64List.fromList([1, 2]),
        ]);
        appender.flush();
        expect(() {
          appender.appendTypedColumns([
            Int64List.fromList([2, 3]),
          ]);
          appender.flush();
        }, throwsA(isA<DuckDBException>()));
      } finally {
        appender.dispose();
        await conn.execute('ROLLBACK');
      }
      expect(await rows('SELECT * FROM samples'), isEmpty);
    },
  );

  test(
    'constant-only batches validate ranges and handle changing masks',
    () async {
      final appender = await create('a UBIGINT, b VARCHAR, c INTEGER');
      expect(
        () => appender.appendTypedColumns(const [
          ConstantColumn(-1),
          ConstantColumn('x'),
          ConstantColumn(1),
        ], rowCount: 1),
        throwsArgumentError,
      );
      expect(
        () => appender.appendTypedColumns(const [
          ConstantColumn(1),
          ConstantColumn(42),
          ConstantColumn(1),
        ], rowCount: 1),
        throwsArgumentError,
      );
      const columns = [
        ConstantColumn(7),
        ConstantColumn(''),
        ConstantColumn(3),
      ];
      expect(
        () => appender.appendTypedColumns(columns, rowCount: -1),
        throwsArgumentError,
      );
      appender.appendTypedColumns(columns, rowCount: 0);
      final mask = Uint8List(4097)..fillRange(0, 2048, 255);
      appender.appendTypedColumns(
        columns,
        rowCount: 4097,
        nullMasks: {1: mask, 2: mask},
      );
      appender.flush();
      expect(
        await rows(
          "SELECT count(*),count(b),count(c),count(*) FILTER (WHERE b='' AND c=3) FROM samples",
        ),
        [
          [4097, 2049, 2049, 2049],
        ],
      );
    },
  );

  test('opening an unknown table reports a native error', () async {
    await expectLater(
      conn.append('missing', null),
      throwsA(isA<DuckDBException>()),
    );
  });
}
