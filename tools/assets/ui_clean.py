r"""Erase the words from the interface art, so the TrueType text stands alone.

    python tools/assets/ui_clean.py [--apply] [name ...]

Every interface picture the game draws carries its words painted into the art.
With the TrueType font on, the port writes the word again over the picture, so
the painted one has to go or the two show through each other. A picture with
its words erased goes in port/upscale/ui/ (and from there into
port/upscale/carregar/ui/, which is what the game loads); each picture only
counts for the exact variant its name ends in, the texture's hash.

Where the words are is not guessed: the texture dump writes the boxes beside
each sheet, in _palavras/<name>.txt, one `x y w h` a line, in the page's own
coordinates (the picture starts at the u, v in its name, so the box is moved
by that much). Inside a box this tool separates the ink from what it sits on
instead of painting the whole box over: a colour of the box that is also in
the frame of pixels just outside it belongs to the plate, anything else is a
letter. The letters are then filled in from their neighbours, so a gradient,
a border or a bar crossing the box survives. Where the word sits on nothing
(a transparent frame), the letters simply become transparent.

Without --apply nothing is written: it says what it would do and leaves a
review picture per texture in port/upscale/ui/limpeza/<name>.png, the art
before and after at 4x on magenta, with the boxes framed. Name any texture to
work on a few; with no names it goes through every dumped interface picture
that has words.
"""
import collections
import glob
import os
import re
import sys

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
UPSCALE = os.path.join(ROOT, "port", "upscale")
DUMP = os.path.join(UPSCALE, "texturas", "ui")
OUT = os.path.join(UPSCALE, "ui")
SHEETS = os.path.join(OUT, "limpeza")
LABELS = os.path.join(ROOT, "port", "assets", "labels.tsv")

# The dialogue font's own sheets: the port draws its TrueType letters from
# these, so their words are the font and stay as they are.
FONT_SHEETS = ("960_0_0_240_", "960_0_16_240_")

# page, py, CLUT x, CLUT y, u, v, w x h, depth, hash
NAME = re.compile(r"^(\d+)_(\d+)_(\d+)_(\d+)_(\d+)_(\d+)_(\d+)x(\d+)_t(\d+)_([0-9a-f]+)$")

MARGIN = 3        # how much plate around a box is read along with it
STROKE = 2        # a letter of this font is at most this many pixels across
SPAN = 0.9        # a patch reaching this much of the region runs the whole way
LONG = 6          # a patch this much wider than it is tall is a band, not a letter
RUN = 10          # ... as long as it is at least this long: no letter is
BULK = 0.25       # a patch holding this much of the region is the plate itself
PACKED = 0.9      # a box this full of ink is a word with no plate showing through
ZOOM = 4


def origin(name):
    """The picture's top left in the page, from its name."""
    m = NAME.match(name[:-4])
    if not m:
        return None
    g = m.groups()
    return int(g[4]), int(g[5])


def labels():
    """Every word the port redraws, as the port's own table lists it."""
    out = []
    for line in open(LABELS, encoding="utf-8"):
        f = line.rstrip("\n").split("\t")
        if line.startswith("#") or len(f) < 10:
            continue
        px, py, bpp, cx, cy, u, v, w, h = map(int, f[:9])
        out.append((px, py, bpp, cx, cy, u, v, w, h))
    return out


def from_labels(path, img):
    """Boxes for a picture the dump left no list beside.

    The page holds other art at other times, so only the words of this
    picture's own CLUT count, and only where the picture really draws them:
    a box that merely grazes it, or falls on a hole, belongs to another
    screen that shares the page.
    """
    name = os.path.basename(path)[:-4].split("_")
    tx, ty, cx0, cy0, u0, v0 = map(int, name[:6])
    w, h = map(int, name[6].split("x"))
    depth = 4 if name[7] == "t0" else 8
    alpha = img.getchannel("A")
    out = []
    for px, py, bpp, cx, cy, u, v, lw, lh in labels():
        if (px, py, bpp, cx, cy) != (tx, ty, depth, cx0, cy0):
            continue
        x, y = u - u0, v - v0
        if x < 0 or y < 0 or x + lw > w or y + lh > h:
            continue
        drawn = alpha.crop((x, y, x + lw, y + lh)).histogram()
        if sum(drawn[1:]) >= lw * lh * 0.6:
            out.append((x, y, lw, lh))
    return out


