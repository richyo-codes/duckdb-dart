# dart_duckdb2

**Independent fork maintained by Richard Young** · [Source](https://github.com/richyo-codes/duckdb-dart/tree/main) · [Changelog](CHANGELOG.md) · [Examples](https://github.com/richyo-codes/duckdb-dart/tree/main/examples) · [MIT license](LICENSE)

Run analytical SQL in a Dart CLI, a server process, or a Flutter app.
The same Dart import works across these environments. Standalone Dart
projects can build and run without installing Flutter.

| Component | This branch |
| --- | --- |
| Dart package | `dart_duckdb2` 2.1.0 |
| Native engine | DuckDB 2.0.1 |
| Dart SDK | 3.10 or later in the 3.x series |
| Development branch | `main` |

The Dart package version tracks changes to the wrapper API. Native releases
identify the exact DuckDB version and a build revision, such as `native-v2.0.1-r1`.

## Use this fork

Add the fork to your application's `pubspec.yaml`.

```yaml
dependencies:
  dart_duckdb2: ^2.1.0
```

### Migrating from dart_duckdb

Replace the [original package](https://pub.dev/packages/dart_duckdb) with
the dependency above. Pub checks the package name in the target repository.
An override for `dart_duckdb` cannot point to a checkout named `dart_duckdb2`.

| Where | Old | New |
| --- | --- | --- |
| Main import or export | `package:dart_duckdb/dart_duckdb.dart` | `package:dart_duckdb2/dart_duckdb2.dart` |
| Explicit library overrides | `package:dart_duckdb/open.dart` | `package:dart_duckdb2/open.dart` |
| Native build settings | `hooks.user_defines.dart_duckdb` | `hooks.user_defines.dart_duckdb2` |

The `duckdb` getter and query API keep their existing names. Update any
adapters that exchange database handles or connections with your app so
they use the same binding package.

### Test a local checkout

With the app and `duckdb-dart` in sibling directories, add this entry to
the app's [`pubspec_overrides.yaml`](https://dart.dev/tools/pub/dependencies#dependency-overrides).
Keep local paths out of version control.

```yaml
dependency_overrides:
  dart_duckdb2:
    path: ../duckdb-dart
  # Uncomment if you also have a Drift adapter migrated to dart_duckdb2.
  # drift_duckdb:
  #   path: ../drift_duckdb
```

For a shared test build, replace the placeholder below with the full SHA
of a commit that declares `name: dart_duckdb2`.

```yaml
dependency_overrides:
  dart_duckdb2:
    git:
      url: https://github.com/richyo-codes/duckdb-dart.git
      ref: <commit-sha>
```

Run `dart pub get` and check `dart pub deps --style=compact` for any dependency
still pulling in `dart_duckdb`. Use `flutter pub` for Flutter apps. Once the
fork and any required adapters are available from your configured sources,
remove their overrides, resolve dependencies again, and rerun your tests.

## Why this fork?

- **Standalone Dart.** Shared build hooks resolve native libraries for Dart
  and Flutter. See the original [standalone Dart request](https://github.com/TigerEyeLabs/duckdb-dart/issues/41).
- **Native packaging.** The hooks verify pinned desktop downloads and
  support source builds on selected targets. Check the [mobile requirements](#installation)
  before choosing a build mode.
- **Typed results.** The experimental native method
  [`ResultSet.copyTypedColumns()`](lib/src/api/result_set.dart)
  copies numeric and timestamp columns into Dart-owned typed arrays. This
  avoids creating a Dart list per row when building charts.
- **Web.** Browser builds use a separate [DuckDB-Wasm setup](#web-setup).
  Typed column extraction requires the native engine.

## Project origins

This fork builds on [TigerEyeLabs/duckdb-dart](https://github.com/TigerEyeLabs/duckdb-dart).
Credit goes to the original contributors and to TigerEye for sponsoring
the upstream project. Richard Young maintains this distribution independently
of TigerEyeLabs and the DuckDB project.

For background, see the DuckCon 2024 talk
[Quack attack: Bringing DuckDB to the Dart side](https://www.youtube.com/watch?v=kWM6ZnTHwYk).

## Installation

### Dart and Flutter native binaries

Dart 3.10+ build hooks download, verify, cache, and bundle DuckDB **2.0.1** on
`dart run`, `dart test`, `dart build cli`, and Flutter builds. A standalone Dart
SDK works; no Flutter SDK or manually installed DuckDB is needed for CLI/server
applications. Deploy the entire CLI bundle, including its native libraries.

Desktop x64/arm64 binaries come from the official DuckDB release, with SHA-256
checksums pinned in `src/native_config.json`. Linux defaults to glibc; set
`linux_libc: musl` for Alpine/musl targets. Android supports arm64/x64. iOS supports
arm64 devices and arm64/x64 simulators (minimum iOS 13).

Android and iOS builds download [DuckDB 2.0.1 mobile binaries](https://github.com/richyo-codes/duckdb-dart/releases/tag/native-v2.0.1-r1)
by default. The hook verifies each archive against the SHA-256 digest in the
package.

Flutter's default Android release targets include 32-bit ARM. DuckDB ships
only for 64-bit Android, so select the supported targets explicitly.

```sh
flutter build apk --release --target-platform android-arm64,android-x64
flutter build appbundle --release --target-platform android-arm64,android-x64
```

Use `native_build: auto` to try the tagged binary first and
compile the pinned source when its archive or checksum asset returns HTTP 404.
This requires the source toolchain for the target. `binary` remains strict;
`source` always compiles. Network, authentication, checksum, and extraction errors
remain errors in every mode. Unsupported source targets require `library_path`
or a published binary. Web retains its separate DuckDB-Wasm setup.

Configure the consuming application's pubspec (or the workspace root pubspec):

```yaml
hooks:
  user_defines:
    dart_duckdb2:
      native_build: auto # download first, compile if release asset is missing
      # linux_libc: musl
      # prebuilt_native_tag: native-v2.0.1-r2 # example mobile rebuild
      # binary_repository: your-org/duckdb-dart # mobile release mirror
      # library_path: /absolute/path/to/libduckdb.so # bundle a local binary
```

The experimental `prebuilt_native_tag` accepts mobile rebuilds of the same
DuckDB version. The hook verifies committed SHA-256 pins even for mirrors.
For revisions without a committed pin, the first download trusts the release's
checksum sidecar. Only select a repository and revision you trust. Subsequent
builds can reuse the cached archive offline and verify it before extraction.
If a cached archive fails verification, clear the corrupted cache entry before
retrying. Desktop downloads always use the pinned upstream binaries.

For an existing system installation, set `native_build: system`; no binary is
downloaded or bundled, and the runtime loader must be able to find DuckDB.
`open.overrideFor(...)` still supports explicit runtime library selection, but use
`system` or `library_path` to avoid the default build-time download as well.

### Building DuckDB from source (Android, iOS, and Linux)

Set `native_build: source` to build the pinned upstream commit using the same
`src/native_source.dart` module as the `tools/build_native.dart` CLI. This requires Dart, Git, CMake, Ninja,
and Android NDK r28+ (`ANDROID_NDK_HOME`) or macOS with Xcode for iOS. Source and
build outputs live in the hook output directory, outside the package source.
Linux x64/arm64 source builds run on a matching native Linux host and require
Git, a C++ compiler, CMake, Ninja, and binutils (`strip`); no Android
NDK is used. Linux cross-compilation, explicit musl targets, macOS desktop, and
Windows desktop source builds are not implemented; use binary mode or
`library_path` for those configurations. Source builds verify the pinned upstream commit. By default
they link core functions, Parquet, JSON and ICU.

The native asset hook calls Dart directly and does not require Python. Existing
release commands can still use `tools/build_native.py`, a compatibility wrapper
which requires `dart` on PATH. For manual builds use:

```sh
dart tools/build_native.dart --target linux-x64 --output build/native --jobs 2
```

### Choose static extensions with Dart native assets (experimental)

This feature requires the local development checkout. The published
`dart_duckdb2` 2.1.0 package does not expose these settings.
The [JSON example](examples/static_json/) links just core functions
and JSON from the pinned DuckDB checkout. It disables automatic installation
and loading, verifies that JSON is statically linked and reads a city from an
inline document. No extra extension checkout or input file is required.

For an app beside `duckdb-dart`, use this root `pubspec.yaml` configuration.

```yaml
dependencies:
  dart_duckdb2:
    path: ../duckdb-dart

hooks:
  user_defines:
    dart_duckdb2:
      native_build: source
      static_extensions: [core_functions, json]
```

JSON is already included in the default native binaries. Use a source build
when you want to customize the linked set.

- Omit `static_extensions` to retain the default set. An explicit list
  replaces it. Keep `core_functions` for ordinary SQL functions.
- `external_extensions` maps names to trusted CMake source directories.
  Paths resolve relative to the declaring pubspec. An external source
  with the same name replaces the built-in source. Use the standard
  DuckDB extension layout with a top-level `CMakeLists.txt` and headers
  under `src/include`. Pin checkouts yourself. Building runs their native
  code and build scripts. Check platform support and redistribution terms.
- Either setting selects a source build even with `auto` or an omitted
  mode. Explicit `binary`, `system` and `library_path` conflict with these
  settings. The source target restrictions above apply. The hook tracks
  source inputs outside `.git`, `.dart_tool` and `build` for rebuilds.
- Dart bundles the resulting shared library under the usual native asset ID.
  The selected extensions are linked into that library. There is no separate
  extension file to install at runtime.

Check the final linked set on a connection opened by your app.

```sql
SELECT extension_name, loaded FROM duckdb_extensions()
WHERE install_mode = 'STATICALLY_LINKED' ORDER BY extension_name;
```

### DuckDB 2.0 compatibility

The Dart interface uses the legacy C API that DuckDB 2.0 continues to export.
This does not expose all new 2.0 types or the separate `duckdb_v2.h` API.

```sh
DUCKDB_TEST_VERSION=v2.0.1 dart test test/ffi test/types test/api test/hooks
```

### Releasing the native binaries and Dart package

1. Review the engine commit, native tag and repository in `src/native_config.json`.
   A manual **Native binary release** run produces test artifacts only. Test
   these on devices before tagging. The workflow checks Android architecture
   and 16 KB alignment, iOS architecture and SDK, and packages license notices.
   The Dart hook extracts each archive twice, including once offline. Both
   copies must match the compiled library byte for byte.
2. Push the exact configured tag (initially `native-v2.0.1-r1`) to build and
   **publish a public GitHub release** after all five targets pass. Each archive
   has a SHA-256 sidecar and provenance JSON. The workflow refuses to overwrite
   a release. Increment the revision for rebuilds. After publication, CI
   downloads all five targets anonymously, compares their checksums with the
   original CI builds, then uploads a `native-pins-<tag>`
   artifact containing the proposed `src/native_config.json`. If this step
   fails, check the public release before continuing to package publication.
3. Run `python3 tools/pin_native.py` to download and verify all five archives
   anonymously. Review and commit the resulting SHA-256 pins. Run
   `python3 tools/pin_native.py --check` and `dart pub publish --dry-run`.
4. Publish the first package version manually with `dart pub publish`.
   For subsequent releases, configure [pub.dev automated publishing](https://dart.dev/tools/pub/automated-publishing)
   for this repository, tag pattern `dart-v{{version}}` and the protected
   GitHub environment `pub.dev`. Protect both release tag patterns.
   Pushing `dart-v<pubspec version>` checks the tag, public archives and pins,
   runs the dry run and CI suite, then publishes with OIDC.
5. The workflow compares the hosted archive to the tagged commit and creates
   a GitHub Release from the matching changelog section. A rerun skips the
   pub.dev upload if the exact version already exists. A mismatch stops the run.

For a manual pub.dev publication that predates the tag workflow, update
`.github/dart-release.json` on `main` with the full publication commit and
the SHA-256 digest of the hosted archive. This path verifies the published
files and creates the missing tag and GitHub Release without uploading to
pub.dev. Use it only for the current stable release, which becomes Latest.

## Getting Started

### Basic Usage

Here's a simple example to start using `dart_duckdb2`:

```dart
Future<void> main() async {
  // Build hooks bundle DuckDB; an explicit runtime override is optional.
  // open.overrideFor(OperatingSystem.macOS, 'path/to/libduckdb.dylib');

  final db = await duckdb.open(":memory:");
  final conn = await duckdb.connect(db);

  await conn.execute("CREATE TABLE users (id INTEGER, name VARCHAR)");
  await conn.execute("INSERT INTO users VALUES (1, 'Alice')");

  final result = await conn.query("SELECT * FROM users");
  for (final row in result.fetchAll()) {
    print(row);
  }

  await conn.dispose();
  await db.dispose();
}
```

This demonstrates opening a database, creating a table, inserting data, querying it, and closing resources.

### Querying Data

Execute SQL queries and process results easily:

```dart
  // ...
  final result = await conn.query("SELECT id, name FROM users WHERE id > 0");
  for (final row in result.fetchAll()) {
    print('ID: ${row[0]}, Name: ${row[1]}');
  }
```

--

## Advanced Examples

### Typed column extraction (experimental, native only)

For a time-series chart, select exactly two columns in order, a `BIGINT`
timestamp and a `DOUBLE` measurement. Both must be free of SQL `NULL` values.
The copy preserves row order and produces Dart-owned `Int64List` and
`Float64List` arrays that remain usable after the result is disposed.

> In our [Linux x64 AOT benchmark](#extraction-performance), extracting one
> million time-series readings was **27.9× faster** with
> `copyInt64DoubleColumns()` (9.0 ms) than with `fetchAll()` followed by
> conversion to the same arrays (251.1 ms). Both timings exclude SQL execution.

```dart
final result = await conn.query('''
  SELECT time_ms::BIGINT, temperature_c::DOUBLE
  FROM readings
  WHERE time_ms IS NOT NULL AND temperature_c IS NOT NULL
  ORDER BY time_ms
''');
try {
  final columns = result.copyInt64DoubleColumns();
  print(columns.integers); // Timestamps in milliseconds
  print(columns.doubles);  // Temperatures in °C
} finally {
  await result.dispose();
}
```

Run the [self-contained example](example/example.dart) from the repository
root with `dart run example/example.dart`. On Web, use `fetchAll()`.

#### Multiple columns and missing readings

Use `copyTypedColumns()` for any number of supported columns. Pass `indices`
to skip other types or change the order. This example skips a text label and
keeps rows where the heart-rate sensor missed a reading.

```dart
final result = await conn.query('''
  SELECT time_ms::BIGINT, label, speed::DOUBLE, heart_rate::SMALLINT
  FROM readings ORDER BY time_ms
''');
final TypedColumns data;
try {
  data = result.copyTypedColumns(indices: [0, 2, 3]);
} finally {
  await result.dispose();
}

final time = data.int64(0);
final speed = data.float64(1);
final heartRate = data.int16(2); // Source column 3
for (var i = 0; i < data.rowCount; i++) {
  final bpm = data.isNull(2, i) ? null : heartRate[i];
  print('${time[i]}  ${speed[i]} m/s  $bpm');
}
```

Each array uses zero for missing values. Check `hasNulls(column)` or
`isNull(column, row)` to distinguish SQL NULL from a real zero. The null
bitmap is allocated only for columns containing NULLs. The copy reads the
entire materialized result without advancing the row cursor.

| DuckDB type | Dart accessor |
| --- | --- |
| TINYINT, SMALLINT, INTEGER, BIGINT | `int8`, `int16`, `int32`, `int64` |
| UTINYINT, USMALLINT, UINTEGER, UBIGINT | `uint8`, `uint16`, `uint32`, `uint64` |
| FLOAT, DOUBLE | `float32`, `float64` |
| TIMESTAMP_S, TIMESTAMP_MS, TIMESTAMP_NS | `int64` in seconds, milliseconds or nanoseconds |
| TIMESTAMP, TIMESTAMPTZ | `int64` in microseconds |

Accessors require matching storage. Check `columnDataType(column)` for
timestamp precision. UBIGINT preserves all 64 bits. Use
`BigInt.from(value).toUnsigned(64)` for unsigned magnitudes above the signed
Dart integer range. Cast unsupported types, including untyped NULL, in SQL.

#### Extraction performance

The typed path copies chunks directly into Dart arrays and skips the
intermediate list for each row.

| Readings | `fetchAll()` + conversion | Typed copy | Speedup |
| ---: | ---: | ---: | ---: |
| 10,000 | 1.925 ms | 0.031 ms | 63.1× |
| 100,000 | 22.790 ms | 0.808 ms | 28.2× |
| 1,000,000 | 251.121 ms | 9.017 ms | 27.9× |

These are local Linux x64 AOT measurements on a Ryzen 9 5900X with Dart
3.15.0-253.0.dev and DuckDB 2.0.1. Each time is the median of 10 runs after
two warmups per method. Speedups use unrounded medians. Results vary by
device and workload.

The [benchmark](benchmark/typed_columns.dart) alternates which method runs
first and starts timing after each query has materialized its result.
It stops before disposal and then checks every timestamp and measurement.
SQL execution and chart rendering are outside these timings.

To reproduce on Linux x64, run these commands from the repository root.

```sh
dart build cli --target benchmark/typed_columns.dart
./build/cli/linux_x64/bundle/bin/typed_columns
```

#### Wider results at one million rows

The [wide benchmark](benchmark/wide_columns.dart) extracts one BIGINT and
the remaining columns as DOUBLE, with no NULLs. At six columns the typed
copy was **28.1× faster** and used **66% less peak process memory**.

| Columns | Rows + conversion | Typed copy | Speedup | Peak MiB, rows → typed | GC events, rows → typed |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | 280.29 ms | 8.47 ms | 33.1× | 308 → 106 | 167 → 4 |
| 6 | 840.33 ms | 29.87 ms | 28.1× | 457 → 156 | 426 → 11 |
| 12 | 1,861.83 ms | 59.95 ms | 31.1× | 830 → 346 | 796 → 17 |
| 32 | 4,662.01 ms | 176.45 ms | 26.4× | 1,920 → 838 | 2,027 → 28 |

These local Linux x64 AOT runs used DuckDB 2.0.1 with one DuckDB thread.
Each method and width ran in a fresh process with one warmup and five timed
samples. Times are median extraction times and exclude SQL, disposal and
verification. Both paths check every value. Peak RSS covers the full process,
including DuckDB. GC counts come from separate runs with verbose logging
and include main-isolate Scavenge and MarkSweep events across all six runs.
These results measure a different workload from the two-column chart above.

```sh
dart build cli --target benchmark/wide_columns.dart
exe=./build/cli/linux_x64/bundle/bin/wide_columns
for width in 2 6 12 32; do
  for mode in rows typed; do
    "$exe" "$width" "$mode"
    DART_VM_OPTIONS=--verbose-gc "$exe" "$width" "$mode" 2>&1 |
      grep -Ec '^\[ main +, +(Scavenge|MarkSweep)\('
  done
done
```

### Bulk ingestion (experimental, native only)

Use `Appender.appendTypedColumns()` to write a batch in table column order.
A `ConstantColumn` repeats metadata such as an activity ID, so the caller
only needs arrays for the values that vary. This example inserts two
readings. The second heart rate is missing.

```dart
// Requires dart:typed_data and package:dart_duckdb2/dart_duckdb2.dart.
await conn.execute('''
  CREATE TABLE readings (
    activity_id BIGINT, time_ms BIGINT, bpm SMALLINT, source_kind VARCHAR
  )
''');
final appender = await conn.append('readings', null);
try {
  appender.appendTypedColumns([
    const ConstantColumn(42),
    Int64List.fromList([1704067200000, 1704067201000]),
    Int16List.fromList([68, 0]),
    const ConstantColumn('fit'),
  ], nullMasks: {2: Uint8List.fromList([0, 1])});
  appender.flush();
} finally {
  appender.dispose();
}
```

- Match the destination type exactly. Numeric lists and timestamp units
  follow the [typed extraction table](#multiple-columns-and-missing-readings).
  All lists must have the same length. Supply `rowCount` for a batch of
  constants only. A string constant targets VARCHAR. Use the row appender
  for varying text.
- A null mask uses one byte per row, with a nonzero byte indicating SQL NULL.
  Use `ConstantColumn(null)` for a column of missing values.
- Inputs can be reused when the call returns. Flush before switching between
  row and batch writes. Flush explicitly to catch constraint errors, and
  always dispose the appender. DuckDB may flush chunks before the batch ends.
  For all-or-nothing imports, use an explicit transaction as shown in the
  [runnable example](example/example.dart).

#### Ingestion performance

The [synthetic activity benchmark](benchmark/typed_appender.dart) compares
row-by-row appends, packing Dart rows into typed lists during the write, and
writing lists that are already packed. Both schemas have composite primary
keys. Heart rate uses four numeric fields. The seven-column metric table
includes two constant strings.

| Schema | Samples | Row appender | Pack + batch | Prepacked batch |
| --- | ---: | ---: | ---: | ---: |
| Heart rate | 12,000 | 6.05 ms | 4.32 ms | 4.27 ms |
| Heart rate | 100,000 | 41.20 ms | 33.31 ms | 31.57 ms |
| Heart rate | 1,000,000 | 436.36 ms | 357.11 ms | 353.47 ms |
| Metric | 12,000 | 10.49 ms | 6.10 ms | 6.05 ms |
| Metric | 100,000 | 77.57 ms | 52.15 ms | 47.27 ms |
| Metric | 1,000,000 | 813.80 ms | 532.35 ms | 519.72 ms |

Local Linux x64 AOT measurements with Dart 3.15.0-253.0.dev and DuckDB
2.0.1 in memory, using one DuckDB thread. Each cell is the median of five
runs after one warmup, rotating method order. Timing includes starting the
transaction, opening the appender, writing, flushing, disposal and commit.
Table creation and verification happen outside the timer. These measurements
exclude file parsing, disk persistence and application UI work.

```sh
dart build cli --target benchmark/typed_appender.dart
./build/cli/linux_x64/bundle/bin/typed_appender
```

### Querying a Parquet File

Query Parquet files directly without loading them into the database:

```dart
  final result = await conn.query(
    "SELECT * FROM 'data/large_dataset.parquet' LIMIT 10",
  );
  for (final row in result.fetchAll()) {
    print(row);
  }
```

### Using Window Functions

Perform advanced analytics with window functions:

```dart
  await conn.execute(
    "CREATE TABLE sales (id INTEGER, amount DECIMAL, date DATE)",
  );
  await conn.execute(
    "INSERT INTO sales VALUES (1, 100.0, '2023-01-01'), (2, 150.0, '2023-01-02'), (3, 200.0, '2023-01-03')",
  );

  final result = await conn.query("""
  SELECT id, amount, date,
         SUM(amount) OVER (ORDER BY date) AS running_total
  FROM sales
""");
  for (final row in result.fetchAll()) {
    print(
      'ID: ${row[0]}, Amount: ${row[1]}, Date: ${row[2]}, Running Total: ${row[3]}',
    );
  }
```

### Working with CSV Files

Query CSV files directly:

```dart
  final result = await conn.query(
    "SELECT * FROM 'data/sales_data.csv' WHERE quantity > 10",
  );
  for (final row in result.fetchAll()) {
    print(row);
  }
```

Explore more examples in the [examples directory](https://github.com/richyo-codes/duckdb-dart/tree/main/examples).

---

## Platform Support

`dart_duckdb2` supports the following platforms:

- 🍎 Apple (macOS, iOS)
- 🤖 Android
- 🐧 Linux
- 🪟 Windows
- 🕸️ Web

### Web setup

For Flutter web builds, add the following to `web/index.html` inside the `<head>` to load DuckDB WASM and Apache Arrow:

```html
  <script type="importmap">
    {
      "imports": {
        "apache-arrow": "https://cdn.jsdelivr.net/npm/apache-arrow@17.0.0/+esm"
      }
    }
  </script>
  <script type="module">
    import * as duckdb from "https://cdn.jsdelivr.net/npm/@duckdb/duckdb-wasm@1.29.1-dev222.0/+esm";
    import * as arrow from "apache-arrow";
    window.duckdbWasmReady = new Promise((resolve) => {
      window.duckdbduckdbWasm = duckdb;
      window.ArrowTable = arrow.Table;
      resolve();
    });
  </script>
```

## API documentation

Start with the [public Dart library](lib/dart_duckdb2.dart) and the
[API declarations](lib/src/api/). Run `dart doc` from this checkout to
generate documentation for the fork.

## Contributing

Target the [main branch](https://github.com/richyo-codes/duckdb-dart/tree/main)
for changes to this distribution. Include a minimal reproduction or a
regression test, the target platform, and the Dart and DuckDB versions.
Reserve upstream reports for issues reproduced against the upstream package.

New public APIs added for DuckDB 2.0 must be labeled **Experimental** in their
Dart documentation and release notes until explicitly stabilized. Include tests
for successful operations, null and empty inputs, errors, resource cleanup, and
platform limitations alongside each API. Experimental APIs may change between
releases; exposing a feature does not imply native/Web parity.

## License

The Dart bindings are distributed under the [MIT license](LICENSE).
Copyright © 2024 TigerEyeLabs. Fork contributions © 2026 Richard Young.

When distributing an app or CLI bundle, include the license and
[third-party notices](THIRD_PARTY_NOTICES.md) with the shipped software.
Check additional extensions and custom libraries for their own notices.

DuckDB is a trademark of the DuckDB Foundation.
