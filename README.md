# Fallout 2 Community Edition for PS5

An independent native PlayStation 5 homebrew port of [Fallout 2 Community Edition](https://github.com/fallout2-ce/fallout2-ce). This repository is private. It does not contain a PlayStation exploit, Sony SDK files, or the original commercial game data. The private repository holds source patches, not the mixed-license test binary.

## Build and game files

Fetch [Fallout 2 CE `df05015`](https://github.com/fallout2-ce/fallout2-ce/commit/df05015d97fed0b2c00ae7d3b13d0cd8711490a7) into a separate clean checkout. Run `bash tools/apply-port.sh /path/to/engine`, then follow the generated `ps5/README.md` for the pinned dependencies, local cross-build, and title-folder ZIP staging. `bash tools/test-core.sh /path/to/disposable-clean-engine-checkout` tests preparation and startup preflight with dummy data. The engine’s Sustainable Use License and GPL-linked runtime need compatibility review before distributing the combined executable; keep it local.

Place your game files under `/data/homebrew/PPSA99742/fallout2/` over FTP. The title opens `/app0/fallout2/` in its own sandbox, without asking for elevated permissions. Config and saves still use relative paths in that directory; write access depends on the loader’s mount and must be verified on hardware. The title ZIP includes its launcher icon. Copy lowercase `master.dat` and `critter.dat` from your own installed PC copy of Fallout 2, not the installer. Keep `patch000.dat` and any later contiguous `patchNNN.dat`, loose `data/`, and `sound/music/` if your installation supplies them. No `.exe` or `.dll` is needed. The baseline does not bundle `ce.dat` or `f2_res.dat`; start without mods or existing saves. The port uses the writable game tree for config and saves.

## DualSense controls

- Left stick moves the cursor; hold R3 for finer movement. Cross is left click (hold to drag); Circle is right click.
- Square sends Enter; Triangle opens Inventory; L1 opens the character sheet; R1 opens Pip-Boy. Options sends Escape; the D-pad sends arrow keys; the physical touchpad click sends Space (end turn in combat).
- Touch-surface gestures and controller text entry are not supported in this build. Boot, physical controller behavior, rendering, audio and save/reload have not been tested on hardware.

## Implementation choices

- Keep the engine's software framebuffer. Present it through the PS5 SDL2 software renderer and VideoOut. This follows [the OpenRCT2 PS5 port](https://github.com/lowbit/ps5-openrct2/blob/e2d9a826846f8c706360df794d5ccc850a1c1ef0/DEVELOPMENT.md#choices-made-in-the-spike) and avoids adding a GPU API just to upload and scale a CPU-rendered frame. Revisit a GL/Vulkan presenter only if hardware measurements or a concrete feature justify it.
- Build a native title-folder ZIP; keep user-supplied game files and writable saves/configuration out of release artifacts.
- Keep device polling separate from portable controller logic. Preserve clickable menus, inventory drag, and right click; test transitions, disconnects, stick centering and movement without PS5 access. Use the [df4l PS4 input layer](https://github.com/df4l/fallout2-ce-ps4) and [jaca772 PS4 pad design](https://github.com/jaca772/fallout2-ce-ps4) as references, not target-specific dependencies.
- Cross-build and inspect the title on the host. Console launch, audio, display, saves and controller input require an explicit hardware test and are not established by host tests.

## Delivery

1. Native engine, title staging, and game-data instructions.
2. Controller adapter and host regression tests.
3. Main-branch CI and versioned hardware-test ZIP, with a local build command if CI quota is unavailable.
