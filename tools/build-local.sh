#!/usr/bin/env bash
# Local front door: build/reuse the pinned Ubuntu 24.04 Docker image and run tools/build.sh inside it.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
out="$root/dist"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/fallout2-ce-ps5"
engine=""
rebuild=0
print_image_tag=0

usage() {
    cat <<'EOF'
usage: tools/build-local.sh [--out DIR] [--cache DIR] [--engine DIR] [--rebuild] [--print-image-tag]

Builds or reuses the pinned Docker image and runs tools/build.sh inside it.
  --out DIR           Output directory (default: ./dist)
  --cache DIR         Persistent download/git cache (default: ~/.cache/fallout2-ce-ps5)
  --engine DIR        Optional host engine checkout mounted into the container
  --rebuild           Force rebuilding the Docker image even if present
  --print-image-tag   Print the computed image tag and exit
EOF
}

while (($#)); do
    case $1 in
    --out) out=$2; shift 2 ;;
    --cache) cache=$2; shift 2 ;;
    --engine) engine=$2; shift 2 ;;
    --rebuild) rebuild=1; shift ;;
    --print-image-tag) print_image_tag=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

hash=$(cd "$root" && sha256sum Dockerfile deps/apt-packages.txt deps/pins.json | sha256sum | awk '{print substr($1, 1, 12)}')
image="fallout2-ce-ps5-build:${hash}"

if (( print_image_tag )); then
    echo "$image"
    exit 0
fi

if (( ! rebuild )) && docker image inspect "$image" >/dev/null 2>&1; then
    echo "Reusing Docker image: $image"
else
    echo "Building Docker image: $image"
    docker build -t "$image" -f "$root/Dockerfile" "$root"
fi

mkdir -p "$out" "$cache"
out_abs=$(cd "$out" && pwd)
cache_abs=$(cd "$cache" && pwd)

rw_opt=""
ro_opt=":ro"
if command -v getenforce >/dev/null 2>&1 && [[ $(getenforce 2>/dev/null || true) == Enforcing ]]; then
    rw_opt=":z"
    ro_opt=":ro,z"
fi

docker_args=(
    --rm
    --user "$(id -u):$(id -g)"
    -e HOME=/tmp
    -e GIT_CONFIG_COUNT=1
    -e GIT_CONFIG_KEY_0=safe.directory
    -e 'GIT_CONFIG_VALUE_0=*'
    -v "$root:/work/repo${ro_opt}"
    -v "$cache_abs:/work/cache${rw_opt}"
    -v "$out_abs:/work/out${rw_opt}"
)

build_args=(--cache /work/cache --out /work/out)
if [[ -n $engine ]]; then
    mkdir -p "$engine"
    engine_abs=$(cd "$engine" && pwd)
    docker_args+=(-v "$engine_abs:/work/engine${rw_opt}")
    build_args+=(--engine /work/engine)
else
    # Use a fixed in-container path so compiler __FILE__/build paths stay identical across runs and CI.
    build_args+=(--engine /tmp/fallout2-ce-build)
fi

docker run "${docker_args[@]}" "$image" \
    bash /work/repo/tools/build.sh "${build_args[@]}"

title_id=$(bash "$root/tools/pins.sh" get expect.title_zip.title_id)
echo "Image: $image"
echo "Output: $out_abs/$title_id.zip"
cat "$out_abs/$title_id.zip.sha256"
