#!/usr/bin/env bash
# Apply the full patch series to a pristine engine checkout and run every host
# regression. No cross toolchain, no console and no game data are needed.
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

# The applied tree must be exactly what the repository documents.
bash "$engine/ps5/test-startup.sh"
bash "$engine/ps5/test-controller.sh"
grep -Fq 'ps5EnterGameDirectory("/app0/fallout2/")' "$engine/src/win32.cc"

# App identity: neutral name, no "core test" wording anywhere in the staged tree.
python3 - "$engine/ps5/sce_sys/param.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    param = json.load(handle)
name = param["localizedParameters"]["en-US"]["titleName"]
assert name == "Fallout 2 CE (PS5)", name
assert param["titleId"] == "PPSA99742"
assert param["contentId"] == "UP9000-PPSA99742_00-FALLOUT2CEPS5000"
PY
if grep -rIq 'core test' "$engine/ps5"; then
    echo 'stale "core test" wording in the generated ps5 tree' >&2
    exit 1
fi

# The launcher icon must be the original artwork, identical to the generator.
python3 "$root/tools/make-icon.py" --check "$engine/ps5/sce_sys/icon0.png"
python3 - "$engine/ps5/sce_sys/icon0.png" <<'PY'
from pathlib import Path
import struct
import sys

data = Path(sys.argv[1]).read_bytes()
assert data[:8] == b"\x89PNG\r\n\x1a\n"
assert data[12:16] == b"IHDR"
assert struct.unpack_from(">II", data, 16) == (512, 512)
assert data[24:26] == b"\x08\x02", "expected 8-bit RGB"
PY

# Nothing machine-specific may reach the generated tree.
if grep -rIq -E '\$HOME/\.hermes|ps5-dev/vulkan-study|/home/[a-z]' "$engine/ps5/README.md"; then
    echo 'local path leaked into ps5/README.md' >&2
    exit 1
fi

bash "$root/tools/privacy-check.sh"
echo 'port preparation, identity, icon and privacy checks passed'
