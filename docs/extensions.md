# Static extensions

[Back to dart_duckdb2](../README.md)

**Experimental · Native only · Unreleased**. Use a
[local checkout](migration.md#test-a-local-checkout) to try these features.

## Reduce the bundled library size

The default source build links core functions, JSON, Parquet and ICU.
If you only query native tables and use core SQL, try the
[core-only app](../examples/static_minimal/). In the app’s root
`pubspec.yaml`, list the extensions to **keep**.

```yaml
hooks:
  user_defines:
    dart_duckdb2:
      native_build: source
      static_extensions: [core_functions]
```

An explicit list replaces the defaults. Keep `core_functions` for ordinary
SQL functions. An empty list without any external extensions is invalid.
This requires a [supported source build](installation.md). The published
2.1.0 package does not yet expose these settings.

### Check what your app needs

Run representative queries with automatic installation and loading disabled
so an extension download cannot hide a missing dependency.

```sql
SET autoinstall_known_extensions = false;
SET autoload_known_extensions = false;

SELECT extension_name, loaded FROM duckdb_extensions()
WHERE install_mode = 'STATICALLY_LINKED' ORDER BY extension_name;
```

Add `parquet` for Parquet scans, `json` for JSON functions or `icu` for
named time zones. Excluding an extension from the binary does not prevent
explicit SQL extension installation or loading.

### Compare library sizes

The core-only build saved **7.50 MiB** in a local Linux x64 comparison.
All three builds used DuckDB 2.0.1, CMake Release settings and
`strip --strip-debug`. Each linked extension list was checked with
`duckdb_extensions()`.

| Statically linked extensions | Uncompressed libduckdb.so | Reduction |
| --- | ---: | ---: |
| Core functions, JSON, Parquet and ICU (default) | 80.42 MiB | baseline |
| Core functions and JSON | 74.40 MiB | 7.5% |
| Core functions only | 72.92 MiB | 9.3% |

These numbers describe the source-built library on one target. Measure your
own release bundle for mobile or desktop distribution.

Run the [size benchmark](../benchmark/native_size.dart) from the checkout root
on Linux x64 or arm64. The optional first argument sets parallel build jobs
(default 2). The first run downloads and compiles DuckDB.

```sh
dart run benchmark/native_size.dart 4
```

The script reuses a single build tree and saves all three stripped libraries
in `build/native_size/`. Compare the uncompressed shared libraries on the same
target. App download size also depends on packaging, compression and ABI.

## Add JSON back

The [JSON example](../examples/static_json/) links just core functions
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

## Link an external extension

- `external_extensions` maps names to trusted CMake source directories.
  Paths resolve relative to the declaring pubspec. An external source
  with the same name replaces the built-in source. Use the standard
  DuckDB extension layout with a top-level `CMakeLists.txt` and headers
  under `src/include`. Pin checkouts yourself. Building runs their native
  code and build scripts. Check platform support and redistribution terms.
- Setting `static_extensions` or `external_extensions` selects a source build
  even with `auto` or an omitted mode. Explicit `binary`, `system` and `library_path` conflict with these
  settings. See [source build requirements](installation.md). The hook tracks
  source inputs outside `.git`, `.dart_tool` and `build` for rebuilds.
- Dart bundles the resulting shared library under the usual native asset ID.
  The selected extensions are linked into that library. There is no separate
  extension file to install at runtime.
