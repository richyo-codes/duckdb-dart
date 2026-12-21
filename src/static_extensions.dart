import 'dart:io';

import 'package:path/path.dart' as p;

const defaultStaticExtensions = ['core_functions', 'parquet', 'json', 'icu'];

String _name(Object? value) {
  if (value is! String ||
      !RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(value) ||
      const {'none', 'jemalloc'}.contains(value)) {
    throw FormatException('Invalid DuckDB extension name: $value');
  }
  return value;
}

class StaticExtensions {
  final List<String> builtins;
  final Map<String, Directory> external;

  const StaticExtensions._(this.builtins, this.external);

  static const defaults = StaticExtensions._(defaultStaticExtensions, {});

  static StaticExtensions? parse({
    required Object? names,
    required Object? sources,
    required Object? mode,
    required Object? libraryPath,
    required Uri? Function(String) baseUri,
  }) {
    if (names == null && sources == null) return null;
    if (libraryPath != null ||
        (mode != null && mode != 'source' && mode != 'auto')) {
      throw const FormatException(
        'Static extensions require native_build: source or auto without library_path.',
      );
    }
    if (names != null && names is! List) {
      throw const FormatException(
        'static_extensions must be a list of extension names.',
      );
    }
    if (sources != null && sources is! Map) {
      throw const FormatException(
        'external_extensions must map names to local source directories.',
      );
    }
    final selected = names is List
        ? names.map(_name).toSet()
        : defaultStaticExtensions.toSet();
    final external = <String, Directory>{};
    if (sources is Map) {
      for (final entry in sources.entries) {
        final name = _name(entry.key);
        final path = entry.value;
        if (path is! String || path.trim().isEmpty) {
          throw FormatException('Expected a local source path for $name.');
        }
        final base = p.isAbsolute(path) ? null : baseUri(name);
        if (!p.isAbsolute(path) && (base == null || base.scheme != 'file')) {
          throw FormatException('Missing package directory for $name.');
        }
        final absolute = p.normalize(
          base == null ? path : p.join(base.resolve('.').toFilePath(), path),
        );
        if (absolute.contains(RegExp(r'[;\r\n]')) || absolute.contains(']]')) {
          throw FormatException('Unsupported CMake path for $name: $absolute');
        }
        if (!File(p.join(absolute, 'CMakeLists.txt')).existsSync()) {
          throw ArgumentError(
            'Expected $name sources with CMakeLists.txt in $absolute',
          );
        }
        external[name] = Directory(absolute);
        selected.remove(name);
      }
    }
    if (selected.isEmpty && external.isEmpty) {
      throw const FormatException('Select at least one static extension.');
    }
    return StaticExtensions._(selected.toList(), external);
  }

  Iterable<Uri> get dependencies sync* {
    for (final directory in external.values) {
      yield* _inputs(directory);
    }
  }

  Iterable<Uri> _inputs(Directory directory) sync* {
    final entries = directory.listSync(followLinks: false);
    // The SDK's directory hasher follows links and can fail on dangling
    // symlinks (for example .clang-format in an uninitialized submodule).
    // Still track individual inputs and child directories in that case.
    if (!entries.whereType<Link>().any(
      (link) =>
          FileSystemEntity.typeSync(link.path) == FileSystemEntityType.notFound,
    )) {
      yield directory.uri;
    }
    for (final entry in entries) {
      if (entry is Directory) {
        if (const {
          '.git',
          '.dart_tool',
          'build',
        }.contains(p.basename(entry.path))) {
          continue;
        }
        yield* _inputs(entry);
      } else if (entry is File || entry is Link) {
        yield entry.uri;
      }
    }
  }

  Future<List<String>> cmakeOptions(Directory output) async {
    var configPath = '';
    if (external.isNotEmpty) {
      final config = File(p.join(output.path, 'dart_extensions.cmake'));
      await config.writeAsString(
        [
          for (final entry in external.entries)
            'duckdb_extension_load(${entry.key} SOURCE_DIR [[${entry.value.path}]])\n',
        ].join(),
      );
      configPath = config.path;
    }
    final linked = [...builtins, ...external.keys];
    return [
      '-DDUCKDB_EXTENSION_CONFIGS=$configPath',
      '-DBUILD_EXTENSIONS=${builtins.join(';')}',
      '-DSTATICALLY_LINK_EXTENSIONS=${linked.join(';')}',
    ];
  }
}
