# dart_duckdb2

[![pub.dev version](https://img.shields.io/pub/v/dart_duckdb2.svg)](https://pub.dev/packages/dart_duckdb2)

**Run DuckDB inside your Dart or Flutter app.** Query Parquet and CSV files
with SQL, analyze data in memory, or save a database on disk. Queries run
locally without a database server.

[Quick start](#quick-start) · [Performance](#performance-at-one-million-rows) · [Fork fixes](doc/fork.md) · [Examples](example/example.dart) · [API reference](https://pub.dev/documentation/dart_duckdb2/latest/) · [Changelog](CHANGELOG.md)

## Native assets for Dart and Flutter

**Add one dependency and ship DuckDB with your app.** The same build hook
works for standalone Dart CLIs, servers and Flutter apps. You can use the
Dart SDK alone for a CLI or server.

- **Precompiled by default, including mobile.** The hook downloads the
  matching library, verifies it against a pinned SHA-256 checksum, caches
  it and bundles it with your app. Desktop binaries come from DuckDB.
  This fork builds and publishes the [Android and iOS binaries](https://github.com/richyo-codes/duckdb-dart/releases/tag/native-v2.0.1-r1).
- **Build from source** on supported Linux, Android and iOS targets with
  `native_build: source`. Choose `auto` to compile the pinned source if a
  release asset is missing. Checksum failures stop the build.
- **Trim the library** with an [experimental core-only build](doc/extensions.md#compare-library-sizes).
  Omitting JSON, Parquet and ICU saved **7.50 MiB (9.3%)** in our Linux x64
  source build. Available since `dart_duckdb2` 2.2.1.

[Choose a build mode](doc/installation.md) · [Dart build hooks and native assets](https://dart.dev/tools/hooks) · [Flutter native code and FFI](https://docs.flutter.dev/interop/bind-native-code)

## Quick start

Use Dart 3.10+ and run `dart pub add dart_duckdb2` or
`flutter pub add dart_duckdb2`. The native engine is **DuckDB 2.0.1**.

### Choose an API

Both native entry points use DuckDB 2.0.1. The version in the import
selects the C API.

- `package:dart_duckdb2/v1.dart` exposes the default async API, also
  available through `package:dart_duckdb2/dart_duckdb2.dart`.
- [`package:dart_duckdb2/v2.dart`](doc/v2.md) exposes the experimental
  native `DuckDBV2` API with scoped sessions and typed chunk reads.

### Run your first query

Save this as `bin/readings.dart` and run `dart run bin/readings.dart`.
The query summarizes one million simulated sensor readings in memory.

```dart
import 'package:dart_duckdb2/dart_duckdb2.dart';

Future<void> main() async {
  final db = await duckdb.open(':memory:');
  try {
    final conn = await duckdb.connect(db);
    try {
      final result = await conn.query('''
        SELECT count(*) AS readings, avg(20 + i % 10) AS average_c
        FROM range(1000000) t(i)
      ''');
      try {
        print(result.fetchOne()); // [1000000, 24.5]
      } finally {
        await result.dispose();
      }
    } finally {
      await conn.dispose();
    }
  } finally {
    await db.dispose();
  }
}
```

To keep data between runs, replace `:memory:` with a writable file path
such as `readings.duckdb`. For existing files, try
[querying Parquet or CSV directly](doc/queries.md).

## Performance at one million rows

**28.1× faster extraction with 66% less peak process memory** in our
six-column benchmark. The experimental native APIs copy columns directly
into Dart typed arrays, skipping the intermediate list for every row.

| Workload | Row API | Typed API | Result |
| --- | ---: | ---: | ---: |
| Extract timestamps and measurements | 251.1 ms | 9.0 ms | **27.9× faster** |
| Extract six columns | 840.3 ms | 29.9 ms | **28.1× faster** |
| Peak process memory for six columns | 457 MiB | 156 MiB | **66% less** |
| Extract 32 columns | 4,662.0 ms | 176.5 ms | **26.4× faster** |
| Append seven metric columns | 813.8 ms | 519.7 ms | **36% less time** |

These Linux x64 AOT benchmarks compare typed reads with `fetchAll()` plus
conversion to the same arrays. Read timings exclude SQL execution. The
write benchmark compares row appends with prepacked batches, including commit.
[See the code, full measurements and how to reproduce them](doc/typed-data.md).

## Why this fork?

We forked [dart_duckdb](https://pub.dev/packages/dart_duckdb) to bring
DuckDB to [standalone Dart](https://github.com/TigerEyeLabs/duckdb-dart/issues/41)
alongside Flutter. Since then we’ve upgraded the engine from 1.4.2 to 2.0.1,
fixed Windows AOT library lookup, handled untyped SQL NULLs and made
appender failures surface when the appender is created.

[Review the full list of fixes and improvements since TigerEyeLabs 1.4.4](doc/fork.md).

## Installation

| Target | Setup |
| --- | --- |
| Linux, macOS, Windows | Prebuilt x64 and arm64 libraries. [Linux musl and custom libraries](doc/installation.md) |
| Android and iOS | Prebuilt mobile libraries. [Select 64-bit Android targets and check iOS support](doc/installation.md) |
| Flutter web | [Set up DuckDB-Wasm and Apache Arrow](doc/installation.md#web-setup) |

## Guides

- [Migrate from dart_duckdb or test a local checkout](doc/migration.md)
- [Query files and calculate running totals](doc/queries.md)
- [Read typed results and write batches](doc/typed-data.md)
- [Reduce library size by selecting static extensions](doc/extensions.md) — experimental, native only
- [Contribute, test and release](doc/contributing.md)

## Project origins

This fork builds on [TigerEyeLabs/duckdb-dart](https://github.com/TigerEyeLabs/duckdb-dart).
Credit goes to the original contributors and to TigerEye for sponsoring
the upstream project. Richard Young maintains this distribution independently
of TigerEyeLabs and the DuckDB project.

For background, see the DuckCon 2024 talk
[Quack attack: Bringing DuckDB to the Dart side](https://www.youtube.com/watch?v=kWM6ZnTHwYk).

## License

The Dart bindings are distributed under the [MIT license](LICENSE).
Copyright © 2024 TigerEyeLabs. Fork contributions © 2026 Richard Young.

When distributing an app or CLI bundle, include the license and
[third-party notices](THIRD_PARTY_NOTICES.md) with the shipped software.
Check additional extensions and custom libraries for their own notices.

DuckDB is a trademark of the DuckDB Foundation.
