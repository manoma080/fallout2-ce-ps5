#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 CLEAN_ENGINE_CHECKOUT" >&2; exit 2; }
engine=$(cd -- "$1" && pwd)
if "$root/tools/apply-port.sh" "$root"; then
    echo 'non-engine checkout was accepted' >&2
    exit 1
fi
"$root/tools/apply-port.sh" "$engine"
if "$root/tools/apply-port.sh" "$engine"; then
    echo 'modified checkout was accepted' >&2
    exit 1
fi
bash "$engine/ps5/test-startup.sh"
bash "$engine/ps5/test-controller.sh"
grep -Fq 'ps5EnterGameDirectory("/data/fallout2/")' "$engine/src/win32.cc"
python3 - "$engine/ps5/sce_sys/icon0.png" <<'PY'
from pathlib import Path
import struct
import sys

data = Path(sys.argv[1]).read_bytes()
assert data[:16] == b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR'
assert struct.unpack_from('>II', data, 16) == (512, 512)
PY
