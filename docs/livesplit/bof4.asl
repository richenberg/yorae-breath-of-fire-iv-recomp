// LiveSplit autosplitter for the Breath of Fire IV recompiled port (bof4.exe).
// Needs `[speedrun] livesplit = true` in bof4.ini (Painel: JOGO > Ritmo >
// LiveSplit). The port keeps a block in its own memory (port/src/qol/timer.odin,
// Livesplit_Block), behind the 16-byte signature "BOF4-LIVESPLIT01":
//   +0x10 u64 igt_ms   the game's play clock in milliseconds
//   +0x18 u32 map_id   the map loaded
//   +0x1c u32 mode     1 loading, 2 field, 4 event, 5 battle, ...
//   +0x20 u32 updates  counts up each vblank the block is written
// Game time is the game's own play clock (as the save screen shows it).
// Splits are left to the runner (manual); add rules in split {} by map_id.
//
// Load it in LiveSplit: Edit Layout > + > Control > Scriptable Auto Splitter,
// and pick this file; set the timer to compare against Game Time.

state("bof4") {}

startup
{
	refreshRate = 30;
}

init
{
	vars.block = IntPtr.Zero;
	var target = new SigScanTarget(0,
		"42 4F 46 34 2D 4C 49 56 45 53 50 4C 49 54 30 31"); // BOF4-LIVESPLIT01
	foreach (var page in game.MemoryPages(true)) {
		var scanner = new SignatureScanner(game, page.BaseAddress, (int)page.RegionSize);
		var found = scanner.Scan(target);
		if (found != IntPtr.Zero) {
			vars.block = found;
			break;
		}
	}
	if (vars.block == IntPtr.Zero) {
		// The block is written once the option is on and the game runs.
		throw new Exception("BOF4 LiveSplit block not found yet");
	}
	vars.igt = new MemoryWatcher<ulong>(vars.block + 0x10);
	vars.map = new MemoryWatcher<uint>(vars.block + 0x18);
	vars.mode = new MemoryWatcher<uint>(vars.block + 0x1c);
	vars.watchers = new MemoryWatcherList() { vars.igt, vars.map, vars.mode };
}

update
{
	vars.watchers.UpdateAll(game);
}

isLoading
{
	// Game time comes from the play clock alone.
	return true;
}

gameTime
{
	return TimeSpan.FromMilliseconds((double)vars.igt.Current);
}

reset
{
	// The play clock going back (a new game or an earlier save loaded).
	return vars.igt.Current + 1000 < vars.igt.Old;
}
