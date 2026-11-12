r"""Collect the game's textures for upscaling without playing through it.

    python tools/assets/collect_textures.py [--jobs N] [--maps] [--battles] [--only 0400,1000] [--redo] [--dedupe]

Runs the built port (port/bof4.exe) once per field map with BOF4_WARP, the
texture dump on ([assets] dump), loading the first save on memory card 1
(a copy of port/bof4_slot1.mcd: the game never writes the real one), waits
for the map to draw, turns the camera both ways and quits. Battles: a fight
on every dungeon map (its area's enemies) and the 32 bosses. Every texture
drawn lands once in port/upscale/texturas/, named so the texture loader
finds the upscaled copy (port/upscale/carregar/). A map whose event never
gives control back is left at its timeout; what it drew is kept.

Spells: every skill id cast in turn (autoplay's `cast`) on a boss kept
standing, the party unhurt, so each spell's and dragon form's art is drawn.
Menus: each camp menu command opened and closed. The more the save has
(party members, dragon forms, items), the more is drawn: a late save gives
the most.

Without flags it does all of them. Progress is kept in
port/upscale/texturas/coleta.txt, so a stopped run picks up where it was.
The files come from the player's own disc: they stay out of git.
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import threading
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
PORT = os.path.join(ROOT, "port")
EXE = os.path.join(PORT, "bof4.exe")
TABLE = os.path.join(ROOT, "tools", "file_table.tsv")
OUT = os.path.join(PORT, "upscale", "texturas")
DONE = os.path.join(OUT, "coleta.txt")

AREA_BITS = {"M": 0x1000, "S": 0x0200, "D": 0x0400, "E": 0x0800}
BOSSES = 32
# A map with random encounters to stage the boss fights on (Caps' forest).
BOSS_MAP = 0x080C

# Title screen, the save list, the first save (autoplay.odin commands).
LOAD_SAVE = """timeout {timeout}
wait 700
press start 6
wait 300
press start 6
wait 300
press cross 6
wait 300
press cross 6
wait 300
press cross 6
wait 300
press cross 6
"""

FIELD = LOAD_SAVE + """until field
wait 90
press l1 40
wait 60
press r1 80
wait 60
quit
"""

FIGHT = LOAD_SAVE + """until field
{boss}fight start
wait 900
quit
"""

# Skills cast one per command menu (autoplay's cast queue), on a sturdy boss
# whose HP the cast refills; the party takes no damage (BOF4_CHEAT=hp).
SPELLS = LOAD_SAVE + """until field
boss 2
{casts}fight start
wait {wait}
quit
"""
SKILLS = range(1, 256)
SPELLS_PER_RUN = 12

# The camp menu's commands, each opened and backed out of.
MENU_COMMANDS = 9


def menus_script():
    steps = []
    for i in range(MENU_COMMANDS):
        steps.append("press start 6\nwait 240\n")
        steps.append("press down 6\nwait 45\n" * i)
        steps.append("press cross 6\nwait 120\npress cross 6\nwait 90\n")
        steps.append("press triangle 6\nwait 40\npress circle 6\nwait 40\n" * 3)
    return LOAD_SAVE + "until field\nwait 60\n" + "".join(steps) + "quit\n"


INI = """[assets]
dump = true
[audio]
pc_music = false
[window]
fullscreen = false
detail = 1
filter = nearest
"""


def field_maps():
    """Every field map id, from the file table's WORLD/AREA<letter><nnn>.EMI."""
    ids = []
    with open(TABLE, encoding="utf-8") as f:
        for line in f:
            path = line.rstrip("\n").split("\t")[-1]
            name = os.path.basename(path).upper()
            if not name.startswith("AREA") or not name.endswith(".EMI") or len(name) < 12:
                continue
            letter, num = name[4], name[5:8]
            if letter in AREA_BITS and num.isdigit():
                ids.append(AREA_BITS[letter] | int(num))
    return sorted(set(ids))


