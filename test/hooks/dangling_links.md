# Dart hook directory dependencies and dangling links

Reproduced on Linux x64 with Dart 3.15.0-253.0.dev
(`5f6f62ae36a53cff62689b766317041035175e9a`) and `hooks` 2.2.0.
An external extension checkout can link its editor configuration to files in
the optional DuckDB submodule. Without that submodule the links dangle.

## Minimal reproduction

In an empty directory run the following with the affected SDK.

```sh
mkdir hook inputs
ln -s duckdb/.clang-format inputs/.clang-format
printf 'name: link_probe\nenvironment:\n  sdk: ^3.10.0\ndependencies:\n  hooks: 2.2.0\n' > pubspec.yaml
echo "void main() => print('ran');" > probe.dart
cat > hook/build.dart <<'DART'
import 'package:hooks/hooks.dart';

Future<void> main(List<String> args) => build(args, (input, output) async {
  output.dependencies.add(input.packageRoot.resolve('inputs/'));
});
DART
dart pub get
dart run probe.dart
```

Expected the SDK to hash the directory entry names and print `ran`.
Instead the process exits with `UnimplementedError` in
`ForwardingDirectory._wrap` after the hook completes. Creating the missing
target with `mkdir inputs/duckdb && touch inputs/duckdb/.clang-format`
makes the same command succeed.

## Local handling

`StaticExtensions.dependencies` omits the directory dependency only when
a direct child is a dangling link. It still tracks individual inputs and
descendant directories. New files directly in the omitted directory might
require touching its CMakeLists.txt to trigger a rebuild.

Report this to dart-lang/native. A regression test for the directory hasher
should cover a broken link and a subsequent change to its target. Once the
supported SDKs handle both, restore unconditional directory tracking.
