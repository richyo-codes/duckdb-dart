"""Verify a hosted package against Git before announcing it on GitHub."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import subprocess
import tarfile
import time
from urllib.error import HTTPError
from urllib.request import urlopen

PACKAGE = 'dart_duckdb2'
REPO = 'richyo-codes/duckdb-dart'


def git(*args):
    return subprocess.check_output(['git', *args])


def notes(version, changelog):
    sections = re.split(r'^## (.+)$', changelog, flags=re.M)
    headings = sections[1::2]
    if headings.count(version) != 1:
        raise ValueError(f'Expected one changelog heading for {version}')
    body = sections[2::2][headings.index(version)].strip()
    if not body:
        raise ValueError('Empty release notes')
    return f'[{PACKAGE} {version} on pub.dev](https://pub.dev/packages/{PACKAGE}/versions/{version})\n\n{body}\n'


def verify_archive(data, digest, commit):
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError('pub.dev archive digest mismatch')
    # Compare Git blobs directly, without extracting untrusted paths to disk.
    entries = git('ls-tree', '-rz', commit).split(b'\0')
    tree = {}
    for entry in filter(None, entries):
        meta, path = entry.split(b'\t', 1)
        if meta.startswith(b'100'):
            tree[path.decode()] = meta.split()[2].decode()
    required = {p for p in tree if p.startswith(('lib/', 'hook/', 'src/'))}
    required.update({'pubspec.yaml', 'LICENSE', 'CHANGELOG.md'})
    seen = set()
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as archive:
        for member in archive:
            if member.isdir():
                continue
            name = member.name
            if not member.isfile() or name in seen or name not in tree:
                raise ValueError(f'Unexpected archive entry: {name}')
            if archive.extractfile(member).read() != git('cat-file', 'blob', tree[name]):
                raise ValueError(f'Published file differs from commit: {name}')
            seen.add(name)
    if required - seen:
        raise ValueError(f'Missing package files: {sorted(required - seen)}')
    print(f'Checked {len(seen)} published files against {commit}')


def hosted(version, commit, expected=None):
    try:
        with urlopen(f'https://pub.dev/api/packages/{PACKAGE}/versions/{version}', timeout=30) as response:
            metadata = json.load(response)
    except HTTPError as error:
        if error.code == 404:
            return False
        raise
    digest = metadata['archive_sha256']
    if expected and digest != expected:
        raise ValueError('Published digest differs from the release record')
    with urlopen(f'https://pub.dev/api/archives/{PACKAGE}-{version}.tar.gz', timeout=60) as response:
        verify_archive(response.read(), digest, commit)
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['check', 'release'])
    args = parser.parse_args()
    if os.environ['GITHUB_REPOSITORY'] != REPO:
        raise ValueError('Unexpected release repository')
    ref = os.environ['GITHUB_REF']
    manual = ref == 'refs/heads/main'
    expected = None
    if manual:
        record = json.loads(Path('.github/dart-release.json').read_text())
        commit, expected = record['commit'], record['archive_sha256']
        if not re.fullmatch('[a-f0-9]{40}', commit) or not re.fullmatch('[a-f0-9]{64}', expected):
            raise ValueError('Invalid manual release record')
        git('merge-base', '--is-ancestor', commit, 'HEAD')
    else:
        commit = git('rev-parse', 'HEAD').decode().strip()
    spec = git('show', commit + ':pubspec.yaml').decode()
    version = re.search(r'^version: (\S+)$', spec, re.M)[1]
    tag = 'dart-v' + version
    if not re.fullmatch(r'\d+\.\d+\.\d+', version) or f'name: {PACKAGE}' not in spec.splitlines():
        raise ValueError('Expected a stable dart_duckdb2 release')
    if not manual and ref != 'refs/tags/' + tag:
        raise ValueError('Dart tag mismatch')
    body = notes(version, git('show', commit + ':CHANGELOG.md').decode())
    if args.action == 'check':
        published = hosted(version, commit, expected)
        if manual and not published:
            raise ValueError('Manual backfill requires a published version')
        with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
            print(f'published={str(published).lower()}', file=output)
        return
    for attempt in range(21):
        if hosted(version, commit, expected):
            break
        if attempt == 20:
            raise RuntimeError('Package not visible on pub.dev')
        time.sleep(30)
    # gh creates a missing tag only for a verified manual publication.
    remote = git('ls-remote', 'origin', f'refs/tags/{tag}', f'refs/tags/{tag}^{{}}').decode()
    refs = {refname: sha for sha, refname in (row.split() for row in remote.splitlines())}
    target = refs.get(f'refs/tags/{tag}^{{}}', refs.get(f'refs/tags/{tag}'))
    if target != commit and (target or not manual):
        raise ValueError('Missing or mismatched remote tag')
    existing = subprocess.check_output([
        'gh', 'release', 'list', '--repo', REPO, '--limit', '1000', '--json', 'tagName,isDraft',
    ])
    for release in json.loads(existing):
        if release['tagName'] == tag:
            if release['isDraft'] or not target:
                raise ValueError('Inspect existing release before proceeding')
            print(f'{tag} already released')
            return
    subprocess.run([
        'gh', 'release', 'create', tag, '--repo', REPO, '--target', commit,
        *(['--verify-tag'] if target else []), '--latest', '--title', f'{PACKAGE} {version}',
        '--notes-file', '-',
    ], input=body, text=True, check=True)


if __name__ == '__main__':
    main()