lock = threading.Lock()


def mark_done(key):
    with lock:
        with open(DONE, "a", encoding="utf-8") as f:
            f.write(key + "\n")


def run(key, script, warp, timeout_s, cheat=False):
    """One port run in its own temp folder (config, memory cards, script)."""
    tmp = tempfile.mkdtemp(prefix="bof4_collect_")
    try:
        for slot in (1, 2):
            src = os.path.join(PORT, "bof4_slot%d.mcd" % slot)
            if os.path.exists(src):
                shutil.copy(src, os.path.join(tmp, "c%d.mcd" % slot))
        with open(os.path.join(tmp, "auto.txt"), "w") as f:
            f.write(script)
        with open(os.path.join(tmp, "collect.ini"), "w") as f:
            f.write(INI)
        env = dict(os.environ)
        env.update({
            "SDL_AUDIODRIVER": "dummy",
            "BOF4_FAST": "1",
            "BOF4_WARP": "%04x" % warp,
            "BOF4_CONFIG": os.path.join(tmp, "collect.ini"),
            "BOF4_MCD": os.path.join(tmp, "c1.mcd"),
            "BOF4_MCD2": os.path.join(tmp, "c2.mcd"),
            "BOF4_AUTO": os.path.join(tmp, "auto.txt"),
        })
        if cheat:
            env["BOF4_CHEAT"] = "hp"
        try:
            subprocess.run([EXE], cwd=PORT, env=env, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, timeout=timeout_s)
        except subprocess.TimeoutExpired:
            pass
        try:
            dedupe()
        except OSError as e:
            print("dedupe: %s (next run tries again)" % e)
        mark_done(key)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


DEDUPE_LOCK = threading.Lock()


def dedupe():
    """One copy of each picture to upscale. A sheet another map's folder
    already has (the same name) goes. A sheet with the same pixels under
    another name (the same art loaded elsewhere in VRAM or with another
    CLUT's copy, as the characters' shadow on every map) goes too, listed in
    _copias.txt beside the one kept: tools/assets/copy_upscaled.py gives
    each name its upscaled copy."""
    from PIL import Image
    import hashlib
    with DEDUPE_LOCK:
        copies_path = os.path.join(OUT, "_copias.txt")
        copies = {}
        if os.path.exists(copies_path):
            for line in open(copies_path, encoding="utf-8"):
                f = line.rstrip("\n").split("\t")
                if len(f) == 2:
                    copies[f[0]] = f[1]
        seen, art = {}, {}

        # The games running meanwhile rename a sheet that grows: a file listed
        # may be gone by the time it is read or removed.
        def drop(p):
            side = os.path.join(os.path.dirname(p), "_palavras", os.path.basename(p)[:-4] + ".txt")
            for f in (p, side):
                try:
                    os.remove(f)
                except OSError:
                    pass

        files = []
        for root, _, names in os.walk(OUT):
            for n in names:
                if n.endswith(".png"):
                    p = os.path.join(root, n)
                    try:
                        files.append((os.path.getmtime(p), p))
                    except OSError:
                        pass
        # Of copies, the one in the most particular folder stays (an effect
        # first seen on a map, before effects had their own folder, goes to
        # efeitos/), then the oldest.
        def rank(p):
            parts = os.path.relpath(p, OUT).replace("\\", "/").split("/")
            return ["efeitos", "sprites", "ui", "cenario"].index(parts[0]) if parts[0] in ("efeitos", "sprites", "ui", "cenario") else 4

        files = [(rank(p), t, p) for t, p in files]
        for _, _, p in sorted(files):
            n = os.path.basename(p)
            if n in seen:
                drop(p)
                continue
            seen[n] = p
            try:
                im = Image.open(p).convert("RGBA")
            except OSError:
                continue
            key = hashlib.md5(b"%dx%d" % im.size + im.tobytes()).hexdigest()
            if key in art:
                copies[n] = os.path.basename(art[key])
                drop(p)
            else:
                art[key] = p
        with open(copies_path, "w", encoding="utf-8") as f:
            for k in sorted(copies):
                f.write("%s\t%s\n" % (k, copies[k]))


