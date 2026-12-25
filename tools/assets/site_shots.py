"""Take the screenshots the project page uses, with the autopilot.

Runs the built port (port/bof4.exe) once per shot: the autopilot loads the
first save on a copy of memory card 1, warps to the shot's map, waits for the
scene to settle and snaps the window. Each shot names an ini, so a feature can
be photographed on and off in the same place for a before/after pair.

    python tools/assets/site_shots.py [--jobs N] [--only hd2d-on,water-on]
                                      [--redo] [--list] [--out DIR]

Pictures go to docs/capturas/site/<slug>.png at the shot's own size (no
resizing: tools/assets/site_pack.py makes the web copies). The save and the
disc stay untouched; every run works on copies in a temporary folder.

Keys follow port/presets/*.ini: most picture effects are a strength from 0 to
1, not a switch (god_rays = 0.4). hd2d, anti_alias, bloom_effects,
depth_of_field, color_grade and vignette are the switches.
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

OUT = os.path.join(ct.ROOT, "docs", "capturas", "site")

# Every picture effect at zero: the baseline a "before" shot uses, and what
# each shot's own lines are laid on top of.
EFFECTS_OFF = """hd2d = false
light_sprites = 0
lighting = 0
sprite_rim = 0
sprite_relief = 0
sprite_shadows = 0
torch_shadows = 0
sun_occlusion = 0
blob_shadow = 1
point_lights = 0
contact_shadows = 0
tilt_shift = 0
scene_glow = 0
dust_motes = 0
god_rays = 0
glow_rays = 0
cloud_shadows = 0
canopy_shadows = 0
falling_leaves = 0
water_reflections = 0
heat_haze = 0
scanlines = 0
crt_mask = 0
crt_selective = false
pixel_art = off
anti_alias = false
sharpen = 0
bloom_effects = false
depth_of_field = false
color_grade = false
vignette = false
brightness = 0
contrast = 1
saturation = 1
temperature = 0
"""

# The look the page shows, as port/presets/02 HD-2D suave.ini sets it: the
# picture the user tuned by hand on the harbour, 23/12. The page used to show
# the full 01 HD-2D, which came out too strong and too saturated in a shot
# shrunk to a card, so the soft preset is what every "the port draws it"
# picture uses now. bloom_effects is on and color_grade, vignette and
# depth_of_field stay off, as the tuning left them. Scenery shadows came
# into the preset on 25/12, so posts, roofs and palms lay their own shadow
# in the page's pictures too.
HD2D = """hd2d = true
light_sprites = 0.3
lighting = 0.5
sprite_rim = 0.2
sprite_relief = 0.1
point_lights = 0.4
sprite_shadows = 0.5
torch_shadows = 0.3
sun_occlusion = 0.7
scenery_shadows = 0.6
blob_shadow = 0.5
contact_shadows = 0.3
tilt_shift = 0.5
scene_glow = 0.3
dust_motes = 0.5
god_rays = 0.4
glow_rays = 0.4
cloud_shadows = 0.4
canopy_shadows = 0.3
falling_leaves = 0.4
water_reflections = 0.8
heat_haze = 0.4
anti_alias = true
scanlines = 0.2
crt_mask = 0.5
sharpen = 0.6
bloom_effects = true
contrast = 1.05
saturation = 1.1
temperature = 0
"""

BASE = """[window]
hardware = true
widescreen = {widescreen}
aspect = {aspect}
size = {size}
detail = {detail}
fullscreen = false
fps_counter = false
smooth_motion = true
{effects}{window}
[audio]
pc_music = false
music_volume = 0
[ui]
language = {language}
[text]
game_language = {language}
ttf = true
scene_skip = true
{text}
[field]
instant_doors = true
[disc]
instant_loading = true
"""

# The autopilot: load the save, warp, let the scene settle, snap.
FIELD = ct.LOAD_SAVE + """until field
wait {settle}
snap
wait 10
quit
"""

# Same, with the camera turned first, for a better framing.
FIELD_TURN = ct.LOAD_SAVE + """until field
wait 60
press r1 {turn}
wait {settle}
snap
wait 10
quit
"""

# The options panel over the scene.
#
# The autopilot cannot open it: F1 is a key (it presses pad buttons only) and
# the emulated digital pad has no L3 (host.PAD_NAMES), so `press l3` was never
# a step at all and the script died on its first line -- the run then took no
# picture and the shot failed.  BOF4_PAINEL=<tab>:<present> (painel.odin) opens
# it instead, at a present of its own.
#
# While the panel is open emulation is paused, as the port pauses for any menu,
# so the script stops where it stands and cannot ask for a picture afterwards.
# The snapshot has to be asked for in the very vblank the panel opens: the panel
# is drawn into the overlay as it opens and the paused redraw then saves the
# window with it.  Hence the run of bare `snap`s, one per vblank: the one at
# PANEL_AT is the last picture the run writes, and that is the one kept.  The
# run then sits paused until its timeout, which is why these two shots are slow.
PANEL = (ct.LOAD_SAVE + "until field\nwait 100\n" + "snap\n" * 160 + "quit\n")
# Presents: on the harbour save the field is up at about 4010 in English and
# 4055 in Portuguese (the dialogue on the way runs at its own pace), so the run
# of snaps covers 4110-4270 in one and 4155-4315 in the other: the panel has to
# open in the stretch both cover.
PANEL_AT = 4200
PANEL_ENV = {"BOF4_PAINEL": "1:%d" % PANEL_AT}

# A fight on the map's own area, snapped once the HUD is up.
BATTLE = ct.LOAD_SAVE + """until field
wait 40
fight start
wait {settle}
snap
wait 10
quit
"""

# Walk into the nearest person and snap the dialogue box.
#
# `talk` on its own goes through the whole conversation and on to the next
# person, so by the time the script could snap, the box is long gone -- the
# shot was a picture of the street.  With `pulse manual` the autopilot stops
# answering, so the first box stays on screen, `talk` never finishes, and the
# step times out: a stuck step takes a snapshot of its own, and that is the
# picture wanted.  The `snap` after it only matters if a map has nobody to
# talk to.
TALK = ct.LOAD_SAVE + """until field
wait 60
pulse manual
timeout 900
talk
snap
wait 10
quit
"""

# The camp menu, for the Guide tab's lists.
#
# `pulse` is on when a script starts and keeps pressing confirm, which walks
# into the menu's first entry and back out of it again: the picture came out
# as the field, with no menu on it at all, under a caption promising one.
# `pulse off` was not enough: it only stops the confirm pulse in battles and
# events, while the pilot still backs out of menus on its own (autoplay.odin,
# "pulse manual: ... menus a talk opens are not backed out of"). So the menu
# opened and was closed again before the snap. `pulse manual` presses nothing.
# And the camp menu is opened with **start**, not triangle: triangle did
# nothing at all, which is why three runs in a row came out as the plain
# field. collect_textures.py's menus_script() is the recipe that works.
MENU = ct.LOAD_SAVE + """until field
wait 60
pulse manual
press start 6
wait {settle}
snap
wait 10
quit
"""


def shot(slug, map_id, caption, ini="", script=FIELD, settle=150, turn=40,
         aspect="16:9", size="1920x1080", detail=4, language="en",
         widescreen="true", window="", text="", timeout=480, env=None,
         crop=None):
    """One picture: a slug, where to stand and what to turn on.

    crop=(x, y, w, h) keeps that box of the frame and blows it back up to
    the frame's size, pixel for pixel. For a filter whose grain is one
    screen pixel wide (the CRT mask): shrunk to a card on the page the
    grain would average away to nothing, so the card shows a magnified
    piece of the real render instead of the whole scene.
    """
    return dict(slug=slug, map_id=map_id, caption=caption, ini=ini,
                script=script, settle=settle, turn=turn, aspect=aspect,
                size=size, detail=detail, language=language,
                widescreen=widescreen, window=window, text=text,
                timeout=timeout, env=env or {}, crop=crop)


# Maps picked from docs/capturas/mapas/ for what each one shows well.
HARBOUR = 0x1011    # Shikk, roofs over the water
BEACH = 0x0491      # palms and shallows
FOREST = 0x0493     # dense canopy
VILLAGE = 0x081B    # forest village from above
RIVER = 0x0806      # river, rocks and a bridge
CAVE = 0x1026       # cave lit by fire
TOWN = 0x1000       # desert town
WATERFALL = 0x0498  # the golden fall
TEMPLE = 0x1028     # the green-lit temple
DUNES = 0x041C      # open desert
WALL = 0x1031       # the wall town
DOCK = 0x1019       # boats at the pier
MARKET = 0x100C     # market stalls
TALKER = MARKET     # the market: a weapon seller a few steps from the tile

SHOTS = [
    # --- the pitch: the scene as the PS1 drew it, then as the port draws it
    shot("ps1-before", HARBOUR,
         "The PlayStation picture: 320x240, stretched to 4:3.",
         aspect="4:3", size="1280x960", detail=1, widescreen="false",
         window="smooth_textures = false\n"),
    shot("ps1-after", HARBOUR,
         "The same place, native widescreen with the HD-2D pass.",
         ini=HD2D, detail=6),

    # --- HD-2D
    shot("hd2d-off", HARBOUR, "HD-2D off.", detail=6),
    shot("hd2d-on", HARBOUR,
         "HD-2D on: tilt-shift, god rays, dust motes, lit sprites.",
         ini=HD2D, detail=6),

    # --- god rays and cloud shadows
    # A beam only shows where the map's hash puts one in view (sun.odin:
    # BEAM_SHARE, 28 cells in 100, and the foot has to fall inside
    # BEAM_FOOT_X/Y of the view's centre), while god_rays dims everything
    # round the beams by SKY_DIM, 110/256. At 0.7, on a spot with no beam in
    # frame, the whole picture simply went 30% darker and the pair sold the
    # feature backwards; the wall town was no better. So the rays are kept
    # low, for the warmth without the dimming, and the drifting shadow
    # patches carry the pair -- they read clearly on open sand.
    shot("rays-off", BEACH, "No sky lighting.", detail=6),
    shot("rays-on", BEACH,
         "Cloud shadows drifting over the ground, under the sky's own light.",
         ini="god_rays = 0.25\ncloud_shadows = 0.9\nsun_occlusion = 1\n"
             "dust_motes = 0.5\nlight_sprites = 0.6\n", detail=6),

    # --- water
    # The pier, not the harbour: on the harbour "water off" came out byte
    # for byte the same picture as "hd2d off", so the page showed one
    # "before" twice. Here the boats and walkways sit on open water.
    shot("water-off", DOCK, "Flat water, as on the disc.", detail=6),
    shot("water-on", DOCK, "The scene mirrored in the water.",
         ini="water_reflections = 1\ngod_rays = 0.4\nlight_sprites = 0.6\n"
             "lighting = 0.6\ncontact_shadows = 0.5\n", detail=6),

    # --- point lights and torch shadows
    shot("torches-off", CAVE, "Cave lighting as the game draws it.", detail=6),
    shot("torches-on", CAVE,
         "Fires light the walls and throw the scenery's shadow.",
         ini="point_lights = 1\ntorch_shadows = 0.8\nlight_sprites = 0.7\n"
             "lighting = 0.7\nsprite_relief = 0.6\ncontact_shadows = 0.5\n"
             "scene_glow = 0.6\nbloom_effects = true\nglow_rays = 0.5\n",
         detail=6),

    # --- CRT. The mask is one screen pixel wide, so it only shows on a
    # screen that gives the picture close to its own 1920: shrunk to the
    # page's width the grain averages away and the grade is what is left.
    shot("crt-off", TOWN, "The picture with no filter on it.",
         ini="color_grade = true\ncontrast = 1.1\n", detail=4),
    shot("crt-on", TOWN, "The CRT filter: scanlines and aperture mask.",
         ini="scanlines = 0.8\ncrt_mask = 0.8\ncrt_selective = false\n"
             "color_grade = true\ncontrast = 1.1\n", detail=4),

    # --- heat haze
    shot("desert", DUNES, "Heat haze over the south desert.",
         ini="heat_haze = 0.8\ngod_rays = 0.5\ncloud_shadows = 0.6\n"
             "sun_occlusion = 1\ncolor_grade = true\nlight_sprites = 0.6\n"
             "lighting = 0.6\ncontrast = 1.1\nsaturation = 1.1\n", detail=6),

    # --- widescreen and ultrawide, the same spot three times
    shot("aspect-43", WALL, "The game's own 4:3 frame.",
         aspect="4:3", size="1280x960", detail=6, widescreen="false",
         ini=HD2D),
    shot("aspect-169", WALL, "Real widescreen: the camera sees wider.",
         aspect="16:9", size="1920x1080", detail=6, ini=HD2D),
    shot("aspect-219", WALL, "Ultrawide, 21:9. 32:9 works too.",
         aspect="21:9", size="2560x1080", detail=6, ini=HD2D),

    # --- colour grading presets
    shot("preset-cinema", WATERFALL,
         "The Cinema preset: graded, vignetted, shallow focus.",
         ini="color_grade = true\nvignette = true\ntilt_shift = 0.7\n"
             "depth_of_field = true\nbloom_effects = true\nsharpen = 0.3\n"
             "light_sprites = 0.5\nlighting = 0.5\ncontrast = 1.15\n"
             "temperature = 0.2\n", detail=6),
    shot("preset-vivid", WATERFALL, "The Vivid preset.",
         ini="color_grade = true\nsaturation = 1.3\ncontrast = 1.1\n"
             "sharpen = 0.4\nanti_alias = true\n", detail=6),

    # --- the panel
    shot("panel-en", HARBOUR, "The options panel: F1, or L3 on a controller.",
         script=PANEL, ini=HD2D, detail=4, language="en",
         env=PANEL_ENV, timeout=400),
    shot("panel-pt", HARBOUR, "The same panel in Brazilian Portuguese.",
         script=PANEL, ini=HD2D, detail=4, language="pt",
         env=PANEL_ENV, timeout=400),

    # --- battle
    shot("battle", 0x080C, "Battle, with the redrawn HUD.",
         script=BATTLE, settle=900,
         ini="light_sprites = 0.6\nlighting = 0.6\nsprite_relief = 0.6\n"
             "contact_shadows = 0.5\ncolor_grade = true\nsharpen = 0.4\n",
         detail=6, timeout=700),

    # --- text
    # --- the dialogue font: the disc's bitmap against the redrawn TrueType.
    # The same box twice, same place and same line, with `ttf` the only
    # difference: BASE writes `ttf = true` and the shot's own `text` lines
    # come after it, so the later value is the one that counts.
    shot("ttf-off", TALKER, "The dialogue font as the disc draws it.",
         script=TALK, settle=120, language="en", detail=6, ini=HD2D,
         text="ttf = false\n"),
    shot("ttf-on", TALKER, "The same line, redrawn in TrueType.",
         script=TALK, settle=120, language="en", detail=6, ini=HD2D),

    shot("text-pt", TALKER, "The Brazilian Portuguese translation, in TrueType.",
         script=TALK, settle=120, language="pt", detail=6, ini=HD2D),
    shot("text-en", TALKER, "The same box in English.",
         script=TALK, settle=120, language="en", detail=6, ini=HD2D),

    # --- menus: the same pair as the dialogue above, on the camp menu.
    # The site showed only the redrawn one, with nothing to compare it to.
    # Same place, same menu, same frame, `ttf` the only difference.
    shot("menu-off", HARBOUR, "The camp menu as the disc draws it.",
         script=MENU, settle=150, detail=6, ini=HD2D,
         text="ttf = false\n"),
    shot("menu", HARBOUR, "The camp menu, drawn in TrueType.",
         script=MENU, settle=150, detail=6, ini=HD2D),

    # --- scenery, for the gallery
    shot("scenery-dock", DOCK, "Boats at the pier.", ini=HD2D, detail=6),
    shot("scenery-wall", WALL, "The wall town.", ini=HD2D, detail=6),
    shot("scenery-temple", TEMPLE, "The temple, lit from within.",
         ini=HD2D + "bloom_effects = true\nglow_rays = 0.6\n", detail=6),
    shot("scenery-market", MARKET, "Market stalls.", ini=HD2D, detail=6),
    shot("scenery-beach", BEACH, "The shallows.", ini=HD2D, detail=6),
    shot("scenery-town", TOWN, "The desert town.", ini=HD2D, detail=6),
]


# Where to stand when the save's own tile lies outside the warped map (the
# picture then comes out black, or empty). The most interesting one is kept
# and remembered in tiles.tsv, so the other shots on that map start there.
TILES = [None, (8, 8), (4, 4), (12, 12), (16, 16), (8, 16), (16, 8),
         (20, 20), (6, 12), (24, 24), (12, 24), (24, 12), (32, 32)]
# A picture worth keeping, by interest() below. Anything under about 10 is an
# empty one: a flat sky or field with the leader alone in it.
GOOD_ENOUGH = 14.0

# Tiles picked by hand from the scout's tries (docs/capturas/site/scout/<map>/).
# These maps are large and only part of them is built, so most tiles land the
# leader in an empty stretch; the pick is the one framing of each that shows
# the place. They are never looked for again: a shot on these maps starts here
# and stays here, which also keeps a before/after pair on the same spot.
PICKED = {
    "041c": (32, 32),   # desert: dunes with posts, bones and a wreck
    "0491": (16, 16),   # beach: palms, the path and the shallows
    "0493": (12, 24),   # forest: a clearing with tall trees, not only treetops
    "0806": (24, 12),   # river: the pool under the fall, for the reflections
    "081b": (20, 20),   # village: the square, its fountain and the houses
    "1019": (20, 20),   # pier: huts, walkways and a boat
    # 8,8 stands the leader at the edge of the lit ground with half the
    # frame in black; 12,12 puts the tent, the fire and the leader
    # together, which is what the pair is meant to show.
    "1026": (12, 12),   # cave camp: the tent and the fire
    "1002": (16, 16),   # the stepped town (no shot stands here now)
    "0498": (24, 12),   # the ruin's painted plaza, two of the party on it
    "100c": (16, 8),    # the market: awnings, carpets, fruit, the stall keepers
    # 16,16 and 20,20 both stand the leader on a roof, which is scenery and
    # not floor: there the game gives the character no light at all and
    # draws it as a flat black silhouette against the lit temple. 12,12 is
    # the platform with the green seal, where the leader is drawn in full.
    "1028": (12, 12),   # temple: the green seal, with the carved front behind
    "1031": (12, 24),   # the wall: the stair up to the red gate
    # None means the save's own tile, which on these two is the best spot
    # there is; it is written down so no other tile is ever tried.
    "1000": None,       # desert town: the gate, its palms and a passer-by
    "1011": None,       # harbour: the jetties, the boat and the crowd
}


def tiles_path():
    return os.path.join(OUT, "tiles.tsv")


def tiles_read():
    found = {}
    try:
        with open(tiles_path()) as f:
            for line in f:
                p = line.split()
                if len(p) == 3:
                    found[p[0]] = (int(p[1]), int(p[2]))
    except OSError:
        pass
    found.update(PICKED)  # a hand-picked tile wins over anything on file
    return found


def tiles_write(found):
    with open(tiles_path(), "w") as f:
        f.write("# map\tx\tz  (tools/assets/site_shots.py)\n")
        for m in sorted(found):
            if found[m] is None:   # the save's own tile: nothing to write
                continue
            f.write("%s\t%d\t%d\n" % (m, found[m][0], found[m][1]))


def interest(path):
    """How worth photographing a spot is: lit, and with something in it.

    Brightness alone picks an empty field of grass over a street of houses,
    so the share of lit pixels is multiplied by how much edge there is (a
    built scene has far more than a texture of leaves) and by how varied the
    colours are.
    """
    from PIL import Image, ImageFilter, ImageStat
    img = Image.open(path).convert("RGB").resize((320, 180))
    grey = img.convert("L")
    px = list(grey.getdata())
    share = sum(1 for v in px if v > 24) / len(px)
    if share < 0.25:
        return 0.0
    edges = ImageStat.Stat(grey.filter(ImageFilter.FIND_EDGES)).mean[0]
    colour = sum(ImageStat.Stat(img).stddev) / 3
    return share * (edges ** 0.5) * (colour ** 0.5)


def magnify(path, box):
    """Keep box = (x, y, w, h) of the picture and scale it back to the
    picture's size with nearest neighbour, so a one-pixel grain survives."""
    from PIL import Image
    x, y, w, h = box
    with Image.open(path) as img:
        size = img.size
        img.crop((x, y, x + w, y + h)).resize(size, Image.NEAREST).save(path)


