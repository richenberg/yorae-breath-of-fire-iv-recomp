r"""Which redrawn words are in which interface picture, for cleaning them.

    python tools/assets/ui_guide.py [folder]

For each PNG in the folder (default port/upscale/ui/, as the texture dump
names them: page, CLUT, box, depth, hash), lists the words of
port/assets/labels.tsv that lie in it with their place in the picture, into
TEXTOS.txt, and writes guia/<name>.png: the picture 4x on magenta with a red
frame round each word to erase.

The words a picture holds come from _palavras/<name>.txt, written by the
texture dump beside each sheet: the boxes of the words the game drew with
that very art (a page holds other art with the same CLUT on other screens).
Without it, every word whose box the picture draws is listed.
"""
import glob
import os
import re
import sys

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
LABELS = os.path.join(ROOT, "port", "assets", "labels.tsv")


def labels():
    out = []
    for line in open(LABELS, encoding="utf-8"):
        f = line.rstrip("\n").split("\t")
        if line.startswith("#") or len(f) < 10:
            continue
        px, py, bpp, cx, cy, u, v, w, h = map(int, f[:9])
        out.append((px, py, bpp, cx, cy, u, v, w, h, f[9].replace("|", " ")))
    return out


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "port", "upscale", "ui")
    guide = os.path.join(folder, "guia")
    os.makedirs(guide, exist_ok=True)
    words = labels()
    lines = [
        "Textos em cada imagem desta pasta (as palavras que o port redesenha em TrueType).",
        "x, y = canto superior esquerdo da palavra na imagem; l x a = largura x altura, em pixels.",
        "A pasta guia/ tem cada imagem ampliada 4x, com um quadro vermelho em volta de cada palavra.",
        "Imagens que não aparecem aqui não têm palavras redesenhadas: não precisa mexer nelas.",
        "",
    ]
    count = 0
    # In the order Windows Explorer shows them (numbers by value).
    natural = lambda p: [int(t) if t.isdigit() else t.lower() for t in re.split(r"(\d+)", os.path.basename(p))]
    for path in sorted(glob.glob(os.path.join(folder, "*.png")), key=natural):
        name = os.path.basename(path)
        # The dialogue font's sheets (page 960 with CLUT 240): its letters are
        # drawn in TrueType from them, so they stay as they are.
        if name.startswith(("960_0_0_240_", "960_0_16_240_")):
            continue
        p = name[:-4].split("_")
        if len(p) < 8:
            continue
        tx, ty, cx0, cy0, u0, v0 = map(int, p[:6])
        w, h = map(int, p[6].split("x"))
        bpp = 4 if p[7] == "t0" else 8
        found = [(t, u - u0, v - v0, lw, lh, (cx, cy)) for (px, py, b, cx, cy, u, v, lw, lh, t) in words
                 if px == tx and py == ty and b == bpp and u < u0 + w and v < v0 + h and u + lw > u0 and v + lh > v0]
        im = Image.open(path).convert("RGBA")
        alpha = im.getchannel("A")

        def drawn(x, y, lw, lh):
            box = alpha.crop((max(x, 0), max(y, 0), min(x + lw, im.width), min(y + lh, im.height)))
            # Mostly drawn: the page holds other art at other times, and a
            # word's box only grazing this picture is not in it.
            if x < 0 or y < 0 or x + lw > im.width or y + lh > im.height:
                return False
            hist = box.histogram()
            return sum(hist[1:]) >= box.width * box.height * 0.6

        # Only words this picture holds drawn (its CLUT's screens drew them).
        side = os.path.join(folder, "_palavras", name[:-4] + ".txt")
        if os.path.exists(side):
            boxes = {tuple(map(int, l.split())) for l in open(side) if l.strip()}
            found = [e for e in found if (e[1] + u0, e[2] + v0, e[3], e[4]) in boxes and
                     e[1] >= 0 and e[2] >= 0 and e[1] + e[3] <= w and e[2] + e[4] <= h]
        else:
            # The label's own CLUT then (other CLUTs draw other screens).
            found = [e for e in found if e[5] == (cx0, cy0) and drawn(e[1], e[2], e[3], e[4])]
        if not found:
            continue
        count += 1
        bg = Image.new("RGBA", im.size, (255, 0, 255, 255))
        bg.alpha_composite(im)
        big = bg.resize((im.width * 4, im.height * 4), Image.NEAREST)
        d = ImageDraw.Draw(big)
        lines.append(name)
        for t, x, y, lw, lh, _ in sorted(found, key=lambda e: (e[2], e[1])):
            d.rectangle((x * 4, y * 4, (x + lw) * 4 - 1, (y + lh) * 4 - 1), outline=(255, 0, 0, 255), width=2)
            lines.append("  %-14s x %3d  y %3d  %3d x %2d" % (t, x, y, lw, lh))
        lines.append("")
        big.save(os.path.join(guide, name))
    open(os.path.join(folder, "TEXTOS.txt"), "w", encoding="utf-8").write("\n".join(lines))
    print("%d pictures with words; TEXTOS.txt and guia/ in %s" % (count, folder))


if __name__ == "__main__":
    main()
