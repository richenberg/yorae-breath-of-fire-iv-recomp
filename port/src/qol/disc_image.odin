// Which disc image the game reads: `[disc] image` in the config file (a .cue),
// for a patched disc such as a fan translation, whose data files (text, fonts,
// pictures) replace the US ones. The executable stays the US one (disc/), as
// the recompiled code is; a patch that changes code would not run right.
package qol

import "core:encoding/ini"
import "core:strings"

// The image the config names, or `default`. Read before the machine starts,
// so it parses the file on its own.
disc_image :: proc(default: string) -> string {
	path, _ := config_path()
	m, err, ok := ini.load_map_from_path(path, context.allocator)
	if err != nil || !ok {
		return default
	}
	if section, has := m["disc"]; has {
		if v, has_v := section["image"]; has_v && strings.trim_space(v) != "" {
			return strings.trim_space(v)
		}
	}
	return default
}
