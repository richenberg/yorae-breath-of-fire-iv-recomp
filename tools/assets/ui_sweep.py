r"""Find the words ui_clean.py erased that nothing redraws.

    python tools/assets/ui_sweep.py [--out FILE] [--png DIR]

`ui_clean.py` takes a word off a plate so `qol/labels.odin` can draw it again
in TrueType from `port/assets/labels.tsv`. A plate cleaned without a row in
that table loses its word and gets nothing back, which is how a button ends
up blank in the game.

This compares every cleaned image in `port/upscale/carregar/ui/` with the
dump it came from (`port/upscale/texturas/ui/<kind>/`, same file name), reads
the boxes where they differ, and reports each box no row covers. Both are at
the game's own size, so the comparison is pixel for pixel, and a box is given
in the texture page's own u, v.

A file name carries where its art sits in VRAM:

    <page x>_<page y>_<clut x>_<clut y>_<u>_<v>_<w>x<h>_t<depth>_<hash>.png

so a box at (bx, by) inside the image is at (u + bx, v + by) on the page,
which is what a labels.tsv row's u, v, w, h are in.

With --png, each uncovered box is also written as a picture of that piece of
the dump, so the word can be read and typed into labels.tsv.
"""
import argparse
import os
import re
import sys

NAME = re.compile(
    r"^(\d+)_(\d+)_(\d+)_(\d+)_(\d+)_(\d+)_(\d+)x(\d+)_t(\d+)_[0-9a-f]+\.png$")

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
CLEAN = os.path.join(ROOT, "port", "upscale", "carregar", "ui")
DUMPS = os.path.join(ROOT, "port", "upscale", "texturas", "ui")
LABELS = os.path.join(ROOT, "port", "assets", "labels.tsv")


def rows():
    """Every labels.tsv row as (page_x, page_y, clut_x, clut_y, u, v, w, h)."""
    out = []
    with open(LABELS, encoding="utf-8") as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            c = line.rstrip("\n").split("\t")
            if len(c) < 9:
                continue
            try:
                r = tuple(int(c[i]) for i in (0, 1, 3, 4, 5, 6, 7, 8))
            except ValueError:
                continue
            # font 2 is the title font, the only kind whose replacement is
            # keyed on the CLUT too (labels.odin passes -1 for the rest, and
            # replace_find then matches on the page alone).
            titled = len(c) > 11 and c[11].strip() == "2"
            out.append(r + (titled,))
    return out


