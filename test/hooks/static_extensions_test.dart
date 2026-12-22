import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../hook/build.dart' as hook;
import '../../src/static_extensions.dart';

void main() {
  late Directory dir;
  late Directory plugin;
  late File cmake;
  late File code;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('duckdb extension test ');
    plugin = await Directory(p.join(dir.path, 'my demo')).create();
    cmake = await File(p.join(plugin.path, 'CMakeLists.txt')).create();
    code = await File(
      p.join(plugin.path, 'src', 'demo.cpp'),
    ).create(recursive: true);
  });
  tearDown(() => dir.delete(recursive: true));

  StaticExtensions? parse({
    Object? names,
    Object? sources,
    String? mode,
    String? libraryPath,
  }) => StaticExtensions.parse(
    names: names,
    sources: sources,
    mode: mode,
    libraryPath: libraryPath,
    baseUri: (name) => dir.uri,
  );

  test(
    'native asset hook packages the custom library and tracks local sources',
    () async {
      final config =
          jsonDecode(await File('src/native_config.json').readAsString())
              as Map;
      var configured = false;
      Future<String> run(String command, List<String> args) async {
        if (args.contains('rev-parse')) {
          return config['duckdb_commit'] as String;
        }
        if (args.contains('-S')) {
          expect(
            args,
            contains('-DSTATICALLY_LINK_EXTENSIONS=core_functions;demo'),
          );
          final option = args.singleWhere(
            (arg) => arg.startsWith('-DDUCKDB_EXTENSION_CONFIGS='),
          );
          expect(
            await File(option.split('=').last).readAsString(),
            contains(plugin.path),
          );
          configured = true;
        }
        if (args.contains('--build')) {
          final so = File(p.join(args[1], 'src', 'libduckdb.so'));
          await so.parent.create(recursive: true);
          await so.writeAsString('custom');
        }
        return '';
      }

      await testBuildHook(
        mainMethod: (args) => hook.buildDuckDb(args, run: run),
        extensions: [
          CodeAssetExtension(
            targetArchitecture: Architecture.x64,
            targetOS: OS.linux,
            linkModePreference: LinkModePreference.dynamic,
          ),
        ],
        userDefines: PackageUserDefines(
          workspacePubspec: PackageUserDefinesSource(
            basePath: dir.uri.resolve('pubspec.yaml'),
            defines: {
              'static_extensions': ['core_functions'],
              'external_extensions': {'demo': 'my demo'},
            },
          ),
        ),
        check: (input, output) async {
          expect(configured, isTrue);
          expect(output.dependencies, containsAll([code.uri, cmake.uri]));
          final asset = output.assets.code.single;
          expect(asset.id, 'package:dart_duckdb2/duckdb');
          expect(await File.fromUri(asset.file!).readAsString(), 'custom');
        },
      );
    },
    skip: Abi.current() != Abi.linuxX64,
  );
  test('no defines preserve ordinary resolution and source defaults', () async {
    expect(parse(), isNull);
    expect(parse(mode: 'system'), isNull);
    expect(await StaticExtensions.defaults.cmakeOptions(dir), [
      '-DDUCKDB_EXTENSION_CONFIGS=',
      '-DBUILD_EXTENSIONS=core_functions;parquet;json;icu',
      '-DSTATICALLY_LINK_EXTENSIONS=core_functions;parquet;json;icu',
    ]);
  });

  test(
    'external sources augment default static extensions and track changes',
    () async {
      final extensions = parse(sources: {'demo': 'my demo'}, mode: 'auto')!;
      expect(
        extensions.dependencies,
        containsAll([plugin.uri, cmake.uri, code.uri]),
      );
      final options = await extensions.cmakeOptions(dir);
      expect(
        options.last,
        '-DSTATICALLY_LINK_EXTENSIONS=core_functions;parquet;json;icu;demo',
      );
      final config = File(options.first.split('=').last);
      expect(
        await config.readAsString(),
        'duckdb_extension_load(demo SOURCE_DIR [[${plugin.path}]])\n',
      );
    },
  );

  test(
    'a dangling checkout link does not prevent tracking demo sources',
    () async {
      final link = Link(p.join(plugin.path, '.clang-format'));
      await link.create('duckdb/.clang-format');
      final inputs = parse(sources: {'demo': 'my demo'})!.dependencies.toList();
      expect(inputs, isNot(contains(plugin.uri)));
      expect(
        inputs,
        containsAll([link.uri, cmake.uri, code.parent.uri, code.uri]),
      );
    },
    skip: Platform.isWindows,
  );

  test(
    'local source wins over a matching built-in name and explicit list replaces defaults',
    () async {
      final extensions = parse(
        names: ['core_functions', 'json', 'json'],
        sources: {'json': plugin.path},
        mode: 'source',
      )!;
      final options = await extensions.cmakeOptions(dir);
      expect(options, contains('-DBUILD_EXTENSIONS=core_functions'));
      expect(options.last, '-DSTATICALLY_LINK_EXTENSIONS=core_functions;json');
      final builtinOnly = parse(names: ['core_functions', 'json'])!;
      expect(await builtinOnly.cmakeOptions(dir), [
        '-DDUCKDB_EXTENSION_CONFIGS=',
        '-DBUILD_EXTENSIONS=core_functions;json',
        '-DSTATICALLY_LINK_EXTENSIONS=core_functions;json',
      ]);
    },
  );

  test('a core-only source build excludes every optional default', () async {
    final minimal = parse(names: ['core_functions'], mode: 'source')!;
    expect(await minimal.cmakeOptions(dir), [
      '-DDUCKDB_EXTENSION_CONFIGS=',
      '-DBUILD_EXTENSIONS=core_functions',
      '-DSTATICALLY_LINK_EXTENSIONS=core_functions',
    ]);
    expect(minimal.dependencies, isEmpty);
    expect(StaticExtensions.defaults.builtins, [
      'core_functions',
      'parquet',
      'json',
      'icu',
    ]);
  });

  test('invalid settings fail before native tools or downloads', () {
    for (final mode in ['binary', 'system']) {
      expect(() => parse(names: ['json'], mode: mode), throwsFormatException);
    }
    expect(
      () => parse(sources: {'demo': 'my demo'}, libraryPath: '/lib.so'),
      throwsFormatException,
    );
    for (final input in <Object>[
      'json',
      [],
      [1],
      ['a;b'],
      ['../test'],
      ['none'],
      ['jemalloc'],
    ]) {
      expect(() => parse(names: input), throwsFormatException);
    }
    for (final input in <Object>[
      'demo',
      {'demo': 3},
      {'demo': ''},
      {'demo)\nmessage(': 'x'},
      {'demo': 'bad;path'},
    ]) {
      expect(() => parse(sources: input), throwsFormatException);
    }
    expect(() => parse(sources: {'demo': 'missing'}), throwsArgumentError);
  });
}
