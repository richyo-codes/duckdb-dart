"""Build a clean Flutter consumer with the public, pinned mobile binaries."""
import argparse
import json
from pathlib import Path
import subprocess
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


def check_ios(app):
    subprocess.run(['flutter', 'build', 'ios', '--release', '--no-codesign'],
                   cwd=app, check=True)
    frameworks = app / 'build/ios/iphoneos/Runner.app/Frameworks'
    libraries = list(frameworks.glob('*duckdb*.framework/*duckdb*'))
    if not any(path.is_file() for path in libraries):
        raise RuntimeError(f'Missing DuckDB framework in {list(frameworks.iterdir())}')

    subprocess.run(['flutter', 'pub', 'add', 'dev:integration_test:{sdk: flutter}'],
                   cwd=app, check=True)
    # Create our own simulator so local runs never change a developer's device.
    simulator = subprocess.check_output([
        'xcrun', 'simctl', 'create', 'DuckDB Smoke', 'com.apple.CoreSimulator.SimDeviceType.iPhone-16',
    ], text=True).strip()
    try:
        subprocess.run(['xcrun', 'simctl', 'boot', simulator], check=True)
        subprocess.run(['xcrun', 'simctl', 'bootstatus', simulator, '-b'], check=True, timeout=300)
        subprocess.run(['flutter', 'test', '--no-pub', '-d', simulator,
                        'integration_test/query_test.dart'], cwd=app, check=True, timeout=900)
    finally:
        subprocess.run(['xcrun', 'simctl', 'delete', simulator], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('platform', choices=['android', 'ios'])
    platform = parser.parse_args().platform
    version = json.loads((ROOT / 'hook/native_config.json').read_text())['duckdb_version']
    with tempfile.TemporaryDirectory(prefix='duckdb-mobile-') as tmp:
        app = Path(tmp)
        subprocess.run(['flutter', 'create', '--empty', '--no-pub', '--platforms', platform,
                        '--project-name', 'duckdb_mobile_smoke', tmp], check=True)
        spec = app / 'pubspec.yaml'
        spec.write_text(spec.read_text().replace(
            '\ndependencies:\n', f'\ndependencies:\n  dart_duckdb2:\n    path: {json.dumps(str(ROOT))}\n', 1
        ))
        (app / 'lib/query.dart').write_text((ROOT / 'tools/native_smoke.dart').read_text())
        (app / 'lib/main.dart').write_text("""import 'package:flutter/widgets.dart';
import 'query.dart' as query;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await query.main();
  runApp(const Center(child: Text('Query passed', textDirection: TextDirection.ltr)));
}
""")
        (app / 'integration_test').mkdir(exist_ok=True)
        (app / 'integration_test/query_test.dart').write_text(f"""
import 'package:dart_duckdb2/dart_duckdb2.dart';
import 'package:duckdb_mobile_smoke/query.dart' as query;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {{
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Bundled DuckDB opens and queries a database', (tester) async {{
    await query.main();
    expect(duckdb.version, '{version}');
  }});
}}
""")
        if platform == 'android':
            check_android(app)
        else:
            check_ios(app)


if __name__ == '__main__':
    main()
