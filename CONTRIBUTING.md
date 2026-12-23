# Contributing

Thanks for taking the time. This is a small project, so the most useful
thing you can send is a **good bug report**. Most of what is still wrong is
something nobody here can reproduce.

Portuguese is welcome in issues and pull requests, and so is English.

## Before anything

**Never attach game files.** No `.bin`, no `.cue`, no extracted textures,
audio or video, no `port/src/rec`. This repository contains no game code or
data and must stay that way. A photo of your own screen is fine. A dump of
the disc is not.

## Reporting a bug

Open an [issue](https://github.com/richenberg/yorae-breath-of-fire-iv-recomp/issues) and
include:

1. **A photo.** Press **F12** in game and it writes to `port/fotos/`. For
   something that only shows in motion, a short clip.
2. **Your `port/bof4.ini`**, pasted whole. Almost every visual problem comes
   from a combination of options, and this is the fastest way to reproduce
   it. The file holds no personal data (the only exception is a
   RetroAchievements user name and token, if you filled them in, so delete
   those two lines before pasting).
3. **Where you were**: the map or town, and what you were doing. If you know
   the map id (Panel › Debug › map tags), even better.
4. **Whether it happens with the options off.** The
   [Known issues](README.md#known-issues) table lists what to turn off for
   the usual suspects. "It still happens with everything off" is a very
   different bug from "it stops when I turn off shadows".
5. **Your machine**: GPU and driver version, resolution, and the scale you
   are running at.

If the game crashes, attach the console output, or run with
`BOF4_TRACE=perf` and attach that.

### Recording a session

For anything that needs the exact scene you were in, record it:
`port/gravar_sessao.bat` writes your inputs, your `bof4.ini` and copies of
your memory cards to `port/sessoes/<date_time>/`. That folder can be replayed
here frame for frame, which turns an unreproducible report into a fixable
one. **It contains your save**, so only share it if you are happy to.

## Suggesting a feature

Say what it should do from the player's side, not how to build it. Two
things make a suggestion much more likely to happen: it can be **turned off**
(everything the port adds is an option, off by default when it changes the
original game), and it does not need art or text nobody has.

## Pull requests

- Branch from `main`. One subject per pull request.
- **Build it**: `port\build.bat` on Windows, `port/build.sh` elsewhere, with
  the Odin compiler on `PATH`. Shaders are built separately with `bash
  build.sh` in `ps-recomp/psx/render/shaders`.
- **Run the tests**: `python tests/run.py`. They replay recorded sessions
  headless and compare every frame against a reference, so a rendering
  change that breaks something unrelated is caught here.
- **Anything that changes the game is an option**, declared in
  `port/src/qol/config.odin`, shown in the Panel, and **off by default** if
  it differs from the PlayStation original.
- **Add a line to [CHANGELOG.md](CHANGELOG.md)**, at the top, in the voice of
  the entries already there: what a player sees, not what the code does.
- Measure before and after when you touch rendering: `BOF4_FAST=1` for 1200
  frames, `BOF4_TRACE=perf` prints MB sent and read per 1000 frames.
- Keep comments and commit messages explaining **why**, not what.

## Where things are

| Path | What |
|---|---|
| `port/src/qol` | everything this project adds, hooked into game functions |
| `port/src/scene` | field and scene hooks |
| `ps-recomp/` | the PS1 reimplementation and the recompiler (shared upstream) |
| `tools/` | setup, extractors, the installer, Ghidra scripts |
| `docs/` | reverse-engineering notes, starting at [docs/README.md](docs/README.md) |
| `tests/` | `run.py` and its recorded routes |

[docs/architecture.md](docs/architecture.md) explains how the port runs the
game and how to hook a game function. Read that before your first change.

## Decisions

Anything structural is written down as an ADR in
[docs/projeto/adr/](docs/projeto/adr/). If your change contradicts one, say
so in the pull request. They are not sacred, but they should be argued with.

## License

By contributing you agree that your work is licensed under GPL-3.0, like the
rest of the project.
