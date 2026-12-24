"""Open the game standing where a site shot is taken, to tune it by hand.

site_shots.py photographs a scene and quits. This opens the same scene and
leaves it to you: the autopilot loads the save, warps to the shot's map and
then presses nothing (`pulse manual`), so the controls are yours. Press F1
for the options panel, change what you like, and the panel writes every
value back to the ini this gave it.

    python tools/assets/open_shot.py                  # the harbour, HD-2D
    python tools/assets/open_shot.py --list
    python tools/assets/open_shot.py scenery-dock     # any shot's scene
    python tools/assets/open_shot.py --map cave --reset

The ini is docs/capturas/site/variantes/cena.ini, kept between runs: what you
save in the panel is still there the next time, and a preset you name in the
panel lands in the same file as [preset.<name>]. --reset writes it again from
the shot's own settings, throwing your changes away.

The memory cards are copied to a temporary folder first, so the save on disc
is never written to. Saving in game therefore does not last.
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import collect_textures as ct  # noqa: E402
import site_shots as ss  # noqa: E402

CONFIG = os.path.join(ct.ROOT, "docs", "capturas", "site", "variantes",
                      "cena.ini")

# Maps by name, for --map: the same ids site_shots.py uses.
MAPS = {"harbour": ss.HARBOUR, "beach": ss.BEACH, "forest": ss.FOREST,
        "village": ss.VILLAGE, "river": ss.RIVER, "cave": ss.CAVE,
        "town": ss.TOWN, "waterfall": ss.WATERFALL, "temple": ss.TEMPLE,
        "dunes": ss.DUNES, "wall": ss.WALL, "dock": ss.DOCK,
        "market": ss.MARKET}

# Load the save, warp, wait for control, then keep hands off.
#
# The last line waits for about a year of vblanks, and it has to be there:
# autoplay.odin appends a `quit` of its own to every script, so a script that
# simply ends closes the game the moment the pilot is done. The timeout above
# it is larger still, because a step that outlives its timeout counts as stuck
# and the port leaves with status 3. `pulse manual` first, so nothing is
# pressed while you play.
FOREVER = 2_000_000_000       # vblanks; the wait that never finishes
HANDS_OFF = ct.LOAD_SAVE + """until field
pulse manual
timeout 2147483647
wait %d
""" % FOREVER


def one_per_key(text):
    """The ini with each key written once, where its last value stood.

    site_shots.py lays a shot's lines over a block of zeros and lets the
    later value win, which is what core:encoding/ini does when it reads.
    The panel, though, writes a value back at the key's *first* line, so
    with the key twice the player's tuning sits above a stale copy of it
    and is lost on the next run. Here the file is for a person to edit, so
    every key appears once, already holding the value that would have won.
    """
    last, sec = {}, ""
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("["):
            sec = s
        elif "=" in s and not s.startswith(("#", ";")):
            last[(sec, s.split("=", 1)[0].strip())] = s
    out, seen, sec = [], set(), ""
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("["):
            sec = s
            out.append(line)
        elif "=" in s and not s.startswith(("#", ";")):
            key = (sec, s.split("=", 1)[0].strip())
            if key in seen:
                continue
            seen.add(key)
            out.append(last[key])
        else:
            out.append(line)
    return "\n".join(out) + "\n"


def find(slug):
    for s in ss.SHOTS:
        if s["slug"] == slug:
            return s
    raise SystemExit("no shot called %r (try --list)" % slug)


def main():
    ap = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("slug", nargs="?", default="hd2d-on",
                    help="which shot's scene and settings to open with")
    ap.add_argument("--list", action="store_true", help="the shots by name")
    ap.add_argument("--map", help="a map by name, in place of the shot's: " +
                                  ", ".join(sorted(MAPS)))
    ap.add_argument("--config", default=CONFIG, help="the ini to use and write")
    ap.add_argument("--reset", action="store_true",
                    help="write the ini again from the shot's settings")
    ap.add_argument("--size", help="window size, e.g. 2560x1440")
    ap.add_argument("--detail", type=int, help="resolution scale, 1 to 9")
    ap.add_argument("--language", choices=("en", "pt"))
    a = ap.parse_args()

    if a.list:
        for s in ss.SHOTS:
            print("%-16s %04x  %s" % (s["slug"], s["map_id"], s["caption"]))
        return

    s = dict(find(a.slug))
    if a.map:
        s["map_id"] = MAPS[a.map]
    for key in ("size", "detail", "language"):
        if getattr(a, key):
            s[key] = getattr(a, key)

    os.makedirs(os.path.dirname(a.config) or ".", exist_ok=True)
    if a.reset or not os.path.exists(a.config):
        with open(a.config, "w", encoding="utf-8") as f:
            f.write(one_per_key(ss.BASE.format(
                aspect=s["aspect"], size=s["size"], detail=s["detail"],
                language=s["language"], widescreen=s["widescreen"],
                effects=ss.EFFECTS_OFF + s["ini"], window=s["window"],
                text=s["text"])))
        print("ini escrito do zero:", a.config)
    else:
        print("ini de antes, com o que voce salvou:", a.config)

    tmp = tempfile.mkdtemp(prefix="bof4_cena_")
    try:
        for slot in (1, 2):
            src = os.path.join(ct.PORT, "bof4_slot%d.mcd" % slot)
            if os.path.exists(src):
                shutil.copy(src, os.path.join(tmp, "c%d.mcd" % slot))
        auto = os.path.join(tmp, "auto.txt")
        with open(auto, "w") as f:
            f.write(HANDS_OFF.format(timeout=9000))

        env = dict(os.environ)
        env.update({
            "BOF4_WARP": "%04x" % s["map_id"],
            "BOF4_CONFIG": a.config,
            "BOF4_MCD": os.path.join(tmp, "c1.mcd"),
            "BOF4_MCD2": os.path.join(tmp, "c2.mcd"),
            "BOF4_AUTO": auto,
            "BOF4_DEBUG_DIR": tmp,
        })
        env.pop("BOF4_FAST", None)   # normal speed: you are playing it

        print("mapa %04x. O piloto carrega o save e para. F1 abre o painel."
              % s["map_id"])
        subprocess.run([ct.EXE], cwd=ct.PORT, env=env)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
