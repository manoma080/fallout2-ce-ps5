# NOTICE — licensing and redistribution

**Short version: you may build and run this port for yourself. You may not
publish the title binary, and no game data or binary is distributed here.**

This repository mixes code under two licences that cannot be combined into a
distributable work. That is a property of the upstream projects, not a choice
this repository can make by adding a licence file.

## What is licensed how

| Part | Licence |
| --- | --- |
| This repository's own code — `tools/*.sh`, workflows, documentation | **GPL-3.0** (see [LICENSE](LICENSE)) |
| Launcher icon [`assets/icon0.png`](assets/icon0.png) (staged as `sce_sys/icon0.png`) | **User-supplied generated artwork** — not covered by the GPL-3.0 grant above and not third-party artwork; see [Launcher icon](#launcher-icon). |
| Fallout 2 Community Edition engine (`alexbatalov/fallout2-ce@df05015`) | **Sustainable Use License 1.0** — [LICENSE.md at the pin](https://github.com/alexbatalov/fallout2-ce/blob/df05015d97fed0b2c00ae7d3b13d0cd8711490a7/LICENSE.md) |
| Native PS5 runtime **copied verbatim** from `lowbit/ps5-openrct2@e2d9a82` (ten files; see [Verbatim copies](#verbatim-copies)) | **GPL-3.0** — [LICENSE at the pin](https://github.com/lowbit/ps5-openrct2/blob/e2d9a826846f8c706360df794d5ccc850a1c1ef0/LICENSE), staged in the package as `licenses/OpenRCT2-PS5.txt` |
| Native tooling and elevation reference fetched/adapted from [`manoma080/ps5-native-app-boilerplate@44ae1dab`](https://github.com/manoma080/ps5-native-app-boilerplate/tree/44ae1dab529654eac795d2a7c4f5a0425102b8d7) (CRT, `ps5-native-tool` sources, clean-room `libc.prx` generator, `tools/build-lapy-helper.py`, and `examples/sandbox-elevation`) | **GPL-3.0-or-later** — [LICENSE at the pin](https://github.com/manoma080/ps5-native-app-boilerplate/blob/44ae1dab529654eac795d2a7c4f5a0425102b8d7/LICENSE); see [Native tooling provenance](#native-tooling-provenance) |
| Bundled one-shot helper `lapy.elf` built from [`mpereiraesaa/PS5-Lapy-JB-Daemon@57fcc19b`](https://github.com/mpereiraesaa/PS5-Lapy-JB-Daemon/commit/57fcc19b7f57e46c823d6f2a6c6233ebf3288079) (with `ps5log` and `ps5-payload-dev/sdk` v0.42) | **GPL-3.0** (linked SDK v0.42 `GPL-3.0` + `ps5log` `GPL-3.0-or-later`; Lapy helper source **MIT**, shared protocol header **LGPL-2.1-or-later**) — staged as `licenses/Lapy-MIT.txt` and `licenses/lapy-helper-GPL-3.0.txt` |
| `ps5-payload-dev/sdk` | **GPL-3.0** — [LICENSE](https://github.com/ps5-payload-dev/sdk/blob/master/LICENSE) |
| SDL fork, zlib, LodePNG, fpattern, stb_vorbis, SDL2 | zlib / MIT / public-domain-or-MIT — see [CREDITS.md](CREDITS.md) |

## Verbatim copies

Some files are not merely adapted from an upstream project: they are that
project's file, byte for byte, renamed into this tree. Copied code carries the
upstream licence as a whole, so this list is part of the licensing statement,
not a courtesy. Development-side detail (pins, what each file does) is in
[CREDITS.md](CREDITS.md).

From [`lowbit/ps5-openrct2@e2d9a826`](https://github.com/lowbit/ps5-openrct2/tree/e2d9a826846f8c706360df794d5ccc850a1c1ef0) (GPL-3.0):

| File in this tree | Upstream path | Lines |
| --- | --- | --- |
| `ps5/src/runtime/libc.c` | `src/runtime/libc.c` | 482 |
| `ps5/src/runtime/path.c` | `src/runtime/path.c` | 253 |
| `ps5/src/runtime/heap.c` | `src/runtime/heap.c` | 149 |
| `ps5/src/runtime/dirent.c` | `src/runtime/dirent.c` | 170 |
| `ps5/src/runtime/log.c` | `src/runtime/log.c` | 154 |
| `ps5/src/runtime/thread.c` | `src/runtime/thread.c` | 28 |
| `ps5/src/runtime/ps5runtime.h` | `src/runtime/ps5runtime.h` | 24 |
| `ps5/src/runtime/ps5.ld` | `src/runtime/ps5.ld` | 7 |
| `ps5/src/runtime/stubs/libSceCommonDialog.txt` | `src/runtime/stubs/libSceCommonDialog.txt` | 1 |
| `ps5/tools/ps5-c++` | `tools/ps5-c++` | 3 |

Lightly edited copies of the same project, with the differences confined to names
and paths: `ps5/tools/ps5-link`, `ps5/tools/ps5-cc`, and the SDL patches
`ps5/patches/sdl/0001`, `0002`, `0003`.

Not copied from that project: `ps5/patches/sdl/0004` (physical pad connection),
`0005` (native IME disabled), `ps5/tools/rebuild-libc.sh`,
`ps5/tools/build-native-tools.sh`, and `ps5/tools/build-runtime.sh`, which was
rewritten for this build.

The GPL-3.0 grant in [LICENSE](LICENSE) covers only the first row. It does not
cover, and cannot relicense, the engine, the linked PS5 runtime, or any
resulting combined binary.

## Why the combined title cannot be distributed

The Sustainable Use License 1.0 grants a "non-exclusive, royalty-free,
worldwide, **non-sublicensable**, non-transferable license" and limits use to
"your own internal business purposes or for **non-commercial** or personal use";
distribution is allowed "only if you do so **free of charge for non-commercial
purposes**". Those are field-of-use and sublicensing restrictions.

GPL-3.0 §10 says: "You may not impose any further restrictions on the exercise
of the rights granted or affirmed under this License."
([gpl-3.0 §10](https://www.gnu.org/licenses/gpl-3.0.html#section10)) It also
requires that recipients of a conveyed work receive the corresponding source
(§6) and permits commercial redistribution. A single binary that contains both
SUL code and GPL-3.0 code therefore has no licence under which it can be
conveyed: complying with the SUL breaches GPL-3.0 §10, and complying with
GPL-3.0 breaches the SUL's non-commercial and no-sublicensing terms.

The FSF reaches the same conclusion for licences of this shape: Creative
Commons BY-NC, the closest well-known analogue of "non-commercial only", is
listed as [incompatible with the
GPL](https://www.gnu.org/licenses/license-list.html#CC-BY-NC) precisely because
of its non-commercial restriction. This document does not claim the FSF has
reviewed the SUL specifically; it applies the same reasoning.

Consequences:

- **Do not publish** `PPSA99742.zip`, `eboot.bin`, `libc.prx`, or any other
  build output, and do not attach them to releases, issues, CI artifacts on a
  public repository, or file-sharing services.
- **Do not claim** that GPL-3.0 covers the engine or the combined work. It
  does not.
- Build locally, for your own use. That is the use the SUL expressly allows.

## What is needed before a binary can be published

Any one of these would have to be true first:

1. **A compatible runtime.** Replace the GPL-3.0 pieces the title links — the
   OpenRCT2-derived native glue, the fetched `ps5/native/` CRT/host-converter/`libc.prx`
   tooling (from `manoma080/ps5-native-app-boilerplate@44ae1dab`),
   and any GPL-3.0 components of the payload SDK — with permissively licensed
   equivalents, then re-audit the whole link line. The engine's own SUL terms
   would still apply to the binary, so it would be a non-commercial,
   source-available distribution at best, not GPL-3.0.
2. **Explicit permission.** Written permission from the fallout2-ce licensor to
   distribute a combined work under GPL-3.0 terms (in effect an SUL exception),
   plus whatever the GPL-3.0 copyright holders require for their side. Nothing
   in this repository implies such permission.
3. **Source-only distribution.** Ship patches and build instructions and let
   each user build for themselves — which is what this repository does. Note
   that the patch files quote SUL-licensed engine text and contain GPL-3.0
   adapted code; they are not offered as a cleanly relicensed whole either.

## Notices that must stay

- The engine has been **modified**. Patch series `patches/` is the modification,
  and every build stages `licenses/Fallout2-CE.txt` with the upstream licence
  plus a notice that the software was changed, as the SUL requires.
- Copyright, licence and attribution notices in upstream files must not be
  removed or obscured (SUL, "Limitations"; GPL-3.0 §5).
- Staged builds include `licenses/` with the upstream texts; keep that folder
  intact when you poke at a locally built package.

## Native tooling provenance

The native CRT, `ps5-native-tool` host converter, clean-room `libc.prx` generator, `tools/build-lapy-helper.py` helper build script, and `examples/sandbox-elevation` client reference were authored as `ps5-native-app-boilerplate` by BlackBearReloaded and are widely used by PS5 homebrew developers. This port fetches the 19 `ps5/native/` files from the public mirror [`manoma080/ps5-native-app-boilerplate@44ae1dab529654eac795d2a7c4f5a0425102b8d7`](https://github.com/manoma080/ps5-native-app-boilerplate/tree/44ae1dab529654eac795d2a7c4f5a0425102b8d7) (`GPL-3.0-or-later`), verified by a single deterministic tree SHA-256 digest (`40ef2b3c…66a9e5`, 19 files, with the archive SHA-256 kept as the download anchor) in [`deps/pins.json`](deps/pins.json), and adapts `src/platform/ps5/elevation.{h,cc}`, `storage.{h,cc}`, and `migrate.{h,cc}` (`GPL-3.0-or-later`) from its `examples/sandbox-elevation` reference implementation. [`deps/pins.json`](deps/pins.json) records one `license` per fetched source rather than per-file licence/SPDX entries; `sce_module_writer.cpp` and `self_container.cpp` carry SvenGDK's GPL-3.0 translation from SharpProspero, and individual files keep their own copyright and licence headers upstream.

Earlier revisions of this port carried the native tooling files inline, copied from a downstream snapshot in `mihawk-99/PS5_Vulkan@7f492b4c`. Nothing from that repository is used now: the patch series no longer contains vendored sources, and the fetched tree credits only its authors. Because the upstream `ps5-native-app-boilerplate` repository was deleted, byte-equality between that earlier snapshot and the mirror cannot be proven for the six files whose contents differ (`app-symbols.map`, `app_crt.cpp`, `build-host-tools.sh`, `rebuild-libc.sh`, `sce_module_writer.cpp`, `self_container.cpp`).

## Resident daemon and bundled helper

`/data` elevation supports two Lapy mechanisms targeting the elevation contract created by [`ArkSama/PS5-Lapy-JB-Daemon`](https://github.com/ArkSama/PS5-Lapy-JB-Daemon) (MIT, v1.2):

- **Resident daemon (`route=resident`, tried first):** a separately installed resident Lapy daemon running on the console; the port never bundles `lapy_jb_daemon.elf`, only writing `/download0/elevate_proc` and polling `/data`.
- **Bundled one-shot helper (`route=helper`, fallback):** when no resident daemon claims `/download0/elevate_proc`, the title streams the bundled `/app0/lapy.elf` (built target-locked to `PPSA99742`, never committed as a binary blob) to a homebrew ELF loader listening on loopback `127.0.0.1:9021` and completes the 24-byte `ELV1` handshake. `lapy.elf` is built from [`mpereiraesaa/PS5-Lapy-JB-Daemon@57fcc19b`](https://github.com/mpereiraesaa/PS5-Lapy-JB-Daemon/commit/57fcc19b7f57e46c823d6f2a6c6233ebf3288079) via `ps5/native/build-lapy-helper.py` (`ps5-native-app-boilerplate`, `GPL-3.0-or-later`) using pinned `ps5log` (`GPL-3.0-or-later`) and `ps5-payload-dev/sdk` v0.42 (`GPL-3.0`). Upstream Lapy helper source is **MIT** and its shared protocol header is **LGPL-2.1-or-later**; because it compiles against `ps5log` and links the GPL-3.0 Payload SDK, the resulting `lapy.elf` binary is covered by **GPL-3.0** (`GPL-3.0-or-later` / `GPL-3.0`) alongside Lapy's MIT notice. Every staged package ships both `licenses/Lapy-MIT.txt` and `licenses/lapy-helper-GPL-3.0.txt`. Neither `eboot.bin` nor `lapy.elf` is distributed by this repository. On the only hardware run so far, the resident daemon had already granted access before the title asked (`route=existing`), so both the resident request path and the bundled helper push remain untested on retail hardware.

## Launcher icon

[`assets/icon0.png`](assets/icon0.png) (staged as `sce_sys/icon0.png`) is **user-supplied AI-generated
artwork** for this port's launcher tile. It is not third-party artwork: no
official Fallout image, logo, typeface or recoloured official asset was copied,
traced or upscaled, and **no retail key art, logos or character art is
included** — the picture is a vault door with the port's own "CE" initials, not
the game's wordmark. There is no artwork credit to give. It is not offered under
the GPL-3.0 grant that covers this repository's scripts and documentation; if
you fork the port, replace the icon with your own.

The image depicts the wasteland setting only: **"Fallout" remains a trademark of
its owner**, as do the names and marks of the game it belongs to. Nothing here
grants or implies a licence to those marks, and the icon is not a claim of
endorsement by, or affiliation with, the trademark owner.

## No game data, no Sony code

This repository contains no Fallout 2 data files, no Fallout 2 executables, no
Sony SDK, no leaked keys and no payload. `master.dat`, `critter.dat` and every
other asset are supplied by the user from their own copy of the game.
