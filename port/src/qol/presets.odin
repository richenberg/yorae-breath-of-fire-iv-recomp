// Presets: one choice that sets every gameplay option at once.
//
//   Original     the game as the PS1 plays it: every port feature off, every
//                rate x1, enemy AI as the game's own
//   Recommended  the port's defaults
//   Custom       anything else (shown, not chosen)
//
// The display, the audio latency, the language, the turbo speed and the
// autosave slot are the player's set-up, not the game's behaviour, so the
// presets leave them alone.
package qol

import host "ps:psx/host"

@(private)
Preset :: enum u8 {
	Original,
	Recommended,
	Custom,
}

// Whether a preset sets this option.
@(private = "file")
in_presets :: proc(o: Option) -> bool {
	// The picture's look is the player's set-up too.
	if o.page == .Display || o.page == .Picture {
		return false
	}
	switch o.section {
	case "audio", "ui", "turbo":
		return false
	}
	return !(o.section == "save" && o.key == "autosave_slot")
}

// The PS1 game's own value for an option, in the shape of its value.
@(private = "file")
set_original :: proc(o: Option) -> bool {
	changed := false
	switch v in o.value {
	case ^bool:
		// The one feature the PS1 has on: attacks shake the camera.
		want := o.section == "camera" && o.key == "screen_shake"
		changed, v^ = v^ != want, want
	case ^f64:
		want := clamp(1, o.lo, o.hi)
		changed, v^ = v^ != want, want
	case ^int:
	case ^host.Scale_Mode, ^host.Filter, ^host.Detail, ^host.Aspect, ^host.Window_Size, ^Language, ^Colorblind, ^Pixel_Art:
	case ^Enemy_AI:
		changed, v^ = v^ != .Original, .Original
	case ^Ko_Hp_Loss:
		changed, v^ = v^ != .Off, .Off
	}
	if changed && o.apply != nil {
		o.apply()
	}
	return changed
}

// The preset the options now match.
@(private)
preset_now :: proc() -> Preset {
	original, recommended := true, true
	saved := config
	for o in options {
		if !in_presets(o) {
			continue
		}
		recommended &= value_matches_default(o)
	}
	// Compare with the original values on a copy of the config.
	for o in options {
		if in_presets(o) {
			o_apply := o
			o_apply.apply = nil
			if set_original(o_apply) {
				original = false
			}
		}
	}
	config = saved
	if original {
		return .Original
	}
	return recommended ? .Recommended : .Custom
}

@(private = "file")
value_matches_default :: proc(o: Option) -> bool {
	offset := uintptr(option_address(o)) - uintptr(&config)
	size := option_size(o)
	a := ([^]u8)(uintptr(&config) + offset)
	b := ([^]u8)(uintptr(&config_defaults) + offset)
	for i in 0 ..< size {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

@(private = "file")
option_address :: proc(o: Option) -> rawptr {
	switch v in o.value {
	case ^bool:
		return v
	case ^f64:
		return v
	case ^int:
		return v
	case ^host.Scale_Mode:
		return v
	case ^host.Filter:
		return v
	case ^host.Detail:
		return v
	case ^host.Aspect:
		return v
	case ^host.Window_Size:
		return v
	case ^Enemy_AI:
		return v
	case ^Ko_Hp_Loss:
		return v
	case ^Language:
		return v
	case ^Colorblind:
		return v
	case ^Pixel_Art:
		return v
	}
	return nil
}

@(private = "file")
option_size :: proc(o: Option) -> int {
	switch _ in o.value {
	case ^bool:
		return size_of(bool)
	case ^f64:
		return size_of(f64)
	case ^int:
		return size_of(int)
	case ^host.Scale_Mode:
		return size_of(host.Scale_Mode)
	case ^host.Filter:
		return size_of(host.Filter)
	case ^host.Detail:
		return size_of(host.Detail)
	case ^host.Aspect:
		return size_of(host.Aspect)
	case ^host.Window_Size:
		return size_of(host.Window_Size)
	case ^Enemy_AI:
		return size_of(Enemy_AI)
	case ^Ko_Hp_Loss:
		return size_of(Ko_Hp_Loss)
	case ^Language:
		return size_of(Language)
	case ^Colorblind:
		return size_of(Colorblind)
	case ^Pixel_Art:
		return size_of(Pixel_Art)
	}
	return 0
}

// Set every option a preset covers; changed[i] is set for each one changed.
@(private)
preset_apply :: proc(p: Preset, changed: []bool) {
	for o, i in options {
		if !in_presets(o) {
			continue
		}
		switch p {
		case .Original:
			changed[i] |= set_original(o)
		case .Recommended:
			changed[i] |= preset_reset(o)
		case .Custom:
		}
	}
}

// Set the option to its built-in default, calling its apply on a change.
@(private = "file")
preset_reset :: proc(o: Option) -> bool {
	if value_matches_default(o) {
		return false
	}
	offset := uintptr(option_address(o)) - uintptr(&config)
	size := option_size(o)
	a := ([^]u8)(uintptr(&config) + offset)
	b := ([^]u8)(uintptr(&config_defaults) + offset)
	for i in 0 ..< size {
		a[i] = b[i]
	}
	if o.apply != nil {
		o.apply()
	}
	return true
}

@(private)
PRESET_TEXT := [Preset][2]string {
	.Original    = {"Original", "Original"},
	.Recommended = {"Recomendado", "Recommended"},
	.Custom      = {"Personalizado", "Custom"},
}
