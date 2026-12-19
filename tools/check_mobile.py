"""Build a clean Flutter consumer with the public, pinned mobile binaries."""
import argparse
import json
from pathlib import Path
import plistlib
import subprocess
import time
import tempfile
from zipfile import ZipFile

from validate_native import validate_library

ROOT = Path(__file__).resolve().parents[1]


def check_android(app):
    subprocess.run([
        'flutter', 'build', 'appbundle', '--release',
        '--target-platform', 'android-arm64,android-x64',
    ], cwd=app, check=True)
    with ZipFile(app / 'build/app/outputs/bundle/release/app-release.aab') as bundle:
        for abi, target in [('arm64-v8a', 'android-arm64'), ('x86_64', 'android-x64')]:
            validate_library(bundle.read(f'base/lib/{abi}/libduckdb.so'), target)


def check_ios(app, version):
    subprocess.run(['flutter', 'build', 'ios', '--release', '--no-codesign'],
                   cwd=app, check=True)
    frameworks = app / 'build/ios/iphoneos/Runner.app/Frameworks'
    libraries = list(frameworks.glob('*duckdb*.framework/*duckdb*'))
    if not any(path.is_file() for path in libraries):
        raise RuntimeError(f'Missing DuckDB framework in {list(frameworks.iterdir())}')

    subprocess.run(['flutter', 'build', 'ios', '--simulator', '--debug'],
                   cwd=app, check=True)
    bundle = app / 'build/ios/iphonesimulator/Runner.app'
    app_id = plistlib.loads((bundle / 'Info.plist').read_bytes())['CFBundleIdentifier']
    # Create our own simulator so local runs never change a developer's device.
    simulator = subprocess.check_output([
        'xcrun', 'simctl', 'create', 'DuckDB Smoke', 'com.apple.CoreSimulator.SimDeviceType.iPhone-16',
    ], text=True).strip()
    try:
        subprocess.run(['xcrun', 'simctl', 'boot', simulator], check=True)
        subprocess.run(['xcrun', 'simctl', 'bootstatus', simulator, '-b'], check=True, timeout=300)
        subprocess.run(['xcrun', 'simctl', 'install', simulator, bundle], check=True)
        data = subprocess.check_output([
            'xcrun', 'simctl', 'get_app_container', simulator, app_id, 'data',
        ], text=True).strip()
        result = Path(data) / 'tmp/duckdb-result'
        subprocess.run(['xcrun', 'simctl', 'launch', simulator, app_id], check=True)
        for _ in range(120):
            if result.is_file():
                message = result.read_text()
                if message != version:
                    raise RuntimeError(f'Expected DuckDB {version}, got {message}')
                print(f'DuckDB {message}: SELECT 42 passed on iOS simulator')
                return
            time.sleep(1)
        subprocess.run(['xcrun', 'simctl', 'spawn', simulator, 'log', 'show',
                        '--last', '2m', '--predicate', 'process == "Runner"'], timeout=60)
        raise TimeoutError('No query result from the iOS simulator')
    finally:
        subprocess.run(['xcrun', 'simctl', 'delete', simulator], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('platform', choices=['android', 'ios'])
    platform = parser.parse_args().platform
    version = json.loads((ROOT / 'src/native_config.json').read_text())['duckdb_version']
    with tempfile.TemporaryDirectory(prefix='duckdb-mobile-') as tmp:
        app = Path(tmp)
        subprocess.run(['flutter', 'create', '--empty', '--no-pub', '--platforms', platform,
                        '--project-name', 'duckdb_mobile_smoke', tmp], check=True)
        spec = app / 'pubspec.yaml'
        spec.write_text(spec.read_text().replace(
            '\ndependencies:\n', f'\ndependencies:\n  dart_duckdb2:\n    path: {json.dumps(str(ROOT))}\n', 1
        ))
        (app / 'lib/query.dart').write_text((ROOT / 'tools/native_smoke.dart').read_text())
        (app / 'lib/main.dart').write_text("""import 'dart:io';
import 'package:dart_duckdb2/dart_duckdb2.dart';
import 'package:flutter/widgets.dart';
import 'query.dart' as query;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String result;
  try {
    await query.main();
    result = duckdb.version;
  } catch (error, stack) {
    result = '$error: $stack';
  }
  if (Platform.isIOS) {
    final path = '${Directory.systemTemp.path}/duckdb-result';
    await File('$path.tmp').writeAsString(result);
    await File('$path.tmp').rename(path);
  }
  if (result != duckdb.version) throw StateError(result);
  runApp(const Center(child: Text('Query passed', textDirection: TextDirection.ltr)));
}
""")
        if platform == 'android':
            check_android(app)
        else:
            check_ios(app, version)


if __name__ == '__main__':
    main()
