# Changelog

## What changed since TigerEyeLabs 1.4.4?

Richard Young maintains `dart_duckdb2` as an independent fork of
[TigerEyeLabs’ `dart_duckdb` 1.4.4](https://github.com/TigerEyeLabs/duckdb-dart/tree/d078d9892843984a980f18e1bc24b4ec84c7515a).
The 1.x entries below record the original project's history.
See the [fork fixes and improvements](doc/fork.md) and [performance benchmarks](doc/typed-data.md).

| Area | Changes in the fork through 2.1.0 |
| --- | --- |
| Standalone Dart | CLI and server apps can build and run with the Dart SDK alone. Flutter apps use the same native asset hooks. |
| Native engine | DuckDB 1.4.2 → 2.0.1 via the compatible C API. The SQL tests cover triggers, data-modifying CTEs, nearest joins and explicit casts from `VARIANT`. |
| Desktop binaries | Build hooks download, verify and cache upstream x64 and arm64 libraries for Linux, macOS and Windows. Linux supports glibc and opt-in musl. Typed bindings address Windows AOT asset lookup. |
| Mobile and source builds | CI builds Android and iOS archives with checksums, provenance and license notices. Pinned source builds also support Linux x64 and arm64 on matching hosts. |
| **Experimental** typed results | Native apps can copy selected numeric and timestamp columns into Dart-owned typed arrays with `ResultSet.copyTypedColumns()`. The arrays survive result disposal. |

### Migrating from 1.4.4

1. **Breaking change** — upgrade from the Dart 3.6 minimum to Dart 3.10 or
   later in the 3.x series. Replace `dart_duckdb` with `dart_duckdb2` in
   dependencies and any hook configuration.
2. Import `package:dart_duckdb2/dart_duckdb2.dart`. The `duckdb` getter
   and existing query methods keep their names. Update integrations that
   exchange connection or result types to use the same package.
3. Deploy the entire `dart build cli` bundle. Mobile binary mode requires
   published archives for the configured release. On supported targets,
   `native_build: auto` can compile from source when an asset returns HTTP 404.
   Web apps continue to configure DuckDB-Wasm separately.

See the [installation guide](doc/installation.md) for toolchains,
library overrides and build modes.

## 2.3.0

- **Experimental, native only** — Use `DuckDBV2.run` from `v2.dart`
  for scoped DuckDB 2.0.1 sessions, incremental chunk reads, native error
  codes and lossless nanosecond time values. See the [v2 guide](https://github.com/richyo-codes/duckdb-dart/blob/dart-v2.3.0/doc/v2.md).
- **Experimental, native only** — Read numeric vectors directly, scan
  BIGINT/DOUBLE chunks, reuse destination buffers and prepared plans, bind typed
  arrays as a statement-local table and run scoped sessions with `DuckDBV2.runAsync`.
- Import `v1.dart` for the existing API. The default `dart_duckdb2.dart`
  import continues to work.
- **Experimental** — Import `package:dart_duckdb2/api.dart` for shared Dart
  types and the `DuckDBEngine` interface. Pass the application's `duckdb`
  instance to code that accepts this interface.

## 2.2.1

- Retry transient native binary download failures up to three attempts.
- Run macOS and iOS CI on Intel by default, with an ARM64 override.

- **Experimental** — Configure static extensions in native asset source builds
  with Dart hooks. Select built-in extensions with `static_extensions` or link
  trusted local sources with `external_extensions`. Both settings opt into
  source compilation. Default builds still use the verified DuckDB 2.0.1
  binaries, including on Android and iOS.
- Add core-only and JSON examples and a [library size benchmark](https://github.com/richyo-codes/duckdb-dart/blob/dart-v2.2.1/benchmark/native_size.dart).
  Linking only core functions saved 7.50 MiB (9.3%) in a Linux x64 source build.
- Split the README into [installation](https://github.com/richyo-codes/duckdb-dart/blob/dart-v2.2.1/doc/installation.md),
  migration, extension and performance guides. The Dart minimum remains 3.10.

## 2.1.0

- Pin the verified [DuckDB 2.0.1 mobile binaries](https://github.com/richyo-codes/duckdb-dart/releases/tag/native-v2.0.1-r1)
  for Android, iOS devices and iOS simulators. For Android releases, use
  `--target-platform android-arm64,android-x64` to exclude 32-bit ARM.
- Add experimental native `Appender.appendTypedColumns()` and `ConstantColumn`
  for batch writes with numeric arrays, timestamp ticks, repeated metadata and
  optional per-column null masks. Report appender creation errors immediately.
- Add experimental native `ResultSet.copyTypedColumns()` and `TypedColumns`.
  Copy numeric and timestamp columns in any order, with separate SQL NULL
  tracking. The two-column convenience method still rejects NULLs.
- Read untyped SQL NULL columns as Dart null and expose their experimental
  native `sqlNull` type in result metadata.
- Publish mobile binaries on matching native tags. Verify public archives and
  committed checksums before automated Dart releases.
- Add the experimental `prebuilt_native_tag` mobile override and reuse verified
  archives offline across concurrent builds.
- Rename the independent fork to `dart_duckdb2`. The optional library override
  is available from `package:dart_duckdb2/open.dart`.
- Include DuckDB and third-party notices in the package and mobile archives.
- Update the native runtime and pinned source builds to DuckDB 2.0.1.
- Constrain intl to compatible 0.20 releases starting at 0.20.2.
- Add experimental native `ResultSet.copyInt64DoubleColumns()` for extracting
  ordered BIGINT/DOUBLE results into Dart-owned typed arrays without row lists.

## 2.0.0

- **Breaking:** Require Dart 3.10 or later and migrate native packaging from
  Flutter plugin registration to Dart build hooks.
- Add DuckDB 2.0 integration tests for triggers, transactional rollback,
  data-modifying CTEs, prepared parameters, nearest joins, and explicit SQL
  conversions from VARIANT. Direct VARIANT decoding is not yet exposed.
- Require new DuckDB 2.0 public APIs to be documented as experimental.
- Support DuckDB 2.0.0 through its compatible legacy C API.
- Remove the obsolete `test_api` override so tests resolve on Dart 3.10.
- Fix standalone Dart/CLI/server use without a Flutter SDK ([#41](https://github.com/TigerEyeLabs/duckdb-dart/issues/41)).
- Bundle precompiled DuckDB through build hooks for Dart and Flutter, with target
  selection, verified downloads and caching. Desktop checksums are pinned; mobile
  archives and checksum sidecars come from a versioned GitHub release.
- Use typed native asset bindings to address missing asset IDs in Windows AOT
  CLI bundles; preserve explicit dynamic-library overrides.
- Replace Flutter plugin registration and filename-based loading with native asset
  resolution; retain explicit runtime overrides and add `system`/`library_path`
  options. Linux defaults to glibc with an explicit musl option.
- Add pinned source builds for Linux and Android arm64/x64, iOS arm64 devices
  and arm64/x64 simulators. Share the Dart build code between hooks and CI.
- Add `native_build: auto` for source fallback on missing release assets.
  Checksum failures and server errors still fail the build.
- Add desktop Dart CI, CLI bundle smoke checks, and a separate mobile workflow that
  uploads binaries, SHA-256 checksums and provenance to a draft release.
- Mobile binary mode requires publishing the first native release; until then use
  source mode or a local library. DuckDB-Wasm remains separately configured.
- Update legacy native build recipes and the iOS framework patch for DuckDB 2.0.
- Upgrade `code_assets` to ^2.1.0, `ffigen` to ^23.0.0, and `lints` to ^6.1.0.

## 1.4.4

- upgrade duckdb binaries to 1.4.2
- introduce the JsonValue for Json columns

## 1.4.3

- Add web folders

## 1.4.1

- Upgrade to DuckDB 1.4.1
- Add JSON column support
- Add web/WASM support for DuckDB
- Update platform-specific build configurations
- Update test suite with new type tests
- Bump Flutter and dependency versions

## 1.3.2

- bump duckdb version

## 1.2.0
- ✨ Added Web support via DuckDB WASM

## 1.1.3
- ✨ Added support for all DuckDB datatypes
- ✨ Added streaming query results
- ⚡️ Improved query performance with faster datachunk indexing
- 🔧 Full Value support for PreparedStatements
- 💡 Enhanced vector and value classes with Dart generics
- 📦 Reduced Android binary size by removing unused symbols

## 1.1.0
- ✨ Added support for cancellable queries via DuckDB's pending results

## 1.0.3
- 📝 Minor documentation updates

## 1.0.2
- 🔧 Auto-download DuckDB builds during build process for Android/Windows/Linux/macOS

## 1.0.1
- 🐛 Fixed pub.dev publishing issues

## 1.0.0
- 🎉 Initial release
