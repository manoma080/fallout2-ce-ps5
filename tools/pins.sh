#!/usr/bin/env bash
# Read and verify deps/pins.json (uses python3 stdlib; no jq required).
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

exec python3 - "$root" "$@" <<'PY'
from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import urllib.request
import zipfile


def fail(msg: str) -> None:
    print(f"FAIL: {msg}", file=sys.stderr)
    raise SystemExit(1)


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def run(cmd: list[str], cwd: pathlib.Path | None = None, capture: bool = False) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        check=True,
        text=True,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.PIPE if capture else None,
    )


def git_rev(repo: pathlib.Path) -> str | None:
    if not (repo / ".git").exists():
        return None
    res = subprocess.run(
        ["git", "-C", str(repo), "rev-parse", "HEAD"],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if res.returncode != 0:
        return None
    return res.stdout.strip()


def load_pins(pins_path: pathlib.Path) -> dict:
    if not pins_path.is_file():
        fail(f"pins file missing ({pins_path})")
    with pins_path.open("r", encoding="utf-8") as f:
        return json.load(f)


def by_name(items: list[dict], key: str = "name") -> dict[str, dict]:
    return {item[key]: item for item in items}


def download_verified(url: str, dest: pathlib.Path, expected_sha256: str, cache_file: pathlib.Path | None) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.is_file() and sha256_file(dest) == expected_sha256:
        return
    if cache_file is not None and cache_file.is_file():
        if sha256_file(cache_file) == expected_sha256:
            shutil.copy2(cache_file, dest)
            return
        cache_file.unlink(missing_ok=True)
    tmp = dest.with_name(dest.name + ".part")
    tmp.unlink(missing_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "fallout2-ce-ps5-pins/1"})
    with urllib.request.urlopen(req, timeout=120) as resp, tmp.open("wb") as out:
        shutil.copyfileobj(resp, out)
    actual = sha256_file(tmp)
    if actual != expected_sha256:
        tmp.unlink(missing_ok=True)
        fail(f"download ({url}): expected {expected_sha256}, got {actual}")
    tmp.replace(dest)
    if cache_file is not None:
        cache_file.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(dest, cache_file)


