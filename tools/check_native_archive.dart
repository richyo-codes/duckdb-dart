// Exercise the consumer's download and cache path against a CI-built archive.
// The runner can verify cross-compiled libraries without loading them.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../hook/native_binary.dart';

Future<void> main(List<String> args) async {
  if (args.length != 3) {
    throw ArgumentError(
      'Expected target, archive directory and library directory.',
    );
  }
  final [target, dist, build] = args;
  final config =
      jsonDecode(await File('hook/native_config.json').readAsString())
          as Map<String, dynamic>;
  // A manual rebuild may have different bytes than an already pinned release.
  // Check this build's own sidecar before a new pin exists.
  config.remove('mobile');
  final base = Uri.parse(
    'https://github.com/${config['repository']}/releases/download/${config['release_tag']}/',
  );
  final library = target.startsWith('android-')
      ? 'libduckdb.so'
      : 'libduckdb.dylib';
  final original = await sha256.bind(File('$build/$library').openRead()).first;
  final temp = await Directory.systemTemp.createTemp('duckdb-archive-');
  try {
    for (final offline in [false, true]) {
      final output = File('${temp.path}/$library');
      await obtainBinary(
        config: config,
        target: target,
        output: output,
        cache: Directory('${temp.path}/cache'),
        fetch: (uri) {
          if (offline || uri.resolve('.') != base) {
            throw StateError('Unexpected archive request for $target at $uri');
          }
          return File('$dist/${uri.pathSegments.last}').readAsBytes();
        },
      );
      if (await sha256.bind(output.openRead()).first != original) {
        throw StateError('Extracted $target library differs from the build.');
      }
      await output.delete();
    }
    stdout.writeln('Verified $target archive and offline cache.');
  } finally {
    await temp.delete(recursive: true);
  }
}
