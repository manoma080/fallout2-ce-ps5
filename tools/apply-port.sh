#!/usr/bin/env bash
# Apply the port's patch series, in dependency order, to a pristine engine
# checkout at the pinned commit.
#
# Every patch after 0004 was produced against the tree left by the patch before
# it, so the order below is not cosmetic: a slice that builds on another one
# must come later. The resulting tree is the one that was cross-built and tested
# on the console (see README, "How the port is put together").
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 CLEAN_ENGINE_CHECKOUT" >&2; exit 2; }
engine=$(cd -- "$1" && pwd)
pin=$(bash "$root/tools/pins.sh" get source.fallout2-ce.pin)
[[ $(git -C "$engine" rev-parse --show-toplevel) == "$engine" ]] || { echo 'Expected engine checkout root' >&2; exit 1; }
[[ $(git -C "$engine" rev-parse HEAD) == "$pin" ]] || { echo "Expected engine commit $pin" >&2; exit 1; }
[[ -z $(git -C "$engine" status --porcelain) ]] || { echo 'Engine checkout must be clean' >&2; exit 1; }

# Ordered series. Keep 0100 last: it replaces the launcher artwork and is
# independent of the source slices, so new slices take the next free 00NN.
patches=(
    0001-native-software-core.patch
    0002-dualsense-input.patch
    0003-data-path-and-launcher-icon.patch
    0004-use-app-sandbox.patch
    0005-explicit-storage-roots.patch
    0006-disable-native-keyboard-ime.patch
    0007-native-text-dialog.patch
    0008-shared-filename-dialog.patch
    0009-display-override.patch
    0010-cursor-speed.patch
    0011-right-stick-map-pan.patch
    0012-right-stick-pan-cadence.patch
    0013-external-keyboard-mouse.patch
    0014-circle-back-and-ui-scale.patch
    0015-l2-r2-trigger-shortcuts.patch
    0016-control-override.patch
    0017-l3-end-turn-touchpad-map.patch
    0018-data-elevation-and-migration.patch
    0019-self-contained-native-tooling.patch
    0020-seed-screen-settings.patch
    0021-reproducible-zip.patch
    0022-seed-screen-on-migration.patch
    0100-launcher-icon.patch
)
for name in "${patches[@]}"; do
    patch="$root/patches/$name"
    [[ -f $patch ]] || { echo "Missing patch $name" >&2; exit 1; }
    git -C "$engine" apply --whitespace=nowarn "$patch" || {
        echo "Failed at $name; use a fresh checkout to retry" >&2
        exit 1
    }
done
