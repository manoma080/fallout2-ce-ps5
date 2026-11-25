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
- [Display override](#display-override)
- [Controls](#controls)
- [Remapping](#remapping)
- [Keyboard and mouse](#keyboard-and-mouse)
- [Build it yourself, keep it to yourself](#build-it-yourself-keep-it-to-yourself)
- [Troubleshooting](#troubleshooting)
- [How the port is put together](#how-the-port-is-put-together)
- [Credits and licensing](#credits-and-licensing)

## What this is

The port keeps the engine's software renderer and presents it through SDL2's
PS5 video backend and VideoOut: no GPU API, no shader pipeline, no Vulkan
driver or RADV artifact (RADV lives outside this project), and no emulation
layer. Game logic, file formats, scripts and saves are the stock Community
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
| Payload SDK | `ps5-payload-dev/sdk` at `611893fc25ef3e138f5bc2c90d829d8b58174cd2` (v0.42-derived). The stock v0.50 SDK is **not** a supported substitute. |
| Build host | Linux x86-64 with Docker. The reference image is `ps5-ce-build:fc44-link` (Fedora 44, Clang/LLVM 22.1.8, CMake, Ninja, the pinned SDK; no Vulkan driver or RADV required). The image is not published; you must build or obtain an equivalent one with those inputs. |
| Host tools | `git`, `curl`, `python3` (3.8+), `docker`, `sha256sum`, ~15 GB free disk. |
| Cross tooling inputs | `PS5_Vulkan@7f492b4c6f67a4e8c8c67a4272cfeef22abea9cc` (used **only** for the native CRT, host converter `ps5-native-tool`, and `libc.prx` — no Vulkan driver is built or linked) and the prepared `PS5_VulkanTemplate` tree (providing `ps5-payload-sdk`). Both are fetched by you, not vendored here. |
| Game data | Your own Fallout 2 installation. See the next section. |

Nothing in the build needs a secret, a Sony developer account or network access:
the reference build runs Docker with `--network none`.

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

`apply-port.sh` only applies patches: the PS5 `ps5/` build tree, `sce_sys/param.json`
and the launcher icon all arrive through them. It refuses a checkout that is not
the pin or that already has local changes, so a failed run leaves you with a
pristine tree to retry.

Now provision the pinned cross-build inputs. This title uses SDL2 software
rendering — no Vulkan driver or RADV artifact is part of the build, and RADV
lives outside this project; `PS5_Vulkan` is used only for the native CRT,
`ps5-native-tool`, and `libc.prx`. The authoritative, tested recipe is
[`../fallout2-ce/ps5/README.md`](../fallout2-ce/ps5/README.md) (added by patch
0001); in short:

```bash
export PS5_NATIVE_TOOLING_ROOT=/path/to/your/ps5-native-tooling   # PS5_Vulkan (CRT, converter, libc.prx) + PS5_VulkanTemplate (payload SDK)
# ps5/README.md copies the SDK, native tool and libc.prx into ps5/.deps/,
# downloads and patches SDL, clones zlib, then runs the container:
docker run --rm --network none -u "$(id -u):$(id -g)" \
  -v "$PWD:/work/engine:Z" -w /work/engine \
  -e PATH=/work/engine/ps5/build/host-bin:/usr/bin:/usr/sbin \
  ps5-ce-build:fc44-link bash ps5/build.sh
bash ps5/stage.sh ../dist
```

Pinned inputs the build verifies before it links:

| Input | Pin | Checked by |
| --- | --- | --- |
| engine | `df05015d97fed0b2c00ae7d3b13d0cd8711490a7` | `apply-port.sh`, `test-core.sh` |
| payload SDK | `611893fc25ef3e138f5bc2c90d829d8b58174cd2` | `ps5/build.sh` reads `.ps5-sdk-revision` |
| SDL fork | `ee4c47dc0d617b3bc8f35108f9956baf228a1322` | tarball SHA-256 `869cf9d2…34dd31` |
| zlib | `v1.3.1` (`51b7f2ab…f9daf`) | `ps5/build.sh` |
| native tool | SHA-256 `c6ff2cfa5e9360ebd55bcf58681f026b0cd786d563c13604ebfd47f5ff593663` | `ps5/stage.sh` |
| `libc.prx` | SHA-256 `e6ff45d16adf687855cc3b33b0c8a4132b6504360b221e0a34c7e99fb3ba0036` | `ps5/stage.sh` |
| build image | `ps5-ce-build:fc44-link`, ID `sha256:6b8bf9d8…15f374` | documented, not enforced |

### Getting the cross-build image

`ps5-ce-build:fc44-link` is a prepared Fedora 44 image carrying Clang/LLVM 22,
the pinned PS5 payload SDK and the OpenRCT2-derived runtime. It is not published
in this repository. The tag is cosmetic — the image content
(`sha256:6b8bf9d8…15f374`) is unchanged, so an existing local copy can be renamed
in place with `docker tag <existing-image> ps5-ce-build:fc44-link`. On a machine
that already has it, archive and host your own copy:

```bash
docker save ps5-ce-build:fc44-link | gzip -1 > ps5-ce-build-fc44-link.tar.gz
sha256sum ps5-ce-build-fc44-link.tar.gz
```

Put that file somewhere publicly readable — a release asset on your own fork,
object storage, any static host — then either `docker load -i` it on the build
machine, or pass its URL and digest to the **Build title ZIP** workflow as
`toolchain_image_url` / `toolchain_image_sha256`. The workflow downloads,
verifies and loads it before building, and never uploads the image.

`ps5/stage.sh OUTDIR` writes `OUTDIR/PPSA99742/…`, packs
`OUTDIR/PPSA99742.zip`, validates the SELF, re-extracts it and compares every
byte except the standalone SCE note, then writes `PPSA99742.zip.sha256`.
Staging refuses to overwrite an existing output.

Host-side regression tests (no console, no cross toolchain):

```bash
bash tools/test-core.sh /path/to/another-pristine-engine-checkout
```

`tools/test-core.sh` applies the whole series twice (once to prove a dirty tree
is rejected), then runs `test-startup`, `test-storage`, `test-data-elevation`,
`test-controller`, `test-text-dialog`, `test-external-input`,
`test-display-override` and `test-display-scale`, checks the app identity, the
launcher icon bytes and its pinned SHA-256, the shipped `display-override.cfg`
and `control-override.cfg`, runs `tools/test-no-radv.sh` (verifying no RADV or
Vulkan-driver references exist in the build inputs or workflow), and checks the
privacy rules.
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

The ZIP contains only `eboot.bin`, `sce_module/libc.prx`, `sce_sys/param.json`,
`sce_sys/icon0.png`, `fallout2/display-override.cfg`,
`fallout2/control-override.cfg` and `licenses/`. No game
data is ever packaged; `ps5/stage.sh` allowlists exactly those members.

## Runtime paths and saves

When a **resident Lapy JB Daemon** is running on the console, the title probes
`/data` and requests filesystem elevation once during single-threaded startup
in `main()` (before SDL or storage initialization). When granted, writable state
moves to `/data/fallout2/`, and the title rediscovers its app directory (the
first of `/app0`, `/system_ex/app/<TITLE_ID>`, `/data/homebrew/<TITLE_ID>`, or
`/mnt/sandbox/<TITLE_ID>_000/app0` containing `eboot.bin`) because elevation
removes the `/app0` sandbox root. When the daemon is not running, elevation is
not granted, or `/data/fallout2` cannot be created as a directory, the title
keeps working on `/download0/fallout2/` and `/app0/fallout2/`.

| Path | Access | Contents |
| --- | --- | --- |
| `<app_dir>/fallout2/` | read | Your `master.dat`, `critter.dat`, optional patches, loose `data/`, music, plus `display-override.cfg` and `control-override.cfg`. Uses `/app0/fallout2/` without elevation, or the rediscovered app folder after elevation. |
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

## Display override

The PS5 video driver exposes one fixed 1920×1080 ABGR8888 surface. CE renders
into a logical framebuffer of `resolution / scale`, and SDL upscales that to the
panel with nearest-neighbour sampling, so `scale` sets how large the fixed-size
interface (menus, character sheet, dialogue) appears.

The title **ships** `fallout2/display-override.cfg`, staged beside your game
data and read at `/app0/fallout2/display-override.cfg`:

```ini
[screen]
resolution_x=1920
resolution_y=1080
scale=2
```

That is 960×540 logical pixels with a 2× interface; the UI is roughly the
original 640×480 size. The three settings that matter at 1080p:

| Interface | Logical framebuffer | `[screen]` |
| --- | --- | --- |
| 1.0× (small; full widescreen) | 1920×1080 | `resolution_x=1920`, `resolution_y=1080`, `scale=1` |
| 1.5× | 1280×720 | `resolution_x=1280`, `resolution_y=720`, `scale=1` |
| 2.0× (shipped default) | 960×540 | `resolution_x=1920`, `resolution_y=1080`, `scale=2` |

`scale` is an integer, and the logical size (`resolution / scale`) must stay at
least 640×480, so other factors are reachable by changing `resolution_x/y` with
`scale=1` (for example 1200×675 gives 1.6×). Delete the file to fall back to
`[screen]` in `fallout2.cfg`. The shipped copy is staged on reinstall, so edit
your own copy only after backing it up.

Accepted grammar, exactly:

- `[screen]` must be the first non-blank, non-comment line; it may appear only
  once.
- The three lowercase keys `resolution_x`, `resolution_y`, `scale` are required
  exactly once each, as `key=value`.
- Blank lines, spaces and tabs around keys and values, CRLF line endings, and
  `#` or `;` comments are allowed.
- Values are decimal integers. `resolution_x` ≤ 1920, `resolution_y` ≤ 1080,
  `scale` in 1–4. The file must be a regular file of at most 1024 bytes.
- After integer division by `scale`, both dimensions must still be at least
  **640×480** logical pixels — that is the engine's minimum.
- Anything else (unknown key, duplicate, missing key, value out of range, a
  directory, a FIFO, an oversized file) makes the title ignore the whole file
  and keep its normal settings. Nothing is copied into `fallout2.cfg`.

Remove the file and relaunch to return to the default. The override changes the
game's framebuffer, not the console's HDMI mode: intro and menu art may still
show bars, and widescreen should be judged in gameplay.

## Controls

Movement is a virtual mouse pointer driven by the pad; every menu in Fallout 2
is clickable, so the whole game is reachable without a cursor-mode toggle.

| Input | Action |
| --- | --- |
| Left stick | Move the pointer (radial deadzone, clamped to the screen edges). |
| R3 (hold) | Slow pointer mode for fine clicks (≈180 px/s instead of ≈500). |
| L3 (click) | Space (end turn in combat). Same one-press rule as the other shortcuts. |
| Cross | Left mouse button; hold to drag items and map scrollbars. |
| Circle | Right-click in the world, barter and loot (cycles the cursor / moves items); **Back/Cancel** in inventory, dialogue, pip-boy, character sheet, skilldex, automap, options, save/load, preferences, help and the world map. |
| Square | Enter (confirm, skip movie, end line). |
| Triangle | Inventory. |
| L1 | Character sheet. |
| R1 | Pip-Boy. |
| L2 (analog trigger) | Map/automap (Tab). One press per squeeze; nothing repeats while held. |
| R2 (analog trigger) | Skilldex (S). Same one-press rule as the face buttons. |
| Options | Escape (close/open the main menu, back out of screens). |
| D-pad | Arrow keys. |
| Touchpad click | Map/automap (Tab). The whole surface is one button, so left and right halves are the same click; L2 keeps the same action. |
| Right stick | Pan the isometric map in eight directions during exploration and your combat turn. |

Every row above is a default, not a constant: `control-override.cfg` in the
asset directory remaps any button at runtime (see [Remapping](#remapping)).

Notes:

- Shortcuts are one press per hold and mean the same as the key in the current
  screen; they do not repeat.
- L2 and R2 are the analog triggers read as buttons past a quarter-travel
  threshold, so they behave like the other shortcuts: a squeeze opens the
  automap or the Skilldex once, a release and a second squeeze opens it again.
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
l2 = back_or_right
circle = map
```

Grammar, exactly:

- `[controls]` appears once, before any `button = action` line. Blank lines,
  spaces and tabs, CRLF line endings, and `#` or `;` comments are allowed.
- Each line is `button = action`. Buttons: `cross`, `circle`, `square`,
  `triangle`, `l1`, `r1`, `l2`, `r2`, `l3`, `options`, `r3`, `up`, `down`,
  `left`, `right`, `touch`.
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
- `back` is always Escape, `precision` holds the slow pointer, `space` ends a
  combat turn. `left_click` and `right_click` are the mouse buttons.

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

The optional `Build title ZIP` workflow exists for exactly this: a self-hosted
runner builds the package, prints its SHA-256, and uploads it as a short-lived
artifact named `…PERSONAL-USE-ONLY-DO-NOT-REDISTRIBUTE` for the person who
triggered it. The workflow has a prominent step summary saying the same thing,
and it never creates a GitHub Release or attaches a binary to one.

GitHub-hosted runners cannot run this job, because it also needs prepared
`PS5_Vulkan` (CRT, host converter, `libc.prx`) and `PS5_VulkanTemplate`
(payload SDK) checkouts and a large pinned workspace. The
image itself no longer has to be preinstalled: host your own `docker save`
archive publicly (see [Getting the cross-build image](#getting-the-cross-build-image))
and pass its URL plus SHA-256 to the workflow, which downloads and loads it.

## Troubleshooting

**Settings or saves revert when I quit.** Without a running resident Lapy JB
Daemon the title falls back to `/download0/fallout2/` (when elevated it writes
to `/data/fallout2/`). If your loader does not provide a writable mount,
preferences and saves are discarded on exit. Check the `[f2-ps5] storage …`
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

**Black bars, a small picture, or a blurry stretched image.** The title ships
`fallout2/display-override.cfg` (1920×1080, `scale=2` → 960×540 logical, 2×
interface). Change `scale` or `resolution_x/y` as described above and judge the
result in gameplay rather than in the intro. The override cannot change the
console's HDMI output mode.

**Controller not detected.** The pad must be assigned to the user who launched
the title; a pad on a guest or second account is not visible. Reconnect the pad
and relaunch if it was attached after start-up. If clicks work but movement is
slow, R3 is held — release it.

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
| `0001-native-software-core.patch` | PS5 platform layer: startup, runtime shims (`dirent`, heap, libc, path, threads), CMake toolchain, native title packaging, software-renderer presentation. |
| `0002-dualsense-input.patch` | Portable pad model and the SDL/CE input seam: left-stick pointer, R3 slow mode, buttons as mouse and shortcuts. |
| `0003-data-path-and-launcher-icon.patch` | Game data path (`/data/fallout2`), SELF packaging and first launcher icon. |
| `0004-use-app-sandbox.patch` | Run from the title's own sandbox (`/app0/fallout2/`) instead of a shared data directory. |
| `0005-explicit-storage-roots.patch` | Split read-only asset and writable state roots, anchor every file lookup, prove the state directory is writable, and replace `chdir`/`getcwd` with explicit resolution. |
| `0006-disable-native-keyboard-ime.patch` | SDL fork patch that stops the PS5 video backend from opening `sceKeyboard`/IME at device creation (the title faults there); the engine gets a link check instead. |
| `0007-native-text-dialog.patch` | On-demand PS5 IME dialog for character names and save descriptions, with the original length limits and validation; the CE editor stays as the fallback. |
| `0008-shared-filename-dialog.patch` | One filename picker for `.GCD`/`.TXT` save and load lists, so manual names work in both. |
| `0009-display-override.patch` | `display-override.cfg` parser and `svga.cc` wiring: logical framebuffer from `resolution / scale`, validated against 1920×1080 and a 640×480 minimum. |
| `0010-cursor-speed.patch` | Resolution-aware pointer scaling: pad pointer speed follows `screenGetWidth()` instead of assuming 640 px. |
| `0011-right-stick-map-pan.patch` | Right-stick eight-way map panning in the local map and the player's combat turn. |
| `0012-right-stick-pan-cadence.patch` | Pan steps at the engine's scroll cooldown instead of once per frame, so the map moves at the normal keyboard cadence. |
| `0013-external-keyboard-mouse.patch` | USB keyboard and mouse behind SDL: HID mapping, presence gating, disconnect releases, mouse/pad button OR-ing, IME fallback when no keyboard is detected. |
| `0014-circle-back-and-ui-scale.patch` | Circle as Back/Cancel (right-click stays in cursor-driven screens), one Escape per press, and the shipped 1920×1080 `scale=2` default. |
| `0015-l2-r2-trigger-shortcuts.patch` | Analog triggers as buttons: L2 = Tab (map), R2 = S (Skilldex), thresholded in `pad.h` and emitted through the existing one-press shortcut path, with host tests. |
| `0016-control-override.patch` | Runtime `control-override.cfg` (`[controls]`, `button = action`): every pad binding becomes data, defaults keep the old behaviour, unknown lines are skipped, ship a commented default. |
| `0017-l3-end-turn-touchpad-map.patch` | Default layout follows the pad: touchpad click = map (Tab), L3 click = Space (end turn), a new `l3` button in the override table, and Circle closes the inventory as well as the other screens. |
| `0018-data-elevation-and-migration.patch` | Resident Lapy JB Daemon `/data` elevation client, `/data/fallout2` state root with `/download0/fallout2` fallback, post-elevation app-dir rediscovery, one-time save/config migration, and host tests. |
| `0100-launcher-icon.patch` | Replaces the placeholder icon with the user-supplied AI-generated launcher artwork, a 512×512 RGB PNG pinned by SHA-256. |

New slices take the next free `00NN` and must apply after the ones they build
on; `0100` stays last because it only replaces launcher artwork.

Reproducibility, verified on 2026-11-24 by applying the series to a fresh
checkout of `df05015` and hashing the result with `git write-tree`:

| After | Tree |
| --- | --- |
| `0004` | `2fd55dbfc3f4f9b4f4a7a21ad1ed2c7eae083b7e` |
| `0005` | `5f178edc69574e8e60a5539c83cc476165fab3c9` |
| `0006` | `37ed595f38e1799770ac090d2758c01525de7e46` |
| `0007` | `9e89e1586541e5d11ae33f334d9406f6c2b2d8a0` |
| `0008` | `b374ecab4744445a9ac791141494d75671b117fa` |
| `0009` | `0137c23d5617772ac02bf5462c73c01cf290125f` |
| `0010` | `f5138d5af53cc12cb50e94567e06806c743fe605` |
| `0011` | `201c004a539c982659ff9e1f9de381e56dfacf85` |
| `0012` | `6968fba3bad680cc40d7c87d2c9bb141b3361635` |
| `0013` | `3095fd95db8161cbeb062b815fd85854856a2e59` |
| `0014` | `94e50397e8334623462a66803b20fda1159ce018` |
| `0015` | `58813cffae7d314c82ee3e31b951e4e76a593951` |
| `0016` | `0194c9fe674e09c5f1a5ebb5fbc2fda4f5ed5e35` |
| `0017` | `492d5e54f8a51c49e0ade3e10b236fe481c4dc99` |
| `0018` | `dfa3752687217ba4fe58e4eb605ec2889611455b` |
| `0100` (whole series) | `628f9ec80944e4daf690276dc209315c9f87481a` |

The console build's source tree was `fc0190810325210055e62b7799320622d299b352`,
taken before the `0015`/`0016`/`0017` control slices and the `0100` artwork now
at the end of the series. For everything that build contained, the replay
differs only in
`ps5/README.md`, `ps5/NOTICES.md` and `ps5/sce_sys/param.json` — the
documentation and app-identity update made after it. Every other source, test,
script and packaging file is byte-identical. The three files are kept as-is
because reverting them would restore a private build-host path that
`tools/privacy-check.sh` (and CI) rejects.

The currently installed build was made from the tree this series replays to:
`0017` plus `0100` is `449999f9a2722ddd76c27aa5cf350ddddae7d1db`, and the
controller edits in `0017` (touchpad = map, L3 = end turn, Circle closes the
inventory) were built, tested and deployed from it before being exported here.

Design notes:

- Software rendering is deliberate. Presenting a CPU-rendered framebuffer
  follows the OpenRCT2 PS5 port's findings; adding GL or Vulkan only to upload
  and scale a 640×480 surface buys nothing on this hardware.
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
