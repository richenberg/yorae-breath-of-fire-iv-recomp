// The game's text in another language (not a game feature): `[text]
// game_language`. translations/<lang>.tsv, built by tools/translation/extract.py
// from the player's own discs, pairs each US string (keyed by the FNV-1a hash
// of its bytes) with its translation.
//
// MESSAGE_TEXT (a0 message id; v0 its text) is hooked: the US string it
// returns is measured to the next string of its bank, hashed, and when the
// table has it, the translation is written into a ring in free RAM and
// returned instead. Strings keep the game's control codes, so boxes, pauses
// and choices work as written; tails (19 lo hi) were written out by the
// extractor, as the translated banks are not the ones loaded.
//
// Accented letters are drawn with the translation's own font page
// (translations/<lang>.font, the cells its patch redrew), put into VRAM over
// the US font while the language is on and put back when it is off.
package qol

import "core:fmt"
import "core:hash"
import "core:os"
import "core:strconv"
import "core:strings"

import cpu "ps:psx/cpu"
import render "ps:psx/render"

// Free RAM the translations are written into, as a ring (descriptions.odin
// uses 0x8001d000..0x8001e000; item names load from 0x80021800).
@(private = "file")
RING_AT :: 0x8001e000
@(private = "file")
RING_END :: 0x80021800
@(private = "file")
STRING_MAX :: 2048

// Bank bases (MESSAGE_TEXT: bank = id >> 13).
@(private = "file")
BANK0 :: 0x80010000
@(private = "file")
BANK2 :: 0x80017000
@(private = "file")
BANK4 :: 0x801eb000

// The font page: VRAM x 960, y 0, 64 halfwords by 256 rows.
@(private = "file")
FONT_X :: 960
@(private = "file")
FONT_W :: 64
@(private = "file")
FONT_H :: 256

// The language's codes for accented letters (the font cells it redrew).
@(private = "file")
Accent :: struct {
	r:    rune,
	code: u8,
}
@(private = "file")
ACCENTS := [?]Accent {
	{'ã', 0x5b}, {'â', 0x5c}, {'á', 0x5d}, {'ê', 0x5f}, {'é', 0x60}, {'ç', 0x7b},
	{'ó', 0x7c}, {'í', 0x7d}, {'ú', 0x7e}, {'ô', 0x3c}, {'õ', 0x3e},
}

@(private = "file")
tr: struct {
	loaded:       bool,
	strings:      map[u32][]u8, // by text
	by_place:     map[u64][]u8, // by text and index in its bank
	font:         [FONT_W * FONT_H]u16, // the translation's font page
	us_font:      [FONT_W * FONT_H]u16, // the US one, put back when off
	has_font:     bool,
	font_on:      bool,
	ring:         u32,
	message_text: cpu.Func_Proc,
	text_draw:    cpu.Func_Proc,
	// The item, weapon, armour, accessory and skill names block (INIT.EMI at
	// 0x80021800): the translation's, and the US one put back when off.
	names:        []u8,
	names_us:     []u8,
	// Enemy names, US to translated, drawn translated (TEXT_DRAW).
	enemies:      map[string][]u8,
	tick:         int,
}

@(private)
translate_init :: proc() -> bool {
	tr.ring = RING_AT
	tr.message_text = cpu.hook(MESSAGE_TEXT, translate_message) or_return
	tr.text_draw = cpu.hook(TEXT_DRAW, translate_text_draw) or_return
	return true
}