def fetch_git_commit(
    url: str,
    pin: str,
    dest: pathlib.Path,
    mirror: pathlib.Path | None,
    ref: str | None = None,
) -> None:
    if git_rev(dest) == pin:
        return
    if dest.exists():
        shutil.rmtree(dest)
    dest.parent.mkdir(parents=True, exist_ok=True)

    fetch_source = url
    fetch_target = ref or pin
    if mirror is not None:
        mirror.parent.mkdir(parents=True, exist_ok=True)
        if not (mirror / "HEAD").exists():
            run(["git", "init", "-q", "--bare", str(mirror)])
        has_commit = subprocess.run(
            ["git", "-C", str(mirror), "cat-file", "-e", f"{pin}^{{commit}}"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ).returncode == 0
        if not has_commit:
            if ref:
                run(["git", "-C", str(mirror), "fetch", "-q", "--depth", "1", url, f"{ref}:refs/pins/{pin}"])
            else:
                run(["git", "-C", str(mirror), "fetch", "-q", "--depth", "1", url, pin])
        has_commit = subprocess.run(
            ["git", "-C", str(mirror), "cat-file", "-e", f"{pin}^{{commit}}"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ).returncode == 0
        if not has_commit:
            fail(f"git mirror ({url}): expected commit {pin}")
        fetch_source = str(mirror)
        fetch_target = f"refs/pins/{pin}" if ref else pin

    run(["git", "init", "-q", str(dest)])
    run(["git", "-C", str(dest), "fetch", "-q", "--depth", "1", fetch_source, fetch_target])
    run(["git", "-C", str(dest), "checkout", "-q", "--detach", "FETCH_HEAD"])
    actual = git_rev(dest)
    if actual != pin:
        fail(f"git checkout ({dest}): expected {pin}, got {actual}")


def cmd_show(pins: dict) -> int:
    tc = pins["toolchain"]
    print("TOOLCHAIN")
    print(f"  base_image   : {tc['base_image']}")
    print(f"  apt_packages : {tc['apt_packages']}")
    print()
    print("SOURCES")
    print(f"  {'NAME':<22} {'KIND':<9} {'PIN':<42} {'DEST'}")
    for s in pins["sources"]:
        dest = s.get("dest") or "-"
        print(f"  {s['name']:<22} {s['kind']:<9} {s['pin']:<42} {dest}")
        if s.get("sha256"):
            print(f"    sha256 : {s['sha256']}")
        if s.get("layout"):
            print(f"    layout : {len(s['layout'])} files -> {dest}")
        print(f"    url    : {s['url']}")
        print(f"    license: {s['license']}")
    print()
    print(f"NATIVE TOOLING ({len(pins['vendored'])} files)")
    for v in pins["vendored"]:
        print(f"  {v['sha256']}  {v['path']}  ({v['license']})")
    print()
    print("EXPECT")
    for e in pins["expect"]:
        name = e["name"]
        if name == "title_zip":
            print(f"  title_zip : {e['title_id']} ({e['content_id']}) \"{e['title_name']}\" members={e['member_count']}")
        else:
            print(f"  {name:<9} : sha256={e['sha256']} member={e['zip_member']}")
    return 0


def cmd_get(pins: dict, key: str) -> int:
    parts = key.split(".")
    if parts[0] == "toolchain" and len(parts) == 2:
        val = pins["toolchain"].get(parts[1])
        if val is None:
            fail(f"unknown toolchain key: {key}")
        print(val)
        return 0
    if parts[0] == "source" and len(parts) == 3:
        src = by_name(pins["sources"]).get(parts[1])
        if src is None or parts[2] not in src:
            fail(f"unknown source key: {key}")
        val = src[parts[2]]
        if isinstance(val, dict):
            print(json.dumps(val, sort_keys=True))
        else:
            print("" if val is None else val)
        return 0
    if parts[0] == "expect" and len(parts) >= 3:
        name = ".".join(parts[1:-1])
        field = parts[-1]
        exp = by_name(pins["expect"]).get(name)
        if exp is None or field not in exp:
            fail(f"unknown expect key: {key}")
        val = exp[field]
        if isinstance(val, list):
            for item in val:
                print(item)
        else:
            print(val)
        return 0
    if key == "vendored.rows":
        for v in pins["vendored"]:
            spdx = "1" if v.get("spdx_header") else "0"
            print(f"{v['path']}\t{v['sha256']}\t{v['license']}\t{spdx}")
        return 0
    fail(f"unknown get key: {key}")
    return 1


def cmd_fetch_engine(pins: dict, dest: pathlib.Path, cache: pathlib.Path | None) -> int:
    eng = by_name(pins["sources"])["fallout2-ce"]
    mirror = (cache / "git" / "fallout2-ce.git") if cache else None
    fetch_git_commit(eng["url"], eng["pin"], dest, mirror)
    return 0


def fetch_native_tooling(pins: dict, engine: pathlib.Path, cache: pathlib.Path | None) -> None:
    native = by_name(pins["sources"])["ps5-native-app-boilerplate"]
    layout: dict[str, str] = native["layout"]
    expected = {v["path"]: v["sha256"] for v in pins["vendored"]}
    if set(layout.values()) != set(expected.keys()):
        fail("pins.json: ps5-native-app-boilerplate layout does not match vendored[] paths")

    archive_path = engine / native["archive"]
    cache_file = (cache / "downloads" / f"ps5-native-app-boilerplate-{native['pin']}.tar.gz") if cache else None
    download_verified(native["url"], archive_path, native["sha256"], cache_file)

    if all((engine / dst).is_file() and sha256_file(engine / dst) == expected[dst] for dst in layout.values()):
        return

    top_prefix = f"ps5-native-app-boilerplate-{native['pin']}/"
    with tarfile.open(archive_path, "r:gz") as tf:
        members = {m.name: m for m in tf.getmembers()}
        for src_rel, dst_rel in layout.items():
            member_name = top_prefix + src_rel
            member = members.get(member_name)
            if member is None or not member.isfile():
                fail(f"native tooling archive missing regular file: {member_name}")
            extracted = tf.extractfile(member)
            if extracted is None:
                fail(f"native tooling archive unreadable member: {member_name}")
            data = extracted.read()
            actual = hashlib.sha256(data).hexdigest()
            if actual != expected[dst_rel]:
                fail(f"native tooling ({dst_rel} from {src_rel}): expected {expected[dst_rel]}, got {actual}")
            dest = engine / dst_rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            tmp = dest.with_name(dest.name + ".part")
            tmp.write_bytes(data)
            os.chmod(tmp, 0o755 if (member.mode & 0o111) else 0o644)
            tmp.replace(dest)

    for dst_rel, exp_sha in expected.items():
        dest = engine / dst_rel
        actual = sha256_file(dest) if dest.is_file() else None
        if actual != exp_sha:
            fail(f"native tooling post-extract ({dst_rel}): expected {exp_sha}, got {actual or 'missing'}")


def cmd_fetch(pins: dict, engine: pathlib.Path, cache: pathlib.Path | None, native_only: bool = False) -> int:
    fetch_native_tooling(pins, engine, cache)
    if native_only:
        return 0

    sources = by_name(pins["sources"])
    sdk = sources["ps5-payload-sdk"]
    sdk_base = sources["ps5-payload-sdk-base"]
    sdl = sources["SDL"]
    zlib = sources["zlib"]

    # 1. SDK base archive (v0.42)
    sdk_base_dest = engine / sdk_base["dest"]
    sdk_base_cache = (cache / "downloads" / f"ps5-payload-sdk-{sdk_base['pin']}.zip") if cache else None
    download_verified(sdk_base["url"], sdk_base_dest, sdk_base["sha256"], sdk_base_cache)

    # 2. SDK commit + setup-sdk.sh
    sdk_dest = engine / sdk["dest"]
    rev_file = sdk_dest / ".ps5-sdk-revision"
    if not (rev_file.is_file() and rev_file.read_text(encoding="utf-8").strip() == sdk["pin"] and (sdk_dest / "bin" / "prospero-lld").exists()):
        if sdk_dest.exists():
            shutil.rmtree(sdk_dest)
        with tempfile.TemporaryDirectory() as tmpdir:
            sdk_src = pathlib.Path(tmpdir) / "sdk-src"
            sdk_mirror = (cache / "git" / "ps5-payload-sdk.git") if cache else None
            fetch_git_commit(sdk["url"], sdk["pin"], sdk_src, sdk_mirror)
            run([
                "bash",
                str(sdk_src / "platform" / "tools" / "setup-sdk.sh"),
                str(sdk_dest),
                sdk["pin"],
                str(sdk_base_dest.parent),
            ])
        if not rev_file.is_file() or rev_file.read_text(encoding="utf-8").strip() != sdk["pin"]:
            fail(f"ps5-payload-sdk ({rev_file}): expected {sdk['pin']}, got {rev_file.read_text(encoding='utf-8').strip() if rev_file.is_file() else 'missing'}")

    # 3. SDL tarball + port SDL patches
    sdl_archive = engine / sdl["archive"]
    sdl_cache = (cache / "downloads" / f"SDL-{sdl['pin']}.tar.gz") if cache else None
    download_verified(sdl["url"], sdl_archive, sdl["sha256"], sdl_cache)

    sdl_dest = engine / sdl["dest"]
    marker = sdl_dest / ".fallout-patched"
    if not marker.is_file():
        if sdl_dest.exists():
            shutil.rmtree(sdl_dest)
        sdl_dest.parent.mkdir(parents=True, exist_ok=True)
        run(["tar", "-xf", str(sdl_archive), "--exclude=*/android-project-ant", "-C", str(sdl_dest.parent)])
        patch_dir = engine / "ps5" / "patches" / "sdl"
        for patch_file in sorted(patch_dir.glob("*.patch")):
            with patch_file.open("rb") as pf:
                subprocess.run(["patch", "--batch", "-d", str(sdl_dest), "-p1"], stdin=pf, check=True)
        marker.touch()

    # 4. zlib commit
    zlib_dest = engine / zlib["dest"]
    zlib_mirror = (cache / "git" / "zlib.git") if cache else None
    fetch_git_commit(zlib["url"], zlib["pin"], zlib_dest, zlib_mirror)

    # 5. One-shot lapy.elf helper inputs (populated for offline build-lapy-helper.py)
    lapy = sources["PS5-Lapy-JB-Daemon"]
    lapy_dest = engine / lapy["dest"]
    lapy_mirror = (cache / "git" / "PS5-Lapy-JB-Daemon.git") if cache else None
    fetch_git_commit(lapy["url"], lapy["pin"], lapy_dest, lapy_mirror, ref=lapy.get("ref"))

    lapy_sdk_dest = engine / "ps5" / ".deps" / "lapy" / "ps5-payload-sdk-v0.42"
    lapy_sdk_stamp = lapy_sdk_dest / ".archive-sha256"
    if not (
        (lapy_sdk_dest / "bin" / "prospero-clang").is_file()
        and lapy_sdk_stamp.is_file()
        and lapy_sdk_stamp.read_text(encoding="utf-8").strip() == sdk_base["sha256"]
    ):
        if lapy_sdk_dest.exists():
            shutil.rmtree(lapy_sdk_dest)
        lapy_sdk_dest.parent.mkdir(parents=True, exist_ok=True)
        staging = pathlib.Path(tempfile.mkdtemp(prefix="lapy-sdk-", dir=lapy_sdk_dest.parent))
        try:
            with zipfile.ZipFile(sdk_base_dest, "r") as zf:
                for member in zf.infolist():
                    parts = pathlib.Path(member.filename).parts
                    if not parts or parts[0] != "ps5-payload-sdk" or ".." in parts:
                        fail(f"unexpected SDK archive path: {member.filename}")
                    rel = parts[1:]
                    if not rel:
                        continue
                    target = staging.joinpath(*rel)
                    if member.is_dir():
                        target.mkdir(parents=True, exist_ok=True)
                        continue
                    target.parent.mkdir(parents=True, exist_ok=True)
                    with zf.open(member) as inp, target.open("wb") as out:
                        shutil.copyfileobj(inp, out)
                    mode = member.external_attr >> 16
                    if mode:
                        target.chmod(mode)
            (staging / ".archive-sha256").write_text(sdk_base["sha256"] + "\n", encoding="utf-8")
            staging.replace(lapy_sdk_dest)
        finally:
            if staging.exists():
                shutil.rmtree(staging)

    ps5log = sources["ps5log"]
    ps5log_dest = engine / ps5log["dest"]
    ps5log_cache = (cache / "downloads" / f"ps5log-{ps5log['pin'][:8]}.h") if cache else None
    download_verified(ps5log["url"], ps5log_dest, ps5log["sha256"], ps5log_cache)
    return 0


def cmd_verify(pins: dict, root: pathlib.Path, engine: pathlib.Path, vendored_only: bool) -> int:
    errors: list[str] = []

    def check(item: str, path: pathlib.Path, expected: str, actual: str | None) -> None:
        if actual != expected:
            errors.append(f"FAIL: {item} ({path}): expected {expected}, got {actual if actual is not None else 'missing'}")

    apt_file = root / pins["toolchain"]["apt_packages"]
    if not apt_file.is_file() or apt_file.stat().st_size == 0:
        errors.append(f"FAIL: toolchain.apt_packages ({apt_file}): missing or empty")

    sources = by_name(pins["sources"])
    eng = sources["fallout2-ce"]
    check("source:fallout2-ce", engine, eng["pin"], git_rev(engine))

    for v in pins["vendored"]:
        fpath = engine / v["path"]
        actual = sha256_file(fpath) if fpath.is_file() else None
        check(f"vendored:{v['path']}", fpath, v["sha256"], actual)

    if not vendored_only:
        sdk = sources["ps5-payload-sdk"]
        sdk_dest = engine / sdk["dest"]
        rev_file = sdk_dest / ".ps5-sdk-revision"
        actual_rev = rev_file.read_text(encoding="utf-8").strip() if rev_file.is_file() else None
        check("source:ps5-payload-sdk", rev_file, sdk["pin"], actual_rev)
        if not (sdk_dest / "bin" / "prospero-lld").exists():
            errors.append(f"FAIL: source:ps5-payload-sdk ({sdk_dest / 'bin' / 'prospero-lld'}): missing")

        sdk_base = sources["ps5-payload-sdk-base"]
        sdk_base_path = engine / sdk_base["dest"]
        check(
            "source:ps5-payload-sdk-base",
            sdk_base_path,
            sdk_base["sha256"],
            sha256_file(sdk_base_path) if sdk_base_path.is_file() else None,
        )

        sdl = sources["SDL"]
        sdl_archive = engine / sdl["archive"]
        check(
            "source:SDL",
            sdl_archive,
            sdl["sha256"],
            sha256_file(sdl_archive) if sdl_archive.is_file() else None,
        )
        sdl_marker = engine / sdl["dest"] / ".fallout-patched"
        if not sdl_marker.is_file():
            errors.append(f"FAIL: source:SDL ({sdl_marker}): expected patched marker, got missing")

        zlib = sources["zlib"]
        zlib_dest = engine / zlib["dest"]
        check("source:zlib", zlib_dest, zlib["pin"], git_rev(zlib_dest))

        native = sources["ps5-native-app-boilerplate"]
        native_archive = engine / native["archive"]
        check(
            "source:ps5-native-app-boilerplate",
            native_archive,
            native["sha256"],
            sha256_file(native_archive) if native_archive.is_file() else None,
        )

        lapy = sources["PS5-Lapy-JB-Daemon"]
        lapy_dest = engine / lapy["dest"]
        check("source:PS5-Lapy-JB-Daemon", lapy_dest, lapy["pin"], git_rev(lapy_dest))
        if (lapy_dest / ".git").exists():
            dirty = subprocess.check_output(
                ["git", "-C", str(lapy_dest), "status", "--porcelain", "--untracked-files=no"],
                text=True,
            ).strip()
            if dirty:
                errors.append(f"FAIL: source:PS5-Lapy-JB-Daemon ({lapy_dest}): local modifications present")

        lapy_sdk_dest = engine / "ps5" / ".deps" / "lapy" / "ps5-payload-sdk-v0.42"
        lapy_sdk_stamp = lapy_sdk_dest / ".archive-sha256"
        actual_lapy_sdk = lapy_sdk_stamp.read_text(encoding="utf-8").strip() if lapy_sdk_stamp.is_file() else None
        check("source:lapy-sdk", lapy_sdk_stamp, sdk_base["sha256"], actual_lapy_sdk)
        if not (lapy_sdk_dest / "bin" / "prospero-clang").is_file():
            errors.append(f"FAIL: source:lapy-sdk ({lapy_sdk_dest / 'bin' / 'prospero-clang'}): missing")

        ps5log = sources["ps5log"]
        ps5log_dest = engine / ps5log["dest"]
        check(
            "source:ps5log",
            ps5log_dest,
            ps5log["sha256"],
            sha256_file(ps5log_dest) if ps5log_dest.is_file() else None,
        )

    if errors:
        for err in errors:
            print(err, file=sys.stderr)
        return 1
    print(
        f"pins verified: engine={eng['pin'][:12]} vendored={len(pins['vendored'])} "
        f"mode={'vendored-only' if vendored_only else 'full'}"
    )
    return 0


def cmd_verify_expect(pins: dict, root: pathlib.Path, dist: pathlib.Path, engine: pathlib.Path | None) -> int:
    expects = by_name(pins["expect"])
    tzip = expects["title_zip"]
    libc_exp = expects["libc.prx"]
    icon_exp = expects["icon0.png"]
    lapy_exp = expects["lapy.elf"]

    title_id = tzip["title_id"]
    zip_path = dist / f"{title_id}.zip"
    sha_path = dist / f"{title_id}.zip.sha256"
    inspect_path = dist / "self-inspect.txt"

    if not zip_path.is_file() or zip_path.stat().st_size == 0:
        fail(f"expect:title_zip ({zip_path}): missing or empty")
    if not sha_path.is_file():
        fail(f"expect:title_zip.sha256 ({sha_path}): missing")

    recorded_line = sha_path.read_text(encoding="utf-8").strip().split()
    actual_zip_sha = sha256_file(zip_path)
    if not recorded_line or recorded_line[0] != actual_zip_sha:
        fail(f"expect:title_zip.sha256 ({sha_path}): expected {actual_zip_sha}, got {recorded_line[0] if recorded_line else 'empty'}")

    if not inspect_path.is_file() or "integrity: valid" not in inspect_path.read_text(encoding="utf-8").splitlines():
        fail(f"expect:self-inspect ({inspect_path}): missing 'integrity: valid'")

    src_icon = root / icon_exp["source_path"]
    if not src_icon.is_file():
        fail(f"expect:icon0.png ({src_icon}): missing")
    src_icon_sha = hashlib.sha256(src_icon.read_bytes()).hexdigest()
    if src_icon_sha != icon_exp["sha256"]:
        fail(f"expect:icon0.png ({src_icon}): expected {icon_exp['sha256']}, got {src_icon_sha}")
    _ = engine

    with zipfile.ZipFile(zip_path, "r") as zf:
        names = zf.namelist()
        if len(names) != tzip["member_count"] or set(names) != set(tzip["members"]):
            fail(f"expect:title_zip.members ({zip_path}): expected {tzip['member_count']} members, got {len(names)} ({names})")
        forbidden = [n for n in names if n.lower().endswith((".dat", ".exe", ".dll"))]
        if forbidden:
            fail(f"expect:title_zip.forbidden ({zip_path}): {forbidden}")

        param = json.loads(zf.read(f"{title_id}/sce_sys/param.json"))
        if param.get("titleId") != title_id:
            fail(f"expect:param.titleId: expected {title_id}, got {param.get('titleId')}")
        if param.get("contentId") != tzip["content_id"]:
            fail(f"expect:param.contentId: expected {tzip['content_id']}, got {param.get('contentId')}")
        got_name = param.get("localizedParameters", {}).get("en-US", {}).get("titleName")
        if got_name != tzip["title_name"]:
            fail(f"expect:param.titleName: expected {tzip['title_name']}, got {got_name}")

        libc_bytes = zf.read(libc_exp["zip_member"])
        libc_sha = hashlib.sha256(libc_bytes).hexdigest()
        if libc_sha != libc_exp["sha256"]:
            fail(f"expect:libc.prx ({libc_exp['zip_member']}): expected {libc_exp['sha256']}, got {libc_sha}")
        if len(libc_bytes) != libc_exp["size"]:
            fail(f"expect:libc.prx size ({libc_exp['zip_member']}): expected {libc_exp['size']}, got {len(libc_bytes)}")

        icon_bytes = zf.read(icon_exp["zip_member"])
        icon_sha = hashlib.sha256(icon_bytes).hexdigest()
        if icon_sha != icon_exp["sha256"]:
            fail(f"expect:icon0.png ({icon_exp['zip_member']}): expected {icon_exp['sha256']}, got {icon_sha}")
        png = icon_exp["png"]
        if len(icon_bytes) < 26 or icon_bytes[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR":
            fail(f"expect:icon0.png ({icon_exp['zip_member']}): invalid PNG IHDR")
        w, h = struct.unpack_from(">II", icon_bytes, 16)
        if (w, h) != (png["width"], png["height"]):
            fail(f"expect:icon0.png dimensions: expected {(png['width'], png['height'])}, got {(w, h)}")
        if icon_bytes[24] != png["bit_depth"] or icon_bytes[25] != png["color_type"]:
            fail(f"expect:icon0.png format: expected {(png['bit_depth'], png['color_type'])}, got {(icon_bytes[24], icon_bytes[25])}")

        lapy_bytes = zf.read(lapy_exp["zip_member"])
        if lapy_bytes[:6] != b"\x7fELF\x02\x01":
            fail(f"expect:lapy.elf ({lapy_exp['zip_member']}): not little-endian ELF64")
        lapy_sha = hashlib.sha256(lapy_bytes).hexdigest()
        if lapy_sha != lapy_exp["sha256"]:
            fail(f"expect:lapy.elf ({lapy_exp['zip_member']}): expected {lapy_exp['sha256']}, got {lapy_sha}")
        if len(lapy_bytes) != lapy_exp["size"]:
            fail(f"expect:lapy.elf size ({lapy_exp['zip_member']}): expected {lapy_exp['size']}, got {len(lapy_bytes)}")

        lapy_manifest = json.loads(zf.read(lapy_exp["manifest_member"]))
        expected_manifest = {
            "schema": "lapy-owned-build/1",
            "target_title": title_id,
            "mode": "elf-helper",
            "max_requests": 1,
            "service": False,
            "require_client_result": False,
            "console_validated": False,
            "features": ["root_layout_probe_retry"],
            "protocol_sha256": lapy_exp["protocol_sha256"],
            "elf_sha256": lapy_sha,
        }
        for key, value in expected_manifest.items():
            if lapy_manifest.get(key) != value:
                fail(f"expect:lapy-manifest.{key}: expected {value!r}, got {lapy_manifest.get(key)!r}")

    print(f"expect verified: {zip_path.name} sha256={actual_zip_sha} members={len(names)}")
    return 0


def main() -> int:
    root = pathlib.Path(sys.argv[1])
    argv = sys.argv[2:]

    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--pins", default=str(root / "deps" / "pins.json"), help="Path to pins.json")

    parser = argparse.ArgumentParser(prog="tools/pins.sh", parents=[common])
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("show", parents=[common], help="Print human-readable pin summary")

    p_get = sub.add_parser("get", parents=[common], help="Print a value from pins.json")
    p_get.add_argument("key")

    p_fe = sub.add_parser("fetch-engine", parents=[common], help="Fetch pinned engine checkout")
    p_fe.add_argument("--dest", required=True)
    p_fe.add_argument("--cache")

    p_f = sub.add_parser("fetch", parents=[common], help="Fetch and verify native tooling and cross-build inputs")
    p_f.add_argument("--engine", required=True)
    p_f.add_argument("--cache")
    p_f.add_argument("--native-only", action="store_true", help="Fetch and verify only ps5/native tooling")

    p_v = sub.add_parser(
        "verify",
        parents=[common],
        help="Verify pinned engine, native tooling, and sources",
        description=(
            "Check every pinned input against the tree. The engine checkout is "
            "required because the pinned sources and fetched native tooling only "
            "exist once the patch series is applied and tools/pins.sh fetch has "
            "populated the tree — pass the same directory you gave tools/build.sh: "
            "tools/pins.sh verify --engine /path/to/fallout2-ce"
        ),
    )
    p_v.add_argument("--engine", help="engine checkout to verify (required; contains the applied tree)")
    p_v.add_argument("--vendored-only", action="store_true")

    p_ve = sub.add_parser("verify-expect", parents=[common], help="Verify staged output against expect[]")
    p_ve.add_argument("--dist", required=True)
    p_ve.add_argument("--engine")

    args = parser.parse_args(argv)
    pins_path = pathlib.Path(args.pins)
    pins = load_pins(pins_path)

    if args.cmd == "show":
        return cmd_show(pins)
    if args.cmd == "get":
        return cmd_get(pins, args.key)
    if args.cmd == "fetch-engine":
        return cmd_fetch_engine(pins, pathlib.Path(args.dest), pathlib.Path(args.cache) if args.cache else None)
    if args.cmd == "fetch":
        return cmd_fetch(pins, pathlib.Path(args.engine), pathlib.Path(args.cache) if args.cache else None, args.native_only)
    if args.cmd == "verify":
        if not args.engine:
            parser.exit(
                2,
                "pins.sh verify: --engine is required — the pinned sources and fetched\n"
                "native tooling only exist after the patch series is applied and\n"
                "tools/pins.sh fetch has run. Pass the same directory you built with,\n"
                "for example:\n"
                "  tools/pins.sh verify --engine ./fallout2-ce\n",
            )
        return cmd_verify(pins, root, pathlib.Path(args.engine), args.vendored_only)
    if args.cmd == "verify-expect":
        return cmd_verify_expect(pins, root, pathlib.Path(args.dist), pathlib.Path(args.engine) if args.engine else None)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
PY
