@TestOn('vm')
library;

import 'dart:typed_data';
import 'package:dart_duckdb2/v2.dart';
import 'package:test/test.dart';

void main() {
  test('cached plan rebinds parameters across typed and ordinary reads', () {
    DuckDBV2.run((db) {
      final stmt = db.prepare(
        'SELECT i, i::DOUBLE FROM range(5000) t(i) WHERE i >= ?::BIGINT ORDER BY i',
        requireCacheable: true,
      );
      expect(stmt.reusesPlan, isTrue);
      expect(stmt.copyInt64DoubleColumns([4998]).integers, [4998, 4999]);
      expect(stmt.query([4999]).single, [4999, 4999.0]);
      expect(stmt.query([5000]), isEmpty);
      stmt.scanInt64DoubleColumns([1], (ids, values) {
        expect(() => stmt.dispose(), throwsStateError);
        expect(() => db.prepare('SELECT 1'), throwsStateError);
        return false;
      });
      expect(stmt.query([4999]), hasLength(1));
    });
  });
  test('positional parameters copy binary and text and reject bad inputs', () {
    DuckDBV2.run((db) {
      final stmt = db.prepare(
        'SELECT ?::BIGINT, ?::DOUBLE, ?::BOOLEAN, ?::VARCHAR, ?::BLOB, ?::INTEGER',
      );
      expect(() => stmt.query([1, DateTime.now()]), throwsArgumentError);
      expect(() => stmt.query([]), throwsA(isA<DuckDBV2Exception>()));
      for (final text in ['a\x00é', '']) {
        final data = Uint8List.fromList([0, 255, 3]);
        final row = stmt.query([42, 2.5, true, text, data, null]).single;
        data[1] = 0;
        expect(row, [
          42,
          2.5,
          true,
          text,
          [0, 255, 3],
          null,
        ]);
      }
    });
  });
  test('statements close explicitly and at session exit', () {
    late DuckDBV2Statement escaped;
    DuckDBV2.run((db) {
      expect(() => db.prepare('SELECT 1;SELECT 2'), throwsArgumentError);
      expect(
        () => db.prepare('SELECT * FROM missing'),
        throwsA(isA<DuckDBV2Exception>()),
      );
      final stmt = db.prepare('SELECT 1');
      expect(stmt.query([]).single.single, 1);
      stmt.dispose();
      stmt.dispose();
      expect(() => stmt.query([]), throwsStateError);
      escaped = db.prepare('SELECT 2');
    });
    escaped.dispose();
    expect(() => escaped.query([]), throwsStateError);
  });
}