// Load the table and font for the language, once.
@(private = "file")
translate_load :: proc() {
	if tr.loaded {
		return
	}
	tr.loaded = true
	lang := LANGUAGE_KEYS[config.game_language]
	if lang == "pt" {
		lang = "pt-br"
	}
	path := fmt.tprintf("translations/%s.tsv", lang)
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil {
		fmt.eprintln("translate: no", path, "- run tools/translation/extract.py")
		return
	}
	for line, n in strings.split_lines(string(data), context.temp_allocator) {
		if n == 0 || line == "" {
			continue
		}
		f := strings.split(line, "\t", context.temp_allocator)
		if len(f) < 4 {
			continue
		}
		key, ok := strconv.parse_uint(f[0], 16)
		if !ok {
			continue
		}
		t := encode(f[3])
		if _, has := tr.strings[u32(key)]; !has {
			tr.strings[u32(key)] = t
		}
		place := strings.split(f[1], ":", context.temp_allocator)
		if len(place) == 3 {
			if index, iok := strconv.parse_uint(place[2]); iok {
				tr.by_place[u64(key) << 16 | u64(index)] = t
			}
		}
	}
	if names, nerr := os.read_entire_file(fmt.tprintf("translations/%s.names", lang), context.allocator); nerr == nil && len(names) > 4 {
		tr.names = names[4:]
	}
	if en, eerr := os.read_entire_file(fmt.tprintf("translations/%s.enemies.tsv", lang), context.temp_allocator); eerr == nil {
		for line, n in strings.split_lines(string(en), context.temp_allocator) {
			f := strings.split(line, "	", context.temp_allocator)
			if n == 0 || len(f) < 2 || f[0] == "" {
				continue
			}
			t := encode(f[1])
			tr.enemies[strings.clone(f[0])] = t[:len(t) - 1] // without the terminator
		}
	}
	font_path := fmt.tprintf("translations/%s.font", lang)
	if font, ferr := os.read_entire_file(font_path, context.temp_allocator); ferr == nil && len(font) >= 4 + FONT_W * FONT_H * 2 {
		tile := font[4:]
		// Tiles of 32x32 halfwords, across then down (docs/disc-files.md).
		for t in 0 ..< (FONT_W / 32) * (FONT_H / 32) {
			tx, ty := t % (FONT_W / 32), t / (FONT_W / 32)
			for r in 0 ..< 32 {
				for c in 0 ..< 32 {
					o := (t * 1024 + r * 32 + c) * 2
					tr.font[(ty * 32 + r) * FONT_W + tx * 32 + c] = u16(tile[o]) | u16(tile[o + 1]) << 8
				}
			}
		}
		tr.has_font = true
	}
	fmt.eprintln("translate:", len(tr.strings), "strings from", path)
}

// A table cell as game bytes: {xx} is a byte, accented letters the
// language's codes, the rest ASCII.
@(private = "file")
encode :: proc(s: string) -> []u8 {
	out := make([dynamic]u8, 0, len(s) + 1)
	i := 0
	for i < len(s) {
		if s[i] == '{' && i + 3 < len(s) && s[i + 3] == '}' {
			if v, ok := strconv.parse_uint(s[i + 1:i + 3], 16); ok {
				append(&out, u8(v))
				i += 4
				continue
			}
		}
		r, size := utf8_decode(s[i:])
		i += size
		code, has := u8(0), false
		for a in ACCENTS {
			if a.r == r {
				code, has = a.code, true
			}
		}
		if has {
			append(&out, code)
		} else if r < 0x80 {
			append(&out, u8(r))
		} else {
			append(&out, '?')
		}
	}
	append(&out, 0)
	return out[:]
}

@(private = "file")
utf8_decode :: proc(s: string) -> (rune, int) {
	for r, i in s {
		_ = i
		n := 1
		switch {
		case r >= 0x10000:
			n = 4
		case r >= 0x800:
			n = 3
		case r >= 0x80:
			n = 2
		}
		return r, n
	}
	return 0, 1
}

// MESSAGE_TEXT, the language's string in place of the US one.
@(private = "file")
translate_message :: proc() {
	id := cpu.state.r[4] & 0xffff
	tr.message_text()
	if config.game_language == .English {
		return
	}
	translate_load()
	text := cpu.state.r[2]
	end, ok := string_end(id, text)
	if !ok {
		return
	}
	key := hash.fnv32a(cpu.mem_slice(text, end - text))
	t, has := tr.by_place[u64(key) << 16 | u64(id & 0xfff)]
	if !has {
		t, has = tr.strings[key]
	}
	if !has || len(t) > STRING_MAX {
		return
	}
	if tr.ring + u32(len(t)) > RING_END {
		tr.ring = RING_AT
	}
	at := tr.ring
	for b, k in t {
		cpu.sb(at + u32(k), u32(b))
	}
	tr.ring = (at + u32(len(t)) + 3) &~ 3
	cpu.state.r[2] = at
}

