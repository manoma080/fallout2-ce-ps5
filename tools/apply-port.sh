#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 CLEAN_ENGINE_CHECKOUT" >&2; exit 2; }
engine=$(cd -- "$1" && pwd)
pin=df05015d97fed0b2c00ae7d3b13d0cd8711490a7
[[ $(git -C "$engine" rev-parse --show-toplevel) == "$engine" ]] || { echo 'Expected engine checkout root' >&2; exit 1; }
[[ $(git -C "$engine" rev-parse HEAD) == "$pin" ]] || { echo "Expected engine commit $pin" >&2; exit 1; }
[[ -z $(git -C "$engine" status --porcelain) ]] || { echo 'Engine checkout must be clean' >&2; exit 1; }
patches=("$root"/patches/*.patch)
for patch in "${patches[@]}"; do
    git -C "$engine" apply --whitespace=nowarn "$patch" || {
        echo "Failed at $patch; use a fresh checkout to retry" >&2
        exit 1
    }
done
