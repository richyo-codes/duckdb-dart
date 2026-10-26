# DuckDB.dart

DuckDB bindings for standalone Dart and Flutter. This is the
[richyo-codes fork](https://github.com/richyo-codes/duckdb-dart) of
[TigerEyeLabs/duckdb-dart](https://github.com/TigerEyeLabs/duckdb-dart), targeting
DuckDB **2.0.0** with Dart **3.10+** native assets.

## Why this fork?

This fork was created to support standalone Dart CLI and server applications
without requiring a Flutter SDK, and to move the package forward with DuckDB 2.0.
The standalone Dart requirement is tracked in
[upstream issue #41](https://github.com/TigerEyeLabs/duckdb-dart/issues/41).
It builds on the original project's Dart API and credits its contributors.

The direction of this fork is:

- Make standalone Dart and Flutter use the same native asset build hooks.
- Download, verify, cache, and bundle precompiled native libraries, with pinned
  source builds for supported targets and CI workflows for mobile binaries.
- Keep the compatible C API as the default integration while evaluating DuckDB
  2.0 capabilities, including VARIANT conversion, incremental result streaming,
  and query progress. These additions are planned; they are not exposed yet.
- Label new public APIs **Experimental** until explicitly stabilized, and test
  their value conversion, cancellation, resource lifetime, and platform behavior.

Native DuckDB 2.0 support does not imply Web feature parity: Web uses a separate
DuckDB-Wasm runtime. Mobile binary availability and source toolchain requirements
are described under [Installation](#installation).

The source package retains the `dart_duckdb` name. The `2.0.0` version in this
branch does not establish that a fork release is available on pub.dev; use a Git
dependency to select this fork explicitly:

```yaml
dependencies:
  dart_duckdb:
    git:
      url: https://github.com/richyo-codes/duckdb-dart.git
      ref: native-assets # use a reviewed full commit SHA for reproducible builds
```

<img src="duckdb-dart.png" alt="DuckDB.dart" style="display:block; margin-left:auto; margin-right:auto;">

---

## Table of Contents

- [Why this fork?](#why-this-fork)
- [Introduction](#introduction)
- [Why DuckDB.dart?](#why-duckdbdart)
- [Features](#features)
- [Installation](#installation)
- [Getting Started](#getting-started)
  - [Basic Usage](#basic-usage)
  - [Querying Data](#querying-data)
- [Advanced Examples](#advanced-examples)
  - [Querying a Parquet File](#querying-a-parquet-file)
  - [Using Window Functions](#using-window-functions)
  - [Working with CSV Files](#working-with-csv-files)
- [Platform Support](#platform-support)
- [API Documentation](#api-documentation)
- [Contributing](#contributing)
- [License](#license)
- [FAQ](#faq)

---

## Introduction

**DuckDB.dart** is the [Dart](https://dart.dev/) interface to [DuckDB](https://duckdb.org/), an in-process SQL OLAP database management system designed for high-performance analytical queries. Whether you're building mobile apps with Flutter, desktop software, or server-side solutions, DuckDB.dart enables fast, efficient, and versatile data analysis without requiring external database servers.

For an in-depth introduction, watch the DuckCon #5 talk from Seattle 2024: "[Quack attack: Bringing DuckDB to the Dart side](https://www.youtube.com/watch?v=kWM6ZnTHwYk)."

---

## Why DuckDB.dart?

**DuckDB.dart** is an excellent choice for Dart developers needing a powerful embedded database. Here's why:

- **Performance**: Powered by DuckDB's vectorized query engine for lightning-fast analytical queries.
- **Portability**: Runs effortlessly across multiple platforms with no additional setup.
- **Ease of Use**: Provides a simple, Dart-native API that's intuitive for developers.
- **Self-Contained**: Includes DuckDB binaries, eliminating external dependencies.
- **Advanced SQL**: Supports a rich SQL dialect, including window functions and complex queries.

Choose DuckDB.dart for a lightweight, high-performance database solution tailored to Dart.

## Features

- **Native Dart API**: Integrates seamlessly with Dart for a natural developer experience.
- **Cross-Platform Support**: Works on Apple (macOS, iOS), Android, Linux, and Windows.
- **Batteries Included**: Ships with DuckDB binaries—no external installations needed.
- **High-Performance Queries**: Leverages DuckDB's vectorized engine for optimal speed.
- **Nonblocking I/O**: Uses dedicated background isolates per connection for efficient, zero-copy query results.
- **Direct File Access**: Query CSV, JSON, Parquet, and other formats without importing data.
- **Comprehensive SQL Dialect**: Supports advanced [SQL](https://duckdb.org/docs/stable/sql/dialect/friendly_sql) features like window functions and collations.

---

## Installation

### Dart and Flutter native binaries

Dart 3.10+ build hooks download, verify, cache, and bundle DuckDB **2.0.0** on
`dart run`, `dart test`, `dart build cli`, and Flutter builds. A standalone Dart
SDK works; no Flutter SDK or manually installed DuckDB is needed for CLI/server
applications. Deploy the entire CLI bundle, including its native libraries.

Desktop x64/arm64 binaries come from the official DuckDB release, with SHA-256
checksums pinned in `hook/native_config.json`. Linux defaults to glibc; set
`linux_libc: musl` for Alpine/musl targets. Android supports arm64/x64. iOS supports
arm64 devices and arm64/x64 simulators (minimum iOS 13).

Mobile archives come from the configured GitHub native-binary release. The first
`native-v2.0.0-r1` release must be built and published before the default mobile
binary mode can work. Use `native_build: auto` to try the tagged binary first and
compile the pinned source when its archive or checksum asset returns HTTP 404.
This requires the source toolchain for the target. `binary` remains strict;
`source` always compiles. Network, authentication, checksum, and extraction errors
remain errors in every mode. Unsupported source targets require `library_path`
or a published binary. Web retains its separate DuckDB-Wasm setup.

Configure the consuming application's pubspec (or the workspace root pubspec):

```yaml
hooks:
  user_defines:
    dart_duckdb:
      native_build: auto # download first, compile if release asset is missing
      # linux_libc: musl
      # binary_repository: your-org/duckdb-dart # mobile release mirror
      # library_path: /absolute/path/to/libduckdb.so # bundle a local binary
```

For an existing system installation, set `native_build: system`; no binary is
downloaded or bundled, and the runtime loader must be able to find DuckDB.
`open.overrideFor(...)` still supports explicit runtime library selection, but use
`system` or `library_path` to avoid the default build-time download as well.

### Building DuckDB from source (Android, iOS, and Linux)

Set `native_build: source` to build the pinned upstream commit using the same
`hook/native_source.dart` module as the `tools/build_native.dart` CLI. This requires Dart, Git, CMake, Ninja,
and Android NDK r28+ (`ANDROID_NDK_HOME`) or macOS with Xcode for iOS. Source and
build outputs live in the hook output directory, outside the package source.
Linux x64/arm64 source builds run on a matching native Linux host and require
Git, a C++ compiler, CMake, Ninja, and binutils (`strip`); no Android
NDK is used. Linux cross-compilation, explicit musl targets, macOS desktop, and
Windows desktop source builds are not implemented; use binary mode or
`library_path` for those configurations. All source builds verify the pinned
upstream commit and include core functions, Parquet, JSON and ICU.

The native asset hook calls Dart directly and does not require Python. Existing
release commands can still use `tools/build_native.py`, a compatibility wrapper
which requires `dart` on PATH. For manual builds use:

```sh
dart tools/build_native.dart --target linux-x64 --output build/native --jobs 2
```

### DuckDB 2.0 compatibility

The Dart interface uses the legacy C API that DuckDB 2.0 continues to export.
This does not expose all new 2.0 types or the separate `duckdb_v2.h` API.

```sh
DUCKDB_TEST_VERSION=v2.0.0 dart test test/ffi test/types test/api test/hooks
```

### Native binary releases

`hook/native_config.json` defines the upstream version/commit, release tag, mobile
repository and desktop checksums. The `Native binary release` GitHub Actions
workflow builds Android and iOS on their supported hosts, checks architecture/SDK
and Android 16 KB load alignment, then packages an archive,
SHA-256 sidecar and provenance JSON for each target. A manual run builds CI
artifacts by default. Enable its `publish` input, or push the matching
`native-v*` tag, to upload a **draft** release after every build succeeds.

Review and test the mobile artifacts before publishing the draft. Draft assets
are not available to normal package consumers. Releases are immutable: the uploader
refuses to overwrite an existing release. For rebuilds, increment `release_tag`
(e.g. `native-v2.0.0-r2`) and keep the hook configuration in sync. Forks must update
`repository` before using the publishing job. The workflow needs only the scoped
GitHub Actions token with `contents: write` in that job; no personal token is needed.

The original package is listed on [pub.dev](https://pub.dev/packages/dart_duckdb).
The commands below select a hosted release, not this fork's Git branch. To use
this fork now, use the Git dependency under [Why this fork?](#why-this-fork).
Use the hosted version examples only after verifying that the desired release
has been published.

### For Flutter Projects

Run this command:

```bash
flutter pub add dart_duckdb
```

This updates your `pubspec.yaml`:

```yaml
dependencies:
  dart_duckdb: ^2.0.0 # after a compatible release is published; see fork Git setup above
```

### For Dart Projects

Run this command:

```bash
dart pub add dart_duckdb
```

This updates your `pubspec.yaml`:

```yaml
dependencies:
  dart_duckdb: ^2.0.0 # after a compatible release is published; see fork Git setup above
```

The build hook bundles the native library automatically.

### Import it

Now you can use the package:

```dart
import 'package:dart_duckdb/dart_duckdb.dart';
```

---

## Getting Started

### Basic Usage

Here's a simple example to start using DuckDB.dart:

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

Explore more examples in the [examples directory](https://github.com/tigereyelabs/duckdb-dart/tree/main/examples).

---

## Platform Support

DuckDB.dart supports the following platforms:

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

See platform-specific details in the [Building Instructions](BUILDING.md)

---

API Documentation

For detailed API information, visit the [API Documentation](https://pub.dev/documentation/dart_duckdb/latest/).

---

If you have any questions, feedback or ideas, feel free to create an [issue](https://github.com/tigereyelabs/duckdb-dart/issues). If you enjoy this project, I'd appreciate your 🌟 on [GitHub](https://github.com/TigerEyeLabs/duckdb-dart).

---

## FAQ

**Q: Can it handle large datasets?**<br/>
A: Yes, DuckDB excels at processing large datasets efficiently, including direct file queries.

**Q: Is it production-ready?**<br/>
A: Yes, built on the stable DuckDB engine, it's suitable for production use.

**Q: How do I report a bug?**<br/>
A: Open an issue on the GitHub issue tracker.

---

## Sponsors

DuckDB.dart is proudly Sponsored by [TigerEye <span style="font-size: 20px;">🐅</span>](https://www.tigereye.com/)

<p align="center">
<table>
    <tbody>
        <tr>
            <td align="center">
              <a href="https://www.tigereye.com/">
                <img src="https://cdn.prod.website-files.com/653addd11146228383e8c898/657238e1116ae296dddecc7b_tigereye-logo.svg" alt="TigerEye Logo" width="200">
              </a>
            </td>
        </tr>
    </tbody>
</table>
</p>

<p align="center">

---

## Contributing

New public APIs added for DuckDB 2.0 must be labeled **Experimental** in their
Dart documentation and release notes until explicitly stabilized. Include tests
for successful operations, null and empty inputs, errors, resource cleanup, and
platform limitations alongside each API. Experimental APIs may change between
releases; exposing a feature does not imply native/Web parity.

We'd love your contributions! Here's how to get started:

1. Fork the repository.
2. Create a new branch for your feature or bug fix.
3. Make your changes and commit them with descriptive messages.
4. Push your changes to your fork.
5. Submit a pull request with a detailed description of your changes.
