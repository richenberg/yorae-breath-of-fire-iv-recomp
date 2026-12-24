<div align="center">

<img src="site/assets/img/emblem.png" alt="" width="190">

# Yorae Project: Breath of Fire IV Recomp for PC

### *Breath of Fire IV*, native on Windows

**Yorae** is a **Breath of Fire IV recomp**: a native Windows PC port of the
PlayStation (PS1) game, made by **static recompilation** of the US release
(SLUS-01324). It adds real widescreen and ultrawide, an HD-2D look, HD texture
packs, achievements and a Brazilian Portuguese translation, with a graphical installer.

It is not an emulator: the game's MIPS code becomes native PC code
running on a reimplemented PS1.

[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-74d2b8?style=flat-square)](LICENSE)
[![Platform: Windows](https://img.shields.io/badge/Platform-Windows%2010%20%7C%2011-d9b25f?style=flat-square)](#installing-windows)
[![Written in Odin](https://img.shields.io/badge/Written%20in-Odin-e8784e?style=flat-square)](https://odin-lang.org/)
[![Renderer: Vulkan](https://img.shields.io/badge/Renderer-Vulkan%201.3-b23a2b?style=flat-square)](docs/graphics.md)

**[Project page](https://richenberg.github.io/yorae-breath-of-fire-iv-recomp/)**&nbsp; ·&nbsp;
**[Download](https://github.com/richenberg/yorae-breath-of-fire-iv-recomp/releases/latest)**&nbsp; ·&nbsp;
**[What changed](CHANGELOG.md)**&nbsp; ·&nbsp;
**[Modding notes](docs/README.md)**&nbsp; ·&nbsp;
**[Em português](https://richenberg.github.io/yorae-breath-of-fire-iv-recomp/pt/)**

<img src="site/shots/hd2d-on.webp" alt="The HD-2D look: tilt-shift, scene glow and lit sprites" width="88%">

</div>

> **This repository contains no game code or data.** You need your own copy of
> the US disc, as a `.cue` + `.bin` image. Everything is generated from it on
> your machine.

## What it adds

This project builds on plaught-armor's [bof4-recomp](https://github.com/plaught-armor/bof4-recomp) and adds:

- **Options panel** (F1, or L3 / the Guide button on a controller), in English or Portuguese, with mouse and keyboard
- **Real widescreen**, including ultrawide (21:9, 32:9), at any resolution
- **Brazilian Portuguese translation** of the game's text, item, skill and enemy names, drawn in a crisp TrueType font
- **The PC release's soundtrack** (GOG), if you own it
- **Visuals**: FidelityFX CAS sharpening, an HD-2D style (tilt-shift, glow, dust motes), CRT filter, anti-aliasing, a pixel-art scaler, colour adjustments, sprites lit by their surroundings
- **Convenience**: turbo, scene skip, repeat last battle action, photo mode (F10/F12), FPS counter, bestiary, 33 achievements
- **Accessibility**: text size, colour-blind correction, reduced flashes
- **Restored cut content** (Panel options):
  - the **Dengeki store** cut from the US release, reopened in a forest south-west of Mt. Glom
  - the **Noritake's Town** test village, with its shop and Manillo, through the same forest
  - the **items** US shops stopped selling
  - the **Identify** skill (Scias learns it at level 3)
  - subtitles for the **opening movie's Japanese voice lines**
- **HD texture and video packs**: extract the art, upscale it, and the game loads it

## How it looks

| The original look | Widescreen and HD-2D |
|---|---|
| <img src="site/shots/ps1-before.webp" alt="The game as the PlayStation drew it" width="420"> | <img src="site/shots/ps1-after.webp" alt="The same scene in widescreen with the port's effects" width="420"> |
| **A battle** | **Ultrawide, 21:9** |
| <img src="site/shots/battle.webp" alt="A battle with the port's HUD" width="420"> | <img src="site/shots/aspect-219.webp" alt="The field at 21:9" width="420"> |

More, side by side, on the **[project page](https://richenberg.github.io/yorae-breath-of-fire-iv-recomp/)**.

## Installing (Windows)

1. Download this repository (Code › Download ZIP) and unzip it.
2. Double-click **`Install.bat`**.
3. Pick your disc's `.cue`, your GOG Breath of Fire IV folder if you have one, and where to install.
4. Click **Install**. The installer fetches the tools it lacks (Visual Studio Build Tools and the Odin compiler), recompiles the game **on your machine**, copies it to the folder you chose and makes Desktop and Start menu shortcuts.

Requirements: 64-bit Windows 10/11, about 10 GB of free RAM while installing (it takes a few minutes), and Vulkan 1.3 to draw on the GPU.

In game: **F1** opens the options panel, **F10** photo mode, **F12** saves a photo, **F11** toggles fullscreen.

## Upscaling textures and video

- Disc textures: `python tools/assets/extract_textures.py "<Track 1 .bin>" port/upscale` writes every texture block to `port/upscale/disco/`. In game, Panel › "Dump art" writes the textures as drawn, in their exact colours, to `port/upscale/texturas/`.
- Put the upscaled versions (same names, 2x to 16x) in `port/upscale/carregar/`.
- Opening movie: `tools/assets/extract_video.py` writes its frames to `port/upscale/video/frames/`. Put the upscaled frames in `port/upscale/video/hd/`.

## Known issues

This is a first public release of a large change to a 25-year-old game, and
some of what it adds is still rough. None of these stop a playthrough, and
every one of them is an option you can turn off in the Panel (F1).

| What you may see | Where | Work around it |
|---|---|---|
| Shadows in battle drawn over sprites or scenery, or not moving with the clouds | Battle, with HD-2D shadows on | Panel › Picture › turn **Shadows** off |
| Bright patches or flicker on a character's sprite | A few scenes, with sprite lighting on | Panel › Picture › turn **Lit sprites** off |
| Menus or selectors out of place, oversized, or not following the aspect ratio | Fairy village menus, the "Camp" selector, some Yes/No prompts | Play that screen at 4:3 (Panel › Picture › Aspect) |
| Words still drawn as the original low-resolution art | Name entry, the world map's Menu tab, a few battle labels | nothing |
| Frame rate dropping in one cutscene | The dragon scene in the crater, with a texture pack loaded | Unload the texture pack for that scene |
| Thin dark lines on stone and path edges | With an upscaled texture pack | Use a pack upscaled without sharpening |
| A visible square on screen | With the CRT filter on | Panel › Picture › turn **CRT** off |
| A missing or blue patch of scenery | One world map area | nothing |
| An item name missing its space ("Espada do Rei") | Portuguese translation | nothing |
| A faint flicker on scenery, strongest on wood and railings | With 60 fps on | Panel › Screen › turn **60 fps** off (`smooth_motion`) |
| The battle ground split into a lighter and a darker half | Battle, while a skill turns the camera, at a wide aspect | Play battles at 4:3 (Panel › Picture › Aspect) |

The project's own list, with what has been tried for each, is kept out of
this repository. If you hit something that is not here, please open an issue.

## Getting help

- **[Discord](https://discord.gg/y8JbC4UEYw)**: questions, screenshots and help installing.

**Help wanted: finding bugs.** One person builds this port and one person
tests it, so a lot of the game has never been played twice. If something
looks wrong while you play, a glitch in the picture, a line of text out of
place, a crash, say so on Discord. A screenshot and the name of the map are
enough.
- **[Issues](https://github.com/richenberg/yorae-breath-of-fire-iv-recomp/issues)**: bugs and requests. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first: a bug report needs your `port/bof4.ini` and, where it is something you can see, a photo (**F12**).

## Building from source

The installer does all of this for you. These are the upstream project's own
notes, for building by hand or on Linux.

<details>
<summary><b>Open the build guide</b></summary>

A native PC port of Breath of Fire IV (PlayStation, US release SLUS-01324),
made by statically recompiling the game's MIPS code to [Odin](https://odin-lang.org/).
The recompiled code runs on a reimplemented PS1 (CPU, GTE, GPU, SPU, CD-ROM,
MDEC, XA, pads, memory cards), with no emulator core and no BIOS image. On
top of that, a quality-of-life layer adds hi-res Vulkan rendering, smooth
60/120/240 Hz motion, a free third-person camera, seamless towns, faster
doors and text, battle and balance options, restored cut content and more.
See [docs/port-changes.md](docs/port-changes.md) for the full list.

**This repository contains no game code or data.** You need your own copy of
the disc. The recompiled code (`port/src/rec`) is generated from it on your
machine by `setup.sh` (`setup.bat` on Windows).

### Building

Requirements:

- Linux, x86-64. Only Linux is tested: the Windows scripts (`setup.bat`,
  `port\build.bat`) are untested, and macOS is untested and has no scripts
- [Odin](https://odin-lang.org/) (developed with `dev-2026-10`). On Windows,
  Odin also needs the MSVC build tools and Windows SDK (see Odin's install
  guide)
- on Linux SDL2 (Windows uses the `SDL2.dll` that ships with Odin)
- about 10 GB of free RAM to build
- for drawing on the GPU: a Vulkan 1.3 driver with dynamic rendering local
  read and 64-bit shader integers and floats (without one the port draws in
  software)
- ps-recomp (its recompiler, the emulated PS1 in its `psx` package, and
  the `core` package: tracing, capture, PNG, environment): kept in
  `ps-recomp/` as a git subtree of plaught-armor/ps-recomp (updated with
  `git subtree pull --prefix=ps-recomp <ps-recomp repo> <branch>`).
  `PS_RECOMP` names another checkout

Steps:

1. Rip your disc as a cue plus raw (2352-byte sector) bin tracks. Put
   `Breath of Fire IV.cue`, `Breath of Fire IV (Track 1).bin` and
   `Breath of Fire IV (Track 2).bin` in the repository root.
2. Run `./setup.sh` (on Windows, `setup.bat` from an
   "x64 Native Tools Command Prompt"). It does the following:
   - builds the tools into `tools/bof4tools` (`tools/build.sh`, or
     `tools\build.bat` on Windows)
   - extracts the disc's files to `disc/` (`bof4tools disc-extract`)
   - checks that the executable is the US release
   - extracts the code overlays to `overlays/` (`bof4tools emi-extract`)
   - recompiles everything into `port/src/rec` (ps-recomp's recompiler, with
     `tools/recomp.tsv`)
   - builds the port (`port/build.sh`, or `port\build.bat` on Windows,
     which also copies `SDL2.dll` next to `bof4.exe`).
3. Run the port from `port/`: `cd port && ./bof4` (Windows: `cd port`,
   then `bof4`).

The build targets the build machine's CPU (`-microarch:native`). To build a
binary for other machines, set `BOF4_ARCH=x86-64-v3` before running setup.
After the first setup, `port/build.sh` (`port\build.bat`) rebuilds on its
own. `port/build.sh debug` (`port\build.bat debug`) adds debug info.

On Windows the port does not load rooms ahead in the background: Linux does
that in a `fork()` copy of the game, which Windows lacks. Rooms load when the
party walks in, as on the PS1.

The hi-res picture is drawn with Vulkan by default. The environment variable
`BOF4_GPU` picks the renderer: `vk` (Vulkan) or `sw` (the CPU rasterizer,
also `[window] hardware = false` in bof4.ini). With no Vulkan device that
will do, the port draws in software. See
[docs/graphics.md](docs/graphics.md#hardware-renderer).

Settings are in `port/bof4.ini` (written when a setting changes in game,
and missing means defaults). Most can also be changed in game, from the
camp menu's Setting > Extras page. Memory cards are
`port/bof4_slot1.mcd` and `port/bof4_slot2.mcd`.

### Layout

| Path | What |
|---|---|
| `port/src/qol` | features and mods, hooked into game functions |
| `port/src/rec` | generated: the recompiled game code (not in the repo) |
| `tools/` | `bof4tools` (in Odin): setup, disc and overlay extractors, map block tool, research helpers, Ghidra scripts |
| `docs/` | reverse-engineering and modding notes: start at [docs/README.md](docs/README.md) |
| `tests/` | `run.py`: replays recorded sessions and routes headless and compares every present against a recorded reference, see [tests/README.md](tests/README.md) |

### Modding

[docs/architecture.md](docs/architecture.md) explains how the port runs the
game and how to hook a game function. The other guides record what is known
about the game's field engine, maps and story flags, battle, text, and
graphics, with addresses.

### License

GPL-3.0, see [LICENSE](LICENSE). Breath of Fire IV is © Capcom. This project
is not affiliated with or endorsed by Capcom.

</details>

## Legal

Breath of Fire IV is © Capcom. This project is not affiliated with or endorsed by Capcom. No game code, art or sound is distributed: everything is generated from the player's own copy (see [docs/projeto/adr/0004](docs/projeto/adr/0004-distribuicao-por-instalador-que-compila-localmente.md)). Licensed under GPL-3.0, see [LICENSE](LICENSE).
