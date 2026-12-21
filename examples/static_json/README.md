# Link DuckDB’s JSON extension at build time

This standalone Dart app selects `core_functions` and `json` from the
pinned DuckDB source. JSON already ships in the default binaries. This
example demonstrates how to choose a smaller set of extensions.

From the repository root on Linux x64 or arm64, with Git, CMake, Ninja,
a C++ compiler and binutils installed, run

```sh
cd examples/static_json
dart pub get
dart run static_json
```

The first build downloads and compiles DuckDB and may take several minutes.
The app disables automatic extension installation and loading, checks
the linked JSON extension and extracts a city from an inline document.

```text
JSON (STATICALLY_LINKED): Toronto
```
