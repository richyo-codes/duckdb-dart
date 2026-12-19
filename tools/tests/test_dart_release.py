import hashlib
import io
from pathlib import Path
import sys
import tarfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from dart_release import hosted, notes, verify_archive


class DartReleaseTest(unittest.TestCase):
    def test_notes_use_exact_heading(self):
        body = notes('2.1.0', '## 2.1.01\nwrong\n## 2.1.0\n- shipped\n## 2.0.0\nold')
        self.assertTrue(body.endswith('- shipped\n'))
        self.assertNotIn('wrong', body)
        for changelog in ('## 2.1.01\nwrong', '## 2.1.0\n', '## 2.1.0\nx\n## 2.1.0\ny'):
            with self.assertRaises(ValueError):
                notes('2.1.0', changelog)

    @patch('dart_release.urlopen')
    def test_only_version_404_means_unpublished(self, get):
        def error(status):
            exc = HTTPError('url', status, 'error', {}, io.BytesIO())
            self.addCleanup(exc.close)
            return exc

        get.side_effect = error(404)
        self.assertFalse(hosted('2.1.0', 'HEAD'))
        get.side_effect = error(503)
        with self.assertRaises(HTTPError):
            hosted('2.1.0', 'HEAD')
        get.side_effect = [io.BytesIO(b'{"archive_sha256":"hash"}'),
                           error(404)]
        with self.assertRaises(HTTPError):
            hosted('2.1.0', 'HEAD')

    @patch('dart_release.git')
    def test_archive_requires_matching_content_and_all_runtime_files(self, git):
        names = ['pubspec.yaml', 'LICENSE', 'CHANGELOG.md', 'src/native_config.json']
        tree = b"".join(f"100644 blob hash\t{name}\0".encode() for name in names)
        git.side_effect = lambda command, *args: tree if command == 'ls-tree' else b'ok'

        def check(paths, content=b'ok'):
            buffer = io.BytesIO()
            with tarfile.open(fileobj=buffer, mode='w:gz') as archive:
                for path in paths:
                    info = tarfile.TarInfo(path)
                    info.size = len(content)
                    archive.addfile(info, io.BytesIO(content))
            data = buffer.getvalue()
            verify_archive(data, hashlib.sha256(data).hexdigest(), 'HEAD')

        check(names)
        for paths in (names[:-1], names + ['extra'], names + names):
            with self.assertRaises(ValueError):
                check(paths)
        with self.assertRaisesRegex(ValueError, 'differs'):
            check(names, b'wrong')
        with self.assertRaisesRegex(ValueError, 'digest'):
            verify_archive(b'', 'invalid', 'HEAD')
