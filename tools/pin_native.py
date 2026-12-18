"""Pin or verify the public mobile release before publishing the Dart package."""
import argparse
import json
import os
from pathlib import Path
import re
from shutil import copyfileobj
from tempfile import TemporaryDirectory
from urllib.request import urlopen

from build_native import CONFIG, MOBILE_TARGETS, ROOT
from publish_native import validate


def check_package_tag():
    version = re.search(r'^version: (\S+)$', (ROOT / 'pubspec.yaml').read_text(), re.M)
    if os.environ['GITHUB_REPOSITORY'] != CONFIG['repository']:
        raise ValueError('Package repository mismatch.')
    if not version or os.environ['GITHUB_REF'] != f'refs/tags/dart-v{version[1]}':
        raise ValueError('Dart tag must match pubspec.yaml.')


def public_pins(directory):
    base = f"https://github.com/{CONFIG['repository']}/releases/download/{CONFIG['release_tag']}"
    for target in MOBILE_TARGETS:
        name = f"duckdb-{CONFIG['duckdb_version']}-{target}.tar.gz"
        for suffix in ('.sha256', '.json', ''):
            # Use the same anonymous URLs as the hook, including on GitHub Actions.
            with urlopen(f'{base}/{name}{suffix}', timeout=120) as source:
                with (directory / (name + suffix)).open('wb') as output:
                    copyfileobj(source, output)
    _, pins = validate(directory)
    return pins


def sync_pins(check, path=ROOT / 'hook/native_config.json'):
    tag = CONFIG['release_tag']
    recorded = CONFIG.get('mobile', {}).get(tag, {})
    if check and set(recorded) != set(MOBILE_TARGETS):
        raise ValueError(f'Missing mobile pins for {tag}. Run python3 tools/pin_native.py and commit them.')
    with TemporaryDirectory() as temp:
        pins = public_pins(Path(temp))
    expected = os.environ.get('EXPECTED_NATIVE_PINS')
    if expected is not None and pins != json.loads(expected):
        raise ValueError('Public archives differ from the CI build.')
    if check:
        if pins != recorded:
            raise ValueError(f'Public archives differ from committed pins for {tag}.')
    else:
        if recorded and pins != recorded:
            raise ValueError('Published binaries changed. Use a new release revision.')
        # Keep earlier rebuilds pinned for consumers selecting them explicitly.
        prefix = f"native-{CONFIG['duckdb_version']}-r"
        revisions = {key: value for key, value in CONFIG.get('mobile', {}).items()
                     if key.startswith(prefix)}
        revisions[tag] = pins
        config = dict(CONFIG, mobile=revisions)
        path.write_text(json.dumps(config, indent=2) + '\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='Compare with committed pins without writing.')
    parser.add_argument('--verify-tag', action='store_true', help='Require the matching GitHub package tag.')
    args = parser.parse_args()
    if args.verify_tag:
        check_package_tag()
    sync_pins(args.check)
