# Install DuckDB for Dart and Flutter

[Back to dart_duckdb2](../README.md)

## Choose a native build mode

The package uses [Dart build hooks](https://dart.dev/tools/hooks) and
[Flutter’s native FFI integration](https://docs.flutter.dev/interop/bind-native-code)
to bundle the library for your target. Set `native_build` in the consuming
app’s hook configuration [below](#dart-and-flutter-native-binaries).

| Mode | Where DuckDB comes from | When to use it |
| --- | --- | --- |
| `binary` (default) | Pinned desktop or mobile release | Ship a verified precompiled library without a DuckDB compilation step. |
| `source` | Pinned DuckDB source commit | Compile for Linux, Android or iOS with the required toolchain. |
| `auto` | Binary first, then source on a missing release asset | Allow a missing archive or checksum asset on a supported source target. |
| `system` | Runtime library search path | Manage DuckDB separately on the target machine. |

To bundle a library you already built, use `library_path` instead.
For browser apps, follow the [Web setup](#web-setup).

## Dart and Flutter native binaries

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

## Building DuckDB from source (Android, iOS, and Linux)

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

## Web setup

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