def boxes(a, b, w, h, gap=2):
    """Boxes of the pixels where images a and b differ, merged when within
    `gap` pixels of each other (letters of one word are one box)."""
    diff = [[False] * w for _ in range(h)]
    any_diff = False
    for y in range(h):
        ra, rb, rd = a[y * w:(y + 1) * w], b[y * w:(y + 1) * w], diff[y]
        for x in range(w):
            if ra[x] != rb[x]:
                rd[x] = True
                any_diff = True
    if not any_diff:
        return []
    found = []
    seen = [[False] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            if not diff[y][x] or seen[y][x]:
                continue
            # Flood the run of differing pixels, reaching `gap` across.
            stack = [(x, y)]
            seen[y][x] = True
            x0, y0, x1, y1 = x, y, x, y
            while stack:
                cx, cy = stack.pop()
                x0, y0, x1, y1 = min(x0, cx), min(y0, cy), max(x1, cx), max(y1, cy)
                for dy in range(-gap, gap + 1):
                    ny = cy + dy
                    if ny < 0 or ny >= h:
                        continue
                    for dx in range(-gap, gap + 1):
                        nx = cx + dx
                        if 0 <= nx < w and diff[ny][nx] and not seen[ny][nx]:
                            seen[ny][nx] = True
                            stack.append((nx, ny))
            found.append((x0, y0, x1 - x0 + 1, y1 - y0 + 1))
    # Merge boxes that overlap or touch: a word split by a wide space.
    merged = True
    while merged:
        merged = False
        for i in range(len(found)):
            for j in range(i + 1, len(found)):
                ax, ay, aw, ah = found[i]
                bx, by, bw, bh = found[j]
                if (ax <= bx + bw + gap and bx <= ax + aw + gap and
                        ay <= by + bh + gap and by <= ay + ah + gap):
                    nx, ny = min(ax, bx), min(ay, by)
                    found[i] = (nx, ny,
                                max(ax + aw, bx + bw) - nx,
                                max(ay + ah, by + bh) - ny)
                    found.pop(j)
                    merged = True
                    break
            if merged:
                break
    return found


def covered(box, page, clut, off, table):
    """Whether a labels.tsv row covers this box on this page."""
    bx, by, bw, bh = box
    u, v = off[0] + bx, off[1] + by
    for px, py, cx, cy, ru, rv, rw, rh, titled in table:
        if (px, py) != page:
            continue
        if titled and (cx, cy) != clut:
            continue
        # A row covers the box when their rectangles meet: a label's own box
        # is the word's, which is what was cleaned.
        if u < ru + rw and ru < u + bw and v < rv + rh and rv < v + bh:
            return True
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(ROOT, "docs", "projeto",
                                                  "ui-varredura.md"))
    ap.add_argument("--png", default="")
    ap.add_argument("--gap", type=int, default=2)
    args = ap.parse_args()

    try:
        from PIL import Image
    except ImportError:
        sys.exit("needs Pillow")

    table = rows()
    dumps = {}
    for kind in sorted(os.listdir(DUMPS)):
        d = os.path.join(DUMPS, kind)
        if os.path.isdir(d):
            for n in os.listdir(d):
                dumps.setdefault(n, (kind, os.path.join(d, n)))

    if args.png:
        os.makedirs(args.png, exist_ok=True)

    report, no_dump, unchanged, compared, done = [], [], 0, 0, 0
    for name in sorted(os.listdir(CLEAN)):
        m = NAME.match(name)
        if not m:
            continue
        px, py, cx, cy, u, v, w, h, _ = (int(g) for g in m.groups())
        if name not in dumps:
            no_dump.append(name)
            continue
        kind, dump = dumps[name]
        with Image.open(os.path.join(CLEAN, name)) as im:
            a = list(im.convert("RGBA").getdata())
            iw, ih = im.size
        with Image.open(dump) as im:
            if im.size != (iw, ih):
                no_dump.append(name + "  (size %s vs %s)" % (im.size, (iw, ih)))
                continue
            b = list(im.convert("RGBA").getdata())
        compared += 1
        found = boxes(a, b, iw, ih, args.gap)
        if not found:
            unchanged += 1
            continue
        loose = [bx for bx in found
                 if not covered(bx, (px, py), (cx, cy), (u, v), table)]
        if not loose:
            done += 1
            continue
        report.append((name, kind, (px, py), (cx, cy), (u, v), found, loose))
        if args.png:
            with Image.open(dump) as im:
                im = im.convert("RGBA")
                for i, (bx, by, bw, bh) in enumerate(loose, start=1):
                    piece = im.crop((bx, by, bx + bw, by + bh))
                    piece = piece.resize((bw * 4, bh * 4), Image.NEAREST)
                    piece.save(os.path.join(
                        args.png, "%s_%d.png" % (name[:-4], i)))

    lines = [
        "# Varredura das palavras em bitmap sem entrada no labels.tsv",
        "",
        "Gerada por `tools/assets/ui_sweep.py`. Cada caixa e uma regiao onde a",
        "imagem limpa (`port/upscale/carregar/ui/`) difere do dump original",
        "(`port/upscale/texturas/ui/`) e nenhuma linha do `port/assets/labels.tsv`",
        "cobre: a placa perdeu a palavra e nao ganha nada no lugar. u, v sao da",
        "pagina de textura, como na tabela.",
        "",
        "| Arquivo | Tipo | Pagina | CLUT | Caixas sem linha (u, v, w, h) |",
        "|---|---|---|---|---|",
    ]
    for name, kind, page, clut, off, found, loose in report:
        cells = "; ".join("%d, %d, %d, %d" % (off[0] + bx, off[1] + by, bw, bh)
                          for bx, by, bw, bh in loose)
        lines.append("| `%s` | %s | %d, %d | %d, %d | %s |"
                     % (name, kind, page[0], page[1], clut[0], clut[1], cells))
    lines += [
        "",
        "## Resumo",
        "",
        "- Imagens limpas comparadas com o dump: %d" % compared,
        "- **Com caixa sem linha no labels.tsv: %d**" % len(report),
        "- Com todas as caixas cobertas pela tabela: %d" % done,
        "- Iguais ao dump (nada foi tirado): %d" % unchanged,
        "- Sem dump para comparar: %d" % len(no_dump),
        "",
    ]
    if no_dump:
        lines.append("Sem dump (colete com `BOF4_SPRITES`, ou a arte mudou):")
        lines += ["- `%s`" % n for n in no_dump]
        lines.append("")
    with open(args.out, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print("compared %d, uncovered %d, covered %d, unchanged %d, no dump %d"
          % (compared, len(report), done, unchanged, len(no_dump)))
    print("wrote", args.out)


if __name__ == "__main__":
    main()
