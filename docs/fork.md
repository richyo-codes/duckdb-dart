# Fixes and improvements since TigerEyeLabs 1.4.4

[Back to dart_duckdb2](../README.md) · [Migration guide](migration.md) · [Changelog](../CHANGELOG.md)

The comparison starts at [TigerEyeLabs 1.4.4](https://github.com/TigerEyeLabs/duckdb-dart/tree/d078d9892843984a980f18e1bc24b4ec84c7515a).
The first sections cover the fork through 2.1.0. Some problems arose during
the fork’s own migration to native assets. Only changes tied to a specific
upstream report carry an issue number.

## Fixes for applications

| Problem | What changed |
| --- | --- |
| A CLI or server needed the Flutter SDK ([upstream #41](https://github.com/TigerEyeLabs/duckdb-dart/issues/41)) | Removed the Flutter SDK dependency and plugin registration. Dart builds resolve the native library through build hooks. |
| Windows AOT bundles could fail to resolve `duckdb_create_config` even with DuckDB bundled | Typed native bindings resolve symbols against the library’s asset ID. Explicit dynamic library overrides still work. |
| `SELECT NULL` could fail during type lookup | Untyped SQL NULL results return Dart `null` and expose experimental `sqlNull` metadata. Typed nullable columns retain their declared type. |
| Creating an appender for a missing table could defer the error until a write | The binding checks the creation status immediately, throws a DuckDB exception and frees the failed handle. |
| Appender creation allocated temporary schema and table strings without releasing them | Scoped allocations now release both strings. Omitting the schema passes a null pointer to DuckDB. |
| Operations on a disposed appender could reach native code | Writes, row completion and flush check the appender state. Switching between row and batch writes requires a flush. |
| Dependency resolution depended on an obsolete `test_api` override | Removed the override and updated the toolchain for Dart 3.10+. Constrained `intl` to compatible 0.20 releases. |

See the [SQL tests](../test/ffi/duckdb_2_features_test.dart),
[appender tests](../test/ffi/typed_appender_test.dart) and
[compiled CLI smoke test](../tools/native_smoke.dart).

## Native assets and deployment

| Deployment problem | How the fork handles it |
| --- | --- |
| Manual library installation or platform-specific lookup | [Build hooks](installation.md) bundle a matching library for Dart and Flutter. Apps can also supply a local library or use the system loader. |
| Slow mobile builds and additional toolchains | Default Android and iOS builds use precompiled, checksum-pinned archives from this fork’s release workflow. |
| Different device and emulator architectures | Android supports arm64 and x64. iOS supports arm64 devices and arm64/x64 simulators. [Android release commands](installation.md#dart-and-flutter-native-binaries) explicitly exclude unsupported 32-bit ARM. |
| Linux hosts and libc variants | Desktop downloads support glibc and opt-in musl. Matching Linux x64 and arm64 hosts can build from source without an Android NDK. |
| Missing mobile release assets | On targets with source support, `auto` can compile the pinned commit after an HTTP 404. Authentication, server and verification errors stop the build. |
| Repeated downloads and concurrent builds | Builds share complete cached archives and recheck integrity before extraction. A populated cache supports offline reuse. |
| Corrupt archives or unexpected contents | The hook checks SHA-256 digests and extracts only the expected library. [Custom mobile revisions](installation.md) without a committed pin trust the release checksum on first use. |
| Source builds needed separate tooling | The hook and CI use the same Dart build implementation. Python is optional. |

See the [binary resolution tests](../test/hooks/native_binary_test.dart) and
[source build tests](../test/hooks/native_source_test.dart).

## New APIs and engine support

- **DuckDB 2.0.1** replaces 1.4.2 through the compatible C API. Tests cover
  triggers, rollback, data-modifying CTEs, prepared parameters, nearest joins
  and SQL casts from `VARIANT`. Direct `VARIANT` decoding remains unsupported.
- **Experimental native reads** copy a BIGINT/DOUBLE pair or selected numeric
  and timestamp columns into Dart-owned arrays. The general API preserves
  nulls separately and supports reordered columns. Arrays survive result disposal.
- **Experimental native writes** append typed batches with timestamp ticks,
  per-column null masks and constant metadata. See [read and write benchmarks](typed-data.md).

## Packaging and release checks

- Kept only the build entry point in `hook/` for pub.dev. Moved shared build
  code into `src/` and included DuckDB and third-party license notices.
- Made Android toolchain path tests portable across Windows and Unix hosts.
  Added desktop Dart and Flutter consumer checks, AOT smoke tests and coverage
  on Ubuntu 24.04 and 26.04.
- Updated mobile build recipes for DuckDB 2.0 and pinned Android NDK r30 LTS.
  CI checks Android architecture and 16 KB alignment, iOS architecture and SDK,
  Flutter bundles and a query on the iOS simulator.
- Added tagged mobile releases with checksums and provenance, public archive
  verification, automated pub.dev publication and matching GitHub releases.
  See the [release procedure](contributing.md).

## Unreleased on main

- **Experimental static extensions** let apps select built-in extensions and
  link trusted sources at build time. Compare the [core-only and JSON examples](extensions.md).
- Static extension builds handle [dangling links in external source trees](../test/hooks/dangling_links.md).
  New files in an affected directory may require touching its CMakeLists.txt
  to trigger a rebuild.