def take(s, tile=None, out_dir=None):
    out = os.path.join(out_dir or OUT, s["slug"] + ".png")
    tmp = tempfile.mkdtemp(prefix="bof4_site_")
    try:
        for slot in (1, 2):
            src = os.path.join(ct.PORT, "bof4_slot%d.mcd" % slot)
            if os.path.exists(src):
                shutil.copy(src, os.path.join(tmp, "c%d.mcd" % slot))
        with open(os.path.join(tmp, "auto.txt"), "w") as f:
            f.write(s["script"].format(timeout=9000, settle=s["settle"],
                                       turn=s["turn"]))
        with open(os.path.join(tmp, "shot.ini"), "w", encoding="utf-8") as f:
            f.write(BASE.format(aspect=s["aspect"], size=s["size"],
                                detail=s["detail"], language=s["language"],
                                widescreen=s["widescreen"],
                                effects=EFFECTS_OFF + s["ini"],
                                window=s["window"], text=s["text"]))
        env = dict(os.environ)
        env.update({
            "SDL_AUDIODRIVER": "dummy",
            "BOF4_FAST": "1",
            "BOF4_WARP": ("%04x" % s["map_id"] if tile is None else
                          "%04x:%d,%d" % (s["map_id"], tile[0], tile[1])),
            "BOF4_CONFIG": os.path.join(tmp, "shot.ini"),
            "BOF4_MCD": os.path.join(tmp, "c1.mcd"),
            "BOF4_MCD2": os.path.join(tmp, "c2.mcd"),
            "BOF4_AUTO": os.path.join(tmp, "auto.txt"),
            "BOF4_DEBUG_DIR": tmp,
        })
        env.update(s.get("env") or {})
        try:
            subprocess.run([ct.EXE], cwd=ct.PORT, env=env,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           timeout=s["timeout"])
        except subprocess.TimeoutExpired:
            pass
        shots = sorted(glob.glob(os.path.join(tmp, "snap*_window.png")))
        if not shots:
            return False
        shutil.copy(shots[-1], out)
        if s.get("crop"):
            magnify(out, s["crop"])
        return True
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def scout_map(map_id, out_dir, timeout=200):
    """Photograph a map from every tile and keep the best spot.

    Cheap settings (low detail, small window, no effects) so a map's dozen
    tries are quick. Every try is kept in out_dir/<map>/ to look over by
    hand; the winner's tile is what the real shots then use.
    """
    key = "%04x" % map_id
    here = os.path.join(out_dir, key)
    os.makedirs(here, exist_ok=True)
    probe = shot("probe", map_id, "", detail=2, size="1920x1080",
                 aspect="16:9", settle=110, timeout=timeout)
    best, best_tile = 0.0, None
    for tile in TILES:
        name = "save" if tile is None else "%d_%d" % tile
        got = os.path.join(here, name + ".png")
        if not take(probe, tile, here):
            continue
        os.replace(os.path.join(here, "probe.png"), got)
        v = interest(got)
        if v > best:
            best, best_tile = v, tile
    return best_tile, best


