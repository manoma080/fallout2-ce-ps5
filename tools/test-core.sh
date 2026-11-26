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

# Validate deps/pins.json schema with a real JSON parser, then fetch and verify
# the vendored source trees and build the byte-identical clean-room libc.prx on
# the host without external checkouts.
bash "$root/tools/pins.sh" validate >/dev/null
python3 - "$root/deps/pins.json" <<'PY'
import json
import re
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    pins = json.load(handle)

assert pins["schema_version"] == 2, pins["schema_version"]
assert isinstance(pins["vendored"], list) and len(pins["vendored"]) == 2
by_name = {entry["name"]: entry for entry in pins["vendored"]}
assert set(by_name.keys()) == {"ps5-native-app-boilerplate", "PS5-Lapy-JB-Daemon"}

for name, entry in by_name.items():
    assert isinstance(entry["layout"], list) and entry["layout"], name
    assert isinstance(entry["license"], str) and entry["license"], name
    tree = entry["tree"]
    assert set(tree.keys()) == {"sha256", "file_count"}, name
    assert re.fullmatch(r"[0-9a-f]{64}", tree["sha256"]), name
    assert isinstance(tree["file_count"], int) and tree["file_count"] > 0, name

raw_json = open(sys.argv[1], encoding="utf-8").read()
assert '"spdx_header"' not in raw_json, "unexpected per-file spdx_header field in pins.json"

bp = by_name["ps5-native-app-boilerplate"]
assert re.fullmatch(r"[0-9a-f]{64}", bp["archive_sha256"])
assert [(r["from"], r["to"]) for r in bp["layout"]] == [
    ("tooling/native/", "ps5/native/"),
    ("tools/", "ps5/native/"),
    ("runtime/", "ps5/native/runtime/"),
    ("", "ps5/native/"),
]
for name, entry in by_name.items():
    for rule in entry["layout"]:
        marked = ("files" in rule) + ("subtree" in rule)
        assert marked == 1, (name, "rule must declare exactly one of files/subtree", rule)
        if "files" in rule:
            assert rule["files"], (name, "empty files list", rule)
            assert rule["from"] == "" or rule["from"].endswith("/"), (name, rule)
            assert rule["to"].endswith("/"), (name, rule)
expects = {e["name"]: e for e in pins["expect"]}
assert "lapy.elf" in expects and re.fullmatch(r"[0-9a-f]{64}", expects["lapy.elf"]["sha256"])
PY

bash "$root/tools/pins.sh" show >/dev/null
native_cache_args=()
if [[ -n ${FALLOUT2_PS5_CACHE:-} ]]; then
    native_cache_args=(--cache "$FALLOUT2_PS5_CACHE")
fi
bash "$root/tools/pins.sh" fetch --engine "$engine" --vendored-only "${native_cache_args[@]}"
bash "$root/tools/pins.sh" verify --engine "$engine" --vendored-only
test "$(bash "$root/tools/pins.sh" get vendored.ps5-native-app-boilerplate.license)" = "GPL-3.0-or-later"
test "$(bash "$root/tools/pins.sh" get vendored.PS5-Lapy-JB-Daemon.license)" = "MIT"
while IFS= read -r vname; do
    manifest_rel=$(bash "$root/tools/pins.sh" get "vendored.$vname.manifest")
    expected_tree_sha=$(bash "$root/tools/pins.sh" get "vendored.$vname.tree.sha256")
    expected_file_count=$(bash "$root/tools/pins.sh" get "vendored.$vname.tree.file_count")
    python3 - "$engine" "$manifest_rel" "$expected_tree_sha" "$expected_file_count" <<'PY'
import hashlib
import pathlib
import re
import sys

engine = pathlib.Path(sys.argv[1])
manifest_path = engine / sys.argv[2]
expected_sha = sys.argv[3]
expected_count = int(sys.argv[4])

assert manifest_path.is_file(), f"missing manifest: {manifest_path}"
raw = manifest_path.read_bytes()
assert hashlib.sha256(raw).hexdigest() == expected_sha, f"manifest digest mismatch for {manifest_path}"
text = raw.decode("utf-8")
assert text.endswith("\n") and not text.endswith("\n\n"), f"bad manifest trailing newline: {manifest_path}"
lines = text.splitlines()
assert len(lines) == expected_count, f"expected {expected_count} lines, got {len(lines)}"
paths = []
for line in lines:
    dest_rel, file_sha = line.split("\t")
    assert re.fullmatch(r"[0-9a-f]{64}", file_sha), f"bad file sha in {line}"
    assert (engine / dest_rel).is_file(), f"missing materialized file: {dest_rel}"
    paths.append(dest_rel)
assert paths == sorted(paths, key=lambda p: p.encode("utf-8")), "manifest not sorted bytewise"
PY
done < <(bash "$root/tools/pins.sh" get vendored.names)

# Negative tree-integrity checks: corruption and unaccounted files must fail loudly and recover cleanly.
backup_license=$(mktemp)
cp "$engine/ps5/native/LICENSE" "$backup_license"
printf 'x' >> "$engine/ps5/native/LICENSE"
if bash "$root/tools/pins.sh" verify --engine "$engine" --vendored-only >/dev/null 2>&1; then
    cp "$backup_license" "$engine/ps5/native/LICENSE"
    rm -f "$backup_license"
    echo 'corrupted ps5/native/LICENSE unexpectedly passed verify' >&2
    exit 1
fi
cp "$backup_license" "$engine/ps5/native/LICENSE"
rm -f "$backup_license"
bash "$root/tools/pins.sh" verify --engine "$engine" --vendored-only >/dev/null

touch "$engine/ps5/native/.unaccounted-test"
if bash "$root/tools/pins.sh" verify --engine "$engine" --vendored-only >/dev/null 2>&1; then
    rm -f "$engine/ps5/native/.unaccounted-test"
    echo 'unaccounted file in ps5/native unexpectedly passed verify' >&2
    exit 1
fi
rm -f "$engine/ps5/native/.unaccounted-test"
bash "$root/tools/pins.sh" verify --engine "$engine" --vendored-only >/dev/null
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
