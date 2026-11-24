# Fallout 2 Community Edition for PS5

An independent native PlayStation 5 homebrew port of [Fallout 2 Community Edition](https://github.com/fallout2-ce/fallout2-ce). This repository is private. It does not contain a PlayStation exploit, Sony SDK files, or the original commercial game data. This initial repository commit contains no executable or installable title yet.

## Port direction

- Keep the engine's software framebuffer. Present it through the PS5 SDL2 software renderer and VideoOut. This follows [the OpenRCT2 PS5 port](https://github.com/lowbit/ps5-openrct2/blob/e2d9a826846f8c706360df794d5ccc850a1c1ef0/DEVELOPMENT.md#choices-made-in-the-spike) and avoids adding a GPU API just to upload and scale a CPU-rendered frame. Revisit a GL/Vulkan presenter only if hardware measurements or a concrete feature justify it.
- Build a native title-folder ZIP; keep user-supplied game files and writable saves/configuration out of release artifacts.
- Keep device polling separate from portable controller logic. Preserve clickable menus, inventory drag, and right click; test transitions, disconnects, stick centering and movement without PS5 access. Use the [df4l PS4 input layer](https://github.com/df4l/fallout2-ce-ps4) and [jaca772 PS4 pad design](https://github.com/jaca772/fallout2-ce-ps4) as references, not target-specific dependencies.
- Cross-build and inspect the title on the host. Console launch, audio, display, saves and controller input require an explicit hardware test and are not established by host tests.

## Delivery

1. Native engine, title staging, and game-data instructions.
2. Controller adapter and host regression tests.
3. Main-branch CI and versioned hardware-test ZIP, with a local build command if CI quota is unavailable.
