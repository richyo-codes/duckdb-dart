"""Generate the experimental v2 subset from the pinned DuckDB header."""
import hashlib
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
header = Path(sys.argv[1]).read_bytes()
if hashlib.sha256(header).hexdigest() != '29da1359d15bb473faf14ceb781a2a2259ac3749311f79516588b13006772278':
    raise SystemExit('Expected DuckDB 2.0.1 src/include/duckdb_v2.h')
(root / '.dart_tool').mkdir(exist_ok=True)
(root / '.dart_tool/duckdb_v2.h').write_bytes(header)
resource = subprocess.check_output(['clang', '-print-resource-dir'], text=True).strip()
subprocess.run(['dart', 'run', 'ffigen', '--config', 'ffi_v2.yaml',
                f'--compiler-opts=-I{resource}/include'], cwd=root, check=True)
