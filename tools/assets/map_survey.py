"""Photograph every field map, to fill port/assets/map_tags.tsv.

Runs the built port (port/bof4.exe) once per field map with BOF4_WARP, the
autopilot loading the save on card 1 (a copy of port/bof4_slot1.mcd) and
waiting until the leader has control, then takes a snapshot of the window
with every picture effect off. Each map's picture goes to
docs/capturas/mapas/<id>.jpg (960x540); a map whose run gets stuck has none.
Maps already photographed are skipped (--redo to take them again).

    python tools/assets/map_survey.py [--jobs N] [--only 080c,1000] [--redo]
"""
import argparse
import glob
import os
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import collect_textures as ct  # noqa: E402

OUT = os.path.join(ct.ROOT, "docs", "capturas", "mapas")

SCRIPT = ct.LOAD_SAVE + """until field
wait 60
snap
wait 10
quit
"""

INI = """[window]
widescreen = true
aspect = 16:9
size = 1920x1080
detail = 2
hd2d = false
vignette = false
color_grade = false
fps_counter = false
[audio]
pc_music = false
[text]
scene_skip = true
"""


def shoot(m, timeout_s, spec=None, out=None):
    tmp = tempfile.mkdtemp(prefix="bof4_survey_")
    try:
        for slot in (1, 2):
            src = os.path.join(ct.PORT, "bof4_slot%d.mcd" % slot)
            if os.path.exists(src):
                shutil.copy(src, os.path.join(tmp, "c%d.mcd" % slot))
        with open(os.path.join(tmp, "auto.txt"), "w") as f:
            f.write(SCRIPT.format(timeout=4000))
        with open(os.path.join(tmp, "survey.ini"), "w") as f:
            f.write(INI)
        env = dict(os.environ)
        env.update({
            "SDL_AUDIODRIVER": "dummy",
            "BOF4_FAST": "1",
            "BOF4_WARP": spec or "%04x" % m,
            "BOF4_CONFIG": os.path.join(tmp, "survey.ini"),
            "BOF4_MCD": os.path.join(tmp, "c1.mcd"),
            "BOF4_MCD2": os.path.join(tmp, "c2.mcd"),
            "BOF4_AUTO": os.path.join(tmp, "auto.txt"),
            "BOF4_DEBUG_DIR": tmp,
        })
        try:
            subprocess.run([ct.EXE], cwd=ct.PORT, env=env, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, timeout=timeout_s)
        except subprocess.TimeoutExpired:
            pass
        shots = sorted(glob.glob(os.path.join(tmp, "snap*_window.png")))
        if not shots:
            return False
        from PIL import Image
        img = Image.open(shots[0]).convert("RGB").resize((960, 540))
        img.save(out or os.path.join(OUT, "%04x.jpg" % m), quality=82)
        return True
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


# Tiles tried on a map whose picture is dark (the save's tile lies outside a
# small map: a town's room), the brightest picture kept.
TILES = [(4, 4), (8, 8), (12, 12), (8, 16), (16, 8), (20, 20), (6, 12)]


def lit(path):
    """The share of a picture's pixels that are not black."""
    from PIL import Image
    img = Image.open(path).convert("L").resize((96, 54))
    px = list(img.getdata())
    return sum(1 for v in px if v > 24) / len(px)


def retry_dark(m):
    path = os.path.join(OUT, "%04x.jpg" % m)
    best = lit(path) if os.path.exists(path) else 0.0
    tmp = tempfile.mkdtemp(prefix="bof4_try_")
    try:
        for x, z in TILES:
            if best > 0.6:
                break
            cand = os.path.join(tmp, "%d_%d.jpg" % (x, z))
            if shoot(m, 150, "%04x:%d,%d" % (m, x, z), cand):
                v = lit(cand)
                if v > best + 0.05:
                    best = v
                    shutil.copy(cand, path)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return best


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--only", default="")
    ap.add_argument("--redo", action="store_true")
    ap.add_argument("--dark", action="store_true", help="retry the maps whose picture is mostly black at other tiles")
    a = ap.parse_args()
    if a.dark:
        os.makedirs(OUT, exist_ok=True)
        maps = [int(x, 16) for x in a.only.split(",")] if a.only else ct.field_maps()
        dark = [m for m in maps if not os.path.exists(os.path.join(OUT, "%04x.jpg" % m)) or lit(os.path.join(OUT, "%04x.jpg" % m)) < 0.35]
        print("%d dark maps to retry" % len(dark), flush=True)
        n = [0]

        def again(m):
            v = retry_dark(m)
            n[0] += 1
            print("[%d/%d] %04x lit %.2f" % (n[0], len(dark), m, v), flush=True)

        with ThreadPoolExecutor(max_workers=max(1, a.jobs)) as pool:
            list(pool.map(again, dark))
        return
    os.makedirs(OUT, exist_ok=True)
    maps = [int(x, 16) for x in a.only.split(",")] if a.only else ct.field_maps()
    if not a.redo:
        maps = [m for m in maps if not os.path.exists(os.path.join(OUT, "%04x.jpg" % m))]
    print("%d maps to photograph" % len(maps), flush=True)
    done = [0, 0]

    def one(m):
        ok = shoot(m, 150)
        done[0] += 1
        done[1] += ok
        print("[%d/%d] %04x %s" % (done[0], len(maps), m, "ok" if ok else "no picture"), flush=True)

    with ThreadPoolExecutor(max_workers=max(1, a.jobs)) as pool:
        list(pool.map(one, maps))
    print("done: %d of %d photographed in %s" % (done[1], len(maps), OUT))


if __name__ == "__main__":
    main()
