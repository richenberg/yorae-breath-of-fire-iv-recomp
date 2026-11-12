# Changes from upstream bof4-recomp

This project builds on [plaught-armor/bof4-recomp](https://github.com/plaught-armor/bof4-recomp) (forked at `019605d`). What the upstream port already changes from the PS1 game is in [docs/port-changes.md](docs/port-changes.md); this file lists what this fork adds on top. The full catalogue with status and notes (in Portuguese) is [docs/projeto/melhorias.md](docs/projeto/melhorias.md), and the decisions behind it are in [docs/projeto/adr/](docs/projeto/adr/).

## Install and launch

- Borderless launcher and installer (`Install.bat`, or the one-file `BoF4-Installer.exe` that downloads the source): picks the disc image, the GOG folder and the install folder, gets Visual Studio Build Tools (winget) and Odin `dev-2026-10`, recompiles on the player's machine, copies the game and makes shortcuts. Installed, it is the game's launcher: quick settings, Play, and Import saves (the Windows/GOG release's BOF4-NN.DAT converted into card 1, or an emulator's card image; the old card kept as a backup). Its background is the game's key art fetched from the Steam store page (never shipped), or an original one.
- Executable icon (original art).
- README in English.

## Options panel (F1 or hold Select+Start)

- Overlay with tabs (Graphics, Game, Battle, Controls, Guide), mouse and keyboard, reset to defaults, Portuguese or English, Inter font.
- Presets: Original, Recommended, Custom (picture options are left out of presets).
- Guide tab: bestiary and achievements.

## Text and translation
- Battle HUD in TrueType: command buttons (Attack, Special, Use Item, Guard), Enter Command, Menu, Enemy(s), HP./AP. on the portrait and the turn order (1st); the save screen's play-time digits. Words drawn as flat screen polygons can be redrawn too.
- A redrawn word whose cleaned picture is in the texture pack shows that picture round its letters (no plate); otherwise its plate covers the old word and the rest of the game's art (a button's body) stays. Multi-line words are stacked by the font's height.

- Brazilian Portuguese translation from the PT-BR fan translation's texts (not its patch), item, skill and enemy names included; game language chosen in the panel.
- Game text in a TrueType font (Mulish), title words in Crimson Pro, picture-words (menus, battle labels, HP/AP digits) redrawn in TrueType with the game's colours; labels only apply over their own art (hash-checked). Words drawn inside a larger box (the battle gauge's Hp and Ap) are marked `loose` in `labels.tsv`, and a rectangle over several of them is drawn in pieces, each with its own word. The slash between numbers (301/301) is TrueType too. A word's plate is drawn only round the new word (as wide as it, not the old one); outlines are round, so a letter's outline is not cut where its cell ends. A loose word keeps the box parts showing through its cell (the colours its surroundings show too); where a redrawn word has no letter, a cleaned picture of the box from a texture pack shows (erase the old words in an image editor, keep the name).

## Widescreen

- Aspect (4:3 to 32:9 or the monitor's) and window size; the 3D view widens, 2D keeps its shape.
- Field and battles widened, their HUD narrowed back (rectangles stay rectangles so their TrueType text holds); menus and title stay 4:3 with their own backdrop on the sides, or a plain colour when the edge is plain.

## Picture

- FidelityFX CAS sharpening; brightness, contrast, saturation, temperature.
- HD-2D style: tilt-shift, scene glow, dust motes, warm grade, vignette; Focus under the fixed cameras (tilt-shift); colour grade under every camera.
- CRT scanlines and aperture mask; FXAA; pixel-art scaler (EPX with a diagonal cut); sprites lit by the ground around them.
- Defaults: detail 4x with the smooth filter.

## Upscaling
- Texture collection sorted by kind: cenario/ (3D scenery, for an upscaler), efeitos/ (see-through effects), sprites/ (characters, enemies: pixel art) and ui/ (interface, portraits); streamed animation slots skipped; one copy of each picture across maps (same name or same pixels, listed in _copias.txt) and tools/assets/copy_upscaled.py to give every name its upscale; faster (half the cores, low internal detail), --redo and --dedupe.
- Texture pack: follows the texture window; never draws where the game's texel is clear; under an erased word it blends as the box round it does.

- Texture packs: upscaled PNGs in `port/upscale/carregar/` drawn in full colour on the GPU, rectangles and polygons, sub-texel precise, only while VRAM holds the art they were made from.
- Texture dumps as whole sheets (page + CLUT) named with the art's hash; automatic collection over every map, dungeon fight, boss, spell and menu (`tools/assets/collect_textures.py`); every disc texture block extracted for reference (`tools/assets/extract_textures.py`).
- Interface sheets with redrawn words, for cleaning by hand: `tools/assets/ui_guide.py` lists each sheet's words (TEXTOS.txt) and frames them (guia/). The dump records which words the game really drew with each sheet's art (`_palavras/`), so a page that shows other art with the same CLUT on another screen is not listed with words it does not hold.
- Opening movie: frames extracted (`tools/assets/extract_video.py`), upscaled frames loaded from `port/upscale/video/hd/`.

- Texture pack lookups follow the game's texture window (E2), so a frame tiled from a few texels (the Memory Card grid) is not drawn from the picture's other art.

## Audio

- The PC release's soundtrack (GOG MP3s) in place of the PS1 sequences.
- Surround 5.1 (`[audio] surround`): the stereo mix upmixed as a matrix decoder does (centre, subwoofer, delayed rear ambience); a stereo output folds it back down.

## Convenience and accessibility

- Turbo (F / R3), scene skip (hold Start), FPS counter, photo mode (F10, F12 saves), pause when unfocused exposed.
- Battle: R2 repeats last round's spell or skill.
- 33 local achievements (masters, combos, damage, dragons, fishing, faeries, level, Zenny, ending, platinum).
- Text size, colour-blind correction, reduced flashes; minimap off by default.

## Uncensored scenes

- The installer takes the patcher's folder and, optionally, the Japanese disc (fields under "Uncensored scenes", or `-Patcher`/`-JpDisc`), and patches the image before recompiling with `bof4tools uncensor` (no Python needed; same result as the script, checked byte for byte).
- `tools/uncensor.py <patcher folder>` restores the scenes the US release censored from the player's copy of the "Breath of Fire IV Uncensored" patcher (GPLv2; not shipped here): its patches go into the player's own disc image in place (a grown map moved to the track's end, the game's file table pointed there), then setup recompiles. With `--jp <Japanese Track 1 .bin>` the third scene too (Emperor Soniel, AREAD145), built from the Japanese release exactly as the patcher's transfer1 does (output checked byte for byte), with the patcher's GAME2 pointer fix in GAME.EMI. Only the moved files' table entries change in the executable; the patcher's own executable deltas only re-lay its rebuilt image and are not applied.

## Fixes
- The game keeps running when its window loses focus (pause when unfocused is off by default).

- Title words drawn clean (no grain), "Attack" no longer drawn as "Memory Card", "slot 1" no longer clipped, "?" no longer doubled, Memory Card label's black box, side lines on the title in widescreen.