def take_lit(s, known):
    """Take the shot, trying other tiles while the picture has nothing in it.

    A map the save has no tile on draws nothing but the leader: either on
    black, or -- and this is what used to slip through -- on a flat stretch of
    ground and sky, which is as lit as a street of houses. Brightness alone
    said yes to those, so the tile the scout had found was thrown away and the
    page got pictures of an empty field. The try is judged by interest()
    instead, which asks for detail and not just light.

    `known` maps a map id to the tile to stand on (tiles.tsv, PICKED): when it
    has one, that tile is used and no other is tried, so a map's shots all
    share a spot and a before/after pair stays comparable. It is added to only
    for a map that had none.
    """
    out = os.path.join(OUT, s["slug"] + ".png")
    key = "%04x" % s["map_id"]
    if key in known:
        return take(s, known[key]), known[key]
    best, best_tile, got = -1.0, None, False
    keep = os.path.join(OUT, "." + s["slug"] + ".best.png")
    for tile in TILES:
        if not take(s, tile):
            continue
        got = True
        v = interest(out)
        if v > best:
            best, best_tile = v, tile
            shutil.copy(out, keep)
        if v >= GOOD_ENOUGH:
            break
    if not got:
        return False, None
    if os.path.exists(keep):
        shutil.move(keep, out)
    if best_tile is not None:
        known[key] = best_tile
    return True, best_tile


