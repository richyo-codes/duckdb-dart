import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import struct
import tarfile
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from build_native import CONFIG, MOBILE_TARGETS, ROOT
from publish_native import check_tag, validate
from pin_native import check_package_tag, public_pins, sync_pins
from validate_native import validate_library

def elf_fixture(alignment=16384, machine=183):
    data = bytearray(120)
    data[:6] = b"\x7fELF\x02\x01"
    struct.pack_into("<HH", data, 16, 3, machine)
    struct.pack_into("<Q", data, 32, 64)
    struct.pack_into("<HH", data, 54, 56, 1)
    struct.pack_into("<I", data, 64, 1)
    struct.pack_into("<Q", data, 112, alignment)
    return bytes(data)



class NativeReleaseTest(unittest.TestCase):
    def test_pub_hook_directory_contains_only_entrypoints(self):
        # The pub.dev server rejects helper files that pass a local dry run.
        hooks = ROOT / 'hook'
        files = {p.relative_to(hooks).as_posix() for p in hooks.rglob('*') if p.is_file()}
        self.assertIn('build.dart', files)
        self.assertFalse(files - {'build.dart', 'link.dart'}, files)

    def test_native_release_requires_matching_tag_push_and_repository(self):
        with patch.dict(os.environ, GITHUB_REF='refs/tags/' + CONFIG['release_tag'],
                        GITHUB_EVENT_NAME='push', GITHUB_REPOSITORY=CONFIG['repository']):
            check_tag()
            for key, value in [('GITHUB_EVENT_NAME', 'workflow_dispatch'),
                               ('GITHUB_REF', 'refs/tags/native-v0.0.0-r1'),
                               ('GITHUB_REPOSITORY', 'other/project')]:
                with patch.dict(os.environ, {key: value}), self.assertRaises(ValueError):
                    check_tag()

    def test_package_tag_is_independent_of_native_tag(self):
        version = next(line.split()[1] for line in (ROOT / 'pubspec.yaml').read_text().splitlines()
                       if line.startswith('version:'))
        with patch.dict(os.environ, GITHUB_REPOSITORY=CONFIG['repository'],
                        GITHUB_REF='refs/tags/dart-v' + version):
            check_package_tag()
            os.environ['GITHUB_REF'] = 'refs/tags/' + CONFIG['release_tag']
            with self.assertRaises(ValueError):
                check_package_tag()

    def test_pin_gate_requires_complete_unchanged_public_release(self):
        pins = dict.fromkeys(MOBILE_TARGETS, 'a' * 64)
        tag = CONFIG['release_tag']
        with tempfile.TemporaryDirectory() as temp, patch.dict(CONFIG, mobile={}), \
                patch('pin_native.public_pins', return_value=pins) as download:
            path = Path(temp) / 'config.json'
            with self.assertRaisesRegex(ValueError, 'Missing mobile pins'):
                sync_pins(True, path)
            download.assert_not_called()
            with patch.dict(os.environ, EXPECTED_NATIVE_PINS='{}'):
                with self.assertRaisesRegex(ValueError, 'differ from the CI build'):
                    sync_pins(False, path)
                self.assertFalse(path.exists())
            with patch.dict(os.environ, EXPECTED_NATIVE_PINS=json.dumps(pins)):
                sync_pins(False, path)
            CONFIG['mobile'] = json.loads(path.read_text())['mobile']
            self.assertEqual(CONFIG['mobile'][tag], pins)
            sync_pins(True, path)
            download.return_value = dict.fromkeys(MOBILE_TARGETS, 'b' * 64)
            for check in (True, False):
                with self.assertRaises(ValueError):
                    sync_pins(check, path)

    def test_rebuild_keeps_pins_for_compatible_overrides(self):
        pins = dict.fromkeys(MOBILE_TARGETS, 'a' * 64)
        rebuild = dict.fromkeys(MOBILE_TARGETS, 'b' * 64)
        mobile = {'native-v2.0.1-r1': pins, 'native-v2.0.0-r1': pins}
        with tempfile.TemporaryDirectory() as temp, patch.dict(
                CONFIG, mobile=mobile, duckdb_version='v2.0.1', release_tag='native-v2.0.1-r2'), \
                patch('pin_native.public_pins', return_value=rebuild):
            path = Path(temp) / 'config.json'
            sync_pins(False, path)
            self.assertEqual(json.loads(path.read_text())['mobile'], {
                'native-v2.0.1-r1': pins, 'native-v2.0.1-r2': rebuild})

    def test_complete_release_and_tampered_archive(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for target in MOBILE_TARGETS:
                archive = root / f'duckdb-{CONFIG["duckdb_version"]}-{target}.tar.gz'
                if target.startswith('android'):
                    name = 'libduckdb.so'
                    data = elf_fixture(machine=183 if target.endswith('arm64') else 62)
                else:
                    name = 'libduckdb.dylib'
                    cpu = 0x0100000C if target.endswith('arm64') else 0x01000007
                    platform = 7 if 'simulator' in target else 2
                    data = struct.pack('<8I', 0xFEEDFACF, cpu, 0, 6, 1, 24, 0, 0)
                    data += struct.pack('<6I', 0x32, 24, platform, 13 << 16, 0, 0)
                with tarfile.open(archive, 'w:gz') as bundle:
                    for member, content in [(name, data), ('THIRD_PARTY_NOTICES.md', CONFIG['duckdb_commit'].encode())]:
                        info = tarfile.TarInfo(member)
                        info.size = len(content)
                        bundle.addfile(info, io.BytesIO(content))
                digest = hashlib.sha256(archive.read_bytes()).hexdigest()
                archive.with_name(archive.name + '.sha256').write_text(f'{digest}  {archive.name}\n')
                archive.with_name(archive.name + '.json').write_text(json.dumps({
                    'duckdb_commit': CONFIG['duckdb_commit'],
                    'duckdb_version': CONFIG['duckdb_version'], 'target': target,
                    'sha256': digest, 'release_tag': CONFIG['release_tag']}))
            files, built = validate(root)
            self.assertEqual(len(files), len(MOBILE_TARGETS) * 3)

            def fetch(url, timeout):
                self.assertTrue(url.startswith(
                    f"https://github.com/{CONFIG['repository']}/releases/download/{CONFIG['release_tag']}/"))
                return (root / url.rsplit('/', 1)[1]).open('rb')

            with patch('pin_native.urlopen', side_effect=fetch), tempfile.TemporaryDirectory() as dest:
                pins = public_pins(Path(dest))
                self.assertEqual(pins, built)
                self.assertEqual(set(pins), set(MOBILE_TARGETS))
                self.assertEqual(pins[target], digest)
            archive.write_bytes(b'tampered')
            with self.assertRaisesRegex(ValueError, 'Checksum mismatch'):
                validate(root)

    def test_android_architecture_and_alignment(self):
        validate_library(elf_fixture(), 'android-arm64')
        with self.assertRaisesRegex(ValueError, 'architecture'):
            validate_library(elf_fixture(), 'android-x64')
        with self.assertRaisesRegex(ValueError, '16 KB'):
            validate_library(elf_fixture(4096), 'android-arm64')

    def test_ios_device_and_simulator_are_distinct(self):
        header = struct.pack('<8I', 0xFEEDFACF, 0x0100000C, 0, 6, 1, 24, 0, 0)
        data = header + struct.pack('<6I', 0x32, 24, 2, 13 << 16, 0, 0)
        validate_library(data, 'ios-arm64')
        with self.assertRaisesRegex(ValueError, 'SDK mismatch'):
            validate_library(data, 'ios-simulator-arm64')

    def test_incomplete_release_is_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaises(FileNotFoundError):
                validate(Path(temporary))

    def test_packaging_round_trip(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / 'libduckdb.so').write_bytes(elf_fixture())
            subprocess.run([sys.executable, 'tools/package_native.py',
                            '--target', 'android-arm64', '--library-dir', str(root),
                            '--output', str(root / 'dist')], check=True)
            archive = next((root / 'dist').glob('*.tar.gz'))
            with tarfile.open(archive) as bundle:
                self.assertEqual(bundle.getnames(), ['libduckdb.so', 'THIRD_PARTY_NOTICES.md'])
                notices = bundle.extractfile('THIRD_PARTY_NOTICES.md').read().decode()
                self.assertIn(CONFIG['duckdb_commit'], notices)
                self.assertIn('Stichting DuckDB Foundation', notices)
                self.assertIn('third_party/tdigest/NOTICES', notices)
                self.assertEqual(bundle.extractfile('libduckdb.so').read(), elf_fixture())


if __name__ == '__main__':
    unittest.main()
