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
| Native PS5 runtime adapted from `lowbit/ps5-openrct2@e2d9a82` | **GPL-3.0** — [LICENSE at the pin](https://github.com/lowbit/ps5-openrct2/blob/e2d9a826846f8c706360df794d5ccc850a1c1ef0/LICENSE) |
| Native tooling fetched into `ps5/native/` (CRT, `ps5-native-tool` sources, clean-room `libc.prx` generator) from [`manoma080/ps5-native-app-boilerplate@44ae1dab`](https://github.com/manoma080/ps5-native-app-boilerplate/tree/44ae1dab529654eac795d2a7c4f5a0425102b8d7) | **GPL-3.0-or-later** — [LICENSE at the pin](https://github.com/manoma080/ps5-native-app-boilerplate/blob/44ae1dab529654eac795d2a7c4f5a0425102b8d7/LICENSE); see [Native tooling provenance](#native-tooling-provenance) |
| `ps5-payload-dev/sdk` | **GPL-3.0** — [LICENSE](https://github.com/ps5-payload-dev/sdk/blob/master/LICENSE) |
| SDL fork, zlib, LodePNG, fpattern, stb_vorbis, SDL2 | zlib / MIT / public-domain-or-MIT — see [CREDITS.md](CREDITS.md) |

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

The native CRT, `ps5-native-tool` host converter, and clean-room `libc.prx` generator fetched into `ps5/native/` were authored as `ps5-native-app-boilerplate` by BlackBearReloaded; `sce_module_writer.cpp` and `self_container.cpp` are GPL-3.0 portions translated by SvenGDK from SharpProspero. This port fetches the 18 files from the public mirror [`manoma080/ps5-native-app-boilerplate@44ae1dab529654eac795d2a7c4f5a0425102b8d7`](https://github.com/manoma080/ps5-native-app-boilerplate/tree/44ae1dab529654eac795d2a7c4f5a0425102b8d7) (`GPL-3.0-or-later`), verified by both archive and per-file SHA-256 digests in [`deps/pins.json`](deps/pins.json).

Earlier revisions of this port carried those files inline, copied from a downstream snapshot in `mihawk-99/PS5_Vulkan@7f492b4c`. Nothing from that repository is used now: the patch series no longer contains vendored sources, and the fetched tree credits only its authors. Because the upstream `ps5-native-app-boilerplate` repository was deleted, byte-equality between that earlier snapshot and the mirror cannot be proven for the six files whose contents differ (`app-symbols.map`, `app_crt.cpp`, `build-host-tools.sh`, `rebuild-libc.sh`, `sce_module_writer.cpp`, `self_container.cpp`).

## Resident daemon

`/data` elevation depends on a separately installed resident daemon, [`ArkSama/PS5-Lapy-JB-Daemon`](https://github.com/ArkSama/PS5-Lapy-JB-Daemon) (MIT, v1.2), which is what actually raises the title's credentials on the console after startup. This port ships no daemon code, no `lapy_jb_daemon.elf`, and no payload transport; the client in `src/platform/ps5/elevation.cc` only writes request files into its own sandbox and reads the result, targeting a daemon the user runs themselves. The concept is the jailbreak-on-demand API popularised by etaHEN (a request file carrying a PID, a credential bump, the request removed on success); the concrete file names this port uses come from the BlackBearReloaded implementation rather than from the daemon repository. On the only hardware run so far the daemon had already granted access before the title asked, so the request path itself is untested on a console.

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