def count_files():
    n = 0
    for _, _, files in os.walk(OUT):
        n += sum(1 for f in files if f.endswith(".png"))
    return n


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--jobs", type=int, default=max(2, (os.cpu_count() or 4) // 2), help="games run at once (default half the cores)")
    ap.add_argument("--maps", action="store_true", help="field maps only")
    ap.add_argument("--battles", action="store_true", help="battles only")
    ap.add_argument("--spells", action="store_true", help="spells, skills and dragon forms only")
    ap.add_argument("--menus", action="store_true", help="camp menu screens only")
    ap.add_argument("--only", default="", help="comma-separated map ids (hex), for a test")
    ap.add_argument("--redo", action="store_true", help="run the chosen kinds again even if done (with --battles, --spells...)")
    ap.add_argument("--dedupe", action="store_true", help="only remove repeated pictures (see dedupe) and stop")
    a = ap.parse_args()
    if a.dedupe:
        dedupe()
        print("pictures now: %d" % count_files())
        return
    if not os.path.exists(EXE):
        sys.exit("port/bof4.exe missing: install or build the port first")
    if not os.path.exists(os.path.join(PORT, "bof4_slot1.mcd")):
        sys.exit("no save: play until the first save and save on memory card 1 (port/bof4_slot1.mcd)")
    os.makedirs(OUT, exist_ok=True)
    done = set()
    if os.path.exists(DONE):
        with open(DONE, encoding="utf-8") as f:
            done = {l.strip() for l in f if l.strip()}

    both = not (a.maps or a.battles or a.spells or a.menus)
    maps = [int(x, 16) for x in a.only.split(",")] if a.only else field_maps()
    jobs = []
    if a.maps or both:
        for m in maps:
            jobs.append(("map %04x" % m, FIELD.format(timeout=4000), m, 240, False))
    if a.battles or both:
        for m in maps:
            if m & 0xFF00 == 0x0400:  # dungeons and routes: their enemies
                jobs.append(("fight %04x" % m, FIGHT.format(timeout=5000, boss=""), m, 300, True))
        if not a.only:
            for b in range(1, BOSSES + 1):
                jobs.append(("boss %d" % b, FIGHT.format(timeout=5000, boss="boss %d\n" % b), BOSS_MAP, 300, True))
    if (a.spells or both) and not a.only:
        skills = list(SKILLS)
        for i in range(0, len(skills), SPELLS_PER_RUN):
            batch = skills[i:i + SPELLS_PER_RUN]
            casts = "".join("cast %d\n" % k for k in batch)
            script = SPELLS.format(timeout=30000, casts=casts, wait=1100 * len(batch))
            jobs.append(("spells %d-%d" % (batch[0], batch[-1]), script, BOSS_MAP, 900, True))
    if (a.menus or both) and not a.only:
        jobs.append(("menus", menus_script(), BOSS_MAP, 600, False))
    if not a.redo:
        jobs = [j for j in jobs if j[0] not in done]
    total = len(jobs)
    print("%d runs to go (%d done before), %d at a time; textures now: %d" % (total, len(done), a.jobs, count_files()))
    finished = [0]

    def one(job):
        key, script, warp, timeout_s, cheat = job
        run(key, script, warp, timeout_s, cheat)
        with lock:
            finished[0] += 1
            print("[%d/%d] %s  (%d textures)" % (finished[0], total, key, count_files()), flush=True)

    with ThreadPoolExecutor(max_workers=max(1, a.jobs)) as pool:
        list(pool.map(one, jobs))
    print("done: %d textures in %s" % (count_files(), OUT))


if __name__ == "__main__":
    main()
