// RetroAchievements (not a game feature; `[retroachievements] enabled`, off
// by default): the official achievement set of the game, through rcheevos'
// rc_client (port/vendor/rcheevos, MIT) and the port's layer over it
// (port/vendor/bof4_ra.c, built into vendor/bof4_ra.lib by build_ra.bat).
//
// The port is not a validated client, so it plays in softcore (the server
// turns any hardcore unlock into a softcore one; hardcore needs RAdmin's
// approval). The game is loaded by the US disc's hash (RA_GAME_HASH), and
// achievements are checked once per emulated vblank against the
// PS1's RAM and scratchpad, which the port keeps where the console has them.
//
// Server calls go over HTTPS with the system's curl.exe, one worker thread
// each; their answers are handed to rc_client on the game's thread.
// Credentials stay in the player's own bof4.ini (never tracked): user and
// token (or password, for the first login; the log then prints the token
// to put in its place).
package qol

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"

import cpu "ps:psx/cpu"
import host "ps:psx/host"

foreign import ra_lib "../../vendor/bof4_ra.lib"

@(private = "file")
Ra_Read :: #type proc "c" (address: u32, buffer: [^]u8, num_bytes: u32) -> u32

@(default_calling_convention = "c")
@(private = "file")
foreign ra_lib {
	ra_init :: proc(read: Ra_Read, user_agent: cstring) -> i32 ---
	ra_login_password :: proc(user, password: cstring) ---
	ra_login_token :: proc(user, token: cstring) ---
	ra_user_token :: proc() -> cstring ---
	ra_load_game :: proc(disc_path: cstring) ---
	ra_load_game_hash :: proc(hash: cstring) ---
	ra_frame :: proc() ---
	ra_idle :: proc() ---
	ra_request_next :: proc(after: i32, url, post, content_type: ^cstring) -> i32 ---
	ra_request_done :: proc(id: i32, body: [^]u8, body_length: u32, http_status: i32) ---
	ra_message_next :: proc(buf: [^]u8, size: i32) -> i32 ---
	ra_logged :: proc() -> i32 ---
	ra_loaded :: proc() -> i32 ---
}

// rcheevos' PlayStation map: main RAM, then the scratchpad.
@(private = "file")
RA_SCRATCH_BASE :: 0x200000

// The game's hash on RetroAchievements: the US disc SLUS-01324 (MD5 of its
// boot executable's name and bytes, as rcheevos hashes a PS1 disc), the one
// the port is recompiled from. The game is loaded by it rather than by
// hashing the player's disc: a patched disc (the uncensored patch rewrites
// the executable) hashes differently, yet the port runs the same game.
@(private = "file")
RA_GAME_HASH :: "118dc6b29c2fc5644f0bcee40c39a382"

// What the server knows the port by (product/version, no spaces).
@(private = "file")
RA_USER_AGENT :: "BoF4Recomp/1.0"

@(private = "file")
Ra_Answer :: struct {
	id:     i32,
	body:   []u8,
	status: i32,
}

@(private = "file")
ra: struct {
	on:         bool,
	dispatched: i32, // the last request id handed to a worker
	lock:       sync.Mutex,
	answers:    [dynamic]Ra_Answer, // under lock
	disc:       string,
	loading:    bool,
	token_said: bool,
	unfair_said: bool,
}

// From config's init, with the disc image's path.
@(private)
retroachievements_init :: proc(disc: string) {
	if !config.ra_enabled || config.ra_user == "" || (config.ra_token == "" && config.ra_password == "") {
		return
	}
	if ra_init(ra_read, RA_USER_AGENT) == 0 {
		fmt.eprintln("retroachievements: rc_client not created")
		return
	}
	ra.on = true
	ra.disc = strings.clone(disc)
	user := strings.clone_to_cstring(config.ra_user, context.temp_allocator)
	if config.ra_token != "" {
		ra_login_token(user, strings.clone_to_cstring(config.ra_token, context.temp_allocator))
	} else {
		ra_login_password(user, strings.clone_to_cstring(config.ra_password, context.temp_allocator))
	}
}