// Where the string at text ends, as the extractor cut it: at the next string
// of its bank (strings may hold 00 as an operand).
@(private = "file")
string_end :: proc(id, text: u32) -> (u32, bool) {
	bank := (id >> 13) & 7
	base: u32
	switch bank {
	case 0:
		base = BANK0
	case 2:
		base = BANK2
	case 4:
		base = BANK4
	case 1, 3:
		base = BANK0 + cpu.lw(BANK0 + (bank - 1) / 2 * 4)
	case:
		return 0, false
	}
	if text < base || text >= base + 0x10000 {
		return 0, false
	}
	first := cpu.lhu(base)
	count := first / 2
	if count == 0 || count > 4096 {
		return 0, false
	}
	at := text - base
	next := u32(0x10000)
	for k in u32(0) ..< count {
		o := cpu.lhu(base + k * 2)
		if o > at && o < next {
			next = o
		}
	}
	if next == 0x10000 {
		// The bank's last string: to its terminator.
		n := u32(0)
		for n < STRING_MAX && cpu.lbu(text + n) != 0 {
			n += 1
		}
		return text + n + 1, true
	}
	return base + next, true
}

// Every vblank: the translation's font page in VRAM while its language is on,
// and its names block (checked every half second).
@(private)
translate_vblank :: proc() {
	want := config.game_language != .English
	if want {
		translate_load()
	}
	tr.tick += 1
	if want {
		name_slots_space()
	}
	if tr.tick % 30 == 0 && len(tr.names) > 0 {
		names_swap(want)
	}
	want &&= tr.has_font
	if want == tr.font_on && !want {
		return
	}
	// The game uploads its own font at start: check a few texels each vblank.
	src := &tr.font if want else &tr.us_font
	if want == tr.font_on && font_matches(src) {
		return
	}
	if want && !tr.font_on {
		for y in 0 ..< FONT_H {
			for x in 0 ..< FONT_W {
				tr.us_font[y * FONT_W + x] = render.vram[y * render.VRAM_W + FONT_X + x]
			}
		}
	}
	for y in 0 ..< FONT_H {
		for x in 0 ..< FONT_W {
			render.vram_put(i32(FONT_X + x), i32(y), src[y * FONT_W + x])
		}
	}
	tr.font_on = want
}

@(private = "file")
font_matches :: proc(src: ^[FONT_W * FONT_H]u16) -> bool {
	for k in 0 ..< 16 {
		at := (k * 997) % (FONT_W * FONT_H)
		x, y := at % FONT_W, at / FONT_W
		if render.vram[y * render.VRAM_W + FONT_X + x] != src[at] {
			return false
		}
	}
	return true
}

// The accented letter a translation's code draws, 0 for none.
@(private)
accent_rune :: proc(code: u8) -> rune {
	for a in ACCENTS {
		if a.code == code {
			return a.r
		}
	}
	return 0
}

@(private = "file")
NAMES_AT :: 0x80021800

// The names block in RAM as the language wants it: the US one is kept when
// first replaced and put back when the language is off.
@(private = "file")
names_swap :: proc(want: bool) {
	n := u32(len(tr.names))
	ram := cpu.mem_slice(NAMES_AT, n)
	is_tr := string(ram) == string(tr.names)
	if want && !is_tr {
		delete(tr.names_us)
		tr.names_us = make([]u8, n)
		copy(tr.names_us, ram)
		for b, k in tr.names {
			cpu.sb(NAMES_AT + u32(k), u32(b))
		}
	} else if !want && is_tr && len(tr.names_us) == int(n) {
		for b, k in tr.names_us {
			cpu.sb(NAMES_AT + u32(k), u32(b))
		}
	}
}

// TEXT_DRAW (string at [sp+16], a3 the elements to draw): an enemy's name
// drawn translated. The battle keeps the US name (the port keys moods by it).
@(private = "file")
translate_text_draw :: proc() {
	c := &cpu.state
	if config.game_language != .English && text_draw_spaced() {
		return
	}
	if config.game_language == .English || len(tr.enemies) == 0 || cpu.lhu(GAME_MODE) != 5 {
		tr.text_draw()
		return
	}
	src := cpu.lw(c.r[29] + 16)
	n := u32(0)
	for n < 9 && cpu.lbu(src + n) != 0 {
		n += 1
	}
	t: []u8
	has := false
	if n > 0 && n <= 8 {
		t, has = tr.enemies[string(cpu.mem_slice(src, n))]
	}
	if !has {
		tr.text_draw()
		return
	}
	if tr.ring + u32(len(t)) + 1 > RING_END {
		tr.ring = RING_AT
	}
	at := tr.ring
	for b, k in t {
		cpu.sb(at + u32(k), u32(b))
	}
	cpu.sb(at + u32(len(t)), 0)
	tr.ring = (at + u32(len(t)) + 4) &~ 3
	cpu.sw(c.r[29] + 16, at)
	if c.r[7] & 0xff == n {
		c.r[7] = c.r[7] &~ 0xff | u32(len(t))
	}
	tr.text_draw()
	cpu.sw(c.r[29] + 16, src)
}

