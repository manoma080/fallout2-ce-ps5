# Credits

Every upstream project this port depends on or was designed against, with the
revision used and its licence. Pins are the ones the build verifies; do not
substitute moving branches.

This file is a development registry and is **not shipped** in the title package.
Licensing terms, redistribution restrictions and the notices that travel with a
built package live in [NOTICE.md](NOTICE.md); where the two overlap, NOTICE.md
governs.

## Runtime and engine

| Project | Pin | Licence | What was used |
| --- | --- | --- | --- |
| [alexbatalov/fallout2-ce](https://github.com/alexbatalov/fallout2-ce) | [`df05015d97fed0b2c00ae7d3b13d0cd8711490a7`](https://github.com/alexbatalov/fallout2-ce/commit/df05015d97fed0b2c00ae7d3b13d0cd8711490a7) | Sustainable Use License 1.0 ([text](https://github.com/alexbatalov/fallout2-ce/blob/df05015d97fed0b2c00ae7d3b13d0cd8711490a7/LICENSE.md)) | The engine. Unmodified files are used as-is; `patches/` is the modification. |
| [lowbit/ps5-openrct2](https://github.com/lowbit/ps5-openrct2) | [`e2d9a826846f8c706360df794d5ccc850a1c1ef0`](https://github.com/lowbit/ps5-openrct2/commit/e2d9a826846f8c706360df794d5ccc850a1c1ef0) | GPL-3.0 ([text](https://github.com/lowbit/ps5-openrct2/blob/e2d9a826846f8c706360df794d5ccc850a1c1ef0/LICENSE)) | Native title glue. **Ten files are copied verbatim** — `src/runtime/{libc.c,path.c,heap.c,dirent.c,log.c,thread.c}`, `ps5runtime.h`, `ps5.ld`, `stubs/libSceCommonDialog.txt`, and `tools/ps5-c++` — and `tools/ps5-link`, `tools/ps5-cc` and the three SDL patches are lightly edited copies; the packaging approach and the documented PS5 facts about software presentation were read as reference. The staged build ships the GPL text as `licenses/OpenRCT2-PS5.txt`. |
| [ArkSama/PS5-Lapy-JB-Daemon](https://github.com/ArkSama/PS5-Lapy-JB-Daemon) | v1.2 | MIT ([text](https://github.com/ArkSama/PS5-Lapy-JB-Daemon/blob/main/LICENSE)) | Original Lapy project and the resident `/data` elevation contract (`elevate_proc` / `lapy_owned_result`) this port's client tries first. **No resident `lapy_jb_daemon.elf` is bundled**; the user runs it themselves. |
| [mpereiraesaa/PS5-Lapy-JB-Daemon](https://github.com/mpereiraesaa/PS5-Lapy-JB-Daemon) | [`57fcc19b7f57e46c823d6f2a6c6233ebf3288079`](https://github.com/mpereiraesaa/PS5-Lapy-JB-Daemon/commit/57fcc19b7f57e46c823d6f2a6c6233ebf3288079) (`refs/pull/50/head`) | MIT (source), LGPL-2.1-or-later (`lapy_elevation_protocol.h`) | Exact-title (`PPSA99742`) one-shot `owned-helper` (`lapy.elf`) built from source during packaging for the route-3 fallback push when no resident daemon is active. Staged with `licenses/Lapy-MIT.txt` and `licenses/lapy-helper-GPL-3.0.txt`. |
| [mpereiraesaa/ps5-agc-gears](https://github.com/mpereiraesaa/ps5-agc-gears/tree/1ae1f9182abd2770c131b97419034fb85173c2dc/native/ps5log) (`ps5log.h`) | `1ae1f9182abd2770c131b97419034fb85173c2dc` | GPL-3.0-or-later | Pinned single-header logger input required when building `lapy.elf` via `build-lapy-helper.py`. |
| [manoma080/ps5-native-app-boilerplate](https://github.com/manoma080/ps5-native-app-boilerplate) | [`44ae1dab529654eac795d2a7c4f5a0425102b8d7`](https://github.com/manoma080/ps5-native-app-boilerplate/commit/44ae1dab529654eac795d2a7c4f5a0425102b8d7) | GPL-3.0-or-later ([LICENSE at the pin](https://github.com/manoma080/ps5-native-app-boilerplate/blob/44ae1dab529654eac795d2a7c4f5a0425102b8d7/LICENSE)) | Minimal native tooling (`app_crt.cpp`, `ps5-pie.ld`, `app-symbols.map`, `ps5-native-tool` sources, clean-room `libc.prx` generator + manifests), `tools/build-lapy-helper.py` helper build script, and the `examples/sandbox-elevation` reference implementation from which `elevation.{h,cc}`, `storage.{h,cc}`, and `migrate.{h,cc}` are adapted (authored by BlackBearReloaded; `sce_module_writer.cpp` and `self_container.cpp` are GPL-3.0 portions translated by SvenGDK from SharpProspero). Fetched into `ps5/native/` by `tools/pins.sh fetch` and verified by tree SHA-256 digest. Staged as `licenses/ps5-native-tooling.txt`. |
| [ps5-payload-dev/sdk](https://github.com/ps5-payload-dev/sdk) (John Törnblom, [@john-tornblom](https://github.com/john-tornblom)) | `611893fc25ef3e138f5bc2c90d829d8b58174cd2` (v0.42-derived) | GPL-3.0 ([text](https://github.com/ps5-payload-dev/sdk/blob/master/LICENSE)) | Cross toolchain, headers and runtime startup used to link the PIE. |
| [ps5-payload-dev/SDL](https://github.com/ps5-payload-dev/SDL) (John Törnblom, [@john-tornblom](https://github.com/john-tornblom)) | [`ee4c47dc0d617b3bc8f35108f9956baf228a1322`](https://github.com/ps5-payload-dev/SDL/commit/ee4c47dc0d617b3bc8f35108f9956baf228a1322) | zlib ([text](https://github.com/ps5-payload-dev/SDL/blob/ee4c47dc0d617b3bc8f35108f9956baf228a1322/LICENSE.txt)) | SDL2 with the PS5 video/pad/audio backends. **Modified** by four patches in `ps5/patches/sdl/` (static build, no unconditional libsamplerate, finished-frame callback, opt out of the keyboard/IME backend that faults at video init). |
| [madler/zlib](https://github.com/madler/zlib) | `v1.3.1` = `51b7f2abdade71cd9bb0e7a373ef2610ec6f9daf` | zlib ([text](https://github.com/madler/zlib/blob/v1.3.1/LICENSE)) | Save compression. |

## Libraries linked into the title

Verified against the actual link line, not guessed:

| Library | Source | Licence |
| --- | --- | --- |
| zlib | engine `third_party/zlib` (and the external `v1.3.1` build) | zlib |
| LodePNG | engine `third_party/lodepng` | zlib |
| stb_vorbis | engine `third_party/stb_vorbis` | MIT or public domain (dual) |
| fpattern | engine `third_party/fpattern` | MIT |
| SDL2 | `ps5-payload-dev/SDL` above; engine `third_party/sdl2` for desktop builds only | zlib |

The PS5 firmware libraries the title imports (`libSceVideoOut`, `libSceAudioOut`,
`libScePad`, `libSceImeDialog`, `libSceSysmodule`, …) are Sony system modules.
They are linked dynamically at runtime; no Sony code or SDK is redistributed
here.

## Design references (no code taken)

| Project | Pin | Licence | How it informed this port |
| --- | --- | --- | --- |
| [jaca772/fallout2-ce-ps4](https://github.com/jaca772/fallout2-ce-ps4) | `c1ef602cc74af4dfa89a04805d36eb76ebd87ff9` | Sustainable Use License 1.0 (engine text, no separate grant for the port code) | Its choice of engine commit, its public write-up of pad-as-mouse behaviour, and its Circle-closes-the-menu predicate (`ps4_gamepad.cc`) were read as a reference. |
| [df4l/fallout2-ce-ps4](https://github.com/df4l/fallout2-ce-ps4) | `65e876d85e4f2621af3afb3c2706b653e4ab26c5` | No licence file in the repository at this pin, so all rights reserved by default | Its public description of the PS4 input layer (pointer acceleration, click-hold, right click) informed the requirements. |
| [lowbit/ps5-openrct2](https://github.com/lowbit/ps5-openrct2) | `e2d9a82…` | GPL-3.0 | Its `DEVELOPMENT.md` notes on using the SDL software renderer + VideoOut instead of adding a GPU API. |

**No source code from either PS4 port is included in this repository or in the
patch series.** The controller model (`src/platform/ps5/pad.h`,
`controller.cc`) is original C++ written against SDL2's `SDL_GameController`
API and is covered by this repository's GPL-3.0 grant. If you believe a
fragment does derive from those repositories, open an issue — attribution
matters more than convenience. Because the df4l repository has no licence
grant, copying from it would not be permissible, which is exactly why the
port reimplements the behaviour instead.

## Tooling used to build and test

| Tool | Use |
| --- | --- |
| Clang/LLVM 18.1 (`ubuntu:24.04` + `clang-18`, `lld-18`) | Cross compiler in the image built from `Dockerfile`; LLVM runtime components retain their upstream Apache-2.0-with-LLVM-exception terms. |
| CMake + Ninja | Build system. |
| Python 3 | Host tests, package validation. |
| SDL2 (host) | Running the input/storage regressions on Linux with a virtual controller. |