// Once per emulated vblank (config.odin).
@(private)
retroachievements_vblank :: proc() {
	if !ra.on {
		return
	}
	// Answers in, then rc_client's frame, then new requests out.
	sync.mutex_lock(&ra.lock)
	answers := ra.answers[:]
	got := make([]Ra_Answer, len(answers), context.temp_allocator)
	copy(got, answers)
	clear(&ra.answers)
	sync.mutex_unlock(&ra.lock)
	for a in got {
		ra_request_done(a.id, raw_data(a.body), u32(len(a.body)), a.status)
		delete(a.body)
	}
	if ra_logged() != 0 && !ra.loading {
		ra.loading = true
		ra_load_game_hash(RA_GAME_HASH)
		if config.ra_token == "" && !ra.token_said {
			ra.token_said = true
			if t := ra_user_token(); t != nil {
				fmt.eprintfln("retroachievements: logged in; put `token = %s` in [retroachievements] and drop the password", t)
			}
		}
	}
	// Achievements are checked only in fair play: not with a cheat on, a
	// room warp, nor a debug warp or the autopilot (test runs).
	if ra_fair() {
		ra_frame()
	} else {
		ra_idle()
	}
	if !ra_fair() && !ra.unfair_said {
		ra.unfair_said = true
		host.osd_toast("RetroAchievements: pausado (trapacas, teleporte ou piloto)")
	}
	for {
		url, post, kind: cstring
		id := ra_request_next(ra.dispatched, &url, &post, &kind)
		if id == 0 {
			break
		}
		ra.dispatched = id
		job := new(Ra_Job)
		job^ = {id, strings.clone_from_cstring(url), post != nil ? strings.clone_from_cstring(post) : "", kind != nil ? strings.clone_from_cstring(kind) : ""}
		thread.create_and_start_with_poly_data(job, ra_fetch, self_cleanup = true)
	}
	buf: [256]u8
	for ra_message_next(&buf[0], len(buf)) != 0 {
		msg := string(cstring(&buf[0]))
		fmt.eprintln("retroachievements:", msg)
		host.osd_toast(msg)
	}
}

@(private = "file")
Ra_Job :: struct {
	id:   i32,
	url:  string,
	post: string,
	kind: string,
}

// One server call, on its own thread: curl with the post data from a
// temporary file (the password never shows in the process list), the
// status code on the last line.
@(private = "file")
ra_fetch :: proc(job: ^Ra_Job) {
	context = runtime.default_context()
	defer {
		delete(job.url)
		delete(job.post)
		delete(job.kind)
		free(job)
	}
	answer := Ra_Answer{id = job.id, status = -1}
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, "curl.exe", "-s", "-m", "30", "-A", RA_USER_AGENT, "-w", "\n%{http_code}")
	post_path := ""
	if job.post != "" {
		post_path = fmt.tprintf("%s/bof4_ra_%d.post", os.get_env("TEMP", context.temp_allocator), job.id)
		if os.write_entire_file(post_path, transmute([]u8)job.post) != nil {
			post_path = ""
		} else {
			append(&cmd, "--data-binary", fmt.tprintf("@%s", post_path))
			if job.kind != "" {
				append(&cmd, "-H", fmt.tprintf("Content-Type: %s", job.kind))
			}
		}
	}
	append(&cmd, job.url)
	state, out, _, err := os.process_exec({command = cmd[:]}, context.allocator)
	if post_path != "" {
		os.remove(post_path)
	}
	if err == nil && state.exit_code == 0 {
		text := string(out)
		if nl := strings.last_index_byte(text, '\n'); nl >= 0 {
			code := 0
			for c in text[nl + 1:] {
				if c >= '0' && c <= '9' {
					code = code * 10 + int(c - '0')
				}
			}
			answer.status = i32(code)
			answer.body = make([]u8, nl)
			copy(answer.body, out[:nl])
		}
	}
	delete(out)
	sync.mutex_lock(&ra.lock)
	append(&ra.answers, answer)
	sync.mutex_unlock(&ra.lock)
}

@(private = "file")
ra_fair :: proc() -> bool {
	if cheats_active() || (config.cheats_enabled && config.cheats_warp != 0) {
		return false
	}
	return os.get_env("BOF4_WARP", context.temp_allocator) == "" && os.get_env("BOF4_AUTO", context.temp_allocator) == "" && os.get_env("BOF4_REPLAY", context.temp_allocator) == ""
}

// rc_client's memory reads (game's thread, inside ra_frame).
@(private = "file")
ra_read :: proc "c" (address: u32, buffer: [^]u8, num_bytes: u32) -> u32 {
	n := num_bytes
	for i in 0 ..< n {
		a := address + i
		switch {
		case a < u32(len(cpu.ram)):
			buffer[i] = cpu.ram[a]
		case a >= RA_SCRATCH_BASE && a < RA_SCRATCH_BASE + u32(len(cpu.scratch)):
			buffer[i] = cpu.scratch[a - RA_SCRATCH_BASE]
		case:
			return i
		}
	}
	return n
}
