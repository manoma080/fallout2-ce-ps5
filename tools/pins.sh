#!/usr/bin/env bash
# Read and verify deps/pins.json (uses python3 stdlib; no jq required).
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

exec python3 - "$root" "$@" <<'PY'
"""Read, validate, fetch, and verify deps/pins.json.

Vendored tree digest definition:
  Each entry in pins.json vendored[] is verified by a deterministic tree
  SHA-256 digest and regular-file count over its materialized tree under the
  engine checkout:

    1. Collect every regular file under the entry's `dest` directory (skipping
       only prefixes listed in `ignore`, such as `.git/` and `build/` for git
       checkouts; symlinks and non-regular files are rejected).
    2. Format each file as one UTF-8 line:
         "<dest-path>\\t<file-sha256>\\n"
       where <dest-path> is the POSIX path relative to the engine root,
       <file-sha256> is the lowercase 64-hex SHA-256 of the file's bytes,
       separated by an ASCII tab and terminated by LF (no timestamps, modes,
       or trailing blank line).
    3. Sort lines bytewise by <dest-path> (UTF-8 / LC_ALL=C byte order).
    4. Concatenate the sorted lines into UTF-8 bytes (the manifest) and take
       SHA-256 over those bytes -> `tree.sha256`, with line count ->
       `tree.file_count`.

Layout rules:
  Every rule declares its intent with exactly one of two keys:

    "files": [...]   an explicit list of file names, mapped from `from`+name to
                     `to`+name. Use this even for a single path: an omitted
                     list used to mean "copy this exact path", which is easy to
                     misread and silently drops the file from the digest.
    "subtree": true  the whole tree under `from` is mapped into `to`. Only for
                     sources that are consumed wholesale (a git checkout); the
                     tree digest still enumerates every resulting file, so the
                     marker widens the mapping, not the verification.

  `from` is a prefix inside the source and must end with `/`, or be empty to
  mean its root; `to` is a directory under the entry's `dest` and must end with
  `/`. A rule with neither key is rejected.

  GitHub codeload tarball archives (`archive_sha256`) are kept as the download
  anchor, but codeload archives are not guaranteed byte-stable over time.
  The tree digest (`tree.sha256`) is therefore the authoritative identity: an
  archive SHA-256 mismatch on a re-download warrants inspecting the extracted
  tree against `tree.sha256` before assuming tampering.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import tarfile
import urllib.request
import zipfile

HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
HEX40_RE = re.compile(r"^[0-9a-f]{40}$")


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


def _is_safe_relpath(path_str: str, allow_empty: bool = False) -> bool:
    if not isinstance(path_str, str):
        return False
    if path_str == "":
        return allow_empty
    if path_str.startswith("/") or "\\" in path_str:
        return False
    parts = path_str.rstrip("/").split("/")
    return all(part not in ("", ".", "..") for part in parts)


def _check_no_spdx_header(obj: object, ctx: str) -> None:
    if isinstance(obj, dict):
        if "spdx_header" in obj:
            fail(f"pins.json: deprecated per-file field 'spdx_header' found in {ctx}")
        for k, v in obj.items():
            _check_no_spdx_header(v, f"{ctx}.{k}")
    elif isinstance(obj, list):
        for idx, item in enumerate(obj):
            _check_no_spdx_header(item, f"{ctx}[{idx}]")


def resolve_layout_rules(entry: dict) -> tuple[list[tuple[str, str]], bool]:
    pairs: list[tuple[str, str]] = []
    seen_dests: set[str] = set()
    has_wildcard = False
    for rule in entry["layout"]:
        src_base = rule["from"]
        dst_base = rule["to"]
        if rule.get("subtree") is True:
            has_wildcard = True
        elif "files" in rule:
            for rel in rule["files"]:
                src_rel = src_base + rel
                dst_rel = dst_base + rel
                if dst_rel in seen_dests:
                    fail(f"pins.json: vendored[{entry['name']}] duplicate layout destination {dst_rel}")
                seen_dests.add(dst_rel)
                pairs.append((src_rel, dst_rel))
        else:
            if dst_base in seen_dests:
                fail(f"pins.json: vendored[{entry['name']}] duplicate layout destination {dst_base}")
            seen_dests.add(dst_base)
            pairs.append((src_base, dst_base))
    return pairs, has_wildcard


def validate_pins(pins: dict) -> None:
    if not isinstance(pins, dict):
        fail("pins.json: top-level value must be an object")
    expected_top = {"schema_version", "toolchain", "sources", "vendored", "expect"}
    if set(pins.keys()) != expected_top:
        fail(f"pins.json: top-level keys must be {sorted(expected_top)}, got {sorted(pins.keys())}")
    if pins.get("schema_version") != 2:
        fail(f"pins.json: expected schema_version 2, got {pins.get('schema_version')!r}")

    _check_no_spdx_header(pins, "pins")

    tc = pins["toolchain"]
    if not isinstance(tc, dict) or not isinstance(tc.get("base_image"), str) or not tc["base_image"]:
        fail("pins.json: toolchain.base_image must be a non-empty string")
    if not _is_safe_relpath(tc.get("apt_packages", "")):
        fail("pins.json: toolchain.apt_packages must be a safe relative path")

    if not isinstance(pins["sources"], list) or not pins["sources"]:
        fail("pins.json: sources must be a non-empty list")
    source_names: set[str] = set()
    valid_source_kinds = {"git", "sdk-git", "archive", "tarball", "file"}
    for idx, src in enumerate(pins["sources"]):
        if not isinstance(src, dict):
            fail(f"pins.json: sources[{idx}] must be an object")
        name = src.get("name")
        if not isinstance(name, str) or not name or name in source_names:
            fail(f"pins.json: sources[{idx}] invalid or duplicate name {name!r}")
        source_names.add(name)
        if src.get("kind") not in valid_source_kinds:
            fail(f"pins.json: sources[{name}] invalid kind {src.get('kind')!r}")
        for req_str in ("url", "pin", "license"):
            if not isinstance(src.get(req_str), str) or not src[req_str]:
                fail(f"pins.json: sources[{name}].{req_str} must be a non-empty string")
        sha = src.get("sha256")
        if sha is not None and (not isinstance(sha, str) or not HEX64_RE.fullmatch(sha)):
            fail(f"pins.json: sources[{name}].sha256 must be null or 64-hex lowercase")

    if not isinstance(pins["vendored"], list) or not pins["vendored"]:
        fail("pins.json: vendored must be a non-empty list")
    vendored_names: set[str] = set()
    for idx, entry in enumerate(pins["vendored"]):
        if not isinstance(entry, dict):
            fail(f"pins.json: vendored[{idx}] must be an object")
        name = entry.get("name")
        if not isinstance(name, str) or not name or name in vendored_names or name in source_names:
            fail(f"pins.json: vendored[{idx}] invalid, duplicate, or colliding name {name!r}")
        vendored_names.add(name)
        kind = entry.get("kind")
        if kind not in {"tarball", "git"}:
            fail(f"pins.json: vendored[{name}].kind must be 'tarball' or 'git', got {kind!r}")
        if not isinstance(entry.get("url"), str) or not entry["url"]:
            fail(f"pins.json: vendored[{name}].url must be a non-empty string")
        if not isinstance(entry.get("pin"), str) or not HEX40_RE.fullmatch(entry["pin"]):
            fail(f"pins.json: vendored[{name}].pin must be a 40-hex commit SHA")
        if not isinstance(entry.get("license"), str) or not entry["license"]:
            fail(f"pins.json: vendored[{name}].license must be a non-empty string")
        dest = entry.get("dest", "")
        if not _is_safe_relpath(dest) or dest.endswith("/"):
            fail(f"pins.json: vendored[{name}].dest must be a safe relative path without trailing slash")
        manifest = entry.get("manifest", "")
        if not _is_safe_relpath(manifest) or manifest.endswith("/"):
            fail(f"pins.json: vendored[{name}].manifest must be a safe relative path without trailing slash")

        if kind == "tarball":
            archive = entry.get("archive", "")
            if not _is_safe_relpath(archive) or archive.endswith("/"):
                fail(f"pins.json: vendored[{name}].archive must be a safe relative path")
            asha = entry.get("archive_sha256")
            if not isinstance(asha, str) or not HEX64_RE.fullmatch(asha):
                fail(f"pins.json: vendored[{name}].archive_sha256 must be 64-hex lowercase")

        layout = entry.get("layout")
        if not isinstance(layout, list) or not layout:
            fail(f"pins.json: vendored[{name}].layout must be a non-empty ordered list")
        dest_prefix = dest + "/"
        for r_idx, rule in enumerate(layout):
            if not isinstance(rule, dict):
                fail(f"pins.json: vendored[{name}].layout[{r_idx}] must be an object")
            if set(rule.keys()) - {"from", "to", "files", "subtree"}:
                fail(f"pins.json: vendored[{name}].layout[{r_idx}] has unknown keys")
            src_from = rule.get("from")
            dst_to = rule.get("to")
            if not _is_safe_relpath(src_from, allow_empty=True):
                fail(f"pins.json: vendored[{name}].layout[{r_idx}].from is invalid: {src_from!r}")
            if not _is_safe_relpath(dst_to):
                fail(f"pins.json: vendored[{name}].layout[{r_idx}].to is invalid: {dst_to!r}")
            dst_norm = dst_to.rstrip("/")
            if dst_norm != dest and not dst_norm.startswith(dest_prefix):
                fail(f"pins.json: vendored[{name}].layout[{r_idx}].to ({dst_to}) is outside dest ({dest})")
            has_files = "files" in rule
            has_subtree = "subtree" in rule
            if has_files == has_subtree:
                fail(
                    f"pins.json: vendored[{name}].layout[{r_idx}] must declare exactly one of "
                    "'files' (explicit list) or 'subtree' (whole tree); an unmarked rule used to "
                    "mean 'copy this exact path' and is now rejected"
                )
            if not (src_from == "" or src_from.endswith("/")) or not dst_to.endswith("/"):
                fail(
                    f"pins.json: vendored[{name}].layout[{r_idx}] requires a trailing '/' on from "
                    "(or an empty from for the source root) and on to"
                )
            if has_subtree:
                if rule["subtree"] is not True:
                    fail(f"pins.json: vendored[{name}].layout[{r_idx}].subtree must be true")
                if src_from == "" and kind != "git":
                    fail(f"pins.json: vendored[{name}].layout[{r_idx}].subtree over a whole archive is not supported")
            else:
                files = rule["files"]
                if not isinstance(files, list) or not files:
                    fail(f"pins.json: vendored[{name}].layout[{r_idx}].files must be a non-empty list")
                for rel in files:
                    if not _is_safe_relpath(rel) or rel.endswith("/"):
                        fail(f"pins.json: vendored[{name}].layout[{r_idx}].files invalid path {rel!r}")

        if "ignore" in entry:
            ignores = entry["ignore"]
            if not isinstance(ignores, list):
                fail(f"pins.json: vendored[{name}].ignore must be a list")
            for ig in ignores:
                if not _is_safe_relpath(ig) or not ig.endswith("/"):
                    fail(f"pins.json: vendored[{name}].ignore entries must end with '/': {ig!r}")

        tree = entry.get("tree")
        if not isinstance(tree, dict) or set(tree.keys()) != {"sha256", "file_count"}:
            fail(f"pins.json: vendored[{name}].tree must have exact keys sha256 and file_count")
        if not isinstance(tree["sha256"], str) or not HEX64_RE.fullmatch(tree["sha256"]):
            fail(f"pins.json: vendored[{name}].tree.sha256 must be 64-hex lowercase")
        fc = tree["file_count"]
        if not isinstance(fc, int) or isinstance(fc, bool) or fc <= 0:
            fail(f"pins.json: vendored[{name}].tree.file_count must be a positive integer")

        pairs, has_wildcard = resolve_layout_rules(entry)
        if not has_wildcard and len(pairs) != fc:
            fail(
                f"pins.json: vendored[{name}] explicit layout file count ({len(pairs)}) "
                f"does not match tree.file_count ({fc})"
            )

    if not isinstance(pins["expect"], list) or not pins["expect"]:
        fail("pins.json: expect must be a non-empty list")
    expect_names: set[str] = set()
    for idx, exp in enumerate(pins["expect"]):
        if not isinstance(exp, dict):
            fail(f"pins.json: expect[{idx}] must be an object")
        name = exp.get("name")
        if not isinstance(name, str) or not name or name in expect_names:
            fail(f"pins.json: expect[{idx}] invalid or duplicate name {name!r}")
        expect_names.add(name)


def load_pins(pins_path: pathlib.Path) -> dict:
    if not pins_path.is_file():
        fail(f"pins file missing ({pins_path})")
    with pins_path.open("r", encoding="utf-8") as f:
        try:
            pins = json.load(f)
        except json.JSONDecodeError as exc:
            fail(f"pins file invalid JSON ({pins_path}): {exc}")
    validate_pins(pins)
    return pins


def by_name(items: list[dict], key: str = "name") -> dict[str, dict]:
    return {item[key]: item for item in items}


def _codeload_hint(url: str) -> str:
    if "codeload.github.com" in url:
        return (
            " (note: GitHub codeload archives are not guaranteed byte-stable over time; "
            "check the extracted tree against tree.sha256 before assuming tampering)"
        )
    return ""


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
        fail(f"download ({url}): expected {expected_sha256}, got {actual}{_codeload_hint(url)}")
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


def walk_tree_files(dest_root: pathlib.Path, engine: pathlib.Path, ignores: tuple[str, ...]) -> tuple[set[str], list[str]]:
    regular_files: set[str] = set()
    non_regular: list[str] = []

    for dirpath, dirnames, filenames in os.walk(dest_root, topdown=True, followlinks=False):
        rel_dir = os.path.relpath(dirpath, dest_root)
        prefix = "" if rel_dir == "." else pathlib.PurePosixPath(rel_dir).as_posix() + "/"

        kept_dirs: list[str] = []
        for d in sorted(dirnames):
            d_rel = prefix + d + "/"
            if any(d_rel == ig or d_rel.startswith(ig) for ig in ignores):
                continue
            dp = pathlib.Path(dirpath) / d
            if dp.is_symlink():
                non_regular.append(dp.relative_to(engine).as_posix())
                continue
            kept_dirs.append(d)
        dirnames[:] = kept_dirs

        for fn in sorted(filenames):
            fp = pathlib.Path(dirpath) / fn
            if fp.is_symlink() or not fp.is_file():
                non_regular.append(fp.relative_to(engine).as_posix())
                continue
            regular_files.add(fp.relative_to(engine).as_posix())

    return regular_files, non_regular


def compute_vendored_tree(entry: dict, engine: pathlib.Path) -> tuple[bytes, str, int, list[str]]:
    errors: list[str] = []
    name = entry["name"]
    dest_root = engine / entry["dest"]
    if dest_root.is_symlink() or not dest_root.is_dir():
        errors.append(f"FAIL: vendored:{name} ({dest_root}): missing directory")
        return b"", "", 0, errors

    ignores = tuple(entry.get("ignore", []))
    disk_files, non_regular = walk_tree_files(dest_root, engine, ignores)
    if non_regular:
        errors.append(f"FAIL: vendored:{name} ({dest_root}): non-regular/symlink entries: {', '.join(non_regular)}")

    pairs, has_wildcard = resolve_layout_rules(entry)
    if not has_wildcard:
        expected_dests = {dst for _, dst in pairs}
        unaccounted = sorted(disk_files - expected_dests)
        missing = sorted(expected_dests - disk_files)
        if unaccounted:
            errors.append(
                f"FAIL: vendored:{name} ({dest_root}): unaccounted file(s) not listed in layout: {', '.join(unaccounted)}"
            )
        if missing:
            errors.append(
                f"FAIL: vendored:{name} ({dest_root}): missing file(s): {', '.join(missing)}"
            )
    elif entry["kind"] == "git":
        if not (dest_root / ".git").exists():
            errors.append(f"FAIL: vendored:{name} ({dest_root}): missing .git directory for git layout accounting")
        else:
            res = subprocess.run(
                ["git", "-C", str(dest_root), "ls-tree", "-r", "--name-only", entry["pin"]],
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            if res.returncode != 0:
                errors.append(
                    f"FAIL: vendored:{name} ({dest_root}): git ls-tree failed for {entry['pin']}: {res.stderr.strip()}"
                )
            else:
                dest_prefix = entry["dest"].rstrip("/") + "/"
                tracked_dests: set[str] = set()
                for rel in res.stdout.splitlines():
                    if not rel:
                        continue
                    rel_slash = rel + "/"
                    if any(rel_slash == ig or rel_slash.startswith(ig) for ig in ignores):
                        continue
                    tracked_dests.add(dest_prefix + rel)
                unaccounted = sorted(disk_files - tracked_dests)
                missing = sorted(tracked_dests - disk_files)
                if unaccounted:
                    errors.append(
                        f"FAIL: vendored:{name} ({dest_root}): unaccounted file(s) not listed in layout: {', '.join(unaccounted)}"
                    )
                if missing:
                    errors.append(
                        f"FAIL: vendored:{name} ({dest_root}): missing file(s): {', '.join(missing)}"
                    )

    lines: list[str] = []
    for rel in sorted(disk_files, key=lambda p: p.encode("utf-8")):
        lines.append(f"{rel}\t{sha256_file(engine / rel)}\n")
    manifest_bytes = "".join(lines).encode("utf-8")
    actual_sha = hashlib.sha256(manifest_bytes).hexdigest()
    actual_count = len(lines)

    expected_count = entry["tree"]["file_count"]
    expected_sha = entry["tree"]["sha256"]
    if actual_count != expected_count:
        errors.append(
            f"FAIL: vendored:{name} ({dest_root}) file count: expected {expected_count}, got {actual_count}"
        )
    if actual_sha != expected_sha:
        errors.append(
            f"FAIL: vendored:{name} ({dest_root}) tree sha256: expected {expected_sha}, got {actual_sha}"
        )

    return manifest_bytes, actual_sha, actual_count, errors


def write_manifest(engine: pathlib.Path, entry: dict, manifest_bytes: bytes) -> pathlib.Path:
    manifest_path = engine / entry["manifest"]
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = manifest_path.with_name(manifest_path.name + ".part")
    tmp.write_bytes(manifest_bytes)
    tmp.replace(manifest_path)
    return manifest_path


def fetch_vendored_entry(entry: dict, engine: pathlib.Path, cache: pathlib.Path | None) -> None:
    name = entry["name"]
    dest_root = engine / entry["dest"]

    if entry["kind"] == "tarball":
        archive_path = engine / entry["archive"]
        cache_file = (cache / "downloads" / f"{name}-{entry['pin']}.tar.gz") if cache else None
        download_verified(entry["url"], archive_path, entry["archive_sha256"], cache_file)

        manifest_bytes, actual_sha, actual_count, errors = compute_vendored_tree(entry, engine)
        if errors:
            pairs, has_wildcard = resolve_layout_rules(entry)
            if has_wildcard:
                fail(f"vendored:{name}: wildcard tarball layout extraction is not supported")
            dest_root.parent.mkdir(parents=True, exist_ok=True)
            staging = pathlib.Path(tempfile.mkdtemp(prefix=f".{name}-staging-", dir=dest_root.parent))
            try:
                top_prefix = f"{name}-{entry['pin']}/"
                dest_prefix = entry["dest"].rstrip("/") + "/"
                with tarfile.open(archive_path, "r:gz") as tf:
                    members = {m.name: m for m in tf.getmembers()}
                    for src_rel, dst_rel in pairs:
                        member_name = top_prefix + src_rel
                        member = members.get(member_name)
                        if member is None or not member.isfile():
                            fail(f"vendored:{name} archive missing regular file: {member_name}")
                        extracted = tf.extractfile(member)
                        if extracted is None:
                            fail(f"vendored:{name} archive unreadable member: {member_name}")
                        data = extracted.read()
                        if not dst_rel.startswith(dest_prefix):
                            fail(f"vendored:{name}: destination {dst_rel} outside {entry['dest']}")
                        rel_inside = dst_rel[len(dest_prefix):]
                        target = staging / rel_inside
                        target.parent.mkdir(parents=True, exist_ok=True)
                        target.write_bytes(data)
                        os.chmod(target, 0o755 if (member.mode & 0o111) else 0o644)
                if dest_root.exists():
                    shutil.rmtree(dest_root)
                staging.rename(dest_root)
            finally:
                if staging.exists():
                    shutil.rmtree(staging)

            manifest_bytes, actual_sha, actual_count, errors = compute_vendored_tree(entry, engine)
            if errors:
                for err in errors:
                    print(err, file=sys.stderr)
                fail(f"vendored:{name} failed tree verification after extraction")

    elif entry["kind"] == "git":
        mirror = (cache / "git" / f"{name}.git") if cache else None
        fetch_git_commit(entry["url"], entry["pin"], dest_root, mirror, ref=entry.get("ref"))
        manifest_bytes, actual_sha, actual_count, errors = compute_vendored_tree(entry, engine)
        if errors:
            for err in errors:
                print(err, file=sys.stderr)
            fail(f"vendored:{name} failed tree verification after checkout")
    else:
        fail(f"vendored:{name}: unsupported kind {entry['kind']}")

    write_manifest(engine, entry, manifest_bytes)
    print(f"vendored fetched: {name} tree_sha256={actual_sha} files={actual_count} manifest={entry['manifest']}")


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
        print(f"    url    : {s['url']}")
        print(f"    license: {s['license']}")
    print()
    print(f"VENDORED TREES ({len(pins['vendored'])} sources)")
    for v in pins["vendored"]:
        print(f"  {v['name']:<26} {v['kind']:<9} {v['pin']}  -> {v['dest']}")
        if v.get("archive_sha256"):
            print(f"    archive_sha256 : {v['archive_sha256']}")
        print(f"    tree_sha256    : {v['tree']['sha256']}  (files={v['tree']['file_count']})")
        print(f"    manifest       : {v['manifest']}")
        print(f"    layout_rules   : {len(v['layout'])}")
        print(f"    url            : {v['url']}")
        print(f"    license        : {v['license']}")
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
        if isinstance(val, (dict, list)):
            print(json.dumps(val, sort_keys=True))
        else:
            print("" if val is None else val)
        return 0
    if key == "vendored.names":
        for v in pins["vendored"]:
            print(v["name"])
        return 0
    if parts[0] == "vendored" and len(parts) >= 3:
        cur: object = by_name(pins["vendored"]).get(parts[1])
        if cur is None:
            fail(f"unknown vendored entry: {key}")
        for field in parts[2:]:
            if not isinstance(cur, dict) or field not in cur:
                fail(f"unknown vendored key: {key}")
            cur = cur[field]
        if isinstance(cur, (dict, list)):
            print(json.dumps(cur, sort_keys=True))
        else:
            print("" if cur is None else cur)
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
    fail(f"unknown get key: {key}")
    return 1


def cmd_fetch_engine(pins: dict, dest: pathlib.Path, cache: pathlib.Path | None) -> int:
    eng = by_name(pins["sources"])["fallout2-ce"]
    mirror = (cache / "git" / "fallout2-ce.git") if cache else None
    fetch_git_commit(eng["url"], eng["pin"], dest, mirror)
    return 0


def cmd_fetch(
    pins: dict,
    engine: pathlib.Path,
    cache: pathlib.Path | None,
    native_only: bool = False,
    vendored_only: bool = False,
) -> int:
    if native_only and vendored_only:
        fail("fetch: --native-only and --vendored-only are mutually exclusive")

    vendored = by_name(pins["vendored"])
    if native_only:
        fetch_vendored_entry(vendored["ps5-native-app-boilerplate"], engine, cache)
        return 0

    for entry in pins["vendored"]:
        fetch_vendored_entry(entry, engine, cache)

    if vendored_only:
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

    # 5. One-shot lapy.elf helper SDK + ps5log inputs (populated for offline build-lapy-helper.py)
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


def cmd_verify(
    pins: dict,
    root: pathlib.Path,
    engine: pathlib.Path,
    vendored_only: bool,
    native_only: bool = False,
) -> int:
    if native_only and vendored_only:
        fail("verify: --native-only and --vendored-only are mutually exclusive")

    errors: list[str] = []

    def check(item: str, path: pathlib.Path, expected: str, actual: str | None, hint: str = "") -> None:
        if actual != expected:
            errors.append(
                f"FAIL: {item} ({path}): expected {expected}, got {actual if actual is not None else 'missing'}{hint}"
            )

    apt_file = root / pins["toolchain"]["apt_packages"]
    if not apt_file.is_file() or apt_file.stat().st_size == 0:
        errors.append(f"FAIL: toolchain.apt_packages ({apt_file}): missing or empty")

    sources = by_name(pins["sources"])
    eng = sources["fallout2-ce"]
    check("source:fallout2-ce", engine, eng["pin"], git_rev(engine))

    vendored_entries = [by_name(pins["vendored"])["ps5-native-app-boilerplate"]] if native_only else pins["vendored"]
    verified_summaries: list[str] = []
    for entry in vendored_entries:
        _, actual_sha, actual_count, tree_errors = compute_vendored_tree(entry, engine)
        errors.extend(tree_errors)
        if not tree_errors:
            verified_summaries.append(f"{entry['name']}={actual_sha[:12]}/{actual_count}")
        if entry["kind"] == "git":
            dest_root = engine / entry["dest"]
            check(f"vendored:{entry['name']}.git_rev", dest_root, entry["pin"], git_rev(dest_root))
            if (dest_root / ".git").exists():
                dirty = subprocess.check_output(
                    ["git", "-C", str(dest_root), "status", "--porcelain", "--untracked-files=no"],
                    text=True,
                ).strip()
                if dirty:
                    errors.append(f"FAIL: vendored:{entry['name']} ({dest_root}): local modifications present")
        elif entry["kind"] == "tarball" and not vendored_only and not native_only:
            archive_path = engine / entry["archive"]
            check(
                f"vendored:{entry['name']}.archive",
                archive_path,
                entry["archive_sha256"],
                sha256_file(archive_path) if archive_path.is_file() else None,
                _codeload_hint(entry["url"]),
            )

    if not vendored_only and not native_only:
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
            _codeload_hint(sdl["url"]),
        )
        sdl_marker = engine / sdl["dest"] / ".fallout-patched"
        if not sdl_marker.is_file():
            errors.append(f"FAIL: source:SDL ({sdl_marker}): expected patched marker, got missing")

        zlib = sources["zlib"]
        zlib_dest = engine / zlib["dest"]
        check("source:zlib", zlib_dest, zlib["pin"], git_rev(zlib_dest))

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
    mode = "native-only" if native_only else ("vendored-only" if vendored_only else "full")
    print(
        f"pins verified: engine={eng['pin'][:12]} vendored={len(vendored_entries)} "
        f"({', '.join(verified_summaries)}) mode={mode}"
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

    sub.add_parser("validate", parents=[common], help="Validate deps/pins.json schema")
    sub.add_parser("show", parents=[common], help="Print human-readable pin summary")

    p_get = sub.add_parser("get", parents=[common], help="Print a value from pins.json")
    p_get.add_argument("key")

    p_fe = sub.add_parser("fetch-engine", parents=[common], help="Fetch pinned engine checkout")
    p_fe.add_argument("--dest", required=True)
    p_fe.add_argument("--cache")

    p_f = sub.add_parser("fetch", parents=[common], help="Fetch and verify vendored trees and cross-build inputs")
    p_f.add_argument("--engine", required=True)
    p_f.add_argument("--cache")
    p_f.add_argument("--native-only", action="store_true", help="Fetch and verify only ps5/native tooling")
    p_f.add_argument("--vendored-only", action="store_true", help="Fetch and verify only vendored[] trees")

    p_v = sub.add_parser(
        "verify",
        parents=[common],
        help="Verify pinned engine, vendored trees, and sources",
        description=(
            "Check every pinned input against the tree. The engine checkout is "
            "required because the pinned sources and fetched vendored trees only "
            "exist once the patch series is applied and tools/pins.sh fetch has "
            "populated the tree — pass the same directory you gave tools/build.sh: "
            "tools/pins.sh verify --engine /path/to/fallout2-ce"
        ),
    )
    p_v.add_argument("--engine", help="engine checkout to verify (required; contains the applied tree)")
    p_v.add_argument("--vendored-only", action="store_true", help="Verify only engine pin and vendored[] trees")
    p_v.add_argument("--native-only", action="store_true", help="Verify only engine pin and ps5/native tooling tree")

    p_ve = sub.add_parser("verify-expect", parents=[common], help="Verify staged output against expect[]")
    p_ve.add_argument("--dist", required=True)
    p_ve.add_argument("--engine")

    args = parser.parse_args(argv)
    pins_path = pathlib.Path(args.pins)
    pins = load_pins(pins_path)

    if args.cmd == "validate":
        print(f"pins schema valid (v{pins['schema_version']})")
        return 0
    if args.cmd == "show":
        return cmd_show(pins)
    if args.cmd == "get":
        return cmd_get(pins, args.key)
    if args.cmd == "fetch-engine":
        return cmd_fetch_engine(pins, pathlib.Path(args.dest), pathlib.Path(args.cache) if args.cache else None)
    if args.cmd == "fetch":
        return cmd_fetch(
            pins,
            pathlib.Path(args.engine),
            pathlib.Path(args.cache) if args.cache else None,
            args.native_only,
            args.vendored_only,
        )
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
        return cmd_verify(pins, root, pathlib.Path(args.engine), args.vendored_only, args.native_only)
    if args.cmd == "verify-expect":
        return cmd_verify_expect(pins, root, pathlib.Path(args.dist), pathlib.Path(args.engine) if args.engine else None)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
PY
