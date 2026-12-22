# Migrate from dart_duckdb

[Back to dart_duckdb2](../README.md)

Add the fork to your application's `pubspec.yaml`.

```yaml
dependencies:
  dart_duckdb2: ^2.2.0
```

## Update imports and build settings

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

## Test a local checkout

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
