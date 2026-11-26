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

# test-startup.sh is an entry-point wrapper around test-storage.sh; verify the
# wrapper directly and run test-storage once instead of running it twice.
test -f "$engine/ps5/test-startup.sh"
grep -Fq 'test-storage.sh' "$engine/ps5/test-startup.sh"

for test in test-storage test-data-elevation test-controller test-text-dialog \
            test-external-input test-screen-seed test-display-scale; do
    bash "$engine/ps5/$test.sh"
done
grep -Fq 'ps5::prepareStorage()' "$engine/src/win32.cc"
grep -Fq 'ps5InitializeStorage(storage.assetRoot.c_str(), storage.stateRoot.c_str())' "$engine/src/win32.cc"
grep -Fq 'ps5SeedScreenSettings' "$engine/src/game_config.cc"
grep -Fq 'ps5SeedScreenSettingsOnMigration' "$engine/src/platform/ps5/migrate.cc"

# Fetched native tooling must exist with GPL-3.0-or-later headers and build
# the byte-identical clean-room libc.prx on the host without external checkouts.
bash "$root/tools/pins.sh" show >/dev/null
native_cache_args=()
if [[ -n ${FALLOUT2_PS5_CACHE:-} ]]; then
    native_cache_args=(--cache "$FALLOUT2_PS5_CACHE")
fi
bash "$root/tools/pins.sh" fetch --engine "$engine" --native-only "${native_cache_args[@]}"
bash "$root/tools/pins.sh" verify --engine "$engine" --vendored-only
while IFS=$'\t' read -r rel _sha license spdx; do
    test -f "$engine/$rel" || { echo "missing $rel" >&2; exit 1; }
    if [[ $spdx == 1 ]]; then
        grep -Fq "SPDX-License-Identifier: $license" "$engine/$rel" || {
            echo "missing SPDX header in $rel" >&2
            exit 1
        }
    fi
done < <(bash "$root/tools/pins.sh" get vendored.rows)
libc_sha256=$(bash "$root/tools/pins.sh" get expect.libc.prx.sha256)
grep -Fxq "$libc_sha256 *libc.prx" "$engine/ps5/native/runtime/libc.prx.sha256"
tmp_native=$(mktemp -d)
trap 'rm -rf -- "$tmp_native"' EXIT
PS5_NATIVE_BUILD_DIR="$tmp_native" bash "$engine/ps5/tools/rebuild-libc.sh"
test -x "$tmp_native/ps5-native-tool"
test -x "$tmp_native/libc-builder"
printf '%s  %s\n' "$libc_sha256" "$tmp_native/libc.prx" | sha256sum --check --strict
grep -Fq 'libc.prx.sha256' "$engine/ps5/stage.sh"
grep -Fq 'ps5-native-tooling.txt' "$engine/ps5/stage.sh"

# App identity: neutral name, no "core test" wording anywhere in the staged tree.
expected_title_id=$(bash "$root/tools/pins.sh" get expect.title_zip.title_id)
expected_content_id=$(bash "$root/tools/pins.sh" get expect.title_zip.content_id)
expected_title_name=$(bash "$root/tools/pins.sh" get expect.title_zip.title_name)
python3 - "$engine/ps5/sce_sys/param.json" "$expected_title_id" "$expected_content_id" "$expected_title_name" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    param = json.load(handle)
name = param["localizedParameters"]["en-US"]["titleName"]
assert name == sys.argv[4], name
assert param["titleId"] == sys.argv[2]
assert param["contentId"] == sys.argv[3]
PY
if grep -rIq 'core test' "$engine/ps5"; then
    echo 'stale "core test" wording in the generated ps5 tree' >&2
    exit 1
fi

# The launcher icon is user-supplied generated artwork stored as an asset in
# this repository: an exact 512x512 8-bit RGB PNG with a pinned SHA-256. The
# patch series must not embed it; ps5/stage.sh copies and re-checks the asset.
test ! -e "$engine/ps5/sce_sys/icon0.png"
icon_sha256=$(bash "$root/tools/pins.sh" get expect.icon0.png.sha256)
icon_source=$(bash "$root/tools/pins.sh" get expect.icon0.png.source_path)
python3 - "$root/$icon_source" "$icon_sha256" <<'PY'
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

# The display override file and reader are retired; display settings live in
# fallout2.cfg ([screen] seeded on startup), and the bundled lapy.elf helper +
# manifest/licences bring the staged ZIP to 18 members.
for retired in ps5/display-override.cfg src/platform/ps5/display_override.cc \
               src/platform/ps5/display_override.h ps5/test-display-override.sh \
               ps5/tests/display_override_test.cc; do
    test ! -e "$engine/$retired" || { echo "retired file still exists: $retired" >&2; exit 1; }
done
if grep -rnq --exclude-dir=.git 'display-override' "$engine"; then
    echo 'stale display-override reference in applied engine tree' >&2
    exit 1
fi
expected_member_count=$(bash "$root/tools/pins.sh" get expect.title_zip.member_count)
grep -Fq "assert len(paths) == $expected_member_count" "$engine/ps5/stage.sh"
grep -Fq 'build-lapy-helper.py' "$engine/ps5/build.sh"
for staged_lapy in lapy.elf lapy-manifest.json Lapy-MIT.txt lapy-helper-GPL-3.0.txt; do
    grep -Fq "$staged_lapy" "$engine/ps5/stage.sh" || {
        echo "missing $staged_lapy staging in ps5/stage.sh" >&2
        exit 1
    }
done
if grep -Fq 'display-override.cfg' "$engine/ps5/stage.sh"; then
    echo 'stale display-override.cfg in ps5/stage.sh' >&2
    exit 1
fi
grep -Fq 'fixed_date_time = (1980, 1, 1, 0, 0, 0)' "$engine/ps5/stage.sh"
grep -Fq '0o100644 << 16' "$engine/ps5/stage.sh"
grep -Fq 'zinfo.flag_bits = 0' "$engine/ps5/stage.sh"
grep -Fq 'pack_archive(recheck)' "$engine/ps5/stage.sh"
if grep -Fq 'z.write(' "$engine/ps5/stage.sh"; then
    echo 'non-deterministic zipfile.write() still in ps5/stage.sh' >&2
    exit 1
fi

# The staged title also ships the commented control override; test-controller
# loads it and proves it parses cleanly to the shipped bindings.
test -f "$engine/ps5/control-override.cfg"
grep -Fq "'fallout2/control-override.cfg'" "$engine/ps5/stage.sh"
grep -Fq 'cp "$ps5/control-override.cfg" "$stage/fallout2/"' "$engine/ps5/stage.sh"

# No local home paths may reach the generated tree.
if grep -rIq -E '\$HOME/|/home/[a-z]' "$engine/ps5/README.md"; then
    echo 'local path leaked into ps5/README.md' >&2
    exit 1
fi

echo 'port preparation, native tooling, identity and icon checks passed'