def word_boxes(path, img=None):
    """The boxes of the words painted into this picture, in its own pixels."""
    name = os.path.basename(path)
    beside = os.path.join(os.path.dirname(path), "_palavras", name[:-4] + ".txt")
    if not os.path.exists(beside):
        return from_labels(path, img) if img is not None else []
    u, v = origin(name)
    out = []
    for line in open(beside, encoding="utf-8").read().splitlines():
        if line.strip():
            x, y, w, h = map(int, line.split())
            out.append((x - u, y - v, w, h))
    return out


def clip(box, w, h):
    x, y, bw, bh = box
    x0, y0 = max(0, x), max(0, y)
    x1, y1 = min(w, x + bw), min(h, y + bh)
    return (x0, y0, x1, y1) if x1 > x0 and y1 > y0 else None


def shade(p):
    """What the eye sees: a see-through pixel is see-through, whatever is under it."""
    return (0, 0, 0, 0) if p[3] == 0 else tuple(p)


def broad(patch):
    """Does this patch survive being worn away from its edges STROKE times?"""
    left = set(patch)
    for _ in range(STROKE):
        left = {(x, y) for (x, y) in left
                if (x-1, y) in left and (x+1, y) in left and (x, y-1) in left and (x, y+1) in left}
        if not left:
            return False
    return True


def band(patch):
    """Is it a long thin run, like one stripe of a small plate?

    No letter of this font is six times as wide as it is tall, or as tall as
    it is wide, and none is ten pixels long either way. The stripes a small
    plate is banded with are both.
    """
    xs = {x for x, y in patch}
    ys = {y for x, y in patch}
    return (len(xs) >= max(RUN, LONG * len(ys))
            or len(ys) >= max(RUN, LONG * len(xs)))


def spans(patch, rx0, ry0, rx1, ry1):
    """Does it run the whole way across the region, as a frame or a rule does?

    Reaching both far sides is the point. The dark outline of a word also
    runs the length of the word, but it stops inside the margin; a rule under
    a row, the frame of a button or one row of a gradient carries on past the
    box and out of the region.
    """
    xs = {x for x, y in patch}
    ys = {y for x, y in patch}
    across = rx0 in xs and rx1 - 1 in xs and len(xs) >= (rx1 - rx0) * SPAN
    down = ry0 in ys and ry1 - 1 in ys and len(ys) >= (ry1 - ry0) * SPAN
    return across or down


def ink_of(px, box, w, h):
    """The letter pixels of one box.

    A letter of this font is a thin stroke: one or two pixels across,
    whichever way it is measured. What a word sits on is not. The fill of a
    button, the bar behind a label and the nothing around loose words are
    broad, and the hairlines that are not broad, the frame of a button or a
    rule under a row, run the whole way across instead.

    So the box is read with a margin of plate on every side, patches of one
    colour are followed from pixel to pixel, and a patch counts as plate if it
    survives being worn away from its edges three times, or if it spans the
    region. Everything else in the box is ink. A gradient costs nothing: each
    of its rows is a patch of its own, and each one spans.
    """
    spot = clip(box, w, h)
    if not spot:
        return set()
    x0, y0, x1, y1 = spot
    rx0, ry0 = max(0, x0 - MARGIN), max(0, y0 - MARGIN)
    rx1, ry1 = min(w, x1 + MARGIN), min(h, y1 + MARGIN)

    patches, seen_px = [], set()
    for y in range(ry0, ry1):
        for x in range(rx0, rx1):
            if (x, y) in seen_px:
                continue
            colour = shade(px[x, y])
            patch, queue = [], [(x, y)]
            seen_px.add((x, y))
            while queue:
                cx, cy = queue.pop()
                patch.append((cx, cy))
                for nx, ny in ((cx-1, cy), (cx+1, cy), (cx, cy-1), (cx, cy+1)):
                    if rx0 <= nx < rx1 and ry0 <= ny < ry1 and (nx, ny) not in seen_px \
                            and shade(px[nx, ny]) == colour:
                        seen_px.add((nx, ny))
                        queue.append((nx, ny))
            kind = (colour[3] == 0 or broad(patch) or band(patch)
                    or len(patch) >= BULK * (rx1 - rx0) * (ry1 - ry0)
                    or spans(patch, rx0, ry0, rx1, ry1))
            patches.append((set(patch), kind))

    plate = {p for patch, kind in patches if kind for p in patch}
    return {(x, y) for y in range(y0, y1) for x in range(x0, x1) if (x, y) not in plate}


