import 'dart:convert';
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

import '../src/native_binary.dart';
import '../src/native_source.dart';
import '../src/static_extensions.dart';

Future<void> main(List<String> args) => buildDuckDb(args);

Future<void> buildDuckDb(
  List<String> args, {
  SourceCommand run = runSourceCommand,
}) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final configFile = input.packageRoot.resolve('src/native_config.json');
    final config =
        jsonDecode(await File.fromUri(configFile).readAsString())
            as Map<String, dynamic>;
    output.dependencies.add(configFile);
    final mode = input.userDefines['native_build'] ?? 'binary';
    if (!['binary', 'auto', 'source', 'system'].contains(mode)) {
      throw FormatException(
        'Invalid native_build: $mode. Use binary, auto, source, or system.',
      );
    }
    final code = input.config.code;
    final libraryName = switch (code.targetOS) {
      OS.windows => 'duckdb.dll',
      OS.macOS || OS.iOS => 'libduckdb.dylib',
      OS.linux || OS.android => 'libduckdb.so',
      final os => throw UnsupportedError('DuckDB does not support $os.'),
    };
    final localPath = input.userDefines['library_path'];
    if (localPath != null && localPath is! String) {
      throw const FormatException(
        'library_path must be an absolute file path.',
      );
    }
    if (localPath != null && mode == 'system') {
      throw const FormatException(
        'Use library_path with binary mode, not system mode.',
      );
    }
    final extensions = StaticExtensions.parse(
      names: input.userDefines['static_extensions'],
      sources: input.userDefines['external_extensions'],
      mode: input.userDefines['native_build'],
      libraryPath: localPath,
      baseUri: (name) =>
          input.userDefines.baseUri(['external_extensions', name]),
    );
    if (mode == 'system') {
      output.assets.code.add(
        CodeAsset(
          package: input.packageName,
          name: 'duckdb',
          linkMode: DynamicLoadingSystem(Uri.file(libraryName)),
        ),
      );
      return;
    }
    final target = binaryTarget(
      code.targetOS,
      code.targetArchitecture,
      simulator:
          code.targetOS == OS.iOS &&
          code.iOS.targetSdk == IOSSdk.iPhoneSimulator,
      linuxLibc: input.userDefines['linux_libc'] ?? 'glibc',
    );
    Future<File> source() async {
      output.dependencies.add(
        input.packageRoot.resolve('src/native_source.dart'),
      );
      output.dependencies.add(
        input.packageRoot.resolve('src/static_extensions.dart'),
      );
      if (extensions != null) {
        output.dependencies.addAll(extensions.dependencies);
      }
      return buildNativeSource(
        run: run,
        extensions: extensions ?? StaticExtensions.defaults,
        config: config,
        target: target,
        output: Directory.fromUri(input.outputDirectory.resolve('source/')),
      );
    }

    // Use one filename across architectures, particularly iOS device/simulator.
    final bundled = File.fromUri(input.outputDirectory.resolve(libraryName));
    await bundled.parent.create(recursive: true);
    File library;
    if (localPath is String) {
      library = File(localPath);
      if (!library.isAbsolute || !await library.exists()) {
        throw ArgumentError(
          'library_path must point to an existing absolute file: $localPath',
        );
      }
      output.dependencies.add(library.uri);
    } else if (mode == 'source' || extensions != null) {
      library = await source();
    } else {
      library = await obtainBinaryOrBuild(
        allowSourceFallback: mode == 'auto',
        source: source,
        binary: () => obtainBinary(
          config: config,
          target: target,
          output: bundled,
          tag: input.userDefines['prebuilt_native_tag'] as String?,
          cache: Directory.fromUri(
            input.outputDirectoryShared.resolve('binaries/'),
          ),
          repository: input.userDefines['binary_repository'] as String?,
        ),
      );
    }
    if (library.path != bundled.path) await library.copy(bundled.path);
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: 'duckdb',
        linkMode: DynamicLoadingBundled(),
        file: bundled.uri,
      ),
    );
  });
}
