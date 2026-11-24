#!/usr/bin/env bash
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
bash "$engine/ps5/test-startup.sh"
bash "$engine/ps5/test-controller.sh"
