<!-- One subject per pull request. Portuguese is welcome. -->

## What this changes

<!-- From the player's side first, then the code. -->

## Why

## Checks

- [ ] It builds (`port\build.bat`, or `port/build.sh`).
- [ ] `python tests/run.py` passes.
- [ ] Anything that changes the game is an option in `config.odin`, shown in
      the Panel, and **off by default** if it differs from the PlayStation original.
- [ ] A line at the top of `CHANGELOG.md`, in the voice of the entries there.
- [ ] No game code, art, sound or disc data added.
- [ ] Rendering change: timings before and after (`BOF4_FAST=1`, 1200 frames,
      `BOF4_TRACE=perf`) — pasted below, or not applicable.
- [ ] Temporary debug code removed.

## Photos

<!-- Before and after, for anything you can see. F12 in game. -->