// A name glued together to fit the translation's names block ("EspadaDoRei":
// it has no room for spaces) with its spaces ("Espada do Rei"): a word of
// letters only (the accent codes, below 0x80, count as small letters), a
// capital right after a small letter starting each next word; the joining
// words do/de/da/dos/das in small letters. ok false when raw is not one.
@(private = "file")
name_spaced :: proc(raw: []u8, out: ^[48]u8) -> (m: int, ok: bool) {
	small :: proc(b: u8) -> bool {return b >= 'a' && b <= 'z' || accent_rune(b) != 0}
	big :: proc(b: u8) -> bool {return b >= 'A' && b <= 'Z'}
	if len(raw) < 4 || len(raw) > 24 {
		return 0, false
	}
	breaks := 0
	for b, k in raw {
		if !small(b) && !big(b) {
			return 0, false
		}
		if k > 0 && big(b) && small(raw[k - 1]) {
			breaks += 1
		}
	}
	if breaks == 0 {
		return 0, false
	}
	for b, k in raw {
		if k > 0 && big(b) && small(raw[k - 1]) {
			out[m] = ' '
			m += 1
			e := k + 1
			for e < len(raw) && !big(raw[e]) {e += 1}
			w := string(raw[k:e])
			if w == "Do" || w == "De" || w == "Da" || w == "Dos" || w == "Das" {
				out[m] = 'd'
				m += 1
				continue
			}
		}
		out[m] = b
		m += 1
	}
	return m, true
}

// TEXT_DRAW (menus): a glued name drawn spaced, from the ring as the
// enemies' names are. False when the string is not one.
@(private = "file")
text_draw_spaced :: proc() -> bool {
	c := &cpu.state
	src := cpu.lw(c.r[29] + 16)
	n := u32(0)
	for n < 25 && cpu.lbu(src + n) != 0 {
		n += 1
	}
	out: [48]u8
	m, ok := name_spaced(cpu.mem_slice(src, n), &out)
	if !ok {
		return false
	}
	if tr.ring + u32(m) + 1 > RING_END {
		tr.ring = RING_AT
	}
	at := tr.ring
	for k in 0 ..< m {
		cpu.sb(at + u32(k), u32(out[k]))
	}
	cpu.sb(at + u32(m), 0)
	tr.ring = (at + u32(m) + 4) &~ 3
	cpu.sw(c.r[29] + 16, at)
	if c.r[7] & 0xff == n {
		c.r[7] = c.r[7] &~ 0xff | u32(m)
	}
	tr.text_draw()
	cpu.sw(c.r[29] + 16, src)
	return true
}

// The name slots messages draw with code 7 (an item got, a skill learnt;
// 32 bytes each, button_text.odin): a glued name there spaced in place,
// where it fits. Only a slot holding a name (letters to a NUL inside it).
@(private = "file")
NAME_SLOTS_AT :: 0x8011a64c
@(private = "file")
NAME_SLOT_SIZE :: 32
@(private = "file")
NAME_SLOTS :: 8

@(private = "file")
name_slots_space :: proc() {
	for i in u32(0) ..< NAME_SLOTS {
		at := NAME_SLOTS_AT + i * NAME_SLOT_SIZE
		n := u32(0)
		for n < NAME_SLOT_SIZE && cpu.lbu(at + n) != 0 {
			n += 1
		}
		if n == NAME_SLOT_SIZE {
			continue
		}
		out: [48]u8
		m, ok := name_spaced(cpu.mem_slice(at, n), &out)
		if !ok || u32(m) >= NAME_SLOT_SIZE {
			continue
		}
		for k in 0 ..< m {
			cpu.sb(at + u32(k), u32(out[k]))
		}
		cpu.sb(at + u32(m), 0)
	}
}