def main():
    global OUT
    ap = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--jobs", type=int, default=3)
    ap.add_argument("--only", default="")
    ap.add_argument("--redo", action="store_true")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--scout", action="store_true",
                    help="photograph every map from every tile and write the "
                         "best spot of each to tiles.tsv")
    ap.add_argument("--out", default=OUT)
    a = ap.parse_args()

    if a.list:
        for s in SHOTS:
            print("%-16s %04x  %s" % (s["slug"], s["map_id"], s["caption"]))
        return 0

    OUT = a.out
    os.makedirs(OUT, exist_ok=True)
    want = [w.strip() for w in a.only.split(",") if w.strip()]

    if a.scout:
        maps = sorted({s["map_id"] for s in SHOTS
                       if not want or s["slug"] in want})
        scout_dir = os.path.join(OUT, "scout")
        os.makedirs(scout_dir, exist_ok=True)
        known = tiles_read()
        print("scouting %d map(s) with %d job(s)" % (len(maps), a.jobs))
        with ThreadPoolExecutor(max_workers=a.jobs) as pool:
            for m, (tile, score) in zip(
                    maps, pool.map(lambda m: scout_map(m, scout_dir), maps)):
                where = "none" if tile is None else "%d,%d" % tile
                print("  %04x  best %-7s score %.1f" % (m, where, score),
                      flush=True)
                if tile is not None:
                    known["%04x" % m] = tile
                elif "%04x" % m in known:
                    del known["%04x" % m]
        tiles_write(known)
        print("tiles written to " + tiles_path())
        print("tries kept in " + scout_dir)
        return 0
    todo = [s for s in SHOTS if not want or s["slug"] in want]
    if not a.redo:
        todo = [s for s in todo
                if not os.path.exists(os.path.join(OUT, s["slug"] + ".png"))]
    if not todo:
        print("nothing to do")
        return 0

    # Shots are grouped by map and a map's shots run one after another, so
    # the tile that lights the scene is looked for once and reused.
    known = tiles_read()
    groups = {}
    for s in todo:
        groups.setdefault("%04x" % s["map_id"], []).append(s)
    print("taking %d shot(s) on %d map(s) with %d job(s)"
          % (len(todo), len(groups), a.jobs))

    bad = []

    def run_map(items):
        out = []
        for s in items:
            ok, tile = take_lit(s, known)
            out.append((s["slug"], ok, tile))
        return out

    with ThreadPoolExecutor(max_workers=a.jobs) as pool:
        for res in pool.map(run_map, groups.values()):
            for slug, ok, tile in res:
                where = "" if tile is None else "  tile %d,%d" % tile
                print(("  ok   " if ok else "  FAIL ") + slug + where,
                      flush=True)
                if not ok:
                    bad.append(slug)
    tiles_write(known)
    if bad:
        print("failed: " + ", ".join(bad))
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main())
