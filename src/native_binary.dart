import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';

class NativeBinaryUnavailable extends HttpException {
  NativeBinaryUnavailable(Uri uri)
    : super('Native release asset not found (HTTP 404).', uri: uri);
}

Future<File> obtainBinaryOrBuild({
  required Future<File> Function() binary,
  required Future<File> Function() source,
  required bool allowSourceFallback,
}) async {
  try {
    return await binary();
  } on NativeBinaryUnavailable catch (error) {
    if (!allowSourceFallback) rethrow;
    stderr.writeln('$error Building pinned DuckDB source instead.');
    return source();
  }
}

String binaryTarget(
  OS os,
  Architecture arch, {
  bool simulator = false,
  Object linuxLibc = 'glibc',
}) {
  if (os == OS.android && arch == Architecture.arm) {
    throw UnsupportedError(
      'DuckDB does not support 32-bit Android ARM. Build the APK or app '
      'bundle with --target-platform android-arm64,android-x64.',
    );
  }
  if (arch != Architecture.x64 && arch != Architecture.arm64) {
    throw UnsupportedError(
      'No DuckDB binary for $os/$arch. Supported architectures are x64 and arm64.',
    );
  }
  if (os == OS.iOS) {
    if (!simulator && arch != Architecture.arm64) {
      throw UnsupportedError('iOS devices require arm64.');
    }
    return 'ios-${simulator ? 'simulator-' : ''}${arch.name}';
  }
  if (os == OS.linux) {
    if (linuxLibc != 'glibc' && linuxLibc != 'musl') {
      throw ArgumentError.value(linuxLibc, 'linux_libc', 'Use glibc or musl.');
    }
    return 'linux-${arch.name}${linuxLibc == 'musl' ? '-musl' : ''}';
  }
  if (os == OS.android || os == OS.macOS || os == OS.windows) {
    return '${os.name}-${arch.name}';
  }
  throw UnsupportedError('No DuckDB binary for $os.');
}

Future<List<int>> download(
  Uri uri, {
  Duration responseTimeout = const Duration(minutes: 2),
  Duration retryDelay = const Duration(seconds: 1),
}) async {
  const attempts = 3;
  for (var attempt = 1; ; attempt++) {
    try {
      return await _downloadOnce(uri, responseTimeout);
    } catch (error) {
      final transient =
          error is TimeoutException ||
          error is SocketException ||
          error is _TemporaryHttpError;
      if (!transient || attempt == attempts) rethrow;
      stderr.writeln(
        'DuckDB download from ${uri.host} failed (${error.runtimeType}). '
        'Retrying attempt ${attempt + 1} of $attempts.',
      );
      await Future<void>.delayed(retryDelay * attempt);
    }
  }
}

class _TemporaryHttpError extends HttpException {
  _TemporaryHttpError(int status, Uri uri) : super('HTTP $status', uri: uri);
}

Future<List<int>> _downloadOnce(Uri uri, Duration responseTimeout) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  client.findProxy = HttpClient.findProxyFromEnvironment;
  try {
    final response = await (await client.getUrl(
      uri,
    )).close().timeout(responseTimeout);
    if (response.statusCode == HttpStatus.notFound) {
      throw NativeBinaryUnavailable(uri);
    }
    if (const {408, 500, 502, 503, 504}.contains(response.statusCode)) {
      throw _TemporaryHttpError(response.statusCode, uri);
    }
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'HTTP ${response.statusCode}. The native release may not be published yet. '
        'Use native_build: source or library_path to supply a local build.',
        uri: uri,
      );
    }
    return await response
        .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk))
        .timeout(const Duration(minutes: 5));
  } finally {
    client.close(force: true);
  }
}

Future<File> obtainBinary({
  required Map<String, dynamic> config,
  required String target,
  required File output,
  required Directory cache,
  String? repository,
  String? tag,
  Future<List<int>> Function(Uri) fetch = download,
}) async {
  final desktop = (config['desktop'] as Map)[target] as Map?;
  final version = config['duckdb_version'] as String;
  final filename = 'duckdb-$version-$target.tar.gz';
  final Uri url;
  final String? pin;
  if (desktop != null) {
    url = Uri.parse(desktop['url'] as String);
    pin = desktop['sha256'] as String;
  } else {
    final repo = repository ?? config['repository'] as String;
    if (!RegExp(
      r'^[A-Za-z0-9_-][A-Za-z0-9_.-]*/[A-Za-z0-9_-][A-Za-z0-9_.-]*$',
    ).hasMatch(repo)) {
      throw ArgumentError.value(
        repo,
        'binary_repository',
        'Expected owner/repository.',
      );
    }
    final release = tag ?? config['release_tag'] as String;
    if (!RegExp(
      '^native-${RegExp.escape(version)}'
      r'-r[1-9][0-9]*$',
    ).hasMatch(release)) {
      throw ArgumentError.value(
        release,
        'prebuilt_native_tag',
        'Expected native-$version-rN.',
      );
    }
    url = Uri.parse(
      'https://github.com/$repo/releases/download/$release/$filename',
    );
    final mobile = config['mobile'] as Map?;
    final pins = mobile?[release] as Map?;
    pin = pins?[target] as String?;
  }

  // Keep revisions, mirrors and trust sources separate. Only the compressed
  // archive is shared. Each build extracts verified bytes into its own output.
  final key = sha256.convert(utf8.encode('$url|${pin ?? "sidecar"}'));
  final entry = Directory('${cache.path}/$key');
  final archive = File('${entry.path}/archive.tar.gz');
  final hit = await archive.exists();
  final String expected;
  if (pin != null) {
    expected = pin;
  } else if (hit) {
    expected = await File('${entry.path}/sha256').readAsString();
  } else {
    final checksum = utf8.decode(await fetch(Uri.parse('$url.sha256'))).trim();
    expected = checksum.split(' ').first;
    if (checksum != '$expected  $filename') {
      throw const FormatException('Invalid DuckDB checksum filename.');
    }
  }
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(expected)) {
    throw const FormatException('Invalid SHA-256 in native binary manifest.');
  }
  final bytes = hit ? await archive.readAsBytes() : await fetch(url);
  verifyDigest(bytes, expected);
  final contents = extractLibrary(bytes, output.uri.pathSegments.last);
  if (!hit) {
    await cache.create(recursive: true);
    final staging = await cache.createTemp('download-');
    try {
      await File('${staging.path}/archive.tar.gz').writeAsBytes(bytes);
      await File('${staging.path}/sha256').writeAsString(expected);
      try {
        await staging.rename(entry.path);
      } on FileSystemException {
        // A concurrent build can win the rename on the same filesystem.
        if (!await archive.exists()) rethrow;
        verifyDigest(await archive.readAsBytes(), expected);
      }
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }
  return output.writeAsBytes(contents, flush: true);
}

void verifyDigest(List<int> bytes, String expected) {
  if (sha256.convert(bytes).toString() != expected) {
    throw const FormatException(
      'DuckDB archive SHA-256 mismatch. Refusing to bundle it.',
    );
  }
}

List<int> extractLibrary(List<int> bytes, String libraryName) {
  final archive = TarDecoder().decodeBytes(
    const GZipDecoder().decodeBytes(bytes),
  );
  final files = archive.files.where(
    (file) => file.name == libraryName && file.isFile && !file.isSymbolicLink,
  );
  if (files.length != 1) {
    throw FormatException(
      'Expected exactly one $libraryName in DuckDB archive.',
    );
  }
  return files.single.content;
}
