// Compare the same Linux release build with three static extension selections.
// Run from the repository root with dart run benchmark/native_size.dart.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import '../src/native_source.dart';
import '../src/static_extensions.dart';

Future<void> main(List<String> args) async {
  final target = switch (Abi.current()) {
    Abi.linuxX64 => 'linux-x64',
    Abi.linuxArm64 => 'linux-arm64',
    _ => throw UnsupportedError('Run on Linux x64 or arm64.'),
  };
  if (args.length > 2) {
    throw ArgumentError('Usage: native_size.dart [jobs] [build-directory]');
  }
  final jobs = args.isEmpty ? 2 : int.parse(args.first);
  final output = Directory(args.length == 2 ? args.last : 'build/native_size');
  final config =
      jsonDecode(await File('src/native_config.json').readAsString())
          as Map<String, dynamic>;
  final sizes = <String, int>{};
  // Reuse the same checkout and object files. Copy each stripped library
  // before the next configuration replaces the source builder's output.
  for (final entry in const {
    'default': defaultStaticExtensions,
    'minimal': ['core_functions'],
    'json': ['core_functions', 'json'],
  }.entries) {
    final extensions = StaticExtensions.parse(
      names: entry.value,
      sources: null,
      mode: 'source',
      libraryPath: null,
      baseUri: (_) => null,
    )!;
    final library = await buildNativeSource(
      config: config,
      target: target,
      output: output,
      jobs: jobs,
      extensions: extensions,
    );
    final copy = await library.copy('${output.path}/libduckdb-${entry.key}.so');
    sizes[entry.key] = await copy.length();
  }
  stdout.writeln('DuckDB ${config['duckdb_version']} on $target');
  final baseline = sizes['default']!;
  for (final entry in sizes.entries) {
    final mib = entry.value / (1024 * 1024);
    final reduction = 100 * (baseline - entry.value) / baseline;
    stdout.writeln(
      '${entry.key}: ${entry.value} bytes '
      '(${mib.toStringAsFixed(2)} MiB, ${reduction.toStringAsFixed(1)}% smaller)',
    );
  }
}
