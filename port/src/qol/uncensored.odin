// Whether the player's disc image carries the Uncensored patch (the scenes
// the US release cut), read from the game's own file table.
//
// `bof4tools uncensor` patches the image in place: a file whose size the
// patch changes cannot stay in its own sectors, so it is written past the end
// of the track and the executable's file table is pointed there, while every
// other file stays where it was. AREAM027 (the hot spring) always grows,
// since the patcher also copies AREAD013's textures into it, so its entry no
// longer holding the US sector is the mark of a patched image. AREAD145
// (Emperor Soniel's death) is built only with --jp, out of the Japanese
// release, and moves the same way: its entry tells that scene from the rest.
//
// The port cannot turn the scenes on by itself. They are changes to the disc
// files, built from a patcher this project does not ship (the player supplies
// it, as with the Dengeki store's translation), so all the Painel does is say
// what the image in play holds.
package qol

import cpu "ps:psx/cpu"

@(private = "file")
AREAM027_FILE :: 0x366
@(private = "file")
AREAM027_LBA :: 195946
@(private = "file")
AREAD145_FILE :: 0x2db
@(private = "file")
AREAD145_LBA :: 147831

@(private)
Uncensored :: enum u8 {
	No,      // the files as the US disc shipped
	Yes,     // the patch's scenes
	With_Jp, // and Emperor Soniel's death, from the Japanese release
}

// The file table is in emulated memory, so a zero entry means the game has
// not got that far yet: read as an unpatched disc.
@(private)
uncensored_now :: proc() -> Uncensored {
	m027 := cpu.lw(FILE_TABLE + AREAM027_FILE * 4)
	if m027 == 0 || m027 == AREAM027_LBA {
		return .No
	}
	d145 := cpu.lw(FILE_TABLE + AREAD145_FILE * 4)
	return d145 != 0 && d145 != AREAD145_LBA ? .With_Jp : .Yes
}
