# SQL examples

[Back to dart_duckdb2](../README.md)

Use the open `conn` from the [quick start](../README.md#quick-start).
Replace the example file paths with files on your machine.

## Read Parquet and CSV files

DuckDB can query a file directly. This helper prints the rows and releases
the result even if processing a row fails.

```dart
Future<void> printRows(String sql) async {
  final result = await conn.query(sql);
  try {
    for (final row in result.fetchAll()) {
      print(row);
    }
  } finally {
    await result.dispose();
  }
}

await printRows("SELECT * FROM 'data/large_dataset.parquet' LIMIT 10");
await printRows("SELECT * FROM 'data/sales_data.csv' WHERE quantity > 10");
```

## Calculate a running total

Use the same helper with an in-memory table. The window function keeps
each sale in the result alongside the cumulative amount.

```dart
await conn.execute('CREATE TABLE sales (id INTEGER, amount DECIMAL, sold DATE)');
await conn.execute('''
  INSERT INTO sales VALUES
    (1, 100.0, '2023-01-01'),
    (2, 150.0, '2023-01-02'),
    (3, 200.0, '2023-01-03')
''');
await printRows('''
  SELECT id, amount, sold, SUM(amount) OVER (ORDER BY sold) AS running_total
  FROM sales ORDER BY sold
''');
```
