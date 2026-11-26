#!/usr/bin/env bash
# Single entry point to fetch, patch, verify, cross-build, test, and stage PPSA99742.zip.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
out="$root/dist"
engine=""
cache=""
skip_fetch=0

usage() {
    cat <<'EOF'
usage: tools/build.sh [--engine DIR] [--out DIR] [--cache DIR] [--skip-fetch]

Builds PPSA99742.zip from deps/pins.json and patches/.
  --engine DIR    Engine checkout directory (defaults to a fresh pinned checkout)
  --out DIR       Output directory for PPSA99742.zip and .sha256 (default: ./dist)
  --cache DIR     Download and git mirror cache directory
  --skip-fetch    Skip fetching ps5/.deps and ps5/native (still verifies all pins)
EOF
}

while (($#)); do
    case $1 in
    --engine) engine=$2; shift 2 ;;
    --out) out=$2; shift 2 ;;
    --cache) cache=$2; shift 2 ;;
    --skip-fetch) skip_fetch=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    echo "OS: ${PRETTY_NAME:-unknown}"
fi
clang-18 --version | head -n1
ld.lld-18 --version | head -n1
cmake --version | head -n1
ninja --version | head -n1

cache_args=()
if [[ -n $cache ]]; then
    mkdir -p "$cache"
    cache_args=(--cache "$cache")
fi

if [[ -z $engine ]]; then
    engine="$work/fallout2-ce"
    bash "$root/tools/pins.sh" fetch-engine --dest "$engine" "${cache_args[@]}"
elif [[ ! -e $engine/.git ]]; then
    bash "$root/tools/pins.sh" fetch-engine --dest "$engine" "${cache_args[@]}"
fi

bash "$root/tools/apply-port.sh" "$engine"

if (( ! skip_fetch )); then
    bash "$root/tools/pins.sh" fetch --engine "$engine" "${cache_args[@]}"
fi

bash "$root/tools/pins.sh" verify --engine "$engine"

(cd "$engine" && bash ps5/build.sh)
(cd "$engine" && bash ps5/test-keyboard-link.sh)

stage_dir="$work/stage"
(cd "$engine" && PS5_ICON_PATH="$root/assets/icon0.png" bash ps5/stage.sh "$stage_dir")

bash "$root/tools/pins.sh" verify-expect --dist "$stage_dir" --engine "$engine"

title_id=$(bash "$root/tools/pins.sh" get expect.title_zip.title_id)
mkdir -p "$out"
rm -rf "$out/$title_id" "$out/$title_id.zip" "$out/$title_id.zip.sha256" "$out/self-inspect.txt"
mv "$stage_dir/$title_id" "$stage_dir/$title_id.zip" "$stage_dir/$title_id.zip.sha256" "$stage_dir/self-inspect.txt" "$out/"

echo "Staged $out/$title_id.zip"
(cd "$out" && sha256sum "$title_id/eboot.bin" "$title_id/lapy.elf" "$title_id/sce_module/libc.prx" "$title_id.zip")