def fill(img, ink):
    """Put back what the letters covered, reading along the row, then the column.

    These plates are flat, striped or barred: along a row the colour either
    holds or changes once. So for each pixel of ink the nearest plate to its
    left and to its right on the same row decide it, the nearer one winning
    and a tie keeping the colour they agree on; a pixel with plate on neither
    side asks its column the same way. Anything still unanswered, in the
    corner of a box that is all ink, grows in from its neighbours.
    """
    px = img.load()
    w, h = img.size

    def reach(x, y, dx, dy):
        """The nearest plate pixel this way, and how far off it is."""
        step = 0
        while True:
            x, y, step = x + dx, y + dy, step + 1
            if not (0 <= x < w and 0 <= y < h):
                return None
            if (x, y) not in ink:
                return step, px[x, y]

    answer = {}
    for (x, y) in ink:
        near = [n for n in (reach(x, y, -1, 0), reach(x, y, 1, 0)) if n]
        if not near:
            near = [n for n in (reach(x, y, 0, -1), reach(x, y, 0, 1)) if n]
        if not near:
            continue
        if len(near) == 2 and near[0][1] == near[1][1]:
            answer[(x, y)] = near[0][1]
        else:
            answer[(x, y)] = min(near)[1]
    for spot, colour in answer.items():
        px[spot] = colour
    left = set(ink) - set(answer)
    while left:
        edge = []
        for (x, y) in left:
            near = [px[nx, ny] for nx, ny in ((x-1, y), (x+1, y), (x, y-1), (x, y+1))
                    if 0 <= nx < w and 0 <= ny < h and (nx, ny) not in left]
            if near:
                edge.append((x, y, collections.Counter(near).most_common(1)[0][0]))
        if not edge:
            break
        for x, y, colour in edge:
            px[x, y] = colour
            left.discard((x, y))


def clean(path):
    """A copy of this picture with its words gone, and what was done to it."""
    img = Image.open(path).convert("RGBA")
    out = img.copy()
    px = out.load()
    w, h = out.size
    boxes = word_boxes(path, img)
    dense = 0
    erased = set()
    for box in boxes:
        spot = clip(box, w, h)
        if not spot:
            continue
        ink = ink_of(px, box, w, h)
        x0, y0, x1, y1 = spot
        if len(ink) > PACKED * (x1 - x0) * (y1 - y0):
            dense += 1          # the word fills its box: worth a look
        erased |= ink
    fill(out, erased)
    return img, out, boxes, len(erased), dense


def sheet(before, after, boxes, path):
    """Before and after at 4x on magenta, each box framed."""
    w, h = before.size
    pad = 8
    card = Image.new("RGBA", (w * ZOOM * 2 + pad * 3, h * ZOOM + pad * 2), (255, 0, 255, 255))
    for i, img in enumerate((before, after)):
        big = img.resize((w * ZOOM, h * ZOOM), Image.NEAREST)
        at = (pad + i * (w * ZOOM + pad), pad)
        card.alpha_composite(big, at)
        pen = ImageDraw.Draw(card)
        for box in boxes:
            spot = clip(box, w, h)
            if spot:
                x0, y0, x1, y1 = spot
                pen.rectangle([at[0] + x0 * ZOOM, at[1] + y0 * ZOOM,
                               at[0] + x1 * ZOOM - 1, at[1] + y1 * ZOOM - 1],
                              outline=(230, 40, 40, 255))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    card.convert("RGB").save(path)


def main():
    args = sys.argv[1:]
    apply = "--apply" in args
    wanted = [a for a in args if not a.startswith("--")]

    paths = sorted(glob.glob(os.path.join(DUMP, "**", "*.png"), recursive=True))
    paths = [p for p in paths if "_palavras" not in p and "limpeza" not in p]
    if wanted:
        paths = [p for p in paths if os.path.basename(p) in wanted]

    done = words = 0
    for path in paths:
        name = os.path.basename(path)
        if not origin(name):
            continue
        if name.startswith(FONT_SHEETS):
            continue
        before, after, boxes, erased, dense = clean(path)
        note = "" if not dense else "  %d caixa(s) cheia(s) de letra: conferir" % dense
        if not erased:
            print("%-58s nada a apagar%s" % (name[:58], note))
            continue
        sheet(before, after, boxes, os.path.join(SHEETS, name))
        if apply:
            after.save(os.path.join(OUT, name))
        print("%-58s %2d caixas, %4d px de letra%s%s" %
              (name[:58], len(boxes), erased, note, "" if apply else "  [ensaio]"))
        done += 1
        words += erased
    print("%d imagens, %d pixels de letra. Revise %s" % (done, words, SHEETS))
    if not apply:
        print("Nada foi escrito: repita com --apply.")


if __name__ == "__main__":
    main()
