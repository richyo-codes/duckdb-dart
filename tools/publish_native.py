#!/usr/bin/env python3
"""Validate all mobile assets and upload a new public release; never overwrite."""
import argparse
import hashlib
import json
import os
import re
from pathlib import Path
import subprocess
import tarfile

from build_native import CONFIG, MOBILE_TARGETS
from validate_native import validate_library


def validate(directory):
    files = []
    pins = {}
    for target in MOBILE_TARGETS:
        archive = directory / f'duckdb-{CONFIG["duckdb_version"]}-{target}.tar.gz'
        checksum = archive.with_name(archive.name + '.sha256')
        provenance = archive.with_name(archive.name + '.json')
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
        if checksum.read_text().strip() != f'{digest}  {archive.name}':
            raise ValueError(f'Checksum mismatch for {archive}')
        metadata = json.loads(provenance.read_text())
        expected = {'duckdb_commit': CONFIG['duckdb_commit'],
                    'duckdb_version': CONFIG['duckdb_version'], 'target': target,
                    'sha256': digest, 'release_tag': CONFIG['release_tag']}
        if metadata != expected:
            raise ValueError(f'Provenance mismatch for {archive}')
        library = 'libduckdb.so' if target.startswith('android-') else 'libduckdb.dylib'
        with tarfile.open(archive) as bundle:
            if sorted(bundle.getnames()) != ['THIRD_PARTY_NOTICES.md', library] or not all(
                    member.isfile() for member in bundle):
                raise ValueError(f'Unexpected archive contents for {target}')
            validate_library(bundle.extractfile(library).read(), target)
            if CONFIG['duckdb_commit'].encode() not in bundle.extractfile('THIRD_PARTY_NOTICES.md').read():
                raise ValueError(f'Outdated notices for {target}')
        pins[target] = digest
        files.extend([archive, checksum, provenance])
    return files, pins


def check_tag():
    tag = CONFIG['release_tag']
    version = re.escape(CONFIG['duckdb_version'])
    if not re.fullmatch(rf'native-{version}-r[1-9][0-9]*', tag):
        raise ValueError('Native release tag must identify the pinned DuckDB version.')
    if os.environ['GITHUB_REPOSITORY'] != CONFIG['repository']:
        raise ValueError('Update hook/native_config.json repository before publishing from a fork.')
    if os.environ.get('GITHUB_EVENT_NAME') != 'push' or os.environ.get('GITHUB_REF') != f'refs/tags/{tag}':
        raise ValueError('Only a push of the configured native tag can publish.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--check-tag', action='store_true')
    mode.add_argument('--directory', type=Path)
    args = parser.parse_args()
    check_tag()
    if args.check_tag:
        return
    files, pins = validate(args.directory)
    if 'GITHUB_OUTPUT' in os.environ:
        with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
            print(f'pins={json.dumps(pins)}', file=output)
    repository = CONFIG['repository']
    tag = CONFIG['release_tag']
    commit = subprocess.check_output(
        ['gh', 'api', f'repos/{repository}/commits/{tag}', '--jq', '.sha'], text=True).strip()
    if commit != os.environ['GITHUB_SHA']:
        raise ValueError('Native tag moved after the build started.')
    # gh release create fails if this release already exists; no --clobber.
    notes = args.directory / 'release-notes.txt'
    notes.write_text(f'DuckDB {CONFIG["duckdb_version"]}\n\n'
                     f'Upstream commit: {CONFIG["duckdb_commit"]}\n'
                     f'Packaging commit: {os.environ["GITHUB_SHA"]}\n\n'
                     'Android: arm64, x64 (NDK r30 LTS, API 21, 16 KB load alignment).\n'
                     'iOS: arm64 device; arm64 and x64 simulators (minimum iOS 13).\n'
                     'Desktop archives are downloaded directly from DuckDB.\n')
    subprocess.run(['gh', 'release', 'create', tag, '--repo', repository,
                    '--verify-tag', '--latest=false',
                    '--title', f'DuckDB native binaries {tag}',
                    '--notes-file', str(notes), *map(str, files)], check=True)


if __name__ == '__main__':
    main()
