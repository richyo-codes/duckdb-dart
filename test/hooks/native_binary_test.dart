import 'dart:io';

import 'package:archive/archive.dart';
import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import '../../src/native_binary.dart';

void main() {
  group('mobile archive cache', () {
    late Directory root;
    late Directory cache;
    late Map<String, dynamic> config;
    final archive = Archive()
      ..addFile(ArchiveFile('libduckdb.so', 3, [1, 2, 3]));
    final bytes = const GZipEncoder().encode(TarEncoder().encode(archive));
    final digest = sha256.convert(bytes).toString();
    const tag = 'native-v2.0.1-r1';
    const target = 'android-arm64';
    final requests = <Uri>[];
    Future<List<int>> fetch(Uri url) async {
      requests.add(url);
      if (url.path.endsWith('.sha256')) {
        return '$digest  duckdb-v2.0.1-$target.tar.gz\n'.codeUnits;
      }
      return bytes;
    }

    Future<File> obtain({
      String? revision,
      String? mirror,
      String build = 'out',
    }) async {
      final output = File('${root.path}/$build/libduckdb.so');
      await output.parent.create(recursive: true);
      return obtainBinary(
        config: config,
        target: target,
        output: output,
        cache: cache,
        tag: revision,
        repository: mirror,
        fetch: fetch,
      );
    }

    setUp(() async {
      root = await Directory.systemTemp.createTemp('duckdb-test-');
      cache = Directory('${root.path}/cache');
      requests.clear();
      config = {
        'desktop': {},
        'repository': 'owner/repo',
        'release_tag': tag,
        'duckdb_version': 'v2.0.1',
        'mobile': {
          tag: {target: digest},
        },
      };
    });
    tearDown(() => root.delete(recursive: true));

    test('uses pinned digest and rejects cache tampering offline', () async {
      await obtain();
      expect(
        requests.single.path,
        endsWith('/$tag/duckdb-v2.0.1-$target.tar.gz'),
      );
      expect(await (await obtain()).readAsBytes(), [1, 2, 3]);
      final entry = await cache.list().single;
      await File('${entry.path}/archive.tar.gz').writeAsBytes([0]);
      await expectLater(obtain(), throwsFormatException);
      expect(requests, hasLength(1));
    });

    test(
      'compatible overrides cache their checksum separately by mirror',
      () async {
        const revision = 'native-v2.0.1-r2';
        await obtain(revision: revision);
        await obtain(revision: revision);
        expect(requests, hasLength(2));
        expect(requests.first.path, contains('/$revision/'));
        await obtain(revision: revision, mirror: 'other/repo');
        expect(requests, hasLength(4));
        expect(requests.last.path, startsWith('/other/repo/'));
      },
    );

    test('rejects invalid versions and paths before download', () async {
      for (final revision in [
        'native-v2.1.0-r1',
        '$tag/../bad',
        'native-v2.0.1-r0',
      ]) {
        await expectLater(obtain(revision: revision), throwsArgumentError);
      }
      await expectLater(obtain(mirror: '../repo'), throwsArgumentError);
      expect(requests, isEmpty);
    });

    test('concurrent builds share one complete entry', () async {
      final outputs = await Future.wait([
        obtain(build: 'a'),
        obtain(build: 'b'),
      ]);
      for (final output in outputs) {
        expect(await output.readAsBytes(), [1, 2, 3]);
      }
      expect(await cache.list().length, 1);
    });
  });
  test('auto prefers binary and builds only when release is missing', () async {
    var builds = 0;
    Future<File> source() async {
      builds++;
      return File('compiled');
    }

    final binary = await obtainBinaryOrBuild(
      binary: () async => File('downloaded'),
      source: source,
      allowSourceFallback: true,
    );
    expect(binary.path, 'downloaded');
    expect(builds, 0);
    final compiled = await obtainBinaryOrBuild(
      binary: () async => throw NativeBinaryUnavailable(
        Uri.parse('https://example.invalid/release'),
      ),
      source: source,
      allowSourceFallback: true,
    );
    expect(compiled.path, 'compiled');
    expect(builds, 1);
  });
  test(
    'strict binary and integrity or transport errors never compile',
    () async {
      var builds = 0;
      for (final error in [
        NativeBinaryUnavailable(Uri.parse('https://example.invalid/release')),
        const FormatException('bad checksum'),
        const HttpException('HTTP 503'),
        const SocketException('offline'),
      ]) {
        for (final auto in [false, true]) {
          if (auto && error is NativeBinaryUnavailable) continue;
          await expectLater(
            obtainBinaryOrBuild(
              binary: () async => throw error,
              source: () async {
                builds++;
                return File('compiled');
              },
              allowSourceFallback: auto,
            ),
            throwsA(same(error)),
          );
        }
      }
      expect(builds, 0);
    },
  );
  test('retries a stalled response and a temporary gateway error', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requests = 0;
    server.listen((request) async {
      requests++;
      if (requests == 1) return;
      if (requests == 2) {
        request.response.statusCode = HttpStatus.badGateway;
      } else {
        request.response.add([1, 2, 3]);
      }
      await request.response.close();
    });
    final bytes = await download(
      Uri.parse('http://127.0.0.1:${server.port}/archive'),
      responseTimeout: const Duration(seconds: 1),
      retryDelay: Duration.zero,
    );
    expect(requests, 3);
    expect(bytes, [1, 2, 3]);
  });

  test(
    'HTTP 404 is classified as unavailable but server errors are not',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.statusCode = int.parse(request.uri.path.substring(1));
        await request.response.close();
      });
      for (final status in [404, 403, 500]) {
        requests = 0;
        await expectLater(
          download(
            Uri.parse('http://127.0.0.1:${server.port}/$status'),
            retryDelay: Duration.zero,
          ),
          throwsA(
            status == 404
                ? isA<NativeBinaryUnavailable>()
                : isA<HttpException>().having(
                    (e) => e is NativeBinaryUnavailable,
                    'missing release',
                    false,
                  ),
          ),
        );
        expect(requests, status == 500 ? 3 : 1);
      }
    },
  );
  test(
    'selects target architecture, libc and iOS SDK independently of host',
    () {
      expect(binaryTarget(OS.linux, Architecture.arm64), 'linux-arm64');
      expect(
        binaryTarget(OS.linux, Architecture.x64, linuxLibc: 'musl'),
        'linux-x64-musl',
      );
      expect(binaryTarget(OS.iOS, Architecture.arm64), 'ios-arm64');
      expect(
        binaryTarget(OS.iOS, Architecture.arm64, simulator: true),
        'ios-simulator-arm64',
      );
      expect(
        binaryTarget(OS.iOS, Architecture.x64, simulator: true),
        'ios-simulator-x64',
      );
      expect(binaryTarget(OS.android, Architecture.x64), 'android-x64');
      expect(binaryTarget(OS.macOS, Architecture.arm64), 'macos-arm64');
      expect(binaryTarget(OS.windows, Architecture.x64), 'windows-x64');
      expect(
        () => binaryTarget(OS.android, Architecture.arm),
        throwsA(
          isA<UnsupportedError>().having(
            (error) => error.message,
            'message',
            contains('--target-platform android-arm64,android-x64'),
          ),
        ),
      );
      expect(
        () => binaryTarget(OS.iOS, Architecture.x64),
        throwsUnsupportedError,
      );
      expect(
        () => binaryTarget(OS.linux, Architecture.x64, linuxLibc: 'unknown'),
        throwsArgumentError,
      );
    },
  );

  test('rejects corrupted binaries before extraction', () {
    final bytes = [1, 2, 3];
    verifyDigest(bytes, sha256.convert(bytes).toString());
    expect(
      () => verifyDigest([1, 2, 4], sha256.convert(bytes).toString()),
      throwsFormatException,
    );
  });

  test('extracts only the expected library and rejects missing entries', () {
    final archive = Archive()
      ..addFile(ArchiveFile('libduckdb.so', 3, [1, 2, 3]))
      ..addFile(ArchiveFile('../outside', 1, [4]));
    final bytes = const GZipEncoder().encode(TarEncoder().encode(archive));
    expect(extractLibrary(bytes, 'libduckdb.so'), [1, 2, 3]);
    expect(() => extractLibrary(bytes, 'duckdb.dll'), throwsFormatException);
  });
}
