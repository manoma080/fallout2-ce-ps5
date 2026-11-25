#!/usr/bin/env bash
# Apply the full patch series to a pristine engine checkout and run every host
# regression. No cross toolchain, no console and no game data are needed.
#
# ps5/test-keyboard-link.sh needs the cross-linked PIE and therefore only runs
# after ps5/build.sh in the pinned image; it is not part of this host suite.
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
for test in test-startup test-storage test-data-elevation test-controller test-text-dialog \
            test-external-input test-display-override test-display-scale; do
    bash "$engine/ps5/$test.sh"
done
grep -Fq 'ps5::prepareStorage()' "$engine/src/win32.cc"
grep -Fq 'ps5InitializeStorage(storage.assetRoot.c_str(), storage.stateRoot.c_str())' "$engine/src/win32.cc"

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

# The launcher icon is user-supplied generated artwork: an exact 512x512 8-bit
# RGB PNG with a pinned SHA-256. The staging script pins the same digest and
# re-checks the copy it puts in the title, so the shipped icon is that file.
icon_sha256=7a6720c5ad6f08a641b9fd996682e438d59b15d73e8e0b7e9a8b9b262956edf4
python3 - "$engine/ps5/sce_sys/icon0.png" "$icon_sha256" <<'PY'
from pathlib import Path
import hashlib
import struct
import sys

data = Path(sys.argv[1]).read_bytes()
assert data[:8] == b"\x89PNG\r\n\x1a\n"
assert data[12:16] == b"IHDR"
assert struct.unpack_from(">II", data, 16) == (512, 512)
assert data[24:26] == b"\x08\x02", "expected 8-bit RGB"
digest = hashlib.sha256(data).hexdigest()
assert digest == sys.argv[2], f"{digest} is not the pinned launcher artwork"
PY
grep -Fq "icon_sha256=$icon_sha256" "$engine/ps5/stage.sh"
grep -Fq 'sha256sum "$stage/sce_sys/icon0.png"' "$engine/ps5/stage.sh"

# The staged title ships the 1920x1080, 2x interface override by default.
test -f "$engine/ps5/display-override.cfg"
grep -Fq 'resolution_x=1920' "$engine/ps5/display-override.cfg"
grep -Fq 'resolution_y=1080' "$engine/ps5/display-override.cfg"
grep -Fq 'scale=2' "$engine/ps5/display-override.cfg"
grep -Fq "'fallout2/display-override.cfg'" "$engine/ps5/stage.sh"

# The staged title also ships the commented control override; test-controller
# loads it and proves it parses cleanly to the shipped bindings.
test -f "$engine/ps5/control-override.cfg"
grep -Fq "'fallout2/control-override.cfg'" "$engine/ps5/stage.sh"
grep -Fq 'cp "$ps5/control-override.cfg" "$stage/fallout2/"' "$engine/ps5/stage.sh"

# Nothing machine-specific may reach the generated tree.
if grep -rIq -E '\$HOME/\.hermes|ps5-dev/vulkan-study|/home/[a-z]' "$engine/ps5/README.md"; then
    echo 'local path leaked into ps5/README.md' >&2
    exit 1
fi

bash "$root/tools/test-no-radv.sh" "$engine"
bash "$root/tools/privacy-check.sh"
echo 'port preparation, identity, icon and privacy checks passed'
