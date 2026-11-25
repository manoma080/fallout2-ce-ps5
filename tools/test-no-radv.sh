#!/usr/bin/env bash
# Fail if PS5 build inputs, scripts, staged docs, or GitHub workflows reference
# RADV, Mesa, or any Vulkan driver. PS5_Vulkan is used only for the native CRT,
# ps5-native-tool, and libc.prx; this title renders with SDL2 software rendering
# into VideoOut.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 APPLIED_ENGINE_CHECKOUT" >&2; exit 2; }
engine=$(cd -- "$1" && pwd)

test -f "$engine/ps5/build.sh" || { echo "missing $engine/ps5/build.sh" >&2; exit 1; }
test -f "$engine/ps5/stage.sh" || { echo "missing $engine/ps5/stage.sh" >&2; exit 1; }
test -d "$engine/ps5/tools" || { echo "missing $engine/ps5/tools" >&2; exit 1; }
test -f "$root/.github/workflows/build-title.yml" || { echo "missing build-title.yml" >&2; exit 1; }

python3 - "$engine/ps5" "$root/.github/workflows" <<'PY'
from pathlib import Path
import re
import sys

ps5_dir = Path(sys.argv[1])
workflows_dir = Path(sys.argv[2])

FORBIDDEN_BUILD = re.compile(r"radv|libvulkan|ps5_mesa|vulkan_radeon|build-radv", re.I)
FORBIDDEN_STALE_DOC = re.compile(
    r"ps5-radv-build|build-radv|libvulkan|ps5_mesa|vulkan_radeon|ps5_vulkan_study_root|vulkan-study",
    re.I,
)
FORBIDDEN_WORKFLOW_STUDY = re.compile(r"ps5_vulkan_study_root|vulkan-study", re.I)

errors: list[str] = []


def scan_lines(path: Path, patterns: list[re.Pattern[str]], label: str) -> None:
    text = path.read_text(encoding="utf-8", errors="ignore")
    for lineno, line in enumerate(text.splitlines(), 1):
        for pat in patterns:
            if pat.search(line):
                errors.append(f"{label}:{lineno}: {line.strip()}")


# 1. Every regular file under ps5/ (excluding .deps/, build/, and prose docs)
for path in sorted(ps5_dir.rglob("*")):
    if not path.is_file():
        continue
    rel = path.relative_to(ps5_dir)
    if rel.parts[0] in {".deps", "build"}:
        continue
    if rel.as_posix() in {"README.md", "NOTICES.md"}:
        continue
    scan_lines(path, [FORBIDDEN_BUILD], f"ps5/{rel.as_posix()}")

# 2. Staged ps5/README.md fenced code blocks and all lines of ps5/{README,NOTICES}.md
ps5_readme = ps5_dir / "README.md"
if ps5_readme.is_file():
    in_fence = False
    for lineno, line in enumerate(ps5_readme.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
        stripped = line.lstrip()
        if stripped.startswith("```"):
            in_fence = not in_fence
            continue
        if in_fence and (FORBIDDEN_BUILD.search(line) or FORBIDDEN_WORKFLOW_STUDY.search(line)):
            errors.append(f"ps5/README.md (code block):{lineno}: {line.strip()}")
        if FORBIDDEN_STALE_DOC.search(line):
            errors.append(f"ps5/README.md:{lineno}: {line.strip()}")

ps5_notices = ps5_dir / "NOTICES.md"
if ps5_notices.is_file():
    scan_lines(ps5_notices, [FORBIDDEN_STALE_DOC], "ps5/NOTICES.md")

# 3. Every workflow YAML under .github/workflows/
for pattern in ("*.yml", "*.yaml"):
    for path in sorted(workflows_dir.glob(pattern)):
        scan_lines(
            path,
            [FORBIDDEN_BUILD, FORBIDDEN_WORKFLOW_STUDY],
            f".github/workflows/{path.name}",
        )

if errors:
    for err in errors:
        print(f"no-radv guard failed: {err}", file=sys.stderr)
    sys.exit(1)

print("no-radv guard passed")
PY
