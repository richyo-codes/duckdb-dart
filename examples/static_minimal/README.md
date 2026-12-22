# Ship a smaller DuckDB library

If your app only needs core SQL, select just `core_functions` in your
app’s `pubspec.yaml`. The explicit list replaces the default selection.
This build leaves out JSON, Parquet and ICU.

```yaml
hooks:
  user_defines:
    dart_duckdb2:
      native_build: source
      static_extensions: [core_functions]
```

On Linux x64 or arm64 with Git, CMake, Ninja, a C++ compiler and binutils,
run these commands from the repository root.

```sh
cd examples/static_minimal
dart pub get
dart run static_minimal
```

The first build downloads and compiles the pinned DuckDB source.
The example checks the linked extensions and sums 100 integers with
automatic extension installation and loading disabled.

```text
Linked extensions: core_functions
Sum of 1 through 100: 5050
```

Test your own queries with those settings before shipping. For example,
Parquet scans need `parquet` and named time zones may require `icu`.
See [the JSON example](../static_json/) for adding a single extension back.
Choosing what to link controls the bundled library size. It does not
disable explicit SQL extension installation or loading.
