# Fallout 2 CE for PlayStation 5

A native PlayStation 5 homebrew port of [Fallout 2 Community Edition](https://github.com/fallout2-ce/fallout2-ce),
built from a pinned engine revision plus the patch series in this repository.

This repository is **source only**. It contains no game data, no Sony SDK files,
no exploit payload and no prebuilt title. You need your own legally obtained
copy of Fallout 2 for the data files, and you build the title yourself.

> **Read [NOTICE.md](NOTICE.md) before you publish anything.** The engine is
> under the Sustainable Use License 1.0, which is incompatible with the
> GPL-3.0 runtime this port links against. The resulting title binary may be
> built and used locally but **must not be redistributed**. This repository's
> own code is GPL-3.0; that does not — and cannot — relicense the engine or the
> combined binary.

- [What this is](#what-this-is)
- [Requirements](#requirements)
- [Game data you must supply](#game-data-you-must-supply)
- [Build from a clean clone](#build-from-a-clean-clone)
- [Install on the console](#install-on-the-console)
- [Runtime paths and saves](#runtime-paths-and-saves)
- [Display settings](#display-settings)
- [Controls](#controls)
- [Remapping](#remapping)
- [Keyboard and mouse](#keyboard-and-mouse)
- [Build it yourself, keep it to yourself](#build-it-yourself-keep-it-to-yourself)
- [Troubleshooting](#troubleshooting)
- [How the port is put together](#how-the-port-is-put-together)
- [Credits and licensing](#credits-and-licensing)

## What this is

The port keeps the engine's software renderer and presents it through SDL2's
PS5 video backend and VideoOut: no GPU API, no shader pipeline, and no
emulation layer. Game logic, file formats, scripts and saves are the stock
Community
Edition code; the patches add a PS5 platform layer, a controller-to-mouse input
adapter and package staging.

The engine is pinned to `alexbatalov/fallout2-ce@df05015`, the revision the
jaca772 PS4 port used as its base. The patch series applies cleanly to a fresh
checkout of exactly that commit.

Development status: builds and host tests pass; the title has been staged and
inspected on the build host but **not** validated end-to-end on retail
hardware. Expect to be the first person to boot it.

## Requirements

| Requirement | Details |
| --- | --- |
| Console | PS5 that can run homebrew titles through a payload/loader. No exploit is included or described here. |
| Payload SDK | `ps5-payload-dev/sdk` at `611893fc25ef3e138f5bc2c90d829d8b58174cd2` (v0.42-derived), supplied as a prepared `ps5-payload-sdk` directory. The stock v0.50 SDK is **not** a supported substitute. |
| Native tooling | Minimal native CRT, host converter (`ps5-native-tool` sources), clean-room `libc.prx` generator fetched into `ps5/native/` by `tools/pins.sh fetch` from [`manoma080/ps5-native-app-boilerplate@44ae1dab`](https://github.com/manoma080/ps5-native-app-boilerplate/tree/44ae1dab529654eac795d2a7c4f5a0425102b8d7) (`GPL-3.0-or-later`; see [NOTICE.md](NOTICE.md) for provenance). |
| Build host | Linux x86-64 (Ubuntu 24.04 with Clang/LLVM 18, `lld-18`, `libclang-rt-18-dev`, CMake, Ninja; or an equivalent Linux container built from `Dockerfile`). |
| Host tools | `git`, `curl`, `wget`, `python3` (3.8+), `cmake`, `ninja`, `zip`, `unzip`, `sha256sum`, Clang/LLVM 18, ~10 GB free disk. |
| Game data | Your own Fallout 2 installation. See the next section. |

Nothing in the build needs a secret or a Sony developer account: all external inputs
are fetched from public upstreams and verified against pinned commit SHAs / SHA-256
digests before `ps5/build.sh` runs without network access.

## Game data you must supply

Copy these from **your own installed PC copy** of Fallout 2 (not from the
installer media, and not from any download):

| File | Required | Notes |
| --- | --- | --- |
| `master.dat` | yes | Lowercase name. Case matters on the console filesystem. |
| `critter.dat` | yes | Lowercase name. |
| `patch000.dat` | if present | Optional, from a patched installation. |
| `patch001.dat` … `patchNNN.dat` | if present | Optional; must be contiguous starting at `001`. |
| `data/` (loose files) | optional | Loose data overrides the archives the way CE expects. |
| `sound/music/` or `data/sound/music/` | optional | Only needed for the CD-music tracks you own. |
| `ce.dat` | optional | Community Edition engine data. Not bundled here. |
| `f2_res.dat` | optional | High-resolution mod data. Not bundled here and not supported out of the box. |

No `.exe` or `.dll` from the PC install is used. Start without mods or existing
saves; add them once the base game runs.

Files go beside each other in the title's `fallout2/` directory. With the
common homebrew layout that is `/data/homebrew/PPSA99742/fallout2/` over FTP;
inside the running title the same directory appears as `/app0/fallout2/`.

## Build from a clean clone

The patch series lives in `patches/` and is applied to a pristine engine
checkout. `tools/apply-port.sh` refuses a tree that is not the pinned commit or
that has local modifications, so nothing silently half-applies.

```bash
# 1. This repository
git clone https://github.com/manoma080/fallout2-ce-ps5.git
cd fallout2-ce-ps5

# 2. The engine, at exactly the pinned revision
git clone https://github.com/fallout2-ce/fallout2-ce.git ../fallout2-ce
git -C ../fallout2-ce checkout --detach df05015d97fed0b2c00ae7d3b13d0cd8711490a7

# 3. Apply the port
bash tools/apply-port.sh ../fallout2-ce
```

`apply-port.sh` applies only Fallout-specific patches (`patches/`): the native tooling is fetched from the mirror at a pinned commit by `tools/pins.sh fetch`, and the launcher icon lives in [`assets/icon0.png`](assets/icon0.png) and is copied by `ps5/stage.sh`. It refuses a checkout that is not the pin or that already has local changes, so a failed run leaves you with a pristine tree to retry.

Now provision and build from the single pin manifest ([`deps/pins.json`](deps/pins.json))
and shared OS dependency list ([`deps/apt-packages.txt`](deps/apt-packages.txt)).
This title renders with SDL2's software renderer into VideoOut, and
`tools/pins.sh fetch` downloads the minimal native tooling (`app_crt.cpp`,
`ps5-native-tool`, and the `libc.prx` generator) from
[`manoma080/ps5-native-app-boilerplate`](https://github.com/manoma080/ps5-native-app-boilerplate)
at `44ae1dab529654eac795d2a7c4f5a0425102b8d7` under `GPL-3.0-or-later` (see
[NOTICE.md](NOTICE.md) for provenance), writes its manifest to
`ps5/.deps/ps5-native-app-boilerplate.manifest`, and verifies the materialised
tree digest and file count before `ps5/build.sh` compiles it from source.

The recommended way to reproduce the exact CI build locally is via the root
`Dockerfile` and `tools/build-local.sh`, which builds/reuses a tagged Ubuntu
24.04 container image and runs `tools/build.sh` inside it:

```bash
# Inspect all pinned inputs and expected output digests:
bash tools/pins.sh show

# Build inside the pinned Ubuntu 24.04 Docker environment (writes ./dist/PPSA99742.zip):
bash tools/build-local.sh
```

Or on an Ubuntu 24.04 host directly (with the packages from `deps/apt-packages.txt`
installed), run the shared entry point `tools/build.sh` (which applies `patches/`,
runs `tools/pins.sh fetch`, builds the title, and stages `assets/icon0.png`):

```bash
sudo xargs -a <(grep -Ev '^[[:space:]]*(#|$)' deps/apt-packages.txt) \
  apt-get install -y --no-install-recommends
bash tools/build.sh --out ../dist
```

For details of the underlying `ps5/build.sh` and `ps5/stage.sh` scripts, see
[`../fallout2-ce/ps5/README.md`](../fallout2-ce/ps5/README.md) (added by patch
0001).

Pinned inputs in [`deps/pins.json`](deps/pins.json) that `tools/pins.sh verify`
checks before linking. `verify` needs the engine checkout, because the pinned
sources and fetched native tooling only exist after `apply-port.sh` and
`tools/pins.sh fetch` have populated the tree:

```bash
bash tools/pins.sh fetch --engine ../fallout2-ce
bash tools/pins.sh verify --engine ../fallout2-ce
bash tools/pins.sh show          # human-readable list, no checkout needed
```

The pins checked:

| Input | Pin | Checked by |
| --- | --- | --- |
| engine | `df05015d97fed0b2c00ae7d3b13d0cd8711490a7` | `apply-port.sh`, `pins.sh`, `test-core.sh` |
| payload SDK | `611893fc25ef3e138f5bc2c90d829d8b58174cd2` | `pins.sh`, `setup-sdk.sh`, `ps5/build.sh` |
| SDL fork | `ee4c47dc0d617b3bc8f35108f9956baf228a1322` | `pins.sh` (tarball SHA-256 `869cf9d2…34dd31`) |
| zlib | `v1.3.1` (`51b7f2ab…f9daf`) | `pins.sh`, `ps5/build.sh` |
| native tooling | `manoma080/ps5-native-app-boilerplate@44ae1dab529654eac795d2a7c4f5a0425102b8d7` (tree SHA-256 `40ef2b3c…66a9e5`, 19 files in `ps5/native/`; archive anchor `d3d78f6e…671d98`) | `pins.sh fetch`, `pins.sh verify`, compiled/run by `ps5/build.sh` |
| launcher icon | `assets/icon0.png` (SHA-256 `b6efca64…13d555`) | `ps5/stage.sh`, `test-core.sh`, `pins.sh verify-expect` |
| `libc.prx` | SHA-256 `e6ff45d16adf687855cc3b33b0c8a4132b6504360b221e0a34c7e99fb3ba0036` | `ps5/tools/rebuild-libc.sh`, `ps5/stage.sh`, `pins.sh verify-expect` |
| CI runner | GitHub-hosted `ubuntu-24.04` running `Dockerfile` | `.github/workflows/build-title.yml` |

#### Tree digest definition

Each fetched tree under `vendored[]` in [`deps/pins.json`](deps/pins.json) is pinned by `tree.sha256` and `tree.file_count`:

1. Walk every regular file under `dest` (skipping prefixes listed in `ignore`, such as `.git/` and `build/` for git checkouts; symlinks and non-regular files are rejected, and any file not accounted for by `layout` fails verification).
2. Format one UTF-8 line per file: `<dest-path>\t<file-sha256>\n`, where `<dest-path>` is the POSIX path relative to the engine checkout root and `<file-sha256>` is lowercase 64-hex SHA-256 (ASCII tab separator, LF terminator, no timestamps, no trailing blank line).
3. Sort lines bytewise by `<dest-path>` (`LC_ALL=C` / UTF-8 byte order) and hash the resulting UTF-8 byte stream with SHA-256.

`tools/pins.sh fetch` writes the manifest to `ps5/.deps/ps5-native-app-boilerplate.manifest` so differences can be inspected directly. Recompute the digest independently from the engine checkout root with:

```bash
# ps5-native-app-boilerplate (19 files)
find ps5/native -type f | LC_ALL=C sort | while IFS= read -r p; do
  printf '%s\t%s\n' "$p" "$(sha256sum "$p" | awk '{print $1}')"
done | sha256sum
```

GitHub `codeload` tarballs (`archive_sha256`) are kept as the download anchor, but `codeload` archives are not guaranteed byte-stable over time. The **tree digest (`tree.sha256`) is the authoritative identity**: an archive SHA-256 mismatch on a re-download warrants checking the extracted tree digest before assuming tampering.

`ps5/stage.sh OUTDIR` writes `OUTDIR/PPSA99742/…`, packs
`OUTDIR/PPSA99742.zip`, validates the SELF, re-extracts it and compares every
byte except the standalone SCE note, then writes `PPSA99742.zip.sha256`.
Staging refuses to overwrite an existing output.

`PPSA99742.zip` is **byte-reproducible for identical inputs**: `ps5/stage.sh`
writes each member in sorted order through explicit `ZipInfo` metadata (fixed
`1980-01-01 00:00:00` timestamp, `0o100644 << 16` Unix permissions,
`create_system=3`, `ZIP_DEFLATED` level 6, and `flag_bits=0` for the ASCII
member names) and packs a second time to assert byte-for-byte equality without
modifying on-disk mtimes of the staged files. This does **not** make the digest
identical across different build environments: different compilers, linkers, or
zlib implementations still change `eboot.bin` (or compressed streams), and so
the ZIP SHA-256.

Host-side regression tests (no console, no cross toolchain):

```bash
bash tools/test-core.sh /path/to/another-pristine-engine-checkout
```

`tools/test-core.sh` applies the whole series twice (once to prove a dirty tree
is rejected), checks `test-startup.sh`, runs `test-storage`,
`test-data-elevation`, `test-controller`, `test-text-dialog`, `test-preferences`,
`test-external-input`, `test-screen-seed` and `test-display-scale`, validates the
`deps/pins.json` schema and fetches the pinned `vendored[]` trees
(`--vendored-only`), checks their manifests, tree digests, and negative
corruption/unaccounted-file cases, builds the host tools via `ps5/tools/rebuild-libc.sh` and verifies `libc.prx` reproduces
its pinned SHA-256, checks the app identity, checks [`assets/icon0.png`](assets/icon0.png)
bytes and its pinned SHA-256 (plus absence of any embedded icon in `patches/`),
verifies `ps5/stage.sh` pins the 14-member allowlist, and checks the shipped
`control-override.cfg`.
`ps5/test-keyboard-link.sh` needs the cross-linked PIE, so it runs after
`ps5/build.sh` in the pinned image.

## Install on the console

1. Unpack `PPSA99742.zip` with your loader's package installer, or copy the
   `PPSA99742/` folder to `/data/homebrew/` and let the loader register it.
2. Upload your game files into `PPSA99742/fallout2/` (same directory as the
   title's `sce_sys/`, `sce_module/` and `eboot.bin`).
3. Reboot or refresh the home screen so the launcher picks up the new title.
4. Launch. The first run without data should fail with a readable message
   naming the missing archive, not a black screen — that is the storage
   preflight working.

The ZIP contains only 14 members: `eboot.bin`, `sce_module/libc.prx`,
`sce_sys/param.json`, `sce_sys/icon0.png`, `fallout2/control-override.cfg`, and
`licenses/`. No game data is ever packaged and no elevation helper is bundled;
`ps5/stage.sh` allowlists exactly those members.

## Runtime paths and saves

During single-threaded startup in `main()` (before SDL or storage
initialization), `ps5::prepareStorage()` tries three `/data` routes in strict
order and logs one summary line:

1. **`route=existing`** — Probe `/data` (create/write/read/remove a PID-specific
   probe and verify `/data` can be listed). This is the normal case on a modern
   setup: [ShadowMountPlus](https://github.com/drakmor/ShadowMountPlus) 1.7beta4
   and later mount `/data` into the title's sandbox automatically, so no daemon
   or loader is needed and state uses `/data/fallout2/`.
2. **`route=resident`** — Otherwise, publish `/download0/elevate_proc` for a
   separately installed **resident [Lapy JB Daemon](https://github.com/ArkSama/PS5-Lapy-JB-Daemon)**
   (MIT, started by you, never bundled) and poll up to a bounded window. This is
   the fallback for consoles without ShadowMountPlus, or with its automatic
   mount disabled.
3. **`route=none`** — Otherwise (no resident daemon answered, or
   `/data/fallout2` cannot be created), clean up any `/download0` request/result
   files and fall back cleanly to sandbox storage (`/download0/fallout2/` and
   `/app0/fallout2/`).

The title no longer pushes an elevation helper of its own: no `lapy.elf` is
built, bundled, or sent to a loopback loader. Elevation is the environment's job
(ShadowMountPlus) or the resident daemon's.

When `/data` elevation succeeds (`existing` or `resident`), writable
state moves to `/data/fallout2/`, and the title rediscovers its app directory
(the first of `/app0`, `/system_ex/app/<TITLE_ID>`, `/data/homebrew/<TITLE_ID>`,
or `/mnt/sandbox/<TITLE_ID>_000/app0` containing `eboot.bin`) because elevation
removes the `/app0` sandbox root.

| Path | Access | Contents |
| --- | --- | --- |
| `<app_dir>/fallout2/` | read | Your `master.dat`, `critter.dat`, optional patches, loose `data/`, music, plus `control-override.cfg`. Uses `/app0/fallout2/` without elevation, or the rediscovered app folder after elevation. |
| `/data/fallout2/fallout2.cfg` (fallback `/download0/fallout2/fallout2.cfg`) | read/write | Display and gameplay settings. |
| `/data/fallout2/data/SAVEGAME/` (fallback `/download0/fallout2/data/SAVEGAME/`) | read/write | Save slots. |
| `/data/fallout2/data/` (fallback `/download0/fallout2/data/`) | read/write | Engine map, automap, and proto scratch files. |
| `/data/fallout2/mods/` (fallback `/download0/fallout2/mods/`) | read/write | Mods managed by the engine. |

**One-time save migration:** When `/data` access is granted and `/data/fallout2`
is completely empty (contains no entries at all, neither `.migrated` nor any
other file or folder), startup copies `fallout2.cfg` and the `SAVEGAME`, `MAPS`,
and `data` trees recursively from `/download0/fallout2` (or
`/mnt/sandbox/<TITLE_ID>_000/download0/fallout2` if `/download0/fallout2` does
not exist). Existing destination files are never overwritten, `.tmp` leftovers
and `.log` files are skipped, and `/data/fallout2/.migrated` is written only if
every copy succeeds. Migration never runs when `/data` access was not granted,
when `.migrated` already exists, or when `/data/fallout2` already contains any
other entry.

Startup prints a single storage summary line to `stderr` / title output:

```text
[f2-ps5] storage access=<status> route=<existing|resident|none> app=<app_dir> data=<root> migrated=<n>
```

At startup the title also resolves the two base archives and proves that the
state directory is writable by creating, reading back and deleting marker
files. A log line `storage ready` means that preflight passed — not that the
archives parsed. If the writable mount is missing, settings and saves are lost
on quit.

## Display settings

The PS5 video driver exposes one fixed 1920×1080 ABGR8888 surface. CE renders
into a logical framebuffer of `resolution / scale`, and SDL upscales that to the
panel with nearest-neighbour sampling, so `scale` sets how large the fixed-size
interface (menus, character sheet, dialogue) appears.

Display settings live in `[screen]` inside `fallout2.cfg` (stored at
`/data/fallout2/fallout2.cfg` when elevated, or `/download0/fallout2/fallout2.cfg`
otherwise). On first run — before the engine loads settings — the port seeds
`resolution_x=1920`, `resolution_y=1080`, and `scale=2` **only when each key is
absent** (creating `[screen]` if needed), never overwrites existing values, and
never rewrites those keys after startup:

```ini
[screen]
resolution_x=1920
resolution_y=1080
scale=2
```

During the one-time migration into `/data/fallout2`, a legacy `fallout2.cfg` that
still carries the engine defaults (`640×480`, `scale=1`) is upgraded once in
place to the recommended console values (`1920×1080`, `scale=2`).

> [!WARNING]
> **Edit `[screen]` in `fallout2.cfg` only while the game is closed.** At
> shutdown, `settingsExit()` writes every registered key back from memory, so
> any edit made while the game is running will be overwritten when you quit.

In-game preferences (`[preferences]`, such as `subtitles`, `combat_speed`, and
`violence_level`) also live in `fallout2.cfg` as the single source of truth;
loading a savegame never overwrites your saved preferences.

Recommended console values at 1080p:

| Interface | Logical framebuffer | `[screen]` |
| --- | --- | --- |
| 1.0× (small; full widescreen) | 1920×1080 | `resolution_x=1920`, `resolution_y=1080`, `scale=1` |
| 1.5× | 1280×720 | `resolution_x=1280`, `resolution_y=720`, `scale=1` |
| 2.0× (seeded default) | 960×540 | `resolution_x=1920`, `resolution_y=1080`, `scale=2` |

`scale` is an integer, and CE requires the logical size (`resolution / scale`)
to stay at least **640×480** (falling back to `scale=1` below that). Other
factors are reachable by changing `resolution_x/y` with `scale=1` (for example
1200×675 gives 1.6×). Display settings change the game's framebuffer, not the
console's HDMI mode: intro and menu art may still show bars, and widescreen
should be judged in gameplay.

## Controls

Movement is a virtual mouse pointer driven by the pad; every menu in Fallout 2
is clickable, so the whole game is reachable without a cursor-mode toggle.

| Input | Action |
| --- | --- |
| Left stick | Move the pointer (radial deadzone, clamped to the screen edges). |
| R3 (click) | Swap active hand (`b`). One press per click; nothing repeats while held. |
| L3 (click) | Space (end turn in combat). Same one-press rule as the other shortcuts. |
| Cross | Left mouse button; hold to drag items and map scrollbars. |
| Circle | Right-click in the world, barter and loot (cycles the cursor / moves items); **Back/Cancel** in inventory, dialogue, pip-boy, character sheet, skilldex, automap, options, save/load, preferences, help and the world map. |
| Square | Enter (confirm, skip movie, end line). |
| Triangle | Inventory. |
| L1 | Character sheet. |
| R1 | Pip-Boy. |
| L2 (analog trigger) | Analog precision mode: harder press slows the pointer (100% down to 15% speed at full pull). |
| R2 (analog trigger) | Skilldex (S). Same one-press rule as the face buttons. |
| Options | Escape (close/open the main menu, back out of screens). |
| D-pad | Arrow keys (all four directions are remappable). |
| Touchpad click | Map/automap (Tab). The whole surface is one button, so left and right halves are the same click. |
| Right stick | Pan the isometric map in eight directions during exploration and your combat turn. |

Every row above is a default, not a constant: `control-override.cfg` in the
asset directory remaps any button at runtime (see [Remapping](#remapping)).

Notes:

- Shortcuts are one press per hold and mean the same as the key in the current
  screen; they do not repeat.
- Triggers not bound to `precision` (R2 by default, and L2 when remapped away
  from `precision`) are read as buttons past a quarter-travel threshold, so they
  behave like the other shortcuts: a squeeze fires once, a release and a second
  squeeze fires again. Whichever trigger (`l2` or `r2`) carries `precision` is
  continuous analog travel with a 6% deadzone and emits no digital hotkey.
  They are ignored wherever the other shortcuts are ignored (shortcut pump off,
  pad suspended or not physically connected).
- Right-stick panning works only in the local map, not in menus, dialogue, the
  world map or the automap. It steps at the engine's own scroll cadence (one
  cell per cooldown, held direction repeated), not one cell per frame, so the
  map does not run away. Let the stick recentre after a disconnect or focus
  loss to rearm it.
- Circle emits at most one Back/Escape per press: a press seen by both the pad
  poll and the hotkey pump still cancels once, and a held Circle cannot repeat.
  Inventory closes on Circle because the pad opens it with Triangle; barter and
  loot stay on the right button so it can cycle their cursor, and loot sitting
  on top of the inventory still gets the right button.
- Releasing a button while the pad disconnects does not produce a stuck click or
  key; press again after reconnecting.
- Touch-surface gestures, lightbar and rumble are not used.

## Remapping

The pad layout is data. The title reads `control-override.cfg` beside your game
data (`/app0/fallout2/control-override.cfg`) at startup; edit it and relaunch,
no rebuild needed. The staged copy is the commented default, so uncommenting one
line is enough:

```ini
[controls]
up = swap_hands
l2 = map
```

Grammar, exactly:

- `[controls]` appears once, before any `button = action` line. Blank lines,
  spaces and tabs, CRLF line endings, and `#` or `;` comments are allowed.
- Each line is `button = action`. Buttons: `cross`, `circle`, `square`,
  `triangle`, `l1`, `r1`, `l2`, `r2`, `l3`, `options`, `r3`, `up`, `down`,
  `left`, `right` (or aliases `dpad_up`, `dpad_down`, `dpad_left`, `dpad_right`),
  `touch`. All four D-pad directions are remappable.
- Actions: `left_click`, `right_click`, `back_or_right`, `back`, `enter`,
  `escape`, `inventory`, `character`, `pipboy`, `map`, `skilldex`,
  `swap_hands`, `combat`, `rest`, `item_action`, `precision`, `space`,
  `arrow_up`, `arrow_down`, `arrow_left`, `arrow_right`, `none`.
- A button you do not mention keeps its default, so a file can be partial.
- Unknown button or action names are logged and skipped by the game and the rest
  of the file still applies — one typo does not cost you the other bindings.
- A malformed file (no `[controls]` section, a line that is not
  `button = action`, a second section, more than 1 KiB, or not a regular file)
  is ignored as a whole and the defaults stay in effect.
- `back_or_right` is one action with two meanings: right-click in the world,
  Back/Cancel in modals. Move it to another button and the rule moves with it.
- `back` is always Escape, `precision` slows the pointer (continuous analog travel
  on whichever trigger carries it — `l2` or `r2` — or full-press slow mode when
  bound to a digital button), `space` ends a combat turn. `left_click` and
  `right_click` are the mouse buttons.

The touchpad is a single SDL button. `SDL_GameControllerGetButton` cannot tell
its left half from its right, so `touch` applies to the whole surface; the
shipped default is `touch = map` (automap), and end turn (`space`) sits on the
L3 stick click. Swap them back with `touch = space` and `l3 = none` if you
prefer the old layout.

## Keyboard and mouse

A USB keyboard and mouse are supported and share the same logical pointer as the
pad. Both are optional; the pad alone can play the whole game.

- **Keyboard:** A–Z, 0–9, punctuation, Space, Enter, Escape, Backspace, Tab,
  Caps Lock, F1–F12, Insert/Home/PageUp/Delete/End/PageDown, arrows, keypad and
  the Ctrl/Shift/Alt/GUI modifiers. Unmapped keys are ignored. Releases are
  synthesised when a key disappears or the system takes the keyboard away, so
  nothing stays stuck.
- **Mouse:** relative motion, left/right buttons and the wheel. Mouse buttons
  and pad buttons are OR-ed, so releasing one does not end the other's drag.
- **Text entry (IME):** character names and save descriptions use the system
  on-screen keyboard. If a keyboard is positively detected, the port skips the
  on-screen keyboard and uses Fallout's own editor instead, with the original
  length limits and validation. Unknown presence keeps the on-screen keyboard,
  so a failed detection never removes text entry.
- Save pickers (`.GCD` / `.TXT`): click the filename field, type 1–8 DOS
  characters without an extension, and the game appends it.
- **Limitations:** devices are opened once at startup — attach them before
  launching. A tap shorter than one input-pump interval can be missed. While a
  keyboard is attached, the save picker's **Edit** button is a no-op (type in
  the field instead). Layouts above basic Latin are untested.

## Build it yourself, keep it to yourself

**No prebuilt binary is distributed here.** This repository ships source,
patches, tests and documentation only — no `eboot.bin`, no `libc.prx`, no ZIP, no
release asset. That is not laziness: the engine is under the Sustainable Use
License 1.0 (non-commercial, no sublicensing) and the runtime it links is
GPL-3.0, and those two cannot be combined into something that may be published.
See [NOTICE.md](NOTICE.md) for the clause-by-clause reason.

So the deal is simple:

- Build the title on your own machine, for your own console, for your own
  non-commercial use.
- **Do not redistribute the build.** Do not upload `PPSA99742.zip`, `eboot.bin`
  or a copy of your install folder to a release, a mirror, a file host, an
  issue, a pull request or a chat. Do not share the CI artifact either.
- If someone asks for a copy, send them this repository and let them build it.

The optional `Build title ZIP` workflow exists for exactly this: a GitHub-hosted
`ubuntu-24.04` runner builds the same `Dockerfile` image from
`deps/apt-packages.txt`, runs `tools/build-local.sh` (which fetches and verifies
all inputs from `deps/pins.json`), and prints the package SHA-256. Whether it also
hands you the ZIP depends on where it runs:

- **Private repository:** the package is uploaded for 1 day as an artifact named
  `…PERSONAL-USE-ONLY-DO-NOT-REDISTRIBUTE`, visible only to people with access to
  that repository.
- **Public repository:** the build runs and prints the digests, but nothing is
  uploaded. GitHub serves every artifact of a public repository to anyone who is
  signed in, and that is the redistribution this licence forbids, so the upload
  step is skipped by design.

So, if you want the workflow to give you a ZIP: **fork this repository, make your
fork private** (Settings → General → Danger zone → Change visibility → Private),
and run *Actions → Build title ZIP → Run workflow* on your fork's `main`. On this
repository or on a public fork, build locally instead — `bash tools/build-local.sh`
writes `./dist/PPSA99742.zip` (see above); the output is byte-identical to what CI
produces.

The workflow is restricted to `workflow_dispatch`, has a prominent step summary
stating the licence position, and never creates a GitHub Release or attaches a
binary to one. Docker Buildx layer caching speeds up repeat builds without
changing the build output.

## Troubleshooting

**Settings or saves revert when I quit.** `/data` comes from the environment:
ShadowMountPlus 1.7beta4+ mounts it into the sandbox automatically, and a
resident Lapy JB Daemon is the fallback. With neither, the title falls back to
`/download0/fallout2/`; when elevated (`existing` or `resident`) it writes to
`/data/fallout2/`. If neither is present, preferences and saves are discarded on
exit. Check the `[f2-ps5] storage …`
and `storage ready` lines in the log, and do not run the title from `/data` —
that tree is read-only game data.

**The game starts but says `master.dat` is missing.** The files are not where
the title looks. They must be lowercase and inside the title's `fallout2/`
directory (`/app0/fallout2/` at runtime). `Master.dat` and `master.DAT` are not
found. Copy from the installed PC game, not the installer.

**No title on the home screen.** The folder name must match `param.json`'s
`titleId` (`PPSA99742`). Install through the loader rather than copying files
by hand, keep `sce_sys/param.json` and `sce_sys/icon0.png` inside the folder,
and reboot or refresh the home screen afterwards. A package missing the icon or
with a malformed `param.json` is silently ignored.

**Black bars, a small picture, or a blurry stretched image.** On first run the
title seeds `[screen]` in `fallout2.cfg` (`1920×1080`, `scale=2` → 960×540
logical, 2× interface). Edit `scale` or `resolution_x/y` in `fallout2.cfg`
while the game is closed as described above, and judge the result in gameplay
rather than in the intro. These settings cannot change the console's HDMI
output mode.

**Controller not detected.** The pad must be assigned to the user who launched
the title; a pad on a guest or second account is not visible. Reconnect the pad
and relaunch if it was attached after start-up. If clicks work but movement is
slow, L2 is held — release it.

**A held button keeps firing after reconnect.** It should not: a press that was
already down at connect is treated as a baseline. If it does, that is a bug —
capture the sequence (connect state, button, screen) before reporting it.

**The title exits immediately.** Most failures print a storage or module-load
diagnostic. Without console logging you cannot tell a missing archive from a
missing system module; install a loader with a kernel/title log viewer before
debugging.

## How the port is put together

The patch series is ordered and each slice is independently testable. Order
matters: every slice after 0004 was produced against the tree left by the one
before it. `tools/apply-port.sh` applies exactly this list.

| Patch | Slice |
| --- | --- |
| `0001-native-software-core.patch` | PS5 platform layer: startup, runtime shims (`dirent`, heap, libc, path, threads), CMake toolchain, build/runtime/native-tool wrappers (`ps5/tools/`), native title packaging (`assets/icon0.png` staging), software-renderer presentation. |
| `0002-dualsense-input.patch` | Portable pad model and the SDL/CE input seam: left-stick pointer, R3 slow mode, buttons as mouse and shortcuts. |
| `0005-explicit-storage-roots.patch` | Split read-only asset (`/app0/fallout2`) and writable state (`/download0/fallout2`) roots, anchor every file lookup, prove the state directory is writable, and replace `chdir`/`getcwd` with explicit resolution. |
| `0006-disable-native-keyboard-ime.patch` | SDL fork patch that stops the PS5 video backend from opening `sceKeyboard`/IME at device creation (the title faults there); the engine gets a link check instead. |
| `0007-native-text-dialog.patch` | On-demand PS5 IME dialog for character names and save descriptions, with the original length limits and validation; the CE editor stays as the fallback. |
| `0008-shared-filename-dialog.patch` | One filename picker for `.GCD`/`.TXT` save and load lists, so manual names work in both. |
| `0010-cursor-speed.patch` | Resolution-aware pointer scaling: pad pointer speed follows `screenGetWidth()` instead of assuming 640 px. |
| `0011-right-stick-map-pan.patch` | Right-stick eight-way map panning in the local map and the player's combat turn. |
| `0012-right-stick-pan-cadence.patch` | Pan steps at the engine's scroll cooldown instead of once per frame, so the map moves at the normal keyboard cadence. |
| `0013-external-keyboard-mouse.patch` | USB keyboard and mouse behind SDL: HID mapping, presence gating, disconnect releases, mouse/pad button OR-ing, IME fallback when no keyboard is detected. |
| `0014-circle-back-and-ui-scale.patch` | Circle as Back/Cancel (right-click stays in cursor-driven screens), one Escape per press, and the 1920×1080 `scale=2` UI scale measurement test. |
| `0015-l2-r2-trigger-shortcuts.patch` | Analog triggers as buttons: L2 = Tab (map), R2 = S (Skilldex), thresholded in `pad.h` and emitted through the existing one-press shortcut path, with host tests. |
| `0016-control-override.patch` | Runtime `control-override.cfg` (`[controls]`, `button = action`): every pad binding becomes data, defaults keep the old behaviour, unknown lines are skipped, ship a commented default. |
| `0017-l3-end-turn-touchpad-map.patch` | Default layout follows the pad: touchpad click = map (Tab), L3 click = Space (end turn), a new `l3` button in the override table, and Circle closes the inventory as well as the other screens. |
| `0018-data-elevation-and-migration.patch` | Resident Lapy JB Daemon `/data` elevation client, `/data/fallout2` state root with `/download0/fallout2` fallback, post-elevation app-dir rediscovery, one-time save/config migration, and host tests. |
| `0020-seed-screen-settings.patch` | Seeds missing `[screen]` keys (`resolution_x=1920`, `resolution_y=1080`, `scale=2`) in `fallout2.cfg` before settings load, logs the active `display logical=...` geometry in `svga.cc`, updates staging to 14 members, and adds host seeding tests. |
| `0021-reproducible-zip.patch` | Makes `PPSA99742.zip` byte-reproducible for identical inputs using explicit `ZipInfo` metadata, fixed compression settings, and a double-pack byte-equality check in `ps5/stage.sh` without modifying on-disk mtimes. |
| `0022-seed-screen-on-migration.patch` | Upgrades a migrated `fallout2.cfg` holding exact engine defaults (`640×480`, `scale=1`) to `1920×1080`, `scale=2` once when `.migrated` is written, extending host seeding tests. |
| `0023-persist-preferences.patch` | Makes `fallout2.cfg` `[preferences]` the single source of truth across savegame loads, logs preference save failures once on `stderr`, and adds `ps5/test-preferences.sh`. |
| `0024-analog-precision-and-swap-hands.patch` | Moves `SwapHands` to R3 click, moves `Precision` to L2 continuous analog travel (6% deadzone, 1.8 exponent, 0.15 floor), adds `dpad_*` aliases, and updates controller tests. |

New slices take the next free `00NN` and must apply after the ones they build on.

Reproducibility, verified on 2026-12-06 by applying the full 20-patch series
to a fresh checkout of `df05015` and hashing the result with `git write-tree`:
`65f36e634cecf96aeac84e6c1290924de0ee1c2d`.

Design notes:

- Software rendering is deliberate. Presenting a CPU-rendered framebuffer
  through SDL2's software renderer and VideoOut follows the OpenRCT2 PS5
  port's findings; adding a GPU API only to upload and scale a 640×480 surface
  buys nothing on this hardware.
- Device polling is separated from portable controller logic so the mapping can
  be tested on Linux with a virtual game controller.
- The title is packaged as a folder ZIP; user data and saves never enter the
  artifact.

## Credits and licensing

Every project this port relies on, with its pin and licence, is listed in
[CREDITS.md](CREDITS.md). Licensing terms for this repository and the
redistribution warning are in [NOTICE.md](NOTICE.md); the full GPL-3.0 text is
[LICENSE](LICENSE).

In one sentence: this repository's own code (scripts, tests, docs) is GPL-3.0,
the launcher icon is user-supplied generated artwork, the engine stays under its
Sustainable Use License, the linked runtime is GPL-3.0, and the combination may
not be published.